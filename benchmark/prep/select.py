#!/usr/bin/env python3
"""Draw a stratified draft of target sentences from candidate pools.

Run from benchmark/:
    python3 prep/select.py splits.json heldout selection/heldout_draft.jsonl
    python3 prep/select.py splits.json dev selection/dev_draft.jsonl

The draft is for human screening, not a final set. It writes the chosen sentences
plus a ranked reserve, so a rejected sentence is replaced from the reserve of the
same document instead of by redrawing (redrawing would let the screener shape the set).

Selection rules (see DATA.md):
- only documents assigned to the requested split in splits.json;
- sentences flagged security_topic are never chosen;
- at most `per_document` sentences from one document and one sentence per paragraph;
- quotas per restriction kind, filled greedily by scarcity; a sentence counts toward
  every kind its cues show, so the quotas overlap;
- a few sentences with no cue at all, so zero-claim and plain-claim cases stay in;
- `preselected` (dev: the pilot) count toward the per-document cap and the size, and
  their paragraphs and sentences are not drawn again.
Deterministic for a given seed and candidate files.
"""
import json
import random
import sys


def load(paths):
    out = []
    for p in paths:
        with open(p, encoding="utf-8") as f:
            out.extend(json.loads(line) for line in f if line.strip())
    return out


def main(config_path, split, out_path):
    cfg = json.load(open(config_path, encoding="utf-8"))
    s = cfg["selection"][split]
    docs = {d for d, sp in cfg["documents"].items() if sp == split}
    pool = [r for r in load(cfg["candidate_files"])
            if r["document"] in docs
            and "security_topic" not in r["flags"]
            and s["min_words"] <= len(r["sentence"].split()) <= s["max_words"]]
    rng = random.Random(s["seed"])
    rng.shuffle(pool)

    quota = dict(s["quotas"])
    need_plain = s["no_cue"]
    per_doc, used_para, chosen = {}, set(), []

    def para_key(r):
        return r["id"].rsplit("-s", 1)[0]

    pre = []
    if s.get("preselected"):
        pre = json.load(open(s["preselected"], encoding="utf-8"))
        pre_paras = {p["text"] for p in pre}
        pre_sents = {p["text"][slice(*p["target_span"])] for p in pre}
        for p in pre:
            per_doc[p["document_group"]] = per_doc.get(p["document_group"], 0) + 1
        for r in pool:
            if r["input"]["text"] in pre_paras:
                used_para.add(para_key(r))
        pool = [r for r in pool if r["sentence"] not in pre_sents]
    target = s["size"] - len(pre)

    def allowed(r):
        return per_doc.get(r["document"], 0) < s["per_document"] and para_key(r) not in used_para

    def gain(r):
        kinds = [k for k in r["cues"] if quota.get(k, 0) > 0]
        if not r["cues"]:
            return 1.0 if need_plain > 0 else 0.0
        # Scarce kinds weigh more: 1 / (remaining eligible sentences showing that kind).
        return sum(1.0 / max(1, avail[k]) for k in kinds)

    while len(chosen) < target:
        cands = [r for r in pool if allowed(r)]
        if not cands:
            break
        avail = {}
        for r in cands:
            for k in r["cues"]:
                avail[k] = avail.get(k, 0) + 1
        # Prefer documents with fewer picks so far, then highest gain; shuffle order breaks ties.
        best = max(cands, key=lambda r: (gain(r) > 0, -per_doc.get(r["document"], 0), gain(r)))
        if gain(best) == 0:
            # Quotas met: spread over documents, preferring sentences with some restriction cue.
            best = min(cands, key=lambda r: (per_doc.get(r["document"], 0), not r["cues"]))
        chosen.append(best)
        pool.remove(best)
        per_doc[best["document"]] = per_doc.get(best["document"], 0) + 1
        used_para.add(para_key(best))
        for k in best["cues"]:
            if k in quota:
                quota[k] -= 1
        if not best["cues"]:
            need_plain -= 1

    # Reserve: the first `reserve_per_document` unused rows of each document, in the same
    # seeded order, so every document can replace its own rejections.
    reserve, kept = [], {}
    for r in pool:
        if para_key(r) in used_para or kept.get(r["document"], 0) >= s["reserve_per_document"]:
            continue
        reserve.append(r)
        kept[r["document"]] = kept.get(r["document"], 0) + 1
    with open(out_path, "w", encoding="utf-8") as out:
        for i, r in enumerate(chosen, 1):
            out.write(json.dumps({"rank": i, "role": "selected", **r}, ensure_ascii=False) + "\n")
        for i, r in enumerate(reserve, 1):
            out.write(json.dumps({"rank": i, "role": "reserve", **r}, ensure_ascii=False) + "\n")

    print(f"{split}: {len(pre)} preselected + {len(chosen)}/{target} selected, {len(reserve)} reserve -> {out_path}")
    print("reserve per document:", dict(sorted(kept.items())))
    print("per document (incl. preselected):", dict(sorted(per_doc.items())))
    got = {}
    for r in chosen:
        for k in r["cues"]:
            got[k] = got.get(k, 0) + 1
    print("kind   got / quota")
    for k, q in s["quotas"].items():
        print(f"  {k:10s} {got.get(k, 0):3d} / {q}" + ("   SHORT" if got.get(k, 0) < q else ""))
    print(f"  {'no cue':10s} {sum(1 for r in chosen if not r['cues']):3d} / {s['no_cue']}")
    short_docs = len(per_doc)
    if short_docs < s["min_documents"]:
        print(f"WARNING: only {short_docs} documents, target is at least {s['min_documents']}")


if __name__ == "__main__":
    main(*sys.argv[1:4])
