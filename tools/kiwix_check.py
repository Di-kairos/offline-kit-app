#!/usr/bin/env python3
"""Сверка записей `kiwix` из catalog/catalog.json с OPDS Kiwix и meta4 (только stdlib).

Для каждой записи: выпуск в OPDS (name + flavour, самый свежий по dc:issued), ссылка на .zim.meta4,
размер и SHA-256 из meta4, сверка размера каталога с OPDS length, проверка лицензии.

Запуск: python3 tools/kiwix_check.py
Отчёт:  tools/kiwix_check_report.md
Код возврата: 1, если запись не найдена, без sha-256 или не удалось получить данные.
"""
import datetime as dt
import json
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "catalog" / "catalog.json"
REPORT = ROOT / "tools" / "kiwix_check_report.md"
OPDS = "https://opds.library.kiwix.org/catalog/v2/entries"
OPDS_HOSTS = {"opds.library.kiwix.org"}
META4_HOSTS = {"download.kiwix.org", "lb.download.kiwix.org"}
UA = "offline-kit-app-kiwix-check/0.1"
PAUSE = 0.3
SIZE_TOL = 0.05
KNOWN_LICENSES = {"CC BY-SA", "CC BY-SA 4.0", "Public domain (US)"}
ATOM = "{http://www.w3.org/2005/Atom}"
DCT = "{http://purl.org/dc/terms/}"
NC_ND = re.compile(r"\b(NC|ND)\b", re.IGNORECASE)


def local(tag):
    return tag.rsplit("}", 1)[-1]


def check_host(url, allowed):
    parts = urllib.parse.urlsplit(url)
    if parts.scheme != "https" or (parts.hostname or "") not in allowed:
        raise ValueError(f"адрес вне белого списка: {url}")


def fetch(url, allowed):
    """GET с проверкой хоста на исходном адресе и на каждом редиректе (не больше 5)."""
    time.sleep(PAUSE)
    check_host(url, allowed)

    class Redirects(urllib.request.HTTPRedirectHandler):
        max_redirections = 5

        def redirect_request(self, req, fp, code, msg, headers, newurl):
            check_host(newurl, allowed)
            return super().redirect_request(req, fp, code, msg, headers, newurl)

    opener = urllib.request.build_opener(Redirects)
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with opener.open(req, timeout=60) as resp:
        return resp.read()


def text_of(el):
    return (el.text or "").strip() if el is not None else ""


def opds_matches(name, flavour):
    """Все записи OPDS с данным name (с листанием по start=), затем фильтр по name и flavour (прямые дети entry)."""
    entries, start = [], 0
    while True:
        query = {"name": name}
        if start:
            query["start"] = start
        root = ET.fromstring(fetch(f"{OPDS}?{urllib.parse.urlencode(query)}", OPDS_HOSTS))
        entries += root.findall(ATOM + "entry")
        per_page = int(text_of(root.find(ATOM + "itemsPerPage")) or 0)
        total = int(text_of(root.find(ATOM + "totalResults")) or 0)
        if per_page <= 0 or start + per_page >= total:
            break
        start += per_page

    found = []
    for entry in entries:
        if text_of(entry.find(ATOM + "name")) != name:
            continue
        if text_of(entry.find(ATOM + "flavour")) != flavour:
            continue
        zim = next((l for l in entry.findall(ATOM + "link") if l.get("type") == "application/x-zim"), None)
        if zim is None:
            continue
        issued = dt.datetime.fromisoformat(text_of(entry.find(DCT + "issued")).replace("Z", "+00:00"))
        lic = next((text_of(c) for c in entry if local(c.tag) in ("rights", "license") and text_of(c)), None)
        found.append({
            "issued": issued,
            "issued_str": text_of(entry.find(DCT + "issued"))[:10],
            "meta4": zim.get("href"),
            "length": int(zim.get("length") or 0),
            "opds_license": lic,
        })
    if not found:
        return None
    # Самая свежая по dc:issued; при равенстве — больший адрес meta4 (SPEC §5).
    return max(found, key=lambda r: (r["issued"], r["meta4"]))


def parse_meta4(data):
    root = ET.fromstring(data)
    for f in root.iter():
        if local(f.tag) != "file":
            continue
        size, sha = None, None
        for child in f:
            if local(child.tag) == "size":
                size = int(text_of(child))
            elif local(child.tag) == "hash" and (child.get("type") or "").lower() == "sha-256":
                sha = text_of(child).lower()
        return size, sha
    return None, None


def license_status(cat_license, opds_license):
    bad = bool(NC_ND.search(cat_license)) or cat_license not in KNOWN_LICENSES
    if opds_license and NC_ND.search(opds_license):
        bad = True
    if bad:
        return "под вопросом"
    if opds_license:
        return "ок (по OPDS)"
    return "ок; из каталога, по OPDS не подтверждена"


def check_entry(entry):
    entry_id = entry["name"] if entry["flavour"] == "" else f"{entry['name']}/{entry['flavour']}"
    out = {"id": entry_id, "found": False, "issued": "", "meta4_size": None, "sha": False,
           "opds_length": None, "snapshot": entry["snapshotSizeBytes"], "diff_pct": None,
           "license": "", "problems": [], "error": None}
    try:
        match = opds_matches(entry["name"], entry["flavour"])
        if match is None:
            out["problems"].append("не найдена в OPDS (name + flavour)")
            return out
        out["found"] = True
        out["issued"] = match["issued_str"]
        out["opds_length"] = match["length"]

        out["diff_pct"] = (abs(entry["snapshotSizeBytes"] - match["length"]) / match["length"] * 100
                           if match["length"] else None)
        if out["diff_pct"] is not None and out["diff_pct"] > SIZE_TOL * 100:
            out["problems"].append(f"размер каталога расходится с OPDS на {out['diff_pct']:.1f} %")

        check_host(match["meta4"], META4_HOSTS)
        size, sha = parse_meta4(fetch(match["meta4"], META4_HOSTS))
        out["meta4_size"] = size
        out["sha"] = sha is not None
        if sha is None:
            out["problems"].append("в meta4 нет sha-256")

        out["license"] = license_status(entry["license"], match["opds_license"])
        if out["license"] == "под вопросом":
            out["problems"].append(f"лицензия под вопросом: каталог «{entry['license']}», OPDS «{match['opds_license'] or '—'}»")
        elif "не подтверждена" in out["license"]:
            out["problems"].append("лицензия из каталога, по OPDS не подтверждена")
    except Exception as exc:  # сеть, разбор XML, адрес вне белого списка
        out["error"] = f"{type(exc).__name__}: {exc}"
        out["problems"].append(f"ошибка проверки: {out['error']}")
    return out


def fmt_bytes(n):
    return f"{n:,}".replace(",", " ") if n is not None else "—"


def write_report(rows, today):
    lines = [
        f"# Сверка каталога Kiwix ({today})",
        "",
        "Источник: `catalog/catalog.json` (`kiwix`) и OPDS `opds.library.kiwix.org`, meta4 с `download.kiwix.org`.",
        "Скрипт: `tools/kiwix_check.py`. Расхождение = |snapshotSizeBytes − OPDS length| / OPDS length.",
        "",
        "| id | найдено | issued | meta4 size, байт | sha-256 | OPDS length, байт | snapshotSizeBytes, байт | расхождение | лицензия |",
        "|---|---|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        lines.append("| {} | {} | {} | {} | {} | {} | {} | {} | {} |".format(
            r["id"],
            "да" if r["found"] else "**нет**",
            r["issued"] or "—",
            fmt_bytes(r["meta4_size"]),
            "есть" if r["sha"] else "**нет**",
            fmt_bytes(r["opds_length"]),
            fmt_bytes(r["snapshot"]),
            f"{r['diff_pct']:.1f} %" if r["diff_pct"] is not None else "—",
            r["license"] or "—",
        ))
    lines += ["", "## Проблемы", ""]
    flagged = [r for r in rows if r["problems"]]
    if not flagged:
        lines.append("Проблем нет.")
    for r in flagged:
        for p in r["problems"]:
            lines.append(f"- `{r['id']}`: {p}")
    lines.append("")
    REPORT.write_text("\n".join(lines), encoding="utf-8")


def main():
    entries = json.loads(CATALOG.read_text(encoding="utf-8"))["kiwix"]
    rows = []
    for entry in entries:
        row = check_entry(entry)
        rows.append(row)
        status = "OK" if not row["problems"] else "; ".join(row["problems"])
        print(f"{row['id']}: {status}")
    write_report(rows, dt.date.today().isoformat())

    total = len(rows)
    n_found = sum(r["found"] for r in rows)
    n_sha = sum(r["sha"] for r in rows)
    n_problems = sum(1 for r in rows if r["problems"])
    hard_fail = any((not r["found"]) or (not r["sha"]) or r["error"] for r in rows)
    print(f"Записей: {total}, найдено в OPDS: {n_found}, с sha-256: {n_sha}, с проблемами: {n_problems}")
    print(f"Отчёт: {REPORT}")
    return 1 if hard_fail else 0


if __name__ == "__main__":
    sys.exit(main())
