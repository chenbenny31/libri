#!/usr/bin/env python3
"""Convert annotations written in the answer format of prep/annotate.py into SCHEMA records.

For annotations produced outside the API runner (an annotator writing answer JSON by hand
or in a chat session). Same snippet -> span resolution and the same validate.py checks.

Run from benchmark/:
    python3 prep/import_answers.py ANSWERS.jsonl --run-id ID --model M --interface TEXT \
        [--prompt FILE] [--out-dir annotations/ID]
    python3 prep/import_answers.py ANSWERS.jsonl --check     # only report errors

ANSWERS.jsonl: one {"id": <selection id>, "answer": {...}} per line, where answer follows
OUTPUT_SCHEMA in prep/annotate.py (every field present; "" / [] when absent).
"""
import argparse
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
sys.path.insert(0, ROOT)
from annotate import OUTPUT_SCHEMA, ResolveError, to_record  # noqa: E402
from validate import validate  # noqa: E402


def shape_errors(value, schema, where="answer"):
    """Check the answer against OUTPUT_SCHEMA (types, enums, required keys, no extras)."""
    errs = []
    t = schema["type"]
    if t == "object":
        if not isinstance(value, dict):
            return [f"{where}: expected object"]
        missing = set(schema["required"]) - set(value)
        extra = set(value) - set(schema["properties"])
        if missing:
            errs.append(f"{where}: missing {sorted(missing)}")
        if extra:
            errs.append(f"{where}: unexpected {sorted(extra)}")
        for k, sub in schema["properties"].items():
            if k in value:
                errs += shape_errors(value[k], sub, f"{where}.{k}")
    elif t == "array":
        if not isinstance(value, list):
            return [f"{where}: expected array"]
        for i, v in enumerate(value):
            errs += shape_errors(v, schema["items"], f"{where}[{i}]")
    else:
        ok = {"string": str, "integer": int, "boolean": bool}[t]
        if not isinstance(value, ok) or (t == "integer" and isinstance(value, bool)):
            errs.append(f"{where}: expected {t}")
        elif "enum" in schema and value not in schema["enum"]:
            errs.append(f"{where}: {value!r} not in {schema['enum']}")
    return errs


def load_selection():
    out = {}
    for split in ("dev", "heldout"):
        for l in open(os.path.join(ROOT, "selection", f"{split}.jsonl"), encoding="utf-8"):
            r = json.loads(l)
            out[r["id"]] = (split, r)
    return out


def convert(item, sel, meta):
    rid = item.get("id")
    if rid not in sel:
        return None, [f"{rid}: not in selection"]
    split, src = sel[rid]
    errs = shape_errors(item.get("answer"), OUTPUT_SCHEMA)
    if errs:
        return None, [f"{rid}: {e}" for e in errs]
    try:
        rec = to_record(item["answer"], src, split, dict(meta))
    except ResolveError as e:
        return None, [f"{rid}: {e}"]
    return rec, validate(rec)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("answers")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--run-id")
    ap.add_argument("--model")
    ap.add_argument("--interface")
    ap.add_argument("--prompt", help="prompt file the annotator was given; its SHA-256 is recorded")
    ap.add_argument("--out-dir")
    a = ap.parse_args()

    sel = load_selection()
    meta = {"model": a.model, "interface": a.interface,
            "prompt_sha256": hashlib.sha256(open(a.prompt, "rb").read()).hexdigest() if a.prompt else None,
            "run_id": a.run_id}
    items = [json.loads(l) for l in open(a.answers, encoding="utf-8") if l.strip()]
    good, bad = {"dev": [], "heldout": []}, {}
    for it in items:
        rec, errs = convert(it, sel, meta)
        if errs:
            bad[it.get("id")] = errs
        else:
            good[rec["split"]].append(rec)
    for rid, errs in bad.items():
        for e in errs[:6]:
            print("ERROR", e)
    print(f"{len(items)} answers: {sum(map(len, good.values()))} valid, {len(bad)} with errors")
    if a.check or not a.out_dir:
        return 1 if bad else 0
    os.makedirs(a.out_dir, exist_ok=True)
    for split, recs in good.items():
        path = os.path.join(a.out_dir, f"{split}.jsonl")
        with open(path, "w", encoding="utf-8") as f:
            for r in sorted(recs, key=lambda r: r["id"]):
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
        print(f"wrote {path} ({len(recs)})")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
