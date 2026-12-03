#!/usr/bin/env python3
"""Списки «что иметь офлайн» из Wikidata (CC0). Только стандартная библиотека.

--fetch : два SPARQL-запроса на список к Wikidata; ответы сохраняются как есть:
            tools/snapshots/wikidata_<list>.json        — топ QID по sitelinks
            tools/snapshots/wikidata_<list>_labels.json — метки, дата, автор для этих QID
          Двухэтапно, потому что один запрос с ORDER BY и метками по всем альбомам
          даёт 502 (таймаут WDQS).
без флага: строит catalog/lists/<list>.json ТОЛЬКО из снимков (без сети).

Отбор: по числу языковых разделов Википедии (wikibase:sitelinks), по убыванию;
при равенстве — по числовому QID по возрастанию.
"""
import argparse
import json
import os
import re
import sys
import urllib.parse
import urllib.request

ENDPOINT = "https://query.wikidata.org/sparql"
USER_AGENT = "offline-kit-app-build-lists/0.1"
TIMEOUT_SEC = 120
STAGE1_LIMIT = 300
TOP_N = 60

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAP_DIR = os.path.join(ROOT, "tools", "snapshots")
OUT_DIR = os.path.join(ROOT, "catalog", "lists")

PREFIXES = (
    "PREFIX wdt: <http://www.wikidata.org/prop/direct/>\n"
    "PREFIX wd: <http://www.wikidata.org/entity/>\n"
    "PREFIX wikibase: <http://wikiba.se/ontology#>\n"
    "PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>\n"
)

# name -> (класс P31, фильтр-сужение, свойство даты, свойство автора)
LISTS = {
    "music": ("wd:Q482994", "", "wdt:P577", "wdt:P175"),  # album; дата публ.; исполнитель
    "classical": (
        "wd:Q105543609",  # musical work/composition
        "?item wdt:P86 ?composer . ?composer wdt:P136 wd:Q9730 .",  # композитор, жанр classical
        "wdt:P571",  # inception
        "wdt:P86",  # композитор
    ),
    "films": ("wd:Q11424", "", "wdt:P577", "wdt:P57"),  # film; режиссёр
    "books": ("wd:Q7725634", "", "wdt:P577", "wdt:P50"),  # literary work; автор
}


def ids_query(cls, narrow):
    return PREFIXES + (
        "SELECT ?item ?sitelinks WHERE {\n"
        f"  ?item wdt:P31 {cls} ;\n"
        "        wikibase:sitelinks ?sitelinks .\n"
        f"  {narrow}\n"
        "}\n"
        "ORDER BY DESC(?sitelinks)\n"
        f"LIMIT {STAGE1_LIMIT}\n"
    )


def labels_query(qids, date_prop, author_prop):
    values = " ".join(f"wd:{q}" for q in qids)
    return PREFIXES + (
        "SELECT ?item ?title ?date ?authorLabel WHERE {\n"
        f"  VALUES ?item {{ {values} }}\n"
        "  ?item rdfs:label ?title .\n"
        "  FILTER(LANG(?title) = \"en\")\n"
        f"  OPTIONAL {{ ?item {date_prop} ?date . }}\n"
        f"  OPTIONAL {{ ?item {author_prop} ?author . ?author rdfs:label ?authorLabel .\n"
        "    FILTER(LANG(?authorLabel) = \"en\") }\n"
        "}\n"
    )


def run_query(query):
    body = urllib.parse.urlencode({"query": query, "format": "json"}).encode("utf-8")
    req = urllib.request.Request(
        ENDPOINT,
        data=body,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/sparql-results+json",
        },
    )
    with urllib.request.urlopen(req, timeout=TIMEOUT_SEC) as resp:
        return resp.read()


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
        raw2 = run_query(labels_query(ids, date_prop, author_prop))
        save(os.path.join(SNAP_DIR, f"wikidata_{name}_labels.json"), raw2)


def load_bindings(path):
    with open(path, "rb") as f:
        return json.loads(f.read().decode("utf-8"))["results"]["bindings"]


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
    for b in load_bindings(os.path.join(SNAP_DIR, f"wikidata_{name}_labels.json")):
        qid = b["item"]["value"].rsplit("/", 1)[-1]
        if qid not in stage1:
            continue
        m = meta.setdefault(qid, {"title": None, "author": None, "year": None})
        for key, field in (("title", "title"), ("authorLabel", "author")):
            if key in b:
                v = b[key]["value"]
                m[field] = v if m[field] is None else min(m[field], v)
        if "date" in b:
            y = year_of(b["date"]["value"])
            if y is not None:
                m["year"] = y if m["year"] is None else min(m["year"], y)

    rows = [
        {
            "qid": qid,
            "title": meta[qid]["title"],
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
