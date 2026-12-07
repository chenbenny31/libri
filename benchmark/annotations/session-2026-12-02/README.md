# Annotation run session-2026-12-02

**LLM-annotated reference set** (2026-12-02). Every saved record has `review.status: "accepted"`; this status does not establish independent human verification.

| File | Content |
| --- | --- |
| `dev.jsonl` | 46 dev sentences (the other 14 dev sentences are the hand-annotated pilot, `pilot/pilot.jsonl`) |
| `heldout.jsonl` | 60 held-out sentences |
| `answers.jsonl` | the annotator's answers in the snippet format of `prep/annotate.py`; source of the two files above |
| `prompt.md` | the full prompt the annotator worked from (instructions, SCHEMA v0.3, 14 pilot examples); its SHA-256 is in each record |

Validate the saved records and source answers (run from `benchmark/`):

```sh
python3 validate.py annotations/session-2026-12-02/dev.jsonl
python3 validate.py annotations/session-2026-12-02/heldout.jsonl
python3 prep/import_answers.py annotations/session-2026-12-02/answers.jsonl --check
```

To rebuild records from the answers, use a separate output directory. The importer creates `unreviewed` records; it does not reconstruct or verify the saved acceptance decisions.

```sh
annotation_output=$(mktemp -d)
python3 prep/import_answers.py annotations/session-2026-12-02/answers.jsonl --run-id session-2026-12-02 \
  --model claude-opus-5-5 --interface interactive_llm_annotation \
  --prompt annotations/session-2026-12-02/prompt.md --out-dir "$annotation_output"
```

For dev scoring, `python3 score.py dev SYSTEM.jsonl` loads `pilot/pilot.jsonl` and `dev.jsonl` together (60 sentences).

## How it was produced

The 106 additional targets were annotated in batches through an interactive LLM interface using the archived prompt. The saved records identify the reported model and prompt hash. Structural validation and consistency corrections preceded acceptance. Fixed API request parameters and raw API responses were not archived. The accepted status does not establish independent human verification. The archived prompt describes an intended human-finalization step; the repository does not contain independent human agreement results for these 106 targets.

The annotation consolidation pass included:

1. **Fixed 6 spans that landed inside a word.** Snippet occurrences count raw substrings, so "if" could resolve inside "modified" and "it" inside "with"; the checker did not catch this. Corrected in `git-commit-manual-p009-s01`, `linux-cp-1-p008-s01`, `linux-hostname-7-p007-s01`, `linux-systemd.exec-5-p445-s03`, `linux-tmpfiles.d-5-p003-s04`, `docker-volumes-p050-s02`. Both the resolver and `validate.py` now reject such spans.
2. **Made conventions consistent across batches** (SCHEMA v0.3.1 rules 14-16): copular predicate is the complement (`linux-systemd.timer-5-p026-s01`, `linux-systemd.timer-5-p031-s01`); means clauses asserted (`linux-crontab-5-p009-s02`, `git-stash-manual-p003-s02`); subtype `cause` renamed `reason` (`git-commit-manual-p062-s02`, `git-stash-manual-p014-s02`).
3. **Annotated three replacement targets** after the second screening pass (see `DATA.md`): `docker-restart-policies-p019-s01`, `linux-tmpfiles.d-5-p008-s03`, `linux-tmpfiles.d-5-p025-s05`. The replacement targets were annotated using the same prompt, and the superseded records were removed.

## Notes on uncertain readings

- **Nested clauses.** Several sentences have a second embedded clause ("to keep containers alive when the daemon becomes unavailable"). Under rule 7 it goes to `unannotated`, but annotators kept the restriction itself with no clause so the condition or purpose is not lost. Relative clauses that carry a required restriction ("containers that are created after the configuration is changed", "commands that were not prefixed with -") stay inside the role text; check that `required` is right there.
- **Readings the annotators were least sure of:** "even if" read as condition (not concession) in `git-rm-manual-p010-s01` and `docker-logging-configure-p015-s03`; "may"/"can" as permission vs possibility (both readings recorded under `ambiguity` in 8 of 22 cases); "By default or with --reflink=auto" in `linux-cp-1-p008-s01`, split into two restrictions that are really alternatives; `git-rm-manual-p009-s01` ("Use this option to ...") marked a directive with the rule-11 reading under `ambiguity`; the `other` subtypes are free text and vary (additive, applicability, frequency, emphasis, ...).

Counts: dev 46 records, 108 claims (64 asserted); held-out 60 records, 139 claims (100 asserted). Required restrictions, dev: condition 28, modality 21, purpose 13, negation 13, time 10, other 9, manner 7, exclusive 7, default 4, exception 4. Held-out: condition 37, modality 25, other 15, negation 14, exclusive 12, time 10, manner 9, purpose 5, default 4, exception 3.

Metadata update (2026-12-06): `annotation.interface` was normalized to `interactive_llm_annotation`. Record IDs, annotation content, model IDs, prompt hashes, and review statuses were unchanged.
