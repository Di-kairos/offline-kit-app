#!/usr/bin/env python3
"""Списки «что иметь офлайн»: альбомы, фильмы, книги — Wikidata (CC0); классика — Open Opus (данные CC0).
Только стандартная библиотека.

--fetch : запросы; ответы как есть в tools/snapshots/lists_<list>_<stage>[_<k>].json
без флага: из снимков (без сети, детерминированно) строит
  tools/drafts/<list>.json      — кандидаты для ручного отбора (DRAFT_N строк);
  catalog/lists/<list>.json     — итог: только позиции из tools/lists_pick.json, в его порядке;
                                позиция вне кандидатов задаётся там целиком (title, creator, year).

Правила кандидатов (D-005 → D-006, ревью Codex 2026-12-04):
- Wikidata: топ CANDIDATES по общему числу sitelinks, вес — число разделов именно Википедии; равенство — QID;
- потолок MAX_PER_CREATOR на автора/исполнителя/режиссёра; серия (P179) и франшиза (P8345) — MAX_PER_SERIES;
- книги: только художественные формы (роман, повесть, пьеса, рассказ, поэма, сказка); «часть другого
  произведения» (P361) — не кандидат; без автора — не кандидат;
- классика: популярные композиторы Open Opus, все их популярные произведения (сначала «recommended»);
- названия: en, ru, uk; нет перевода — en; нет en — mul. Классика: ru/uk — в lists_pick.json вручную.
Окончательный состав и жанр каждой позиции утверждаются вручную в tools/lists_pick.json; жанры и квота — catalog/lists/genres.json.
aliases (музыка, классика) — вручную в lists_pick.json: как альбом подписан в тегах, если не совпадает с title/creator.
"""
import argparse
import glob
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ENDPOINT = "https://query.wikidata.org/sparql"
USER_AGENT = "offline-kit-app-build-lists/0.2"
TIMEOUT_SEC = 120
CANDIDATES = 400
BATCH = 50
PAUSE_SEC = 5
DRAFT_N = 100
MAX_PER_CREATOR = 2
MAX_PER_SERIES = 1
LANGS = ("en", "ru", "uk")
OPENOPUS = "https://api.openopus.org"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAP_DIR = os.path.join(ROOT, "tools", "snapshots")
DRAFT_DIR = os.path.join(ROOT, "tools", "drafts")
PICK_FILE = os.path.join(ROOT, "tools", "lists_pick.json")
OUT_DIR = os.path.join(ROOT, "catalog", "lists")
GENRES_FILE = os.path.join(OUT_DIR, "genres.json")   # D-018/D-019: жанры раздела и квота на жанр, правится вручную

PREFIXES = (
    "PREFIX wdt: <http://www.wikidata.org/prop/direct/>\n"
    "PREFIX wd: <http://www.wikidata.org/entity/>\n"
    "PREFIX wikibase: <http://wikiba.se/ontology#>\n"
    "PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>\n"
    "PREFIX schema: <http://schema.org/>\n"
    "PREFIX xsd: <http://www.w3.org/2001/XMLSchema#>\n"
)

BOOK_FORMS = "wd:Q8261 wd:Q149537 wd:Q25379 wd:Q49084 wd:Q37484 wd:Q5185279 wd:Q699"
# name -> (тело выборки кандидатов, свойство автора, свойство даты)
LISTS = {
    # Альбомов слишком много для ORDER BY по всем — порог отсекает на сервере (факт 2026-12-04: без него таймаут).
    "music": ("?item wdt:P31 wd:Q482994 ; wikibase:sitelinks ?sl . FILTER(?sl >= 25)", "wdt:P175", "wdt:P577"),
    "films": ("?item wdt:P31 wd:Q11424 .", "wdt:P57", "wdt:P577"),
    "books": (
        f"VALUES ?form {{ {BOOK_FORMS} }}\n  {{ ?item wdt:P7937 ?form }} UNION {{ ?item wdt:P31 ?form }}\n"
        "  FILTER NOT EXISTS { ?item wdt:P361 ?whole }",
        "wdt:P50", "wdt:P577",
    ),
}
ALL_LISTS = ["music", "classical", "films", "books"]


def q_candidates(body):
    return PREFIXES + (
        "SELECT DISTINCT ?item ?sitelinks WHERE {\n"
        f"  {body}\n  ?item wikibase:sitelinks ?sitelinks .\n"
        f"}}\nORDER BY DESC(?sitelinks) ?item\nLIMIT {CANDIDATES}\n"
    )


def values(qids):
    return "VALUES ?item { " + " ".join(f"wd:{q}" for q in qids) + " }"


# Метки и sitelinks — через MediaWiki API (wbgetentities, до 50 id): подсчёт по schema:isPartOf в WDQS даёт 504.
ENTITIES_API = "https://www.wikidata.org/w/api.php"
# Ключи sitelinks вида «xxwiki» — разделы Википедии, кроме этих проектов.
NON_WIKIPEDIA = {"commonswiki", "specieswiki", "metawiki", "mediawikiwiki", "wikidatawiki", "sourceswiki",
                 "outreachwiki", "wikimaniawiki", "foundationwiki", "incubatorwiki", "wikifunctionswiki"}


def entities_url(qids):
    return ENTITIES_API + "?" + urllib.parse.urlencode({
        "action": "wbgetentities", "ids": "|".join(qids), "props": "labels|sitelinks",
        "languages": "en|ru|uk|mul", "format": "json"})


def wikipedia_count(entity):
    return sum(1 for k in (entity.get("sitelinks") or {}) if k.endswith("wiki") and k not in NON_WIKIPEDIA)


def q_creators(qids, prop):
    return PREFIXES + (
        "SELECT ?item ?creator ?label WHERE {\n"
        f"  {values(qids)}\n  ?item {prop} ?creator .\n"
        '  OPTIONAL { ?creator rdfs:label ?label . FILTER(LANG(?label) IN ("en", "ru", "uk", "mul")) }\n}\n'
    )


def q_extra(qids, date_prop):
    return PREFIXES + (
        "SELECT ?item ?date ?series WHERE {\n"
        f"  {values(qids)}\n"
        f"  OPTIONAL {{ ?item {date_prop} ?date . }}\n"
        "  OPTIONAL { { ?item wdt:P179 ?series } UNION { ?item wdt:P8345 ?series } }\n"
        "}\n"
    )


MAX_RETRIES = 3
RETRY_CODES = {429, 500, 502, 503, 504}


def run_query(query):
    """Пауза перед каждым запросом; до MAX_RETRIES повторов на 429/5xx и сетевые ошибки."""
    body = urllib.parse.urlencode({"query": query, "format": "json"}).encode()
    for attempt in range(MAX_RETRIES + 1):
        time.sleep(PAUSE_SEC)
        req = urllib.request.Request(ENDPOINT, data=body, headers={
            "User-Agent": USER_AGENT, "Accept": "application/sparql-results+json"})
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT_SEC) as resp:
                raw = resp.read()
            try:
                json.loads(raw)   # WDQS при таймауте шлёт 200 и дописывает ошибку в тело — не сохраняем такое
                return raw
            except ValueError:
                if attempt == MAX_RETRIES:
                    raise RuntimeError("WDQS: обрезанный ответ (таймаут на сервере)")
                wait = 60
        except urllib.error.HTTPError as e:
            if e.code not in RETRY_CODES or attempt == MAX_RETRIES:
                raise
            wait = int(e.headers.get("Retry-After", 60)) if e.headers else 60
        except urllib.error.URLError:
            if attempt == MAX_RETRIES:
                raise
            wait = 60
        print(f"retry {attempt + 1}/{MAX_RETRIES} after {wait}s", file=sys.stderr)
        time.sleep(wait)


def snap(name, stage, k=None):
    suffix = f"_{k}" if k is not None else ""
    return os.path.join(SNAP_DIR, f"lists_{name}_{stage}{suffix}.json")


def save(path, raw):
    with open(path, "wb") as f:
        f.write(raw)
    print(f"saved {len(raw)} bytes -> {os.path.relpath(path, ROOT)}")


def qid(b, key="item"):
    return b[key]["value"].rsplit("/", 1)[-1]


def http_get(url):
    for attempt in range(MAX_RETRIES + 1):
        time.sleep(1 if attempt == 0 else 30)
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT_SEC) as resp:
                return resp.read()
        except (urllib.error.HTTPError, urllib.error.URLError):
            if attempt == MAX_RETRIES:
                raise
            print(f"retry {attempt + 1}/{MAX_RETRIES}: {url[:80]}", file=sys.stderr)


def clear_snapshots(name):
    # Старые пакеты не смешиваются с новыми после обрыва (ревью Codex).
    for path in glob.glob(os.path.join(SNAP_DIR, f"lists_{name}_*.json")):
        os.remove(path)


def fetch_classical():
    clear_snapshots("classical")
    raw = http_get(f"{OPENOPUS}/composer/list/pop.json")
    save(snap("classical", "composers"), raw)
    for c in json.loads(raw)["composers"]:
        cid = c["id"]
        if re.fullmatch(r"\d+", cid):
            save(snap("classical", "works", cid), http_get(f"{OPENOPUS}/work/list/composer/{cid}/Popular.json"))


def fetch(names):
    os.makedirs(SNAP_DIR, exist_ok=True)
    for name in names:
        if name == "classical":
            fetch_classical()
            continue
        clear_snapshots(name)
        body, creator_prop, date_prop = LISTS[name]
        raw = run_query(q_candidates(body))
        save(snap(name, "candidates"), raw)
        ids = [qid(b) for b in json.loads(raw)["results"]["bindings"]]
        ids = list(dict.fromkeys(q for q in ids if re.fullmatch(r"Q\d+", q)))
        for k in range(0, len(ids), BATCH):
            chunk, idx = ids[k:k + BATCH], k // BATCH
            save(snap(name, "entities", idx), http_get(entities_url(chunk)))
            save(snap(name, "creators", idx), run_query(q_creators(chunk, creator_prop)))
            save(snap(name, "extra", idx), run_query(q_extra(chunk, date_prop)))


def bindings(name, stage):
    out = []
    for path in sorted(glob.glob(snap(name, stage, "*"))):
        with open(path, "rb") as f:
            out += json.loads(f.read())["results"]["bindings"]
    return out


def pick_lang(found):
    """{lang: text} → {en, ru, uk}: нет перевода — en; нет en — mul. None, если нет ни en, ни mul."""
    base = found.get("en") or found.get("mul")
    if not base:
        return None
    return {lang: found.get(lang, base) for lang in LANGS}


def draft_wikidata(name):
    with open(snap(name, "candidates"), "rb") as f:
        candidates = [qid(b) for b in json.loads(f.read())["results"]["bindings"]]
    candidates = set(q for q in candidates if re.fullmatch(r"Q\d+", q))

    wp, labels = {}, {}
    for path in sorted(glob.glob(snap(name, "entities", "*"))):
        with open(path, "rb") as f:
            for q, e in json.loads(f.read()).get("entities", {}).items():
                wp[q] = wikipedia_count(e)
                labels[q] = {lang: v["value"] for lang, v in (e.get("labels") or {}).items()}
    creators, creator_names = {}, {}
    for b in bindings(name, "creators"):
        c = qid(b, "creator")
        creators.setdefault(qid(b), set()).add(c)
        if "label" in b:
            creator_names.setdefault(c, {}).setdefault(b["label"]["xml:lang"], b["label"]["value"])
    years, series = {}, {}
    for b in bindings(name, "extra"):
        q = qid(b)
        if "date" in b and (m := re.match(r"[+-]?\d+", b["date"]["value"])):
            years[q] = min(years.get(q, 10**6), int(m.group()))
        if "series" in b:
            series.setdefault(q, set()).add(qid(b, "series"))

    ranked = sorted((q for q in candidates if q in wp), key=lambda q: (-wp[q], int(q[1:])))
    per_creator, per_series, rows = {}, {}, []
    for q in ranked:
        title = pick_lang(labels.get(q, {}))
        if title is None or re.fullmatch(r"Q\d+", title["en"]):
            continue
        cs = sorted(creators.get(q, ()))
        if name == "books" and not cs:
            continue
        if any(per_creator.get(c, 0) >= MAX_PER_CREATOR for c in cs):
            continue
        if any(per_series.get(s, 0) >= MAX_PER_SERIES for s in series.get(q, ())):
            continue
        for c in cs:
            per_creator[c] = per_creator.get(c, 0) + 1
        for s in series.get(q, ()):
            per_series[s] = per_series.get(s, 0) + 1
        names = [n for c in cs if (n := pick_lang(creator_names.get(c, {})))]
        rows.append({
            "qid": q,
            "title": title,
            "creator": {lang: ", ".join(n[lang] for n in names) for lang in LANGS} if names else None,
            "year": years.get(q),
            "wikipedias": wp[q],
        })
        if len(rows) == DRAFT_N:
            break
    return rows


def draft_classical():
    with open(snap("classical", "composers"), "rb") as f:
        composers = json.loads(f.read())["composers"]
    rows = []
    for c in composers:
        path = snap("classical", "works", c["id"])
        if not os.path.exists(path):
            continue
        with open(path, "rb") as f:
            works = json.loads(f.read()).get("works") or []
        # сначала recommended, затем по id — стабильно
        works = sorted(works, key=lambda w: (w.get("recommended") != "1", int(w["id"])))
        name = {lang: c["complete_name"] for lang in LANGS}
        for w in works:   # все популярные — состав классики выбирается вручную (ревью Codex: id ≠ популярность)
            rows.append({"id": f"openopus:{w['id']}", "title": {lang: w["title"] for lang in LANGS},
                         "creator": name, "year": None, "genre": w.get("genre")})
    return rows


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(json.dumps(data, ensure_ascii=False, indent=1, sort_keys=True) + "\n")


def check_genres(name, rows):
    """Каждая позиция — ровно в одном известном жанре раздела; в жанре не больше квоты (D-018)."""
    with open(GENRES_FILE, encoding="utf-8") as f:
        section = json.load(f)[name]
    known = {g["id"] for g in section["genres"]}
    counts = {}
    for r in rows:
        if r["genre"] not in known:
            sys.exit(f"{name}: {r['id']} — неизвестный жанр {r['genre']!r}")
        counts[r["genre"]] = counts.get(r["genre"], 0) + 1
    over = {g: n for g, n in counts.items() if n > section["quota"]}
    if over:
        sys.exit(f"{name}: жанры сверх квоты {section['quota']}: {over}")


def build(name):
    rows = draft_classical() if name == "classical" else draft_wikidata(name)
    for r in rows:
        r.setdefault("id", r.pop("qid", None))
    write_json(os.path.join(DRAFT_DIR, f"{name}.json"), rows)
    print(f"draft {name}: {len(rows)} rows")
    if not os.path.exists(PICK_FILE):
        return
    with open(PICK_FILE, encoding="utf-8") as f:
        picks = json.load(f).get(name, [])
    by_id = {r["id"]: r for r in rows}
    out = []
    for p in picks:
        if p["id"] not in by_id:
            # Ручная позиция вне кандидатов (сверка с рейтингами): всё — из lists_pick.json
            if not all(k in p for k in ("title", "creator", "year")):
                sys.exit(f"{name}: {p['id']} нет среди кандидатов, а title/creator/year не заданы вручную")
            r = {"id": p["id"]}
        else:
            r = dict(by_id[p["id"]])
        for key in ("title", "creator"):   # ручные переводы и правки поверх данных
            if key in p:
                r[key] = {**(r.get(key) or {}), **p[key]}
        for key in ("title", "creator"):   # D-012: русского интерфейса нет, новые позиции без ru; формат требует поле
            if r.get(key):
                r[key].setdefault("ru", r[key]["en"])
        if "year" in p:
            r["year"] = p["year"]
        r["genre"] = p.get("genre")
        row = {k: r[k] for k in ("id", "title", "creator", "year", "genre")}
        # Варианты «артист / альбом» для импорта из Rubis (ark-hub D-006): только вручную, у конкретной позиции.
        if "aliases" in p:
            if not all(isinstance(x, dict) and set(x) == {"artist", "title"}
                       and all(isinstance(v, str) and v.strip() for v in x.values()) for x in p["aliases"]):
                sys.exit(f"{name}: {p['id']} — aliases: нужен список {{artist, title}} с непустыми строками")
            row["aliases"] = p["aliases"]
        out.append(row)
    check_genres(name, out)
    write_json(os.path.join(OUT_DIR, f"{name}.json"), out)
    print(f"built {name}: {len(out)} rows")


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--fetch", action="store_true", help="запросить Wikidata и сохранить снимки")
    p.add_argument("lists", nargs="*", default=ALL_LISTS, help="какие списки (по умолчанию все)")
    a = p.parse_args()
    if a.fetch:
        fetch(a.lists)
    for name in a.lists:
        build(name)


if __name__ == "__main__":
    main()
