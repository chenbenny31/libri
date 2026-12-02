# Benchmark annotation schema (v0.3.1, frozen 2026-12-02)

Status: **frozen** for the LLM annotation run over the 120 target sentences (`selection/dev.jsonl`, `selection/heldout.jsonl`). v0.2 came from hand-annotating 14 real Git/Docker sentences (`pilot/pilot.jsonl`); v0.3 adds rules 11-13 from screening Linux, Git and Docker candidates. Any change after this point is a new version, recorded here with its date and the records it affects.

**v0.3.1 (2026-12-02)** adds rules 14-16, conventions the first annotation run needed that no rule or example covered; they were applied to 6 records of `annotations/session-2026-12-02` (listed in its README). It also makes `validate.py` reject spans that start or end inside a word; that check found three such spans in the pilot ("it" inside "git", "if" inside "specified", "start" inside "restart"), now corrected in `pilot/author_pilot.py`. Pilot record 14 was changed to follow rule 11.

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
14. **Copular clauses take the complement as predicate.** "Comments are mandatory" has predicate "mandatory", kind `state`; "this setting is primarily a power saving option" has predicate "option". The copula is not the predicate (as in Part B's nominal predicates). Existential "There is / There are" keeps the copula as predicate. *(v0.3.1)*
15. **Means clauses are asserted.** A "by + gerund" clause ("looked up by searching through a list") is a `manner` restriction whose clause has `asserted: true`: the main claim entails it, as with concession (rule 6). *(v0.3.1)*
16. **Reason clauses** ("since ...", "as this creates conflicts") are `other` with subtype `reason`, clause asserted. *(v0.3.1)*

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
