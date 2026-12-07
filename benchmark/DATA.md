# Benchmark data

Status: the 120 target sentences are final (`selection/dev.jsonl`, `selection/heldout.jsonl`); references are available for all 120 targets: 14 pilot annotations and 106 LLM-assisted annotations. The latter have accepted review status; independent human verification is not established by the archived records.

## Size and split (decided 2026-12-02)

**120 target sentences: 60 dev + 60 held-out**, as in the proposal. The 14 pilot sentences count toward dev. The plan calls for 20-30 of the 120, from both splits, to be annotated independently by two people for agreement. Independent paired annotations and agreement results are not archived in this repository. Held-out may grow to 80 only if decided before rules are frozen.

The split is **by document and mixed by domain**: each split has Git, Docker and Linux documents, so a dev/held-out difference is not also a domain difference. `splits.json` assigns every document to one split.

| Split | Git | Docker | Linux |
| --- | --- | --- | --- |
| dev (6 docs) | git-add, git-rm | restart-policies, live-restore | crontab(5), systemd.timer(5) |
| held-out (10 docs) | git-stash, git-commit | volumes, logging/configure | cp(1), hostname(7), journald.conf(5), systemd.exec(5), systemd.service(5), tmpfiles.d(5) |

**Part B tuned its rules on git-add, git-rm, restart-policies and live-restore** (fixtures `old20`, `new12`), and the pilot uses the same four. They are dev only. Part B's Python and Rust documents (`nominal_real`) are also development material and are not used here. No held-out document has been seen by Part A, Part B or the pilot.

## Sources

| Directory | What | Provenance |
| --- | --- | --- |
| `sources/b-dev-docs/` | the four Part B documents | byte-identical copies from commit `ca86b28` |
| `sources/gitdocker-2026-12-02/` | git-stash, git-commit, Docker volumes, logging/configure | `raw.githubusercontent.com`: git tag v2.56.0; docker/docs commit 7e404ea6b4b6 |
| `sources/linux-man7-2026-12-02/html/` | 8 man pages | man7.org, one HTML page per request |

`sources/markup_sources.json` and `sources/linux-man7-2026-12-02/manifest.json` record URL, revision, SHA-256 and license for every file. All fetches were single files; no archives were downloaded and nothing fetched was run.

**Licenses.** Git: GPL-2.0-only (`GIT_COPYING`). Docker docs: Apache-2.0 (`DOCKER_LICENSE`). cp(1): GPL-3.0-or-later, stated in the page. **crontab(5), hostname(7) and the systemd pages are `unverified`**: confirm each from the upstream project before release.

## Candidates

```sh
python3 prep/prepare_man7.py sources/linux-man7-2026-12-02 candidates/linux_candidates.jsonl
python3 prep/prepare_markup.py sources/markup_sources.json candidates/markup_candidates.jsonl
```

Each line is one sentence inside its paragraph, in the `input` shape of SCHEMA.md, plus selection-only fields:

- `option_term`: the option the paragraph describes (`Restart=`, `--keep-index`), as context.
- `cues`: cue words by restriction kind, from a keyword list. A rough count for stratified sampling, not an annotation.
- `flags`: `security_topic` (sandboxing, privileges, signals, credentials and similar; never selected) and `inline_code`.
- Markup sources also keep `source.raw_lines_inclusive` and `source.raw_paragraph_sha256`.

`input.text` is one paragraph as plain text, the way the pilot was prepared: inline markup removed (`` `x` `` to x, links to their text, `linkgit:git-x[1]` to `git-x(1)`), line wraps collapsed. Check: the prep reproduces 13 of the 14 pilot paragraphs exactly; the other differs only where the pilot kept a raw `linkgit:` macro in context. 13 of the 14 pilot target sentences come out as candidates; the 14th has 5 words, under the 6-word minimum.

Candidates are regenerated from the saved sources and are not committed (`.gitignore`). Pool on 2026-12-02: 2366 Linux and 601 Git/Docker sentences.

## Selection

```sh
python3 prep/select.py splits.json dev selection/dev_draft.jsonl
python3 prep/select.py splits.json heldout selection/heldout_draft.jsonl
# drafts, candidates and the screening sheet were removed after screening;
# they are kept in commit 78b80d8 and can be regenerated with these commands
```

Stratified and deterministic (seeded). No `security_topic` sentences, 8-45 words, one sentence per paragraph, a per-document cap (dev 12 including the pilot, held-out 7), quotas per restriction kind, and a few sentences with no cue. Dev starts from the 14 pilot sentences and draws 46 more.

Draft on 2026-12-02: dev has 10 sentences from each of its 6 documents; held-out has 6 from each of its 10. Every quota is met.

**Screening.** A reviewer reads each `selected` row and rejects broken extractions (a mis-split sentence, an option name leaking into the text, a fragment with no clause). A rejected sentence is replaced by the first `reserve` row from the same document. Record every rejection and its reason; do not redraw. Each document keeps up to 8 reserve rows (`reserve_per_document`); cp(1) and hostname(7) have only one, as their pages are short.

```sh
python3 prep/review.py sheet   # selection/review.csv
python3 prep/review.py apply   # adds replacements; writes selection/dev.jsonl, heldout.jsonl when done
```

**Screening done 2026-12-02.** 135 rows read: 120 accepted, 15 rejected; the sheet with every decision and reason is `selection/review.csv` in commit 78b80d8. Rejections were for context outside the paragraph (an example, a following list, a tutorial step), preparation artifacts (a leading `--`, a glued field name, a split inside parentheses), one near-duplicate, value lists, and a cross-reference. Dev: 14 pilot + 43 draft + 3 replacements. Held-out: 51 draft + 9 replacements.

**Second screening pass 2026-12-02**, after annotation. Three accepted targets refer to something outside their paragraph, which rule 13 excludes: `docker-restart-policies-p021-s01` ("These" = process managers in the previous paragraph), `linux-tmpfiles.d-5-p036-s01` ("this line type") and `linux-tmpfiles.d-5-p060-s02` ("this field"). Each was replaced by the next usable reserve row of its document, in reserve order: `docker-restart-policies-p019-s01`; `linux-tmpfiles.d-5-p008-s03` (skipping `p046-s01`, a fragment with a glued line-type name); `linux-tmpfiles.d-5-p025-s05` (skipping `p032-s02`, word-for-word the same as `p029-s03` already in held-out). The 120 targets in `selection/` are now final.

After replacement some cue counts fall just under the draft quotas (dev default 5/6, exception 3/4; held-out exception 4/5). The dev counts leave out the 14 pilot sentences, which carry no cue field but are annotated and include defaults and exceptions. Known text artifacts kept in context only: glued field names at a paragraph start (`$PIDFILE The path...`, `x Ignore a path...`) and a split hyphenation (`dot- separated`).
