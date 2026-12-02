You annotate English sentences from technical documentation for an information-loss benchmark. The annotation schema below is frozen; follow it exactly, including its numbered rules.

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
# Benchmark annotation schema (v0.3, frozen 2026-12-02)

Status: **frozen** for the LLM annotation run over the 120 target sentences (`selection/dev.jsonl`, `selection/heldout.jsonl`). v0.2 came from hand-annotating 14 real Git/Docker sentences (`pilot/pilot.jsonl`); v0.3 adds rules 11-13 from screening Linux, Git and Docker candidates. Any change after this point is a new version, recorded here with its date and the records it affects.

Check any file with `python3 validate.py FILE.jsonl`.

## Conventions

- Spans are `[start, end)` over Unicode code points of `input.text`, the same convention as Part B. Never offsets into the original document file.
- One record = one target sentence inside its paragraph. `input.text` is the paragraph; `input.target_span` selects the sentence.
- The schema is independent of libri's IR. Adapters map each system's output to it for scoring.
- Labels are **LLM-drafted and human-verified**. Report them under that name, not as human gold.

## Record

```json
{
  "id": "git-add-default-001",
  "split": "pilot | dev | heldout",
  "document": "git-add-manual",
  "source": {"url": "...", "revision": "...", "license_snapshot": "..."},
  "input": {"text": "<paragraph>", "target_span": [0, 58]},
  "claims": [ "<claim>" ],
  "no_claim_reason": "only when claims is empty",
  "annotation": {"model": "...", "prompt_sha256": "...", "run_id": "..."},
  "review": {"status": "unreviewed | accepted | edited | rejected", "reviewer": null, "edits": []}
}
```

## Claim

```json
{
  "id": "c1", "kind": "event | state", "voice": "passive (optional)",
  "predicate": {"text": "add", "span": [34, 37]},
  "roles": [{"role": "actor", "text": "The git add command", "span": [0, 19]}],
  "restrictions": ["<restriction>"],
  "scope_order": ["r3", "r2", "r1"],
  "asserted": true,
  "evidence": [0, 58],
  "unannotated": [{"text": "...", "span": [0, 0]}],
  "ambiguity": ["free-text tag"]
}
```

| Field | Rule |
| --- | --- |
| `predicate` | A span, or `{"elided_from": "<claim id>"}` for ellipsis ("..., but not if you stopped it"). |
| `roles[].role` | `actor`, `theme`, `recipient`, `location`, `instrument`, `source`, `goal`, `other`. `other` needs a `label` (e.g. the preposition or `result_state`). Roles absent from the text are not annotated; no invented "the reader". |
| `roles[].shared_from` | Role shared with another claim in a coordination or ellipsis; the span points at the original mention. |
| `roles[].reference` | Optional gloss when the phrase is a pronoun ("it" = the container). |
| `asserted` | `false` for clauses embedded in a condition, time or purpose restriction. **`true` for concession clauses** ("though networking is interrupted"): they are asserted. |
| `scope_order` | Restriction ids, outermost first. Omitted when the source does not fix an order. |
| `evidence` | Inside `target_span`; must contain the predicate and every required cue. |
| `unannotated` | Text deliberately left as words (nesting deeper than one embedded clause). It stays in the record so a reviewer can see what was skipped. |
| `ambiguity` | Free-text tags when another reading is plausible. The reference stores one chosen reading. |

## Restriction

```json
{"id": "r1", "kind": "negation", "cue": {"text": "not", "span": [20, 23]}, "required": true,
 "subtype": null, "target": "claim", "clause": null, "clauses": null, "connective": null, "holder": null}
```

| Field | Rule |
| --- | --- |
| `kind` | `negation`, `modality`, `condition`, `default`, `exception`, `purpose`, `time`, `manner`, `exclusive`, `concession`, `other`. |
| `subtype` | Required for `modality`: `obligation`, `permission`, `recommendation`, `possibility`, `prediction` (plain "will"/"shall"), `directive` (imperative). For `negation`: `lexical` when the negation is carried by a verb like "avoid"/"prevent" rather than a particle. Free for `time` (`after`, `until`, `at`, `during`) and `other` (`iterative`, `circumstance`, `applicability`, `emphasis`). |
| `cue` | One span, or a list when discontinuous ("if it exits or **if** the daemon restarts"). `{"implicit": true}` when there is no token (imperative mood). |
| `target` | What the restriction scopes over: `claim` (default), `role:<role>` ("**only** commit *staged changes*"), or `restriction:<id>` ("**only** [after X]"). |
| `clause` / `clauses` | Embedded claim id(s) the restriction introduces. `connective` (`and`/`or`) is required with `clauses`. |
| `holder` | Span of the source of a recommendation or permission ("**Docker** recommends ..."). |
| `required` | `true` if dropping it changes what the source licenses. Drives scoring. |

## Rules found by the pilot

1. **Matrix verbs of recommendation or permission are not claims.** "Docker recommends that you use X, and avoid using Y" yields two claims (use X; using Y), each with a `recommendation` restriction whose cue is "recommends".
2. **Lexical negation counts.** "avoid using" is a `negation` restriction on the gerund claim; open question whether it should be a different kind.
3. **Focus particles scope over a part, not the claim.** "only", "just" are `exclusive` with `target` set to a role or another restriction. Collapsing them onto the claim loses what is restricted: "will not remove from *just* your working directory" is not "will not remove".
4. **Ellipsis makes a new claim.** "..., but not if you stopped it" is a second claim with `elided_from`, shared roles via `shared_from`, its own negation and condition.
5. **Disjunction** inside a restriction: `clauses` + `connective: "or"`.
6. **Embedded clauses are claims with `asserted: false`** (condition/time/purpose); concession clauses are `asserted: true`. A claim with `asserted: false` must be referenced by some restriction (validator-enforced).
7. **Depth limit applies to clause recursion, not to scope operators.** The number of restrictions stacked on one claim (negation, modality, condition, default, ...) is *not* capped: a claim with four — `condition > obligation > negation > predicate`, the README's GPU case — is annotated in full via `restrictions` + `scope_order`, matching Part A's nested scope tree (`Modal(Not(...))`, `Conditional{condition; consequent}`). What is capped is clause *recursion*: a clause embedded in a condition/time/purpose restriction is annotated (one level); a further clause embedded inside *that* clause goes in `unannotated` rather than becoming a third-level claim. Cross-sentence / shared-node graph structure is out of scope for sentence-level evaluation (README defers it past the first milestone).
8. **"may not" and similar** keep one chosen reading in `scope_order` and record the alternative under `ambiguity`.
9. Zero-claim sentences use `claims: []` plus `no_claim_reason` and stay in the denominator.
10. Inline code is kept whole and may fill any role.
11. **Imperatives in option descriptions are not directives.** "Exit with a zero status even if no files matched." under `--ignore-unmatch` describes what the option does: the implicit actor is the command or option, not the reader, and there is no `modality: directive`. Imperatives addressed to the reader ("Don't combine Docker restart policies with host-level process managers") remain `directive`. *(decided 2026-12-02)*
12. **The option name is part of the input.** When a record has `option_term`, systems receive it with the paragraph, so "These options are only valid for the apply command" can be resolved. Every system gets the same input. *(decided 2026-12-02; the exact input format is set when adapters are written)*
13. **Pronouns resolved inside the paragraph are annotated** with `reference`. Targets whose antecedent lies outside the paragraph (an earlier example, a following list) were rejected during screening.

## Retrieval reference (separate file, not yet written)

`queries.json`: `{"id", "keyword" | "predicate", "relevant": [{"record", "claim"}]}`. Defined by the benchmark; Part A's example query set is explicitly not this reference.

## Scoring (for the scorer)

- **Semantic retention**: reference claims matched by a system claim with the same predicate, all required roles, and every `required` restriction attached at the right `target`.
- **Overclaim**: system claims that match a reference claim's predicate and roles but omit a `required` restriction, or that assert something no reference claim supports after review.
- **Coverage**: records with output / all records. Failures and abstentions stay in the denominator.
- Embedded claims with `asserted: false` are not counted as asserted output; a system that emits them as unconditional claims has overclaimed.
- Matching uses span overlap and normalized text, never libri's internal fields.

## Resolved decisions (2026-12-02)

These close the v0.1/v0.2 open questions. Default values chosen by Avery; flag any you want changed before the first LLM run.

1. **Role set** is fixed at `actor, theme, recipient, location, instrument, source, goal, other`. Anything else is `other` + `label`. No further roles without a team change.
2. **`required` is LLM-drafted, human-finalized.** The annotation run proposes a value; the reviewer sets the value that scoring uses. Both the proposed value and any reviewer change are kept in `review.edits`.
3. **Span matching is head-word by default, with an exact-match column reported alongside.** "the exact filename of an ignored file" matches "filename". The scorer reports both numbers so a loose threshold cannot inflate a system.
4. **Alternative readings:** returning the reference's chosen reading scores full; returning any valid reading listed under `ambiguity` scores partial; returning a reading not licensed by the source scores zero. This matches Part A returning several readings for undecided modals.
5. **`avoid`/`prevent` + gerund** stays `negation` with `subtype: "lexical"`, so it can be analyzed apart from particle negation.
6. **Embedding depth is one level.** Deeper structure goes in `unannotated`. Revisit only if error analysis shows it loses required meaning.

Items 3 and 4 set direction only; they are implemented when the scorer is written.


=== Worked examples ===

--- Example 1 ---
Document: git-add-manual
Option or setting described: (none)

Paragraph:
<<<The git add command will not add ignored files by default. You can use the --force option to add ignored files. If you specify the exact filename of an ignored file, git add will fail with a list of ignored files. Otherwise it will silently ignore the file.>>>

Target sentence (annotate only this):
<<<The git add command will not add ignored files by default.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "add", "occurrence": 1}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "The git add command", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "ignored files", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "negation", "subtype": "", "cues": [{"snippet": "not", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "modality", "subtype": "prediction", "cues": [{"snippet": "will", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": false, "note": ""}, {"id": "r3", "kind": "default", "subtype": "", "cues": [{"snippet": "by default", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r3", "r2", "r1"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 2 ---
Document: docker-restart-policies
Option or setting described: (none)

Paragraph:
<<<A restart policy only takes effect after a container starts successfully. In this case, starting successfully means that the container is up for at least 10 seconds and Docker has started monitoring it. This prevents a container which doesn't start at all from going into a restart loop.>>>

Target sentence (annotate only this):
<<<A restart policy only takes effect after a container starts successfully.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "takes effect", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "A restart policy", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "exclusive", "subtype": "", "cues": [{"snippet": "only", "occurrence": 0}], "target": "restriction:r2", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "time", "subtype": "after", "cues": [{"snippet": "after", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "starts", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "a container", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "manner", "subtype": "", "cues": [{"snippet": "successfully", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 3 ---
Document: git-add-manual
Option or setting described: (none)

Paragraph:
<<<The git add command will not add ignored files by default. You can use the --force option to add ignored files. If you specify the exact filename of an ignored file, git add will fail with a list of ignored files. Otherwise it will silently ignore the file.>>>

Target sentence (annotate only this):
<<<If you specify the exact filename of an ignored file, git add will fail with a list of ignored files.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "fail", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "git add", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "other", "label": "with", "snippet": "a list of ignored files", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "condition", "subtype": "", "cues": [{"snippet": "If", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "modality", "subtype": "prediction", "cues": [{"snippet": "will", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": false, "note": ""}], "scope_order": ["r1", "r2"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "specify", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "the exact filename of an ignored file", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 4 ---
Document: git-add-manual
Option or setting described: (none)

Paragraph:
<<<The git status command can be used to obtain a summary of which files have changes that are staged for the next commit.>>>

Target sentence (annotate only this):
<<<The git status command can be used to obtain a summary of which files have changes that are staged for the next commit.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "passive", "predicate": {"snippet": "used", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "The git status command", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "possibility", "cues": [{"snippet": "can", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "purpose", "subtype": "", "cues": [{"snippet": "to", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "obtain", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "a summary of which files have changes that are staged for the next commit", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [{"snippet": "which files have changes that are staged for the next commit", "occurrence": 0}], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 5 ---
Document: docker-restart-policies
Option or setting described: (none)

Paragraph:
<<<If you manually stop a container, the restart policy is ignored until the Docker daemon restarts or the container is manually restarted. This prevents a restart loop.>>>

Target sentence (annotate only this):
<<<If you manually stop a container, the restart policy is ignored until the Docker daemon restarts or the container is manually restarted.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "passive", "predicate": {"snippet": "ignored", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "the restart policy", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "condition", "subtype": "", "cues": [{"snippet": "If", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "time", "subtype": "until", "cues": [{"snippet": "until", "occurrence": 0}], "target": "claim", "clause": "", "clauses": ["c3", "c4"], "connective": "or", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "stop", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "a container", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "manner", "subtype": "", "cues": [{"snippet": "manually", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c3", "kind": "event", "voice": "active", "predicate": {"snippet": "restarts", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "the Docker daemon", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c4", "kind": "event", "voice": "passive", "predicate": {"snippet": "restarted", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "the container", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "manner", "subtype": "", "cues": [{"snippet": "manually", "occurrence": 1}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 6 ---
Document: docker-restart-policies
Option or setting described: (none)

Paragraph:
<<<The following command starts a Redis container with the unless-stopped restart policy. Docker restarts the container if it exits or if the daemon restarts, but not if you stopped the container yourself.>>>

Target sentence (annotate only this):
<<<Docker restarts the container if it exits or if the daemon restarts, but not if you stopped the container yourself.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "restarts", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "Docker", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "the container", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "condition", "subtype": "", "cues": [{"snippet": "if", "occurrence": 0}, {"snippet": "if", "occurrence": 1}], "target": "claim", "clause": "", "clauses": ["c2", "c3"], "connective": "or", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "exits", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "it", "occurrence": 0, "shared_from": "", "reference": "the container", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c3", "kind": "event", "voice": "active", "predicate": {"snippet": "restarts", "occurrence": 1}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "the daemon", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c4", "kind": "event", "voice": "active", "predicate": {"snippet": "", "occurrence": 0}, "elided_from": "c1", "roles": [{"role": "actor", "label": "", "snippet": "Docker", "occurrence": 0, "shared_from": "c1", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "the container", "occurrence": 0, "shared_from": "c1", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "negation", "subtype": "", "cues": [{"snippet": "not", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "condition", "subtype": "", "cues": [{"snippet": "if", "occurrence": 2}], "target": "claim", "clause": "c5", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c5", "kind": "event", "voice": "active", "predicate": {"snippet": "stopped", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "the container", "occurrence": 1, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "manner", "subtype": "", "cues": [{"snippet": "yourself", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 7 ---
Document: git-add-manual
Option or setting described: (none)

Paragraph:
<<<When you run git commit without any other arguments, it will only commit staged changes. For example, if you've edited file.c and want to commit your changes to that file, you can run:>>>

Target sentence (annotate only this):
<<<When you run git commit without any other arguments, it will only commit staged changes.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "commit", "occurrence": 1}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "it", "occurrence": 0, "shared_from": "", "reference": "git commit", "implicit": false}, {"role": "theme", "label": "", "snippet": "staged changes", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "condition", "subtype": "", "cues": [{"snippet": "When", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "modality", "subtype": "prediction", "cues": [{"snippet": "will", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": false, "note": ""}, {"id": "r3", "kind": "exclusive", "subtype": "", "cues": [{"snippet": "only", "occurrence": 0}], "target": "role:theme", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "run", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "git commit", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "manner", "subtype": "", "cues": [{"snippet": "without any other arguments", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 8 ---
Document: git-add-manual
Option or setting described: (none)

Paragraph:
<<<This command can be performed multiple times before a commit. It only adds the content of the specified file(s) at the time the add command is run; if you want subsequent changes included in the next commit, then you must run git add again to add the new content to the index.>>>

Target sentence (annotate only this):
<<<It only adds the content of the specified file(s) at the time the add command is run; if you want subsequent changes included in the next commit, then you must run git add again to add the new content to the index.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "adds", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "It", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "the content of the specified file(s)", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "exclusive", "subtype": "", "cues": [{"snippet": "only", "occurrence": 0}], "target": "restriction:r2", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "time", "subtype": "at", "cues": [{"snippet": "at", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "passive", "predicate": {"snippet": "run", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "the add command", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c3", "kind": "event", "voice": "active", "predicate": {"snippet": "run", "occurrence": 1}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "git add", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "obligation", "cues": [{"snippet": "must", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "condition", "subtype": "", "cues": [{"snippet": "if", "occurrence": 0}], "target": "claim", "clause": "c4", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r3", "kind": "other", "subtype": "iterative", "cues": [{"snippet": "again", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r4", "kind": "purpose", "subtype": "", "cues": [{"snippet": "to", "occurrence": 0}], "target": "claim", "clause": "c5", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r2", "r1"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c4", "kind": "state", "voice": "active", "predicate": {"snippet": "want", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "subsequent changes included in the next commit", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c5", "kind": "event", "voice": "active", "predicate": {"snippet": "add", "occurrence": 3}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "c3", "reference": "", "implicit": true}, {"role": "theme", "label": "", "snippet": "the new content", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "other", "label": "to", "snippet": "the index", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 9 ---
Document: docker-restart-policies
Option or setting described: (none)

Paragraph:
<<<Docker provides restart policies to control whether your containers start automatically when they exit, or when Docker restarts. Docker recommends that you use restart policies, and avoid using process managers to start containers.>>>

Target sentence (annotate only this):
<<<Docker recommends that you use restart policies, and avoid using process managers to start containers.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "use", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "restart policies", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "recommendation", "cues": [{"snippet": "recommends", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "Docker", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "using", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": true}, {"role": "theme", "label": "", "snippet": "process managers", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "recommendation", "cues": [{"snippet": "recommends", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "Docker", "occurrence": 0}, "required": true, "note": "matrix verb scopes over both coordinated complements"}, {"id": "r2", "kind": "negation", "subtype": "lexical", "cues": [{"snippet": "avoid", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": "avoid + gerund"}, {"id": "r3", "kind": "purpose", "subtype": "", "cues": [{"snippet": "to", "occurrence": 0}], "target": "claim", "clause": "c3", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c3", "kind": "event", "voice": "active", "predicate": {"snippet": "start", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "containers", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 10 ---
Document: docker-restart-policies
Option or setting described: (none)

Paragraph:
<<<Restart policies are different from the --live-restore flag of the dockerd command. Using --live-restore lets you keep your containers running during a Docker upgrade, though networking and user input are interrupted.>>>

Target sentence (annotate only this):
<<<Using --live-restore lets you keep your containers running during a Docker upgrade, though networking and user input are interrupted.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "keep", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "your containers", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "other", "label": "result_state", "snippet": "running", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "permission", "cues": [{"snippet": "lets", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "condition", "subtype": "", "cues": [{"snippet": "Using", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": "gerund subject = enabling condition"}, {"id": "r3", "kind": "time", "subtype": "during", "cues": [{"snippet": "during a Docker upgrade", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r4", "kind": "concession", "subtype": "", "cues": [{"snippet": "though", "occurrence": 0}], "target": "claim", "clause": "c3", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r2", "r1"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "Using", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "--live-restore", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c3", "kind": "event", "voice": "passive", "predicate": {"snippet": "interrupted", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "networking and user input", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 11 ---
Document: git-rm-manual
Option or setting described: (none)

Paragraph:
<<<Remove files matching pathspec from the index, or from the working tree and the index. git rm will not remove a file from just your working directory. (There is no option to remove a file only from the working tree and yet keep it in the index; use /bin/rm if you want to do that.) The files being removed have to be identical to the tip of the branch, and no updates to their contents can be staged in the index, though that default behavior can be overridden with the -f option. When --cached is given, the staged content has to match either the tip of the branch or the file on disk, allowing the file to be removed from just the index. When sparse-checkouts are in use (see linkgit:git-sparse-checkout[1]), git rm will only remove paths within the sparse-checkout patterns.>>>

Target sentence (annotate only this):
<<<git rm will not remove a file from just your working directory.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "remove", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "git rm", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "a file", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "source", "label": "", "snippet": "your working directory", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "prediction", "cues": [{"snippet": "will", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": false, "note": ""}, {"id": "r2", "kind": "negation", "subtype": "", "cues": [{"snippet": "not", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r3", "kind": "exclusive", "subtype": "", "cues": [{"snippet": "just", "occurrence": 0}], "target": "role:source", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2", "r3"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 12 ---
Document: docker-live-restore
Option or setting described: (none)

Paragraph:
<<<Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades.>>>

Target sentence (annotate only this):
<<<Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "keep", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "containers", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "other", "label": "result_state", "snippet": "running", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "modality", "subtype": "permission", "cues": [{"snippet": "allows", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "other", "subtype": "circumstance", "cues": [{"snippet": "across Docker daemon updates", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c2", "kind": "event", "voice": "passive", "predicate": {"snippet": "supported", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "Live restore", "occurrence": 0, "shared_from": "c1", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "exclusive", "subtype": "", "cues": [{"snippet": "only", "occurrence": 0}], "target": "restriction:r2", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "condition", "subtype": "", "cues": [{"snippet": "when", "occurrence": 0}], "target": "claim", "clause": "c3", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c3", "kind": "event", "voice": "active", "predicate": {"snippet": "installing", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "patch releases (YY.MM.x)", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}, {"id": "c4", "kind": "event", "voice": "passive", "predicate": {"snippet": "", "occurrence": 0}, "elided_from": "c2", "roles": [{"role": "theme", "label": "", "snippet": "Live restore", "occurrence": 0, "shared_from": "c1", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "negation", "subtype": "", "cues": [{"snippet": "not", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "other", "subtype": "applicability", "cues": [{"snippet": "for major (YY.MM) daemon upgrades", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2"], "asserted": true, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 13 ---
Document: docker-live-restore
Option or setting described: (none)

Paragraph:
<<<If you skip releases during an upgrade, the daemon may not restore its connection to the containers. If the daemon can't restore the connection, it can't manage the running containers and you must stop them manually.>>>

Target sentence (annotate only this):
<<<If you skip releases during an upgrade, the daemon may not restore its connection to the containers.>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "restore", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "the daemon", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "its connection to the containers", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "condition", "subtype": "", "cues": [{"snippet": "If", "occurrence": 0}], "target": "claim", "clause": "c2", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "modality", "subtype": "possibility", "cues": [{"snippet": "may", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r3", "kind": "negation", "subtype": "", "cues": [{"snippet": "not", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": ["r1", "r2", "r3"], "asserted": true, "unannotated": [], "ambiguity": ["modal_negation_order: possibly-not (chosen) vs not-permitted"], "note": ""}, {"id": "c2", "kind": "event", "voice": "active", "predicate": {"snippet": "skip", "occurrence": 0}, "elided_from": "", "roles": [{"role": "actor", "label": "", "snippet": "you", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}, {"role": "theme", "label": "", "snippet": "releases", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "time", "subtype": "during", "cues": [{"snippet": "during an upgrade", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}], "scope_order": [], "asserted": false, "unannotated": [], "ambiguity": [], "note": ""}], "no_claim_reason": ""}

--- Example 14 ---
Document: git-rm-manual
Option or setting described: (none)

Paragraph:
<<<Don't actually remove any file(s). Instead, just show if they exist in the index and would otherwise be removed by the command.>>>

Target sentence (annotate only this):
<<<Don't actually remove any file(s).>>>

Answer:
{"claims": [{"id": "c1", "kind": "event", "voice": "active", "predicate": {"snippet": "remove", "occurrence": 0}, "elided_from": "", "roles": [{"role": "theme", "label": "", "snippet": "any file(s)", "occurrence": 0, "shared_from": "", "reference": "", "implicit": false}], "restrictions": [{"id": "r1", "kind": "negation", "subtype": "", "cues": [{"snippet": "n't", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": true, "note": ""}, {"id": "r2", "kind": "other", "subtype": "emphasis", "cues": [{"snippet": "actually", "occurrence": 0}], "target": "claim", "clause": "", "clauses": [], "connective": "", "holder": {"snippet": "", "occurrence": 0}, "required": false, "note": ""}], "scope_order": ["r1"], "asserted": true, "unannotated": [], "ambiguity": [], "note": "option description (--dry-run): implicit actor is git rm, not the reader"}], "no_claim_reason": ""}