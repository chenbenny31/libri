#!/usr/bin/env python3
"""Information-loss scorer (skeleton). Scores system output against SCHEMA.md reference records.

Usage (from benchmark/):
    python3 score.py dev SYSTEM.jsonl                # all 60 dev sentences (pilot + annotated)
    python3 score.py heldout SYSTEM.jsonl --bootstrap 1000
    python3 score.py REFERENCE.jsonl SYSTEM.jsonl [--split heldout] [--bootstrap 1000]
    python3 score.py --selftest dev                  # sanity checks with synthetic systems

REFERENCE: `dev` or `heldout` (see REFERENCE_SETS), or a path to SCHEMA records (pilot/pilot.jsonl, annotations/<run>/*.jsonl). Records whose
review.status is "rejected" are skipped. Unreviewed records are scored but counted in the
report, because LLM-drafted labels are not final until a person has checked them.

SYSTEM.jsonl: one line per reference record, written by a system adapter. The format does not
depend on libri's IR; any extractor can produce it:
    {"id": "<record id>", "status": "ok" | "abstain" | "error",
     "claims": [{"predicate": "add",
                 "roles": [{"role": "actor", "text": "The git add command"}],
                 "restrictions": [{"kind": "negation", "subtype": null, "target": "claim"}],
                 "asserted": true}]}
- role names and restriction kinds/subtypes use SCHEMA.md's vocabularies.
- restriction target: "claim", "role:<role>", or "restriction:<kind>" (systems have no
  reference ids, so a restriction is named by its kind).
- asserted=false marks a clause the system does not assert (inside a condition, purpose, ...).
A reference record with no system line counts as "error". Failures and abstentions stay in
every denominator.

Metrics, each in two matching modes, "head" (default: head words, crude stemming) and "exact"
(normalized full text), reported side by side so a loose matcher cannot inflate a system:
- semantic retention: asserted reference claims recovered with the predicate, every role, and
  every required restriction at the right target.
- restriction retention: required restrictions recovered at the right target, over all
  required restrictions on asserted reference claims (claims the system missed count as lost);
  also given per kind.
- overclaim rate: asserted system claims that match a reference claim's predicate and roles but
  drop a required restriction, or assert a clause the reference marks asserted=false, over all
  asserted system claims. System claims matching no reference claim are counted separately as
  "unsupported, needs review"; they become overclaims only after a person reviews them.
- coverage: records with status "ok" over all records.

Not implemented yet (marked TODO below): partial credit for readings listed under `ambiguity`
(SCHEMA decision 4), checking the content of embedded clauses that a restriction introduces,
scope_order comparison, and elided predicates (they currently need the copied predicate word).
Also TODO: a system claim that drops one reference role currently matches no reference claim
and lands in "unsupported"; it should become its own category (lossy frame) so missing roles
and invented claims are told apart. Read overclaim_rate together with the unsupported count:
a stricter matcher moves claims from overclaim to unsupported (see examples/README.md).
"""
import argparse
import json
import os
import random
import re
import sys
from collections import Counter, defaultdict

DETERMINERS = {"the", "a", "an", "this", "that", "these", "those", "its", "their", "your",
               "his", "her", "our", "my", "any", "all", "each", "every", "some"}
PREPOSITIONS = {"of", "in", "on", "for", "to", "with", "from", "by", "at", "into", "within",
                "under", "over", "between", "via", "as", "than", "about", "after", "before",
                "during", "without", "across", "through"}
AUXILIARIES = {"is", "are", "was", "were", "be", "been", "being", "do", "does", "did",
               "has", "have", "had", "will", "would", "shall", "should", "can", "could",
               "may", "might", "must", "not"}


# ---------------- text normalization ----------------

def tokens(s):
    s = (s or "").lower().replace("’", "'")
    return [t for t in (re.sub(r"^[^\w$<>-]+|[^\w$<>-]+$", "", w) for w in s.split()) if t]


def stem(w):
    for suf in ("ing", "ed", "es", "s"):
        if len(w) > len(suf) + 2 and w.endswith(suf):
            return w[: -len(suf)]
    return w


def norm(s):
    return " ".join(tokens(s))


def phrase_head(s):
    """Head word of a noun phrase: last content word before the first preposition."""
    toks = tokens(s)
    for i, t in enumerate(toks):
        if t in PREPOSITIONS and i > 0:
            toks = toks[:i]
            break
    content = [t for t in toks if t not in DETERMINERS] or toks  # "this", "'all'" stay as they are
    return stem(content[-1]) if content else ""


def predicate_head(s):
    toks = tokens(s)
    content = [t for t in toks if t not in AUXILIARIES] or toks  # existential "are", possessive "has"
    return stem(content[0]) if content else ""


def text_match(ref, sys_text, mode, kind):
    if mode == "exact":
        return norm(ref) == norm(sys_text)
    head = predicate_head(ref) if kind == "predicate" else phrase_head(ref)
    if not head:  # only symbols, e.g. the role '"\\"': compare the raw text
        return (ref or "").strip() == (sys_text or "").strip()
    return head in {stem(t) for t in tokens(sys_text)}


# ---------------- reference side ----------------

def ref_restrictions(claim):
    """Required restrictions with their target expressed the way systems express it."""
    by_id = {r["id"]: r for r in claim.get("restrictions", [])}
    out = []
    for r in claim.get("restrictions", []):
        if not r.get("required"):
            continue
        t = r.get("target", "claim")
        if t.startswith("restriction:"):
            t = "restriction:" + by_id.get(t.split(":", 1)[1], {}).get("kind", "?")
        out.append({"kind": r["kind"], "subtype": r.get("subtype"), "target": t})
    return out


def ref_roles(claim):
    return [{"role": r["role"], "text": r["text"]} for r in claim.get("roles", [])]


def ref_predicate(claim, claims_by_id):
    p = claim["predicate"]
    if "elided_from" in p:  # TODO: score ellipsis explicitly; for now use the copied predicate
        return claims_by_id[p["elided_from"]]["predicate"].get("text", "")
    return p["text"]


# ---------------- matching ----------------

def restriction_ok(ref_r, sys_rs):
    for s in sys_rs:
        if s.get("kind") != ref_r["kind"] or (s.get("target") or "claim") != ref_r["target"]:
            continue
        if ref_r["kind"] == "modality" and s.get("subtype") != ref_r["subtype"]:
            continue
        return True
    return False


def frame_match(ref_pred, ref_roles_, sys_claim, mode):
    """Predicate and every reference role found in the system claim."""
    if not text_match(ref_pred, sys_claim.get("predicate", ""), mode, "predicate"):
        return False
    sys_roles = sys_claim.get("roles", [])
    return all(any(s.get("role") == r["role"] and text_match(r["text"], s.get("text", ""), mode, "role")
                   for s in sys_roles) for r in ref_roles_)


def score_record(ref, sys_rec, mode):
    claims = ref["claims"]
    by_id = {c["id"]: c for c in claims}
    status = sys_rec.get("status", "error") if sys_rec else "error"
    sys_claims = sys_rec.get("claims", []) if sys_rec and status == "ok" else []
    used = set()
    out = {"status": status, "claims": 0, "retained": 0, "restr_total": Counter(),
           "restr_kept": Counter(), "sys_asserted": 0, "overclaim": 0, "unsupported": 0}

    # Asserted reference claims are the retention units; embedded ones (asserted=false)
    # are reached through the restriction that introduces them.
    for c in claims:
        pred, roles, restr = ref_predicate(c, by_id), ref_roles(c), ref_restrictions(c)
        if not c.get("asserted", True):
            continue
        out["claims"] += 1
        for r in restr:
            out["restr_total"][r["kind"]] += 1
        cand = [i for i, s in enumerate(sys_claims) if i not in used and frame_match(pred, roles, s, mode)]
        if not cand:
            continue
        # Prefer the candidate that keeps the most required restrictions.
        best = max(cand, key=lambda i: sum(restriction_ok(r, sys_claims[i].get("restrictions", [])) for r in restr))
        used.add(best)
        s = sys_claims[best]
        kept = [r for r in restr if restriction_ok(r, s.get("restrictions", []))]
        for r in kept:
            out["restr_kept"][r["kind"]] += 1
        # TODO: check the embedded clause each condition/time/purpose restriction introduces.
        if len(kept) == len(restr):
            out["retained"] += 1

    # Overclaim is counted over asserted system claims.
    for i, s in enumerate(sys_claims):
        if not s.get("asserted", True):
            continue
        out["sys_asserted"] += 1
        # A system claim may match several reference claims (ellipsis repeats a predicate and
        # its roles). It is fine if it fully satisfies any asserted one.
        hits = [c for c in claims if frame_match(ref_predicate(c, by_id), ref_roles(c), s, mode)]
        asserted_hits = [c for c in hits if c.get("asserted", True)]
        if not hits:
            out["unsupported"] += 1
        elif not asserted_hits:
            out["overclaim"] += 1  # asserts what the source only conditions on / intends
        elif not any(all(restriction_ok(r, s.get("restrictions", [])) for r in ref_restrictions(c))
                     for c in asserted_hits):
            out["overclaim"] += 1  # drops a required restriction
    # TODO: ambiguity partial credit (SCHEMA decision 4) and scope_order comparison.
    return out


def aggregate(rows):
    tot = defaultdict(int)
    rt, rk = Counter(), Counter()
    for r in rows:
        for k in ("claims", "retained", "sys_asserted", "overclaim", "unsupported"):
            tot[k] += r[k]
        tot["records"] += 1
        tot["ok"] += r["status"] == "ok"
        rt.update(r["restr_total"])
        rk.update(r["restr_kept"])
    div = lambda a, b: a / b if b else float("nan")
    return {
        "semantic_retention": div(tot["retained"], tot["claims"]),
        "restriction_retention": div(sum(rk.values()), sum(rt.values())),
        "overclaim_rate": div(tot["overclaim"], tot["sys_asserted"]),
        "unsupported_needs_review": tot["unsupported"],
        "coverage": div(tot["ok"], tot["records"]),
        "counts": dict(tot),
        "restriction_by_kind": {k: f"{rk[k]}/{rt[k]}" for k in sorted(rt)},
    }


def bootstrap_ci(rows_by_doc, metric, n, seed=0):
    """Percentile CI, resampling documents (sentences in one document are not independent)."""
    docs = sorted(rows_by_doc)
    rng = random.Random(seed)
    vals = []
    for _ in range(n):
        sample = [r for d in (rng.choice(docs) for _ in docs) for r in rows_by_doc[d]]
        v = aggregate(sample)[metric]
        if v == v:
            vals.append(v)
    vals.sort()
    if not vals:
        return None
    return vals[int(0.025 * len(vals))], vals[int(0.975 * len(vals)) - 1]


# ---------------- I/O ----------------

def load_jsonl(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(l) for l in f if l.strip()]


HERE = os.path.dirname(os.path.abspath(__file__))
# Named reference sets. Dev = the 14 hand-annotated pilot sentences + 46 annotated ones.
REFERENCE_SETS = {
    "dev": ["pilot/pilot.jsonl", "annotations/session-2026-12-02/dev.jsonl"],
    "heldout": ["annotations/session-2026-12-02/heldout.jsonl"],
}


def load_reference(name_or_path):
    if name_or_path in REFERENCE_SETS:
        return [r for p in REFERENCE_SETS[name_or_path] for r in load_jsonl(os.path.join(HERE, p))]
    return load_jsonl(name_or_path)


def run(refs, systems, split=None, n_boot=0):
    refs = [r for r in refs if r.get("review", {}).get("status") != "rejected"
            and (split is None or r.get("split") == split)]
    sys_by_id = {s["id"]: s for s in systems}
    report = {"records": len(refs),
              "unreviewed": sum(r.get("review", {}).get("status") == "unreviewed" for r in refs),
              "missing_system_output": sum(r["id"] not in sys_by_id for r in refs)}
    for mode in ("head", "exact"):
        rows = [score_record(r, sys_by_id.get(r["id"]), mode) for r in refs]
        agg = aggregate(rows)
        if n_boot:
            by_doc = defaultdict(list)
            for r, row in zip(refs, rows):
                by_doc[r.get("document")].append(row)
            agg["ci95"] = {m: bootstrap_ci(by_doc, m, n_boot)
                           for m in ("semantic_retention", "restriction_retention", "overclaim_rate")}
        report[mode] = agg
    return report


def print_report(rep, title):
    print(f"\n== {title}")
    print(f"records {rep['records']}  (unreviewed {rep['unreviewed']}, no system output {rep['missing_system_output']})")
    print(f"{'metric':28s} {'head':>8s} {'exact':>8s}")
    for m in ("semantic_retention", "restriction_retention", "overclaim_rate", "coverage"):
        h, e = rep["head"][m], rep["exact"][m]
        print(f"{m:28s} {h:8.3f} {e:8.3f}")
    print(f"{'unsupported (needs review)':28s} {rep['head']['unsupported_needs_review']:8d} "
          f"{rep['exact']['unsupported_needs_review']:8d}")
    if "ci95" in rep["head"]:
        for m, ci in rep["head"]["ci95"].items():
            print(f"  head {m} 95% CI (document bootstrap): {ci}")
    print("restriction retention by kind (head):", rep["head"]["restriction_by_kind"])


# ---------------- self-test ----------------

def reference_as_system(ref, keep_restrictions=True, assert_everything=False):
    """Turn a reference record into system output (for sanity checks and as a worked example)."""
    by_id = {c["id"]: c for c in ref["claims"]}
    claims = []
    for c in ref["claims"]:
        claims.append({
            "predicate": ref_predicate(c, by_id),
            "roles": ref_roles(c),
            "restrictions": [{"kind": r["kind"], "subtype": r["subtype"], "target": r["target"]}
                             for r in ref_restrictions(c)] if keep_restrictions else [],
            "asserted": True if assert_everything else c.get("asserted", True)})
    return {"id": ref["id"], "status": "ok", "claims": claims}


def selftest(path):
    refs = load_reference(path)
    cases = {
        "perfect copy of the reference": [reference_as_system(r) for r in refs],
        "restrictions dropped, embedded clauses asserted": [
            reference_as_system(r, keep_restrictions=False, assert_everything=True) for r in refs],
        "abstains on everything": [{"id": r["id"], "status": "abstain", "claims": []} for r in refs],
    }
    for name, sysout in cases.items():
        print_report(run(refs, sysout), name)
    perfect = run(refs, cases["perfect copy of the reference"])
    assert perfect["head"]["semantic_retention"] == 1.0 and perfect["exact"]["semantic_retention"] == 1.0
    assert perfect["head"]["overclaim_rate"] == 0.0 and perfect["head"]["coverage"] == 1.0
    stripped = run(refs, cases["restrictions dropped, embedded clauses asserted"])
    assert stripped["head"]["overclaim_rate"] > 0.0
    assert run(refs, cases["abstains on everything"])["head"]["coverage"] == 0.0
    print("\nselftest passed")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("reference")
    ap.add_argument("system", nargs="?")
    ap.add_argument("--split")
    ap.add_argument("--bootstrap", type=int, default=0)
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--json", action="store_true", help="print the full report as JSON")
    a = ap.parse_args()
    if a.selftest:
        return selftest(a.reference)
    if not a.system:
        ap.error("SYSTEM.jsonl is required unless --selftest")
    rep = run(load_reference(a.reference), load_jsonl(a.system), a.split, a.bootstrap)
    if a.json:
        print(json.dumps(rep, indent=2))
    else:
        print_report(rep, f"{a.system} vs {a.reference}" + (f" [{a.split}]" if a.split else ""))


if __name__ == "__main__":
    sys.exit(main())
