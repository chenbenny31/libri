#!/usr/bin/env python3
"""Screening sheet for the 120 target sentences.

Run from benchmark/:
    python3 prep/review.py sheet    # write or extend selection/review.csv
    python3 prep/review.py apply    # replace rejections from the reserve; write finals when done

review.csv opens in Numbers or Excel. Fill two columns per row:
    decision  accept | reject
    reason    required for reject (e.g. "mis-split", "fragment", "option name in text")
Leave other columns alone and save as CSV (UTF-8).

`apply` never redraws. For each rejected row it appends the first unused reserve row from
the same document (one sentence per paragraph still holds) as a new pending row. Run
`apply` again after deciding those. When every row is decided and each split has its full
size of accepted rows, it writes selection/dev.jsonl and selection/heldout.jsonl.
Rejections and reasons stay in review.csv as the screening record.
"""
import csv
import json
import os
import sys

SEL = "selection"
SHEET = os.path.join(SEL, "review.csv")
SPLITS = {"dev": "dev_draft.jsonl", "heldout": "heldout_draft.jsonl"}
COLS = ["split", "order", "id", "document", "origin", "decision", "reason",
        "sentence", "option_term", "cues", "flags", "paragraph"]


def para_key(rid):
    return rid.rsplit("-s", 1)[0]


def load_drafts():
    rows = {}
    for split, f in SPLITS.items():
        with open(os.path.join(SEL, f), encoding="utf-8") as fh:
            rows[split] = [json.loads(l) for l in fh if l.strip()]
    return rows


def pilot_records():
    cfg = json.load(open("splits.json", encoding="utf-8"))
    path = cfg["selection"]["dev"].get("preselected")
    out = []
    for p in json.load(open(path, encoding="utf-8")) if path else []:
        a, b = p["target_span"]
        out.append({"id": p["id"], "document": p["document_group"],
                    "input": {"text": p["text"], "target_span": [a, b]},
                    "sentence": p["text"][a:b], "option_term": None, "cues": {}, "flags": [],
                    "source": p.get("source"), "origin": "pilot"})
    return out


def to_row(split, order, r, origin):
    return {"split": split, "order": order, "id": r["id"], "document": r["document"],
            "origin": origin, "decision": "", "reason": "", "sentence": r["sentence"],
            "option_term": r.get("option_term") or "",
            "cues": "; ".join(f"{k}: {', '.join(v)}" for k, v in r.get("cues", {}).items()),
            "flags": ", ".join(r.get("flags", [])), "paragraph": r["input"]["text"]}


def read_sheet():
    with open(SHEET, encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def write_sheet(rows):
    with open(SHEET, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLS)
        w.writeheader()
        for r in rows:
            w.writerow({k: r.get(k, "") for k in COLS})


def cmd_sheet():
    if os.path.exists(SHEET):
        sys.exit(f"{SHEET} exists; edit it, then run `apply`. Delete it only to start over.")
    drafts = load_drafts()
    rows, order = [], 0
    for r in pilot_records():
        order += 1
        rows.append(to_row("dev", order, r, "pilot"))
    for split in SPLITS:
        for r in drafts[split]:
            if r["role"] == "selected":
                order += 1
                rows.append(to_row(split, order, r, "draft"))
    write_sheet(rows)
    print(f"wrote {SHEET}: {len(rows)} rows to screen")


def cmd_apply():
    cfg = json.load(open("splits.json", encoding="utf-8"))
    drafts = load_drafts()
    rows = read_sheet()
    bad = [r["id"] for r in rows if r["decision"].strip().lower() not in ("", "accept", "reject")]
    if bad:
        sys.exit(f"decision must be accept or reject: {bad[:5]}")
    missing = [r["id"] for r in rows if r["decision"].strip().lower() == "reject" and not r["reason"].strip()]
    if missing:
        sys.exit(f"reject needs a reason: {missing[:5]}")

    in_sheet = {r["id"] for r in rows}
    order = max(int(r["order"]) for r in rows)
    added = 0
    for r in list(rows):
        if r["decision"].strip().lower() != "reject":
            continue
        # Already replaced on an earlier run: a later row names this one in its origin.
        if any(x["origin"] == f"replaces {r['id']}" for x in rows):
            continue
        live = [x for x in rows if x["split"] == r["split"] and x["decision"].strip().lower() != "reject"]
        used_paras = {para_key(x["id"]) for x in live}
        pick = next((c for c in drafts[r["split"]]
                     if c["role"] == "reserve" and c["document"] == r["document"]
                     and c["id"] not in in_sheet and para_key(c["id"]) not in used_paras), None)
        if pick is None:
            print(f"NO RESERVE left for {r['document']} (replacing {r['id']}); decide with the team")
            continue
        order += 1
        new = to_row(r["split"], order, pick, f"replaces {r['id']}")
        rows.append(new)
        in_sheet.add(pick["id"])
        added += 1
    write_sheet(rows)

    pending = [r for r in rows if not r["decision"].strip()]
    print(f"{len(rows)} rows: {sum(r['decision'].strip().lower() == 'accept' for r in rows)} accepted, "
          f"{sum(r['decision'].strip().lower() == 'reject' for r in rows)} rejected, {len(pending)} pending"
          + (f" ({added} replacement rows just added at the end)" if added else ""))
    if pending:
        print("decide the pending rows, then run apply again")
        return

    lookup = {c["id"]: c for split in drafts for c in drafts[split]}
    lookup.update({p["id"]: p for p in pilot_records()})
    for split in SPLITS:
        acc = [r for r in rows if r["split"] == split and r["decision"].strip().lower() == "accept"]
        size = cfg["selection"][split]["size"]
        if len(acc) != size:
            print(f"{split}: {len(acc)} accepted, expected {size}; not writing final file")
            continue
        out = os.path.join(SEL, f"{split}.jsonl")
        with open(out, "w", encoding="utf-8") as f:
            for r in acc:
                c = lookup[r["id"]]
                rec = {"id": c["id"], "split": split, "document": c["document"],
                       "input": c["input"], "source": c.get("source"),
                       "option_term": c.get("option_term"), "screening": r["origin"]}
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        kinds = {}
        for r in acc:
            for k in lookup[r["id"]].get("cues", {}):
                kinds[k] = kinds.get(k, 0) + 1
        print(f"{split}: wrote {out} ({size} sentences); cue kinds now {dict(sorted(kinds.items()))}")


if __name__ == "__main__":
    {"sheet": cmd_sheet, "apply": cmd_apply}[sys.argv[1]]()
