#!/usr/bin/env python3
"""Сверка раздела `models` каталога с Hugging Face API и гайдом (только stdlib).

Запуск из корня репо: python3 tools/models_check.py
Пишет tools/models_check_report.md и печатает таблицу. Код возврата 1 при любой проблеме.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "catalog", "catalog.json")
REPORT = os.path.join(ROOT, "tools", "models_check_report.md")
UA = "offline-kit-app-models-check/0.1"
TIMEOUT = 30
PAUSE = 0.5  # пауза между запросами к HF
SIZE_TOLERANCE = 0.02

# Эталон: таблица памяти в гайде ../offline-kit/README.md (шаг 3). Ключ — порог памяти в байтах.
GUIDE = {
    16_000_000_000: "lmstudio-community/gemma-4-12B-it-MLX-4bit",
    24_000_000_000: "lmstudio-community/gemma-4-12B-it-MLX-8bit",
    32_000_000_000: "lmstudio-community/gemma-4-26B-A4B-it-MLX-4bit",
    96_000_000_000: "nightmedia/gpt-oss-120b-heretic-v2-mxfp4-q8-hi-mlx",
}
# Строки гайда, которые в каталоге намеренно отличаются (SPEC §4): не проблема, а заметка.
INTENTIONAL = {96_000_000_000}
FORBIDDEN = ("heretic", "uncensored", "abliterat")
# Порог памяти против файла (правило из github.com/51bodila/all-uncensored-ai, MIT: uai/detect.py, uai/fit.py):
# модели на Apple Silicon доступно ~75% общей памяти, сверх файла нужно ~1,5 ГБ на буферы и контекст 8K.
UNIFIED_SHARE = 0.75
OVERHEAD_BYTES = 1_500_000_000


def memory_problem(m):
    """Текст проблемы, если файл с запасом не помещается в долю памяти порога; иначе None."""
    need = m["sizeBytes"] + OVERHEAD_BYTES
    budget = m["minMemoryBytes"] * UNIFIED_SHARE
    if need > budget:
        return (f"{m['id']}: на пороге {m['minMemoryBytes'] / 1e9:g} ГБ модели доступно {budget / 1e9:.1f} ГБ, "
                f"а файлу с запасом нужно {need / 1e9:.1f} ГБ — поднять minMemoryBytes")
    return None


def fetch_json(url):
    """Возвращает (HTTP-статус или None, данные или None, текст ошибки)."""
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8")), ""
    except urllib.error.HTTPError as e:
        return e.code, None, f"HTTP {e.code}"
    except (urllib.error.URLError, TimeoutError, ValueError) as e:
        return None, None, f"сеть/разбор: {e}"


def repo_of(hf_url):
    """owner/repo из hfURL; None, если это не huggingface.co/<owner>/<repo>."""
    parts = urllib.parse.urlparse(hf_url)
    segs = parts.path.strip("/").split("/")
    if parts.netloc != "huggingface.co" or len(segs) < 2:
        return None
    return f"{segs[0]}/{segs[1]}"


def licenses_of(data):
    """Лицензии из cardData и тегов license:*, в нижнем регистре."""
    found = set()
    card_lic = (data.get("cardData") or {}).get("license")
    if isinstance(card_lic, str):
        found.add(card_lic.lower())
    elif isinstance(card_lic, list):
        found.update(str(x).lower() for x in card_lic)
    for tag in data.get("tags") or []:
        if tag.startswith("license:"):
            found.add(tag[len("license:"):].lower())
    return found


def total_size(owner_repo, data):
    """Сумма размеров файлов: siblings из API, иначе tree/main."""
    sizes = [s.get("size") for s in data.get("siblings") or [] if isinstance(s.get("size"), int)]
    if sizes:
        return sum(sizes), "siblings"
    time.sleep(PAUSE)
    status, tree, err = fetch_json(f"https://huggingface.co/api/models/{owner_repo}/tree/main?recursive=true")
    if tree is None:
        return None, f"tree/main: {err}"
    return sum(e.get("size", 0) for e in tree if e.get("type") == "file"), "tree/main"


def check_model(m, problems, infos):
    row = {"id": m["id"], "http": "-", "gated": "-", "license": "-", "size": "-", "sha": "-", "guide": "-"}
    if (p := memory_problem(m)):
        problems.append(p)
    repo = repo_of(m["hfURL"])
    if repo is None:
        problems.append(f"{m['id']}: hfURL не разбирается как huggingface.co/<owner>/<repo>: {m['hfURL']}")
        return row

    status, data, err = fetch_json(f"https://huggingface.co/api/models/{repo}?blobs=true")
    row["http"] = str(status) if status else "-"
    if data is None:
        problems.append(f"{m['id']}: API {repo} недоступен ({err})")
        return row
    row["sha"] = data.get("sha", "-")

    # gated: false/None/"" = открыто; строка ("auto"/"manual") или true = вход нужен
    api_gated = data.get("gated", False)
    api_gated_bool = api_gated not in (False, None, "")
    if api_gated_bool == m["gated"]:
        row["gated"] = "да" if m["gated"] else "нет"
    else:
        row["gated"] = f"НЕТ (API: {api_gated!r}, каталог: {m['gated']})"
        problems.append(f"{m['id']}: gated API {api_gated!r} != каталог {m['gated']}")

    lic_api = licenses_of(data)
    if m["license"].lower() in lic_api:
        row["license"] = "да"
    else:
        row["license"] = f"НЕТ (API: {sorted(lic_api) or '—'}, каталог: {m['license']})"
        problems.append(f"{m['id']}: лицензия API {sorted(lic_api)} != каталог {m['license']}")

    api_size, src = total_size(repo, data)
    if api_size is None:
        problems.append(f"{m['id']}: размер не получен ({src})")
    else:
        delta = (api_size - m["sizeBytes"]) / m["sizeBytes"]
        row["size"] = f"{api_size} vs {m['sizeBytes']} ({delta:+.2%}, {src})"
        if abs(delta) > SIZE_TOLERANCE:
            problems.append(f"{m['id']}: размер расходится на {delta:+.2%} (API {api_size}, каталог {m['sizeBytes']})")

    # Сверка с гайдом
    guide_repo = GUIDE.get(m["minMemoryBytes"])
    if guide_repo is None:
        problems.append(f"{m['id']}: minMemoryBytes {m['minMemoryBytes']} не совпадает с порогом ни одной строки гайда")
        row["guide"] = "нет строки"
    elif repo.lower() == guide_repo.lower():
        row["guide"] = "совпадает"
    elif m["minMemoryBytes"] in INTENTIONAL:
        row["guide"] = f"намеренно иной репо ({repo}), см. заметки"
        infos.append(f"{m['id']}: гайд даёт heretic-сборку {guide_repo}; в каталоге обычная {repo} (SPEC §4)")
    else:
        row["guide"] = f"РАСХОЖДЕНИЕ: гайд {guide_repo}"
        problems.append(f"{m['id']}: репо {repo} != гайд {guide_repo}")

    # Обычная сборка и формат для LM Studio на Mac
    haystack = " ".join([repo.lower(), *[t.lower() for t in data.get("tags") or []]])
    bad = [w for w in FORBIDDEN if w in haystack]
    if bad:
        problems.append(f"{m['id']}: в репо/тегах найдено {bad} (в сторе 1.0 не включаем)")
    fmt = [w for w in ("mlx", "gguf") if w in haystack]
    if not fmt:
        problems.append(f"{m['id']}: формат не MLX/GGUF — LM Studio на Mac может не открыть")
    else:
        infos.append(f"{m['id']}: формат {','.join(fmt)}, без heretic/uncensored/abliterated" if not bad else f"{m['id']}: формат {','.join(fmt)}")
    time.sleep(PAUSE)
    return row


def write_report(rows, problems, infos, now):
    lines = [
        "# Сверка models: каталог ↔ Hugging Face ↔ гайд",
        "",
        f"Дата проверки (UTC): {now}. Скрипт: `tools/models_check.py`. User-Agent: `{UA}`.",
        "",
        "| id | HTTP | gated ок | лицензия ок | размер API vs каталог | sha | соответствие гайду |",
        "|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        lines.append(f"| {r['id']} | {r['http']} | {r['gated']} | {r['license']} | {r['size']} | `{r['sha']}` | {r['guide']} |")
    lines += ["", "## Проблемы", ""]
    lines += [f"- {p}" for p in problems] or ["Нет."]
    lines += ["", "## Заметки", ""]
    lines += [f"- {i}" for i in infos] or ["Нет."]
    lines.append("")
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def main():
    with open(CATALOG, encoding="utf-8") as f:
        models = json.load(f)["models"]
    problems, infos, rows = [], [], []
    for m in models:
        rows.append(check_model(m, problems, infos))
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M")
    write_report(rows, problems, infos, now)
    print(f"{'id':<32}{'HTTP':<6}{'gated':<8}{'lic':<6}{'sha':<42}guide")
    for r in rows:
        print(f"{r['id']:<32}{r['http']:<6}{r['gated'][:7]:<8}{r['license'][:5]:<6}{r['sha'][:40]:<42}{r['guide']}")
    print("\nПроблемы:" if problems else "\nПроблем нет.")
    for p in problems:
        print(f"  - {p}")
    if infos:
        print("Заметки:")
        for i in infos:
            print(f"  - {i}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
