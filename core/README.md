# libri core (OCaml)

Reads frozen bundles from the Python extractor, checks them, holds them in a
typed form in memory, returns complete statements with their evidence for
keyword queries, and saves and reloads without changing what a statement
says.

**This branch (`part-a-complete-statements`) goes past the course proposal.**
The proposal gives scope to the extractor and has the core return what the
extractor emitted; that version is on `part-a-ocaml-core`. Here the core
also does its own work on each statement, described under "What the core
adds". Everything it adds is marked as the core's and sits beside the
extractor's output, never in place of it, so the two can be scored as
separate methods. `--extractor-scope` gives the proposal's behaviour.

## Build and test

```sh
cd core
opam install . --deps-only   # once; installs yojson
dune build
dune test
```

Built and tested with OCaml 5.5.2, dune 3.25.0 and yojson 3.0.0 on Linux
arm64, and not yet tried on other versions or on macOS. `yojson` is the only
library dependency outside the OCaml distribution.

## Try it

```sh
EX=test/fixtures/b-v0.11/examples.candidates.plain.json
dune exec libri -- import $EX -o /tmp/ex.snapshot
dune exec libri -- query /tmp/ex.snapshot keyword policy
dune exec libri -- query /tmp/ex.snapshot predicate start
dune exec libri -- run test/fixtures/queries.example.json /tmp/ex.snapshot -o /tmp/results.json
dune exec libri -- show /tmp/ex.snapshot nr-docker-patch-only-11
dune exec libri -- repl /tmp/ex.snapshot
```

In the REPL: `import PATH...`, `load PATH`, `save PATH`,
`query keyword WORDS`, `query predicate LEMMA`, `show ID`, `list`, `stats`,
`audit`, `help`, `quit`.

`libri digest BUNDLE.json` prints the same value as `stable_bundle_sha256`
in the extractor's `fixtures/replay.sha256.json`.

## What a query returns

One tree per matching statement:

```text
[1] git-add-default-001  status=pattern_covered  basis=structured
  match: "add" [29,32): predicate of f1
  sentence: "The git add command will not add ignored files by default."
  default: "by default"
  `-- modal(prediction): "will"
      `-- negation: "not"
          `-- add [f1]   <== match
              |-- subject: "git add command"
              `-- object: "ignored files"
```

- The tree is always the whole statement for the sentence. Unresolved
  restrictions stay in the tree as words, marked unresolved, with the
  core's reading after `=>` when it has one. With `--extractor-scope` the
  operators are only those of the structure the extractor proposed.
- A keyword matches other forms of the word through the lemmas in the
  extractor's parse: `policy` finds "policies". The core has no lemmatizer
  of its own, so a form it has never seen written matches only itself.
- Each result says what it rests on: `structured` (a predicate, a
  participant, or a restriction whose meaning the extractor decided),
  `attached words only` (an unresolved restriction), or `source text only`
  (nothing extracted covers the match).
- A keyword found only in a neighbouring sentence of the paragraph is not a
  result; those records are listed separately.

## Results for the benchmark

```sh
libri run QUERIES.json FILE -o results.json                  # full statements
libri run QUERIES.json FILE -o noscope.json --scope-removed  # same records, scope left out
libri run QUERIES.json FILE -o frames.json --frames-only     # predicates and participants only
```

The query set is `{"queries": [{"id": "...", "keyword": "..."}, {"id":
"...", "predicate": "..."}]}`. The output is plain JSON that uses no
internal identifiers beyond the extractor's record and local ids:

- per query: the forms the keyword was allowed to match, how many
  statements matched and on what basis, the records matched only in a
  neighbouring sentence, and latency (median, min, max over repeated runs;
  `--no-timing` leaves it out and makes the file reproducible byte for
  byte)
- per result: record id, basis, the extractor's status and whether the
  extractor itself calls the statement complete, the source, the sentence
  and its span, where the matches are, the statement (frames with
  participants, restrictions with their words and interpretation, the
  proposed structure), and the tree as text for a human reviewer

Matching never looks at the view, so every view returns the same records in
the same order; only what is shown of each statement changes.
`--scope-removed` leaves out the proposed structure and the restriction
kinds that the extractor's own `scope_operators_removed` ablation removes.

`test/fixtures/queries.example.json` is an example, not the annotated
retrieval reference.

## What the core adds

The extractor gives up on the structure of a whole sentence as soon as one
piece is unresolved, and keeps what it could not model as words. The core
uses what is already in the bundle, the extractor's decided cues and its
parse, to return more of each statement's conditions and restrictions.

**Scope composition** (`lib/compose.mli` has the rules). The cues the
extractor decided are nested into a tree even when other parts of the
sentence are unresolved: negation and modal in the order the extractor
recorded, a default outside them, a condition outermost. Two cues of one
kind on a frame are left alone, and nothing is built around a negation or
modal that is still unresolved.

**Alternative readings.** Where the input leaves an order or a sense open,
every reading is returned, each a complete tree. "may not" comes back as
possibly-not and as not-permitted. Nothing chooses between them.

**Readings of unresolved restrictions** (`lib/refine.mli`). For words the
extractor attached but did not model, the core says what kind of
restriction they are from the word that introduces them in the parse:
condition, concession, time, purpose, complement, exclusive, contrast,
alternative, circumstance, adverb, particle, participant. It does not break
them into frames and does not decide what an "only" focuses on.

```text
conditional if: "If"   (stated for the case where the condition holds)
|-- condition
|   `-- stop [f2]
|       |-- subject: "you"
|       |-- object: "container"
|       `-- manner: "manually"
`-- consequent
    `-- ignore [f1]
        |-- subject: "restart policy"
        |-- passive_auxiliary: "is"
        |-- unmodeled, unresolved => time(until): "until the Docker daemon restarts"
        `-- unmodeled, unresolved => alternative: "or the container is manually restarted"
coverage: partial (2 restrictions not composed; ...); scope composed by the core
```

On the 32 development records (2026-11-12):

| | Extractor as emitted | With the core's additions |
| --- | ---: | ---: |
| Sentences with a scope tree | 3 | 14 |
| Scope operators placed | 4 | 18 |
| Sentences with alternative readings | 0 | 1 |
| Unresolved restrictions with a stated kind | 0 of 40 | 32 of 40 |
| Sentences counted as whole | 3 | 3 |

What this does and does not show. The core's tree equals the extractor's on
all 3 sentences where the extractor proposed one (`libri audit FILE`). The
other numbers count what was produced, not what is right: nobody has judged
the added trees and readings against the source, and the rules were written
looking at these same 32 sentences. A sentence still counts as whole only
when the extractor itself reports full coverage.

In `libri run` output the additions are under `statement.composed` and each
restriction's `core_reading`, and the file's `scope_source` says which mode
it was written in.

## Layout

Reading order for the design: `model.ml`, `record.mli`, `query.mli`,
`chain.mli`, `results.mli`.

| Path | Purpose |
| --- | --- |
| `lib/id.ml` | Distinct types for record, frame and qualifier ids |
| `lib/model.ml` | The parts of a candidate: evidence, frames, qualifiers, scope structure |
| `lib/validate.ml` | Span, text and reference checks |
| `lib/record.ml` | A record that has passed validation; cannot be built any other way |
| `lib/import_b.ml` | Adapter for `libri-b-candidate-0.11-local`; the only module that knows the extractor's field names |
| `lib/collection.ml` | Immutable set of records; adding is idempotent and refuses conflicts |
| `lib/snapshot.ml` | The core's own saved format, version 1 |
| `lib/tokens.ml`, `lib/index.ml` | Search words with lemmas, and lookup tables; derived, never saved |
| `lib/query.ml` | Keyword and predicate queries; match locations; what a result rests on |
| `lib/chain.ml` | One statement as a single tree, in full or with scope left out |
| `lib/results.ml` | Query results as JSON for the benchmark |
| `lib/runtime.ml` | Collection plus indexes, changed only by whole successful operations |
| `lib/inspect.ml`, `lib/repl.ml` | Text views and the command language |
| `lib/scope.ml`, `lib/compose.ml` | The core's scope tree and the rules that build it |
| `lib/refine.ml` | Kinds of restriction read from the extractor's parse |
| `lib/text.ml` | Code point spans over UTF-8 text |
| `lib/json.ml`, `lib/sha256.ml`, `lib/decode.ml`, `lib/diagnostic.ml` | Support |
| `bin/main.ml` | `libri` command |
| `test/test_core.ml` | Unit, negative and random-damage tests |
| `test/cli.t` | Expected command output |
| `bench/scale.ml` | Rough scaling check, run by hand |

## Fixtures

`test/fixtures/b-v0.11/examples.candidates.plain.json` is a byte-for-byte
copy of `nlp/examples/candidates.plain.json` from branch
`codex/part-b-nlp-v0.11` at commit `aa9cccd`. It holds four real extractor
records. Do not edit it.

`test/fixtures/constructed.valid.json` is written by hand in the same shape,
for cases the real data does not contain (non-ASCII text, the two modal
scope orders, an unrecorded order, a condition around a modal). It is not
extractor output.

## Rough scale check

`bench/scale.exe 100 old20.json new12.json`, 2026-11-12, Linux arm64 VM, one
core. The 32 real development records imported 100 times under renamed ids:
the same sentences repeated, so this measures the machinery only.

| | As imported | Without `syntax` and `variants` |
| --- | ---: | ---: |
| Records | 3200 | 3200 |
| Ingest per record | 0.88 ms | 0.24 ms |
| Heap after ingest | 474 MB | 120 MB |
| Snapshot size | 67.7 MB | 20.8 MB |
| Save | 1.78 s | 0.51 s |
| Load, including index rebuild | 1.28 s | 0.34 s |
| `query predicate add` (400 results) | 0.29 ms | |
| `query keyword "restart policy"` (800 results) | 0.95 ms | |

Most of the memory is the parser output and baseline variants that each
record carries verbatim. The core reads only word positions and lemmas out
of the parse, and keeps those separately, so the rest could be dropped
without losing keyword matching. The right-hand column drops the whole
parse and therefore has no lemmas.

On the 32 records themselves, a keyword query takes a few microseconds.
