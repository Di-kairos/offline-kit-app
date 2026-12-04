#!/usr/bin/env python3
"""Списки «что иметь офлайн» из Wikidata (CC0). Только стандартная библиотека.

--fetch : SPARQL-запросы к Wikidata; ответы сохраняются как есть в tools/snapshots/:
            wikidata_<list>.json                 — этап 1: топ QID по sitelinks
            wikidata_<list>_labels_<k>.json      — этап 2а: метка en + дата, пачка k
            wikidata_<list>_authors_<k>.json     — этап 2б: метка автора en, пачка k
          Разбито, потому что один запрос с ORDER BY и метками по всем альбомам даёт
          502/504 (таймаут WDQS), а декартово произведение дат × авторов теряет строки.
без флага: строит catalog/lists/<list>.json ТОЛЬКО из снимков (без сети).

Отбор: по числу языковых разделов Википедии (wikibase:sitelinks), по убыванию;
при равенстве — по числовому QID по возрастанию.
Классика: экземпляр одной из форм (симфония, опера, концерт, балет, соната,
фортепианная соната, струнный квартет, оратория, симфоническая поэма);
композитор (P86) родился до 1900 (P569), ни один композитор не родился позже.
Метки: en, при её отсутствии mul (часть названий в Wikidata только в mul).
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
USER_AGENT = "offline-kit-app-build-lists/0.1"
TIMEOUT_SEC = 120
STAGE1_LIMIT = 120
BATCH = 50
PAUSE_SEC = 5
TOP_N = 60

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAP_DIR = os.path.join(ROOT, "tools", "snapshots")
OUT_DIR = os.path.join(ROOT, "catalog", "lists")

PREFIXES = (
    "PREFIX wdt: <http://www.wikidata.org/prop/direct/>\n"
    "PREFIX wd: <http://www.wikidata.org/entity/>\n"
    "PREFIX wikibase: <http://wikiba.se/ontology#>\n"
    "PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>\n"
    "PREFIX xsd: <http://www.w3.org/2001/XMLSchema#>\n"
)

CUTOFF_1900 = '"1900-01-01T00:00:00Z"^^xsd:dateTime'

# name -> (класс P31, фильтр-сужение этапа 1, свойство даты, свойство автора)
LISTS = {
    "music": ("wd:Q482994", "", "wdt:P577", "wdt:P175"),  # album; дата публ.; исполнитель
    "classical": (
        "?form",  # формы — VALUES ниже
        "VALUES ?form { wd:Q9734 wd:Q1344 wd:Q9748 wd:Q15079786 wd:Q131269 wd:Q1546995 wd:Q11487510 wd:Q85477 wd:Q271802 }\n"
        "  ?item wdt:P86 ?composer . ?composer wdt:P569 ?birth .\n"
        f"  FILTER(?birth < {CUTOFF_1900})\n"
        "  FILTER NOT EXISTS { ?item wdt:P86 ?c2 . ?c2 wdt:P569 ?b2 .\n"
        f"    FILTER(?b2 >= {CUTOFF_1900}) }}",
        "wdt:P571",  # inception
        "wdt:P86",  # композитор
    ),
    "films": ("wd:Q11424", "", "wdt:P577", "wdt:P57"),  # film; режиссёр
    "books": ("wd:Q7725634", "", "wdt:P577", "wdt:P50"),  # literary work; автор
}


def ids_query(cls, narrow):
    return PREFIXES + (
        "SELECT DISTINCT ?item ?sitelinks WHERE {\n"
        f"  ?item wdt:P31 {cls} ;\n"
        "        wikibase:sitelinks ?sitelinks .\n"
        f"  {narrow}\n"
        "}\n"
        "ORDER BY DESC(?sitelinks)\n"
        f"LIMIT {STAGE1_LIMIT}\n"
    )


def values_clause(qids):
    return "VALUES ?item { " + " ".join(f"wd:{q}" for q in qids) + " }"


def labels_query(qids, date_prop):
    return PREFIXES + (
        "SELECT ?item ?title (MIN(?date) AS ?d) WHERE {\n"
        f"  {values_clause(qids)}\n"
        "  ?item rdfs:label ?title .\n"
        "  FILTER(LANG(?title) IN (\"en\", \"mul\"))\n"
        f"  OPTIONAL {{ ?item {date_prop} ?date . }}\n"
        "}\n"
        "GROUP BY ?item ?title\n"
    )


def authors_query(qids, author_prop):
    # en предпочтительнее; mul — фолбэк (у части персон в Wikidata нет en-метки,
    # напр. Q25191 — только mul «Christopher Nolan»). Выбор по рангу — в build_one.
    return PREFIXES + (
        "SELECT ?item ?authorLabel WHERE {\n"
        f"  {values_clause(qids)}\n"
        f"  ?item {author_prop} ?author .\n"
        "  ?author rdfs:label ?authorLabel .\n"
        "  FILTER(LANG(?authorLabel) IN (\"en\", \"mul\"))\n"
        "}\n"
    )


MAX_RETRIES = 3
RETRY_CODES = {429, 500, 502, 503, 504}
DEFAULT_RETRY_SEC = 60


def retry_after_sec(err):
    """Retry-After в секундах (если есть), иначе DEFAULT_RETRY_SEC."""
    value = err.headers.get("Retry-After") if err.headers else None
    try:
        return int(value)
    except (TypeError, ValueError):
        return DEFAULT_RETRY_SEC


def run_query(query):
    """Пауза PAUSE_SEC перед КАЖДЫМ запросом; до MAX_RETRIES повторов на 429/5xx."""
    body = urllib.parse.urlencode({"query": query, "format": "json"}).encode("utf-8")
    retries = 0
    while True:
        time.sleep(PAUSE_SEC)
        req = urllib.request.Request(
            ENDPOINT,
            data=body,
            headers={
                "User-Agent": USER_AGENT,
                "Accept": "application/sparql-results+json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT_SEC) as resp:
                return resp.read()
        except urllib.error.HTTPError as e:
            if e.code not in RETRY_CODES or retries >= MAX_RETRIES:
                raise
            wait = retry_after_sec(e)
            print(f"HTTP {e.code}, retry {retries + 1}/{MAX_RETRIES} after {wait}s", file=sys.stderr)
        except urllib.error.URLError as e:
            if retries >= MAX_RETRIES:
                raise
            wait = DEFAULT_RETRY_SEC
            print(f"network error {e}, retry {retries + 1}/{MAX_RETRIES} after {wait}s", file=sys.stderr)
        retries += 1
        time.sleep(wait)


def save(path, raw):
    with open(path, "wb") as f:
        f.write(raw)
    print(f"saved {len(raw)} bytes -> {path}")


def fetch():
    os.makedirs(SNAP_DIR, exist_ok=True)
    for name, (cls, narrow, date_prop, author_prop) in LISTS.items():
        raw1 = run_query(ids_query(cls, narrow))
        save(os.path.join(SNAP_DIR, f"wikidata_{name}.json"), raw1)
        ids = [b["item"]["value"].rsplit("/", 1)[-1] for b in json.loads(raw1)["results"]["bindings"]]
        ids = [q for q in ids if re.fullmatch(r"Q\d+", q)][:STAGE1_LIMIT]
        for k in range(0, len(ids), BATCH):
            chunk = ids[k:k + BATCH]
            idx = k // BATCH
            raw_l = run_query(labels_query(chunk, date_prop))
            save(os.path.join(SNAP_DIR, f"wikidata_{name}_labels_{idx}.json"), raw_l)
            raw_a = run_query(authors_query(chunk, author_prop))
            save(os.path.join(SNAP_DIR, f"wikidata_{name}_authors_{idx}.json"), raw_a)


def load_bindings(path):
    with open(path, "rb") as f:
        return json.loads(f.read().decode("utf-8"))["results"]["bindings"]


def snapshot_files(name, kind):
    return sorted(glob.glob(os.path.join(SNAP_DIR, f"wikidata_{name}_{kind}_*.json")))


def year_of(date_value):
    m = re.match(r"[+-]?\d+", date_value)
    return int(m.group()) if m else None


def build_one(name):
    stage1 = {}
    for b in load_bindings(os.path.join(SNAP_DIR, f"wikidata_{name}.json")):
        qid = b["item"]["value"].rsplit("/", 1)[-1]
        if re.fullmatch(r"Q\d+", qid):
            stage1[qid] = int(b["sitelinks"]["value"])

    meta = {}
    for path in snapshot_files(name, "labels"):
        for b in load_bindings(path):
            qid = b["item"]["value"].rsplit("/", 1)[-1]
            if qid not in stage1:
                continue
            m = meta.setdefault(qid, {"title": None, "author": None, "year": None})
            key = (0 if b["title"].get("xml:lang") == "en" else 1, b["title"]["value"])   # en, затем mul
            m["title"] = key if m["title"] is None else min(m["title"], key)
            if "d" in b:
                y = year_of(b["d"]["value"])
                if y is not None:
                    m["year"] = y
    best_author = {}  # qid -> (ранг языка, имя); en = 0, mul = 1
    for path in snapshot_files(name, "authors"):
        for b in load_bindings(path):
            qid = b["item"]["value"].rsplit("/", 1)[-1]
            if qid not in meta or "authorLabel" not in b:
                continue
            lang = b["authorLabel"].get("xml:lang")
            key = (0 if lang == "en" else 1, b["authorLabel"]["value"])
            if qid not in best_author or key < best_author[qid]:
                best_author[qid] = key
    for qid, (_, val) in best_author.items():
        meta[qid]["author"] = val

    rows = [
        {
            "qid": qid,
            "title": meta[qid]["title"][1],
            "author": meta[qid]["author"],
            "year": meta[qid]["year"],
            "sitelinks": sl,
        }
        for qid, sl in stage1.items()
        if qid in meta and meta[qid]["title"] is not None
    ]
    rows.sort(key=lambda r: (-r["sitelinks"], int(r["qid"][1:])))
    top = rows[:TOP_N]
    if not top:
        sys.exit(f"{name}: пустой снимок")

    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, f"{name}.json")
    text = json.dumps(top, ensure_ascii=False, indent=1, sort_keys=True) + "\n"
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"built {name}: {len(top)} rows -> {out}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--fetch", action="store_true", help="запросить Wikidata и сохранить снимки")
    args = parser.parse_args()

    if args.fetch:
        fetch()
        return
    for name in LISTS:
        build_one(name)


if __name__ == "__main__":
    main()
