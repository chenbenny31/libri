# /// script
# requires-python = ">=3.11"
# dependencies = ["anthropic>=1"]
# ///
"""LLM-drafted annotations for the benchmark target sentences (SCHEMA.md v0.3).

Run from benchmark/ (uv supplies Python 3.11+ and the SDK; the system python is too old):
    export ANTHROPIC_API_KEY=...
    uv run prep/annotate.py --run-id ann-v1 --limit 3      # try a few first
    uv run prep/annotate.py --run-id ann-v1                # all remaining sentences

What it does, per target sentence in selection/dev.jsonl and selection/heldout.jsonl
(the 14 pilot sentences are skipped; they are hand-annotated):
  1. Sends the frozen SCHEMA.md, the pilot annotations as worked examples, and the
     paragraph + option name + target sentence to the model.
  2. The model answers in a fixed JSON shape (structured outputs) that names text by
     snippet + occurrence, never by character offset. This script resolves snippets to
     spans inside the target sentence, the same way pilot/author_pilot.py does.
  3. The record is checked with validate.py. On errors the model gets them back once
     and may correct its answer in the same conversation.
Output:
  annotations/<run-id>/raw/<id>.json   full API responses (resume: existing ids are skipped)
  annotations/<run-id>/dev.jsonl, heldout.jsonl   SCHEMA records, review.status "unreviewed"
  annotations/<run-id>/run.json        model, effort, prompt hash, counts, token usage
Every record's annotation block carries the model that served it, the prompt SHA-256
and the run id. Labels are LLM-drafted and must be human-verified before scoring.

No refusal fallback is configured on purpose: all labels should come from one model.
A refused or failed sentence is reported and left out; rerun or annotate it by hand.
"""
import argparse
import concurrent.futures as cf
import datetime as dt
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
from validate import validate  # noqa: E402

MODEL = "claude-opus-5-5"
EFFORT = "high"
MAX_TOKENS = 32000

ROLE_ENUM = ["actor", "theme", "recipient", "location", "instrument", "source", "goal", "other"]
RESTR_ENUM = ["negation", "modality", "condition", "default", "exception", "purpose",
              "time", "manner", "exclusive", "concession", "other"]


def obj(props):
    return {"type": "object", "properties": props, "required": list(props),
            "additionalProperties": False}


STR = {"type": "string"}
INT = {"type": "integer"}
BOOL = {"type": "boolean"}
SNIP = obj({"snippet": STR, "occurrence": INT})

OUTPUT_SCHEMA = obj({
    "claims": {"type": "array", "items": obj({
        "id": STR,
        "kind": {"type": "string", "enum": ["event", "state"]},
        "voice": {"type": "string", "enum": ["active", "passive", "not_applicable"]},
        "predicate": SNIP,
        "elided_from": STR,
        "roles": {"type": "array", "items": obj({
            "role": {"type": "string", "enum": ROLE_ENUM},
            "label": STR, "snippet": STR, "occurrence": INT,
            "shared_from": STR, "reference": STR, "implicit": BOOL})},
        "restrictions": {"type": "array", "items": obj({
            "id": STR,
            "kind": {"type": "string", "enum": RESTR_ENUM},
            "subtype": STR,
            "cues": {"type": "array", "items": SNIP},
            "target": STR, "clause": STR,
            "clauses": {"type": "array", "items": STR},
            "connective": {"type": "string", "enum": ["", "and", "or"]},
            "holder": SNIP,
            "required": BOOL, "note": STR})},
        "scope_order": {"type": "array", "items": STR},
        "asserted": BOOL,
        "unannotated": {"type": "array", "items": SNIP},
        "ambiguity": {"type": "array", "items": STR},
        "note": STR})},
    "no_claim_reason": STR,
})

INSTRUCTIONS = """You annotate English sentences from technical documentation for an information-loss benchmark. The annotation schema below is frozen; follow it exactly, including its numbered rules.

You receive a paragraph (context), optionally the option or setting the paragraph describes, and one target sentence inside that paragraph. Annotate only the target sentence. Use the paragraph and option name to resolve references (rule 13), but every snippet you give must be text inside the target sentence.

How to answer (this replaces character offsets in the schema):
- Name every piece of text by `snippet` (copied exactly from the target sentence, same case and punctuation) and `occurrence` (0 for the first occurrence of that exact string in the target sentence, 1 for the second, ...). Prefer the shortest snippet that identifies the head word for predicates and cues; give the full phrase for roles.
- Absent string fields are "" and absent lists are []. A predicate recovered by ellipsis has predicate.snippet "" and `elided_from` set to the claim it copies. A cue list that is empty means the cue is implicit (only imperative `directive`, and see rule 11). A holder with snippet "" means no holder.
- `target` is "claim", "role:<role>" or "restriction:<id>". `clause` / `clauses` name claim ids; `connective` is required with `clauses`.
- `required` is your proposal; a human reviewer finalizes it. Set it true when dropping the restriction would change what the source licenses.
- Do not invent roles that are absent from the text. Use `implicit: true` only for a role that is understood but whose snippet appears elsewhere in the sentence (as in the pilot examples).
- Zero-claim sentences: claims [] and a short no_claim_reason.
- `voice` is "passive" for passive clauses, otherwise "active"; use "not_applicable" for states without a verb.

The worked examples are the 14 hand-annotated pilot sentences, shown in this answer format.

=== SCHEMA.md (v0.3, frozen) ===
"""


# ---------- snippets <-> spans (same search as pilot/author_pilot.py S()) ----------

def find_nth(text, snip, lo, hi, n):
    pos = lo - 1
    for _ in range(n + 1):
        pos = text.find(snip, pos + 1, hi)
        if pos < 0:
            return None
    return pos


def to_snip(text, target, span):
    a, b = target
    s = text[span[0]:span[1]]
    n, pos = 0, a - 1
    while True:
        pos = text.find(s, pos + 1, b)
        if pos < 0 or pos >= span[0]:
            break
        n += 1
    return {"snippet": s, "occurrence": n}


class ResolveError(Exception):
    pass


def resolve(text, target, sn, where):
    a, b = target
    pos = find_nth(text, sn["snippet"], a, b, sn["occurrence"])
    if not sn["snippet"] or pos is None:
        raise ResolveError(f"{where}: snippet {sn['snippet']!r} occurrence {sn['occurrence']} "
                           "not found in the target sentence")
    end = pos + len(sn["snippet"])
    # Occurrences count raw substrings, so "it" can land inside "with". Reject a span that
    # starts or ends inside a word; contractions split as in the pilot ("Do|n't", "ca|n't") are fine.
    cut_left = pos > 0 and text[pos - 1].isalnum() and text[pos].isalnum() and not sn["snippet"].startswith("n'")
    cut_right = end < len(text) and text[end - 1].isalnum() and text[end].isalnum() \
        and not text.startswith("n't", end)
    if cut_left or cut_right:
        raise ResolveError(f"{where}: snippet {sn['snippet']!r} occurrence {sn['occurrence']} falls inside "
                           f"a word ({text[max(0, pos - 6):end + 6]!r}); use the occurrence of the whole word")
    return {"text": sn["snippet"], "span": [pos, end]}


# ---------- pilot records -> answer format (worked examples) ----------

def pilot_as_answer(rec):
    text, tgt = rec["input"]["text"], rec["input"]["target_span"]
    out = []
    for c in rec["claims"]:
        p = c["predicate"]
        out.append({
            "id": c["id"], "kind": c["kind"], "voice": c.get("voice", "active"),
            "predicate": to_snip(text, tgt, p["span"]) if "span" in p else {"snippet": "", "occurrence": 0},
            "elided_from": p.get("elided_from", ""),
            "roles": [{"role": r["role"], "label": r.get("label", ""), **to_snip(text, tgt, r["span"]),
                       "shared_from": r.get("shared_from", ""), "reference": r.get("reference", ""),
                       "implicit": bool(r.get("implicit"))} for r in c["roles"]],
            "restrictions": [{
                "id": x["id"], "kind": x["kind"], "subtype": x.get("subtype") or "",
                "cues": [to_snip(text, tgt, q["span"])
                         for q in (x["cue"] if isinstance(x["cue"], list) else [x["cue"]])
                         if not q.get("implicit")],
                "target": x.get("target", "claim"), "clause": x.get("clause", ""),
                "clauses": x.get("clauses", []), "connective": x.get("connective", ""),
                "holder": to_snip(text, tgt, x["holder"]["span"]) if x.get("holder")
                else {"snippet": "", "occurrence": 0},
                "required": x["required"], "note": x.get("note", "")} for x in c["restrictions"]],
            "scope_order": c.get("scope_order", []),
            "asserted": c["asserted"],
            "unannotated": [to_snip(text, tgt, u["span"]) for u in c.get("unannotated", [])],
            "ambiguity": c.get("ambiguity", []),
            "note": c.get("note", "")})
    return {"claims": out, "no_claim_reason": rec.get("no_claim_reason", "")}


def user_message(text, target, option_term, document):
    a, b = target
    return (f"Document: {document}\n"
            f"Option or setting described: {option_term or '(none)'}\n\n"
            f"Paragraph:\n<<<{text}>>>\n\n"
            f"Target sentence (annotate only this):\n<<<{text[a:b]}>>>")


def build_system():
    schema = open(os.path.join(ROOT, "SCHEMA.md"), encoding="utf-8").read()
    pilot = [json.loads(l) for l in open(os.path.join(ROOT, "pilot", "pilot.jsonl"), encoding="utf-8")]
    ex = []
    for i, r in enumerate(pilot, 1):
        ex.append(f"--- Example {i} ---\n"
                  + user_message(r["input"]["text"], r["input"]["target_span"], None, r["document"])
                  + "\n\nAnswer:\n" + json.dumps(pilot_as_answer(r), ensure_ascii=False))
    return INSTRUCTIONS + schema + "\n\n=== Worked examples ===\n\n" + "\n\n".join(ex)


# ---------- answer -> SCHEMA record ----------

def to_record(ans, src, split, meta):
    text, tgt = src["input"]["text"], src["input"]["target_span"]
    claims = []
    for c in ans["claims"]:
        w = c["id"]
        d = {"id": c["id"], "kind": c["kind"]}
        if c["voice"] == "passive":
            d["voice"] = "passive"
        d["predicate"] = ({"elided_from": c["elided_from"]} if c["elided_from"]
                          else resolve(text, tgt, c["predicate"], f"{w}/predicate"))
        d["roles"] = []
        for r in c["roles"]:
            ro = {"role": r["role"], **resolve(text, tgt, r, f"{w}/role {r['role']}")}
            for k in ("label", "shared_from", "reference"):
                if r[k]:
                    ro[k] = r[k]
            if r["implicit"]:
                ro["implicit"] = True
            d["roles"].append(ro)
        d["restrictions"] = []
        for x in c["restrictions"]:
            xw = f"{w}/{x['id']}"
            cues = [resolve(text, tgt, q, f"{xw}/cue") for q in x["cues"]]
            r = {"id": x["id"], "kind": x["kind"],
                 "cue": {"implicit": True} if not cues else cues[0] if len(cues) == 1 else cues}
            if x["subtype"]:
                r["subtype"] = x["subtype"]
            if x["target"] and x["target"] != "claim":
                r["target"] = x["target"]
            if x["clause"]:
                r["clause"] = x["clause"]
            if x["clauses"]:
                r["clauses"], r["connective"] = x["clauses"], x["connective"]
            if x["holder"]["snippet"]:
                r["holder"] = resolve(text, tgt, x["holder"], f"{xw}/holder")
            if x["note"]:
                r["note"] = x["note"]
            r["required"] = x["required"]
            d["restrictions"].append(r)
        if c["scope_order"]:
            d["scope_order"] = c["scope_order"]
        d["asserted"] = c["asserted"]
        d["evidence"] = list(tgt)
        if c["unannotated"]:
            d["unannotated"] = [resolve(text, tgt, u, f"{w}/unannotated") for u in c["unannotated"]]
        if c["ambiguity"]:
            d["ambiguity"] = c["ambiguity"]
        if c["note"]:
            d["note"] = c["note"]
        claims.append(d)
    rec = {"id": src["id"], "split": split, "document": src["document"], "source": src.get("source"),
           "input": src["input"]}
    if src.get("option_term"):
        rec["option_term"] = src["option_term"]
    rec["claims"] = claims
    if not claims:
        rec["no_claim_reason"] = ans["no_claim_reason"] or "none given"
    rec["annotation"] = meta
    rec["review"] = {"status": "unreviewed", "reviewer": None, "edits": []}
    return rec


# ---------- API ----------

def ask(client, system, messages):
    with client.messages.stream(
        model=MODEL,
        max_tokens=MAX_TOKENS,
        system=[{"type": "text", "text": system, "cache_control": {"type": "ephemeral", "ttl": "1h"}}],
        messages=messages,
        output_config={"effort": EFFORT, "format": {"type": "json_schema", "schema": OUTPUT_SCHEMA}},
    ) as stream:
        return stream.get_final_message()


def annotate_one(client, system, src, split, run_id, prompt_sha):
    msgs = [{"role": "user", "content": user_message(src["input"]["text"], src["input"]["target_span"],
                                                      src.get("option_term"), src["document"])}]
    log = []
    for attempt in (1, 2):
        resp = ask(client, system, msgs)
        log.append(resp.model_dump(mode="json"))
        if resp.stop_reason == "refusal":
            return None, f"refused ({resp.stop_details.category if resp.stop_details else 'unknown'})", log
        if resp.stop_reason == "max_tokens":
            return None, "hit max_tokens", log
        txt = next(b.text for b in resp.content if b.type == "text")
        ans = json.loads(txt)
        meta = {"model": resp.model, "effort": EFFORT, "prompt_sha256": prompt_sha,
                "run_id": run_id, "attempts": attempt}
        try:
            rec = to_record(ans, src, split, meta)
            errs = validate(rec)
        except ResolveError as e:
            errs = [str(e)]
        if not errs:
            return rec, None, log
        if attempt == 2:
            return None, "; ".join(errs[:5]), log
        msgs += [{"role": "assistant", "content": resp.content},
                 {"role": "user", "content": "Your answer fails these checks:\n- " + "\n- ".join(errs)
                  + "\nReturn the corrected full answer."}]
    return None, "unreachable", log


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--limit", type=int, default=0, help="annotate at most N new sentences")
    ap.add_argument("--workers", type=int, default=4)
    args = ap.parse_args()

    os.chdir(ROOT)
    out_dir = os.path.join("annotations", args.run_id)
    raw_dir = os.path.join(out_dir, "raw")
    os.makedirs(raw_dir, exist_ok=True)

    system = build_system()
    prompt_sha = hashlib.sha256(json.dumps(
        {"model": MODEL, "effort": EFFORT, "system": system, "output_schema": OUTPUT_SCHEMA,
         "user_template": user_message("{paragraph}", [0, 0], "{option}", "{document}")},
        sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()

    todo = []
    for split in ("dev", "heldout"):
        for l in open(os.path.join("selection", f"{split}.jsonl"), encoding="utf-8"):
            src = json.loads(l)
            if src.get("screening") == "pilot":
                continue
            if not os.path.exists(os.path.join(raw_dir, f"{src['id']}.json")):
                todo.append((split, src))
    if args.limit:
        todo = todo[:args.limit]
    print(f"{len(todo)} sentences to annotate with {MODEL} (effort {EFFORT}); prompt sha256 {prompt_sha[:12]}")

    import anthropic  # only needed for API runs; the helpers above work without the SDK

    client = anthropic.Anthropic()
    failures = {}

    def work(item):
        split, src = item
        try:
            rec, err, log = annotate_one(client, system, src, split, args.run_id, prompt_sha)
        except anthropic.APIStatusError as e:
            return src["id"], f"API error {e.status_code}: {e.message}"
        except anthropic.APIConnectionError as e:
            return src["id"], f"connection error: {e}"
        with open(os.path.join(raw_dir, f"{src['id']}.json"), "w", encoding="utf-8") as f:
            json.dump({"split": split, "record": rec, "error": err, "responses": log}, f, ensure_ascii=False)
        return src["id"], err

    with cf.ThreadPoolExecutor(max_workers=args.workers) as ex:
        for i, (rid, err) in enumerate(ex.map(work, todo), 1):
            print(f"[{i}/{len(todo)}] {rid}: {'ok' if not err else 'FAILED ' + err}")
            if err:
                failures[rid] = err

    # Assemble from every raw file of this run (so resumed runs include earlier results).
    per_split = {"dev": [], "heldout": []}
    usage = {"input_tokens": 0, "output_tokens": 0, "cache_read_input_tokens": 0,
             "cache_creation_input_tokens": 0}
    failed = {}
    models = set()
    for fn in sorted(os.listdir(raw_dir)):
        d = json.load(open(os.path.join(raw_dir, fn), encoding="utf-8"))
        for r in d["responses"]:
            for k in usage:
                usage[k] += (r.get("usage") or {}).get(k) or 0
            models.add(r.get("model"))
        if d["record"]:
            per_split[d["split"]].append(d["record"])
        else:
            failed[fn[:-5]] = d["error"]
    for split, recs in per_split.items():
        with open(os.path.join(out_dir, f"{split}.jsonl"), "w", encoding="utf-8") as f:
            for r in sorted(recs, key=lambda r: r["id"]):
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
    run = {"run_id": args.run_id, "finished": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
           "model_requested": MODEL, "models_served": sorted(m for m in models if m), "effort": EFFORT,
           "prompt_sha256": prompt_sha, "schema": "SCHEMA.md v0.3",
           "records": {k: len(v) for k, v in per_split.items()}, "failed": failed, "usage": usage}
    json.dump(run, open(os.path.join(out_dir, "run.json"), "w", encoding="utf-8"), indent=2, ensure_ascii=False)
    print(json.dumps(run, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
