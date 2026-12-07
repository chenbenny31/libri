# Libri Part B: Python extraction

Rule version **`libri-b-local-0.13`** uses schema **`libri-b-candidate-0.11-local`**. The default input mode remains **`plain`**. Run the following commands from this `nlp/` directory. Each output filename must be new.

## Offline verification

Python 3.11 or later is sufficient for saved-parse replay and the portable tests; neither command downloads models or calls an API.

```sh
python3 check_replay.py
python3 -m unittest libri.b_pipeline.test_participle
```

The replay checks 77 records: the original 32 targets in each of two input modes, one PEP 8 example, and all 12 Python/Rust targets. These are **45 distinct real targets**, not 77 independent examples. It also checks six diagnostic failure cases, source retention, stable output metadata, and the saved examples. The test module contains 13 tests using saved and explicitly synthetic parses.

The original v0.11 replay digests remain in `fixtures/replay.v0.11.sha256.json`. The current runtime and expected outputs are identified by `fixtures/replay.sha256.json`. The 32-target historical meaning comparison remains separate in [development/README.md](development/README.md).

## Nominal examples

```sh
python3 -m libri.b_pipeline.run \
  --input fixtures/nominal_pep8/inputs.json \
  --observed fixtures/nominal_pep8/observed.plain.json \
  --output runs/nominal_pep8.json

python3 -m libri.b_pipeline.run \
  --input fixtures/nominal_real/inputs.json \
  --observed fixtures/nominal_real/observed.plain.json \
  --output runs/nominal_real.json
```

| Record | Expected result |
| --- | --- |
| `nom-pep8-comments` | A state with subject `Comments`, predicate `complete sentences`, and the `should` qualification. |
| `py-pip` | A state with subject `pip` and complete predicate `the preferred installer program`. `preferred` remains a modifier rather than becoming a separate event. |
| `rust-inhabited` | A known limitation: the technical classification is mislabelled as a passive event; conditional direction, reference and instantiability remain unresolved. The record is `partial`, not a correct complete interpretation. |

The full twelve-target `nominal_real` batch contains 1 `pattern_covered`, 9 `unsupported`, and 2 `partial` records. It is a targeted development diagnostic, not an independent accuracy estimate. The table highlights the successful pip target and the known-error inhabited target; all twelve remain in the replay denominator.

Full current outputs are in [examples/nominal_pep8.json](examples/nominal_pep8.json) and [examples/nominal_real.json](examples/nominal_real.json). The [four original importer examples](examples/candidates.plain.json) keep their original record IDs and now carry current rule metadata.

Nominal support is deliberately bounded: a main-clause noun predicate, one explicit subject and a simple form of `be`; complete simple noun phrases retain ordinary articles, adjective modifiers, noun compounds, and leaf participial modifiers. A participle must be labelled `VERB/amod` with `VerbForm=Part` and a `VBN` or `VBG` tag, occur before the modified noun, and have no dependents. It does not introduce a separate action. Existing negation and modal handling still applies. Complex noun-attached prepositions, relative clauses, coordination, quantity/focus expressions and code-valued predicates remain outside this nominal rule. Source text remains available when a structure is withheld.

## Plain and atomic code modes

The same 32 development inputs can be replayed under either saved representation:

```sh
python3 -m libri.b_pipeline.run \
  --input fixtures/new12/inputs.json \
  --observed fixtures/new12/observed.plain.json --code-mode plain \
  --output runs/new12.plain.json

python3 -m libri.b_pipeline.run \
  --input fixtures/new12/inputs.json \
  --observed fixtures/new12/observed.atomic.json --code-mode atomic_code \
  --output runs/new12.atomic.json
```

Use the corresponding paths under `fixtures/old20/` for the original twenty targets. `atomic_code` requires verified `source_code` metadata, including an explicitly empty inventory when no inline code is present. It groups source-marked code spans as parser units; it does not establish command semantics or guarantee better parsing. The saved parser mode and requested mode must match. Do not mix duplicate record IDs across the two modes or select a different mode per sentence to improve a reported score.

## Failure examples

All six current bundles are under [examples/failures/](examples/failures/). Their inputs, saved observations, derivations and expected runtime statuses are listed in [fixtures/failures/cases.json](fixtures/failures/cases.json).

| Case | Origin and expected handling |
| --- | --- |
| `parse_error` | A previously observed atomic planning failure on synthetic text. Preserve the source; `candidate` is null. |
| `alignment_error` | The saved normal parse from that same synthetic example. Its requested target spans two parsed sentences and is rejected. |
| `extraction_error` | An explicitly injected extraction exception on otherwise valid input. This is an interface test, not an observed model error. |
| `mixed_batch` | Two healthy records surrounding one injected failure; all three remain in order and the healthy outputs stay unchanged. |
| `missing_target_parse_error` | A constructed input with no target and a parser failure. Preserve the whole paragraph without inventing a sentence range. |
| `invalid_target` | A constructed out-of-bounds target. Preserve the supplied input and error; do not use that range for highlighting. |

To regenerate an example, including its declared injection when needed:

```sh
python3 replay_failure.py mixed_batch --output runs/mixed_batch.json
```

Use `replay_failure.py` for injected cases: ordinary extractor replay intentionally does not inject an exception. Errors retain `input`, `runtime_status`, `error`, raw `syntax` when available, and `candidate: null`. Later-stage fields such as top-level `target_span` may be absent. A consumer should preserve these as source-only records; one failure must not delete healthy neighbors or disappear from evaluation denominators. These fixtures do not establish that an external importer already accepts them.

## Output contract and limits

Pair results by `records[].id`. The paragraph is `input.text`; spans use zero-based, end-exclusive **Unicode code points**, not UTF-8 bytes. The primary prediction is `candidate`, containing frames, qualifiers, structure, reasons and source evidence. Diagnostic alternatives live under `variants`.

`runtime_status` describes processing; `candidate.status` describes rule coverage. `pattern_covered` is not proof of semantic correctness. Unresolved qualifications must accompany a displayed result, and `is_independent_assertion=false` must not be interpreted as asserting either occurrence or non-occurrence. A saved source sentence and a structurally valid graph can still contain incorrect semantic classifications, as the inhabited example demonstrates. Independent agreement, LLM comparison and user-task evaluation are not supplied by these replay checks.

## Parse new text

Live parsing additionally needs Stanza and its matching English model files. The recorded environment used Python 3.12.14, Stanza 1.15.0, PyTorch 2.14.1 and NumPy 2.5.4 on CPU. Obtain the models once in a compatible environment; the optional setup below downloads them.

```sh
python -m pip install stanza==1.15.0 torch==2.14.1 numpy==2.5.4
python -c "import stanza; from libri.experiments.stanza_probe.probe import PROCESSORS; stanza.download('en', model_dir='models/stanza', package=None, processors=PROCESSORS)"
python -m libri.b_pipeline.run \
  --input fixtures/new12/inputs.json --models models/stanza \
  --save-observed runs/live.new12.parse.json --output runs/live.new12.candidates.json
```

Supply a JSON array with unique string IDs and text. A multi-sentence paragraph needs `target_span` aligned to one complete parser sentence. Real-document fixtures show source and preparation metadata. A minimal single-sentence input is:

```json
[{"id":"smoke-001","text":"The service writes logs by default."}]
```

## Sources and attribution

Git and Docker snapshots under `libri/sources/` retain their original licenses: [Git at a0189536](https://github.com/git/git/tree/a018953688f1b10bddf91bff8747068f5f4746a4/Documentation) and [Docker docs at dc98e192](https://github.com/docker/docs/tree/dc98e192e7879ab36c55905844feda9685487324/content/manuals/engine).

The pip example comes from [Python's installation guide at 2dc476bc](https://github.com/python/cpython/blob/2dc476bcb9142cd25d7e1d52392b73a3dcdf1756/Doc/installing/index.rst); the source snapshot and CPython LICENSE are included. The inhabited example comes from the [Rust glossary at c4b085f5](https://github.com/rust-lang/reference/blob/c4b085f522ff985974ce663697f9b2049bb93891/src/glossary.md), with its MIT and Apache licenses. For the Python/Rust fixtures, `source.file` explicitly names a format-only Markdown derivative and `source.origin` identifies the downloaded original. The complete paragraph and Unicode character maps are retained and checked. This finite fixture preparation is not a general RST converter.

The PEP 8 example preserves one exact sentence from the [Comments section](https://peps.python.org/pep-0008/#comments), verified on 2026-12-01; it is an attributed excerpt, not a full page or Git revision snapshot. Selected parses retain original model/run identities and hash-based derivations; subset export does not claim a fresh parser run.

Development judgments remain distinct from independent human annotations; see [their provenance and limitations](development/README.md).
