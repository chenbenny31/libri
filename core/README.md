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
arm64, and not yet tried on other versions. On macOS, `./setup-macos.sh` installs
the toolchain through Homebrew and opam and builds; the tests pass and the demo
runs there (Apple silicon, 2026-12-03). `yojson` is the only
library dependency outside the OCaml distribution.

## Try it

```sh
EX=test/fixtures/b-v0.11/examples.candidates.plain.json
dune exec libri -- import $EX -o /tmp/ex.snapshot
dune exec libri -- query /tmp/ex.snapshot keyword policy
dune exec libri -- query /tmp/ex.snapshot predicate start
dune exec libri -- run test/fixtures/queries.example.json /tmp/ex.snapshot -o /tmp/results.json
dune exec libri -- export /tmp/ex.snapshot -o /tmp/records.jsonl
dune exec libri -- add /tmp/ex.snapshot test/fixtures/b-v0.13/nominal_pep8.json
dune exec libri -- query /tmp/ex.snapshot predicate add --with negation
dune exec libri -- show /tmp/ex.snapshot nr-docker-patch-only-11
dune exec libri -- repl /tmp/ex.snapshot
```

In the REPL: `import PATH...`, `load PATH`, `save PATH`,
`query keyword WORDS`, `query predicate LEMMA`, `show ID`, `list`, `stats`,
`audit`, `help`, `quit`.

`libri digest BUNDLE.json` prints the same value as `stable_bundle_sha256`
in the extractor's `fixtures/replay.sha256.json`.

## Demo

`demo/demo.sh` runs the core on two extractor bundles and prints every command it
runs. `demo/transcript.txt` records a run on 165 sentences of real documentation
from 2026-12-03. It shows the two things the core is for.

**Persistence.** The extractor's output is imported once and saved. After that a new
process reads the store with no Python, no parser and no model. On the 60 Git, Docker
and Linux sentences, parsing and extraction took 8.8 s; importing the result took 0.10 s
and reopening the saved store 0.05 s (one run each, Linux arm64 VM, process start
included).

- `libri add SNAPSHOT BUNDLE...` grows a saved store. Adding a bundle it already has
  changes nothing, and a refused bundle leaves the file as it was.
- A store that was saved, reopened and grown gives byte-identical answers to one built
  in memory from the same bundles, and the two snapshot files are identical.
- A snapshot whose words no longer match its source text is refused.

**Query.** A keyword in any of its forms, or a predicate, returns the whole statement
with its conditions. `--with KIND` asks what a store of bare frames cannot answer:

```sh
libri query docs.snapshot predicate add --with negation        # where is "add" negated
libri query docs.snapshot keyword restart policy --with condition
libri query docs.snapshot keyword container --with unresolved  # something nobody decided
```

`KIND` is `negation`, `modal`, `default`, `condition`, any restriction kind the extractor
names, or `unresolved`. Except for `unresolved`, only restrictions whose meaning the
extractor decided count. The demo also shows the same result with `--frames-only`: "A
restart policy only takes effect after a container starts successfully" comes back as
two unconnected frames, "restart policy takes effect" and "container starts".

The 19 queries of `demo/queries.json` on the 165 records: median latency 0.008 ms,
slowest query 0.032 ms. The collection is small; "Rough scale check" below has larger
numbers.

The two bundles used in that transcript are not in the repository: 60 sentences
from Git, Docker and Linux documentation, and 105 from Kubernetes documentation,
PEP 8 and The Elements of Style. Provide both bundle paths explicitly:

```sh
DOCS_A="/path/to/first-bundle.json" \
DOCS_B="/path/to/second-bundle.json" \
./demo/demo.sh
```

Paths may be absolute or relative to the directory where the script is invoked;
quote paths containing spaces. `LIBRI` optionally selects another executable path;
the default is `core/_build/default/bin/main.exe`. The script checks these paths
before starting. Different bundles will produce different counts and query results.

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
  `core_read` (the predicate of a clause the core read inside words the
  extractor left unresolved; the extractor did not vouch for it),
  `attached words only` (an unresolved restriction), or `source text only`
  (nothing extracted covers the match). Results come in that order.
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
`--extractor-scope` is different: it also stops clauses read by the core
from counting as matches, so a predicate query can return fewer records.

`test/fixtures/queries.example.json` is an example, not the annotated
retrieval reference.

`libri export FILE` writes the same per-record content without a query:
every record of the collection, in order of import, one JSON object per
line. A scorer that pairs by record id reads this file.

In the full view each frame, participant and restriction, and the statement
itself, also carries `extractor_fields`: whatever the extractor wrote on
that object and the core stores without interpreting (the actions and
limitations of a purpose, the scopes of an "only" phrase, `pp_candidates`,
`assertion_policy`), verbatim. The ablated views leave these out, so scope
cannot come back in through a side field.

## Records the extractor failed on

A record with `"candidate": null` and an `error` is imported as source text.
It does not stop its neighbours from being imported, and it stays in every
count and in the export, with `extraction_status` `not_extracted` and
`failure` set.

- It has no frame, no restriction and no structure. Its saved parse stays in
  the record verbatim and is never read, so no predicate query can return
  it and the core reads no clause from it. A keyword finds its words with
  basis `source_only`.
- Its sentence is the record's own `target_span` when the extractor had
  confirmed one before it failed (`"stands_for": "sentence"`). Otherwise the
  record stands for its whole paragraph (`"whole_input"`). `input.target_span`
  is kept as written and never used.
- It must still be a sound record: readable text that matches its hash, an
  `error` with a type and a message, a `runtime_status` other than `ok`.
  Corrupt input is refused as before, and the bundle with it.

`Record.t` enforces this: a record with a failure cannot be built with a
frame or a parse, and no other record can have the status `not_extracted`.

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

**Clauses inside those words** (`lib/clause.mli`). Where the words are a
clause, the core reads its predicate, participants and modifiers from the
extractor's parse, and the clauses inside it in turn. Auxiliaries and
negation are kept as written, not interpreted. A predicate read this way can
be found by `query ... predicate`; the result's basis is then `core_read`,
ranked after everything the extractor framed.

**Back to the source words when the parse is wrong.** A clause is read only
if every word in it has a place. If the parse of the region does not hold
together, nothing is read from it: the words come back unchanged with a
reason code. The reasons are checks on the parse itself, not on meaning:

| Reason | What was seen |
| --- | --- |
| `code_as_grammar` | inline code given a grammatical job (a verb, a coordinated clause) |
| `marker_elsewhere` | the introducing word attached to something other than its clause |
| `passive_without_auxiliary` | a subject marked passive, no passive auxiliary |
| `loose_clause` | a clause hung on another with no relation (parataxis) |
| `unplaced_words` | a word with no place in the clause |
| `negation_inside_phrase` | a phrase negated on its own ("not for major upgrades") |
| `broken_phrase` | a participant or clause that is not one run of text |
| `several_heads`, `no_predicate` | not one phrase, or no verb to read |

A clause that cannot be read inside one that can is returned the same way,
without affecting the outer one. The same reading is tried on a sentence the
extractor produced no frame for.

```text
restart [f1]
|-- subject: "Docker"
|-- object: "container"
`-- if, unresolved: "if"
    `-- condition
        `-- exit [f2]
            |-- subject: "it" (reference unresolved)
            `-- unmodeled, unresolved => alternative: "or if the daemon restarts, but not if you stopped the container yourself"
                `-- core reads, or + condition(if): restart
                    |-- subject: "the daemon"
                    `-- but left as written (no place in the clause for "if" (mark)): "but not if you stopped the container yourself"
```

On the 32 development records (2026-11-12), from `libri audit`:

| | Extractor as emitted | With the core's additions |
| --- | ---: | ---: |
| Sentences with a scope tree | 3 | 14 |
| Scope operators placed | 4 | 18 |
| Sentences with alternative readings | 0 | 1 |
| Unresolved restrictions with a stated kind | 0 of 40 | 32 of 40 |
| Sentences counted as whole | 3 | 3 |

What became of the 40 restrictions the extractor left unresolved:

| | |
| --- | ---: |
| A clause, read by the core | 16 |
| A clause, returned as written with a reason | 5 |
| A phrase: kind named, nothing more to read | 15 |
| The extractor's own cue, nothing added | 4 |

Counting clauses inside clauses, 29 were read and 10 regions were returned
as written: 4 `code_as_grammar` and one each of the six other reasons that
occur. That includes all 3 sentences the extractor produced no frame for:
none of them could be read.

What this does and does not show. The core's scope tree equals the
extractor's on all 3 sentences where the extractor proposed one. Every
reading quotes the source exactly at the spans it gives and uses no word
twice; that is tested, including on randomly damaged parses. The other
numbers count what was produced, not what is right: nobody has judged the
added trees, kinds and clauses against the source, and the rules were
written looking at these same 32 sentences. The checks catch a parse that
contradicts itself. They cannot catch one that is wrong but consistent, for
example a clause attached to the wrong verb. A sentence still counts as
whole only when the extractor itself reports full coverage.

One comparison with someone else's output is possible: the same reader run
on the 34 clauses the extractor did frame (`libri audit`, last lines). It
reads 32 and would return 2 as written (a main clause with inline code read
as a coordinated verb, and one with a loosely hung clause; the extractor
framed both and marked the rest unresolved). Of the 32, the predicate is
the same in 30; the other two are "take effect" (one predicate for the
extractor, verb plus object here) and "shut" / "shut down". All 44 of the
extractor's participants are found under the same role: 27 with the same
words, 17 inside a longer phrase here, almost always just the article. One
of the 17 is a real difference: the extractor lifts "to the index" out of
"contents of new or changed files to the index" as a destination, while the
reader follows the parser and leaves it in the object. Both sides read the
same parse, so this shows the two implementations agree, not that either is
right.

The checks are strict on purpose, and that has a cost: "until the Docker
daemon restarts" is returned as written because the parser hung "until" on
"daemon", although the clause itself would have read correctly.

In `libri run` output the additions are under `statement.composed`
(including `core_sentence`), each restriction's `core_reading` and
`core_clause`, and matches with `"in": "core_clause_predicate"`. The file's
`scope_source` says which mode it was written in. With `--extractor-scope`
none of this is produced or counted.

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
| `lib/clause.ml` | Clauses read inside unresolved words; the checks that send words back as written |
| `lib/text.ml` | Code point spans over UTF-8 text |
| `lib/json.ml`, `lib/sha256.ml`, `lib/decode.ml`, `lib/diagnostic.ml` | Support |
| `bin/main.ml` | `libri` command |
| `test/test_core.ml` | Unit, negative and random-damage tests |
| `test/cli.t` | Expected command output |
| `bench/scale.ml` | Rough scaling check, run by hand |

## Fixtures

`test/fixtures/b-v0.11/examples.candidates.plain.json` is a byte-for-byte
copy of `nlp/examples/candidates.plain.json` at commit `aa9cccd`.
It holds four real extractor
records. Do not edit it.

`test/fixtures/b-v0.13/` holds byte-for-byte copies at
commit `ca86b28`: `nlp/examples/nominal_pep8.json` (a state with a noun
phrase as its predicate, under a modal) and the six bundles of
`nlp/examples/failures/`. Some of those failures are injected on purpose by
the extractor's fixture runner; they test the interface and are not
observed parser errors. Do not edit them.

`test/fixtures/constructed.valid.json` is written by hand in the same shape,
for cases the real data does not contain (non-ASCII text, the two modal
scope orders, an unrecorded order, a condition around a modal). It is not
extractor output.

`test/fixtures/constructed.parsed.json` is also written by hand: short
sentences, each with a hand-written parse, one per behaviour of
`lib/clause.ml` (a clause read, each reason for returning words as written).
It is not the output of the extractor or of any parser.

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
