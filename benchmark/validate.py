#!/usr/bin/env python3
"""Validate benchmark annotation records (SCHEMA.md v0.3.1). Usage: validate.py FILE.jsonl"""
import json
import sys

SPLITS = {"pilot", "dev", "heldout"}
CLAIM_KINDS = {"event", "state"}
ROLES = {"actor", "theme", "recipient", "location", "instrument", "source", "goal", "other"}
RESTR_KINDS = {"negation", "modality", "condition", "default", "exception", "purpose",
               "time", "manner", "exclusive", "concession", "other"}
MODALITY = {"obligation", "permission", "recommendation", "possibility", "prediction", "directive"}
REVIEW = {"accepted", "edited", "rejected", "unreviewed"}


def span_ok(sp, n):
    return (isinstance(sp, list) and len(sp) == 2 and all(isinstance(x, int) for x in sp)
            and 0 <= sp[0] < sp[1] <= n)


def cuts_word(text, a, b):
    """True if [a, b) starts or ends inside a word ("it" in "git"). Contractions split as
    "Do|n't" / "ca|n't" are allowed."""
    left = a > 0 and text[a - 1].isalnum() and text[a].isalnum() and not text.startswith("n'", a)
    right = b < len(text) and text[b - 1].isalnum() and text[b].isalnum() and not text.startswith("n't", b)
    return left or right


def check_text(obj, text, where, errs):
    sp = obj.get("span")
    if not span_ok(sp, len(text)):
        errs.append(f"{where}: bad span {sp}")
    elif text[sp[0]:sp[1]] != obj.get("text"):
        errs.append(f"{where}: text {obj.get('text')!r} != source {text[sp[0]:sp[1]]!r}")
    elif cuts_word(text, sp[0], sp[1]):
        errs.append(f"{where}: span {sp} {obj.get('text')!r} starts or ends inside a word")


def cues(r):
    c = r.get("cue")
    if c is None:
        return []
    return c if isinstance(c, list) else [c]


def validate(rec):
    errs = []
    rid = rec.get("id", "?")

    def e(msg):
        errs.append(f"{rid}: {msg}")

    if rec.get("split") not in SPLITS:
        e(f"split {rec.get('split')!r}")
    inp = rec.get("input", {})
    text = inp.get("text", "")
    ts = inp.get("target_span")
    if not span_ok(ts, len(text)):
        e(f"bad target_span {ts}")
        return errs
    claims = rec.get("claims")
    if not isinstance(claims, list):
        e("claims missing")
        return errs
    if not claims and not rec.get("no_claim_reason"):
        e("empty claims without no_claim_reason")
    ids = [c.get("id") for c in claims]
    if len(set(ids)) != len(ids):
        e("duplicate claim ids")
    idset = set(ids)
    referenced = set()

    for c in claims:
        cid = c.get("id")
        w = f"{rid}/{cid}"
        if c.get("kind") not in CLAIM_KINDS:
            errs.append(f"{w}: kind {c.get('kind')!r}")
        pred = c.get("predicate", {})
        if "elided_from" in pred:
            if pred["elided_from"] not in idset:
                errs.append(f"{w}: elided_from {pred['elided_from']!r} unknown")
        else:
            check_text(pred, text, f"{w}/predicate", errs)
        for ro in c.get("roles", []):
            if ro.get("role") not in ROLES:
                errs.append(f"{w}: role {ro.get('role')!r}")
            if ro.get("role") == "other" and not ro.get("label"):
                errs.append(f"{w}: role 'other' needs label")
            check_text(ro, text, f"{w}/role {ro.get('role')}", errs)
            if "shared_from" in ro and ro["shared_from"] not in idset:
                errs.append(f"{w}: shared_from {ro['shared_from']!r} unknown")
        rids = [r.get("id") for r in c.get("restrictions", [])]
        if len(set(rids)) != len(rids):
            errs.append(f"{w}: duplicate restriction ids")
        ev = c.get("evidence")
        if not span_ok(ev, len(text)) or not (ts[0] <= ev[0] and ev[1] <= ts[1]):
            errs.append(f"{w}: evidence {ev} not inside target_span {ts}")
        for r in c.get("restrictions", []):
            rw = f"{w}/{r.get('id')}"
            if r.get("kind") not in RESTR_KINDS:
                errs.append(f"{rw}: kind {r.get('kind')!r}")
            if r.get("kind") == "modality" and r.get("subtype") not in MODALITY:
                errs.append(f"{rw}: modality subtype {r.get('subtype')!r}")
            if not isinstance(r.get("required"), bool):
                errs.append(f"{rw}: required must be boolean")
            implicit = any(x.get("implicit") for x in cues(r))
            if not cues(r):
                errs.append(f"{rw}: no cue")
            for x in cues(r):
                if x.get("implicit"):
                    continue
                check_text(x, text, f"{rw}/cue", errs)
                if span_ok(x.get("span"), len(text)) and r.get("required") and span_ok(ev, len(text)):
                    if not (ev[0] <= x["span"][0] and x["span"][1] <= ev[1]):
                        errs.append(f"{rw}: required cue outside evidence")
            t = r.get("target", "claim")
            if t != "claim":
                kind, _, name = t.partition(":")
                if kind == "role" and name not in {ro.get("role") for ro in c.get("roles", [])}:
                    errs.append(f"{rw}: target {t!r} has no such role")
                elif kind == "restriction" and name not in rids:
                    errs.append(f"{rw}: target {t!r} has no such restriction")
                elif kind not in ("role", "restriction"):
                    errs.append(f"{rw}: target {t!r}")
            for ref in ([r["clause"]] if "clause" in r else []) + r.get("clauses", []):
                if ref not in idset:
                    errs.append(f"{rw}: clause {ref!r} unknown")
                referenced.add(ref)
            if r.get("clauses") and r.get("connective") not in ("and", "or"):
                errs.append(f"{rw}: clauses need connective and|or")
            if "holder" in r:
                check_text(r["holder"], text, f"{rw}/holder", errs)
        so = c.get("scope_order")
        if so is not None and not set(so) <= set(rids):
            errs.append(f"{w}: scope_order has unknown ids {sorted(set(so) - set(rids))}")
        for u in c.get("unannotated", []):
            if not span_ok(u.get("span"), len(text)):
                errs.append(f"{w}: bad unannotated span")

    for c in claims:
        if c.get("asserted", True) is False and c["id"] not in referenced:
            errs.append(f"{rid}/{c['id']}: asserted=false but no restriction references it")

    if rec.get("review", {}).get("status") not in REVIEW:
        e("review.status")
    return errs


def main(path):
    n = 0
    allerrs = []
    with open(path) as f:
        for line in f:
            if line.strip():
                n += 1
                allerrs += validate(json.loads(line))
    for x in allerrs:
        print("ERROR", x)
    print(f"{n} records, {len(allerrs)} errors")
    return 1 if allerrs else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
