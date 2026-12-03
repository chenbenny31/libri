Import the four real example records from the v0.11 extractor and save them.

  $ EX=fixtures/b-v0.11/examples.candidates.plain.json
  $ libri import $EX -o ex.snapshot
  bundle 755fbfcbcbda schema=libri-b-candidate-0.11-local rule=libri-b-local-0.11
    records: 4 (added 4, already present 0)
    status: partial=1 pattern_covered=2 unsupported=1
    frames: 4  qualifiers: 8 (unresolved 3)  with structure: 2
    warnings: 0
  saved ex.snapshot: 4 records from 1 bundle(s)

The record whose restriction the extractor could not interpret. The clause
limiting support to patch releases must stay attached to f1, marked
unresolved, with its exact source range.

  $ libri show $EX nr-docker-patch-only-11
  record: nr-docker-patch-only-11
  status: partial
  runtime: ok
  bundle: 755fbfcbcbda
  reasons: nondeclarative_or_complex_punctuation; unmodeled_predicate_attachment:iobj:you; unmodeled_predicate_attachment:xcomp:keep; unmodeled_predicate_attachment:conj:support
  source: https://docs.docker.com/engine/daemon/live-restore/ @ dc98e192e787 section "Live restore during upgrades"
  sentence [0,183): "Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades."
  
  allow [f1]
  |-- subject: "Live restore"
  |-- unmodeled, unresolved => participant(iobj): "you"
  |-- unmodeled, unresolved => complement: "to keep containers running across Docker daemon updates"
  |   `-- core reads, complement(to): keep
  |       |-- object: "containers"
  |       `-- complement: run
  |           `-- across: "across Docker daemon updates"
  `-- unmodeled, unresolved => contrast: ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"
      `-- core reads, but: support (passive)
          |-- auxiliary, as written: "is"
          |-- exclusive (what it singles out is not decided): "only"
          `-- time(when) left as written ("not for major (YY.MM) daemon upgrades" is negated on its own; what that negation covers is not decided here): "when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"
  coverage: partial (3 restrictions not composed; the extractor reports material it did not model); scope composed by the core
  
  details:
    structure: (none proposed)
    frame f1 [event] allow "allows" [13,19) subject=explicit  (kept, not interpreted: clause_form, head_word_id, voice)
      position: no structure proposed for this sentence; not an independent statement
      subject: "Live restore" [0,12) nominal/source_mention_only
    restriction q1 [unmodeled] -> f1 (unresolved; words only)
      cue: "you" [20,23)
    restriction q2 [unmodeled] -> f1 (unresolved; words only)
      cue: "to keep containers running across Docker daemon updates" [24,79)
    restriction q3 [unmodeled] -> f1 (unresolved; words only)
      cue: ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades" [79,182)

The view from the saved snapshot is the same as the view from the bundle.

  $ libri show $EX nr-docker-patch-only-11 > before.txt
  $ libri show ex.snapshot nr-docker-patch-only-11 > after.txt
  $ diff before.txt after.txt

A necessary condition: the policy taking effect requires a successful start.
The direction is kept as the extractor stated it.

  $ libri show ex.snapshot docker-restart-prerequisite-001
  record: docker-restart-prerequisite-001
  status: pattern_covered
  runtime: ok
  bundle: 755fbfcbcbda
  reasons: (none)
  source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
  sentence [0,73): "A restart policy only takes effect after a container starts successfully."
  
  conditional only_after: "only after"   (the condition is required; it is not stated to be enough)
  |-- condition
  |   `-- start [f2]
  |       |-- subject: "container"
  |       `-- manner: "successfully"
  `-- consequent
      `-- take effect [f1]
          `-- subject: "restart policy"
  coverage: whole sentence; scope composed by the core
  
  details:
    structure:
      conditional relation=only_after direction=main_requires_condition; neither side is stated to occur  (kept, not interpreted: condition)
        condition:
          frame f2
        consequent:
          frame f1
    frame f1 [event] take effect "takes effect" [22,34) subject=explicit  (kept, not interpreted: clause_form, head_word_id, voice)
      position: consequent of only_after (main_requires_condition) > f1; not an independent statement
      subject: "restart policy" [2,16) nominal/source_mention_only
    frame f2 [event] start "starts" [53,59) subject=explicit  (kept, not interpreted: clause_form, head_word_id, voice)
      position: condition of only_after (main_requires_condition) > f2; condition for restriction q2; not an independent statement
      subject: "container" [43,52) nominal/source_mention_only
    restriction q1 [manner] -> f2 (supported; modifier)
      cue: "successfully" [60,72)
    restriction q2 [only_after] -> f1 (supported; condition cue only_after) condition=f2
      cue: "only after" [17,21)+[35,40)
      kept, not interpreted: condition_evidence, condition_status, condition_structure, unresolved_reasons

Nesting order is kept: default over modal over negation.

  $ libri show ex.snapshot git-add-default-001
  record: git-add-default-001
  status: pattern_covered
  runtime: ok
  bundle: 755fbfcbcbda
  reasons: (none)
  source: https://git-scm.com/docs/git-add @ a018953688f1 section "DESCRIPTION"
  sentence [0,58): "The git add command will not add ignored files by default."
  
  default: "by default"
  `-- modal(prediction): "will"
      `-- negation: "not"
          `-- add [f1]
              |-- subject: "git add command"
              `-- object: "ignored files"
  coverage: whole sentence; scope composed by the core
  
  details:
    structure:
      default
        modal force=prediction
          negation
            frame f1
    frame f1 [event] add "add" [29,32) subject=explicit  (kept, not interpreted: clause_form, head_word_id, voice)
      position: default > modal(prediction) > negation > f1; not an independent statement
      subject: "git add command" [4,19) nominal/source_mention_only
      object: "ignored files" [33,46) nominal/source_mention_only
    restriction q1 [modal] -> f1 (supported; modal cue force=prediction modal over negation)
      cue: "will" [20,24)
      kept, not interpreted: modal_flavor
    restriction q2 [negation] -> f1 (supported; negation cue)
      cue: "not" [25,28)
    restriction q3 [default] -> f1 (supported; default cue)
      cue: "by default" [47,57)
      kept, not interpreted: scope_candidate, scope_candidate_excluded_qualifier_ids, scope_candidate_is_complete_claim, scope_candidate_scope

A record the extractor could not handle is still a record.

  $ libri show ex.snapshot docker-policy-only-containers-003
  record: docker-policy-only-containers-003
  status: unsupported
  runtime: ok
  bundle: 755fbfcbcbda
  reasons: missing_explicit_subject; subjectless_parataxis_not_supported
  source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
  sentence [0,42): "Restart policies only apply to containers."
  
  (nothing was extracted from this sentence)
  core: left as written (the parser hung "policies only apply to containers" on this clause without a relation)
  coverage: partial (nothing was extracted from this sentence; the extractor reports material it did not model); scope composed by the core
  
  details:
    structure: (none proposed)
    frames: (none)
    restrictions: (none)

  $ libri list ex.snapshot
  docker-restart-prerequisite-001	pattern_covered
  git-add-default-001	pattern_covered
  nr-docker-patch-only-11	partial
  docker-policy-only-containers-003	unsupported

Importing the same bundle twice adds nothing, and saving again writes the
same bytes.

  $ libri import $EX $EX -o again.snapshot
  bundle 755fbfcbcbda schema=libri-b-candidate-0.11-local rule=libri-b-local-0.11
    records: 4 (added 4, already present 0)
    status: partial=1 pattern_covered=2 unsupported=1
    frames: 4  qualifiers: 8 (unresolved 3)  with structure: 2
    warnings: 0
  bundle 755fbfcbcbda schema=libri-b-candidate-0.11-local rule=libri-b-local-0.11
    records: 4 (added 0, already present 4)
    status: partial=1 pattern_covered=2 unsupported=1
    frames: 4  qualifiers: 8 (unresolved 3)  with structure: 2
    warnings: 0
  saved again.snapshot: 4 records from 1 bundle(s)
  $ cmp ex.snapshot again.snapshot

A keyword query answers with one tree per statement: the extractor's scope
operators outside, the frame inside, every restriction under what it
restricts. The keyword matches other forms of the word through the parser's
lemma, and each result says what it rests on.

  $ libri query ex.snapshot keyword policy
  query: keyword "policy"
  2 of 4 records matched
  
  [1] docker-restart-prerequisite-001  status=pattern_covered  basis=structured
    match: "policy" [10,16): subject of f1
    source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
    sentence: "A restart policy only takes effect after a container starts successfully."
    conditional only_after: "only after"   (the condition is required; it is not stated to be enough)
    |-- condition
    |   `-- start [f2]
    |       |-- subject: "container"
    |       `-- manner: "successfully"
    `-- consequent
        `-- take effect [f1]
            `-- subject: "restart policy"   <== match
    coverage: whole sentence; scope composed by the core
  
  [2] docker-policy-only-containers-003  status=unsupported  basis=source text only
    match: "policies" [8,16): in the sentence, outside everything extracted
    source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
    sentence: "Restart policies only apply to containers."
    (nothing was extracted from this sentence)
    core: left as written (the parser hung "policies only apply to containers" on this clause without a relation)
    coverage: partial (nothing was extracted from this sentence; the extractor reports material it did not model); scope composed by the core

A match on a frame that is only a condition comes back inside its
conditional.

  $ libri query ex.snapshot predicate start
  query: predicate "start"
  1 of 4 records matched
  
  [1] docker-restart-prerequisite-001  status=pattern_covered  basis=structured
    match: "starts" [53,59): predicate of f2
    source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
    sentence: "A restart policy only takes effect after a container starts successfully."
    conditional only_after: "only after"   (the condition is required; it is not stated to be enough)
    |-- condition
    |   `-- start [f2]   <== match
    |       |-- subject: "container"
    |       `-- manner: "successfully"
    `-- consequent
        `-- take effect [f1]
            `-- subject: "restart policy"
    coverage: whole sentence; scope composed by the core

Nesting order is the meaning: default over modal over negation.

  $ libri query ex.snapshot predicate add
  query: predicate "add"
  1 of 4 records matched
  
  [1] git-add-default-001  status=pattern_covered  basis=structured
    match: "add" [29,32): predicate of f1
    source: https://git-scm.com/docs/git-add @ a018953688f1 section "DESCRIPTION"
    sentence: "The git add command will not add ignored files by default."
    default: "by default"
    `-- modal(prediction): "will"
        `-- negation: "not"
            `-- add [f1]   <== match
                |-- subject: "git add command"
                `-- object: "ignored files"
    coverage: whole sentence; scope composed by the core

Words that survive only in an unresolved restriction are found and labelled.
No operator is invented when the extractor proposed no structure.

  $ libri query ex.snapshot keyword patch releases
  query: keyword "patch releases"
  1 of 4 records matched
  
  [1] nr-docker-patch-only-11  status=partial  basis=attached words only
    match: "patch releases" [119,133): words of restriction q3 (unresolved)
    source: https://docs.docker.com/engine/daemon/live-restore/ @ dc98e192e787 section "Live restore during upgrades"
    sentence: "Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades."
    allow [f1]
    |-- subject: "Live restore"
    |-- unmodeled, unresolved => participant(iobj): "you"
    |-- unmodeled, unresolved => complement: "to keep containers running across Docker daemon updates"
    |   `-- core reads, complement(to): keep
    |       |-- object: "containers"
    |       `-- complement: run
    |           `-- across: "across Docker daemon updates"
    `-- unmodeled, unresolved => contrast: ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"   <== match
        `-- core reads, but: support (passive)
            |-- auxiliary, as written: "is"
            |-- exclusive (what it singles out is not decided): "only"
            `-- time(when) left as written ("not for major (YY.MM) daemon upgrades" is negated on its own; what that negation covers is not decided here): "when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"
    coverage: partial (3 restrictions not composed; the extractor reports material it did not model); scope composed by the core

Nothing found is reported as nothing found here, not as absent from the
sources.

  $ libri query ex.snapshot keyword kubernetes
  query: keyword "kubernetes"
  0 of 4 records matched. This does not show that the sources lack it.

The same query with scope removed returns the same record. What changes is
what is shown: the condition now reads as a statement of its own.

  $ libri query ex.snapshot predicate start --scope-removed
  query: predicate "start"
  1 of 4 records matched
  
  [1] docker-restart-prerequisite-001  status=pattern_covered  basis=structured
    match: "starts" [53,59): predicate of f2
    source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
    sentence: "A restart policy only takes effect after a container starts successfully."
    (view: scope removed; left out: the proposed structure and default, if, modal, negation, only_after, purpose, unresolved_condition)
    take effect [f1]
    `-- subject: "restart policy"
    (not connected to the above)
    start [f2]   <== match
    |-- subject: "container"
    `-- manner: "successfully"

Answers carry the core's own work on top of the extractor's: scope composed
from the cues the extractor decided, and a reading of each restriction it
left as words. `--extractor-scope` shows only what the extractor emitted.

  $ libri show ex.snapshot nr-docker-patch-only-11 --extractor-scope | sed -n '/^sentence/,/^details/p'
  sentence [0,183): "Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades."
  
  (no scope structure proposed; each restriction is under what it restricts)
  allow [f1]
  |-- subject: "Live restore"
  |-- unmodeled, unresolved: "you"
  |-- unmodeled, unresolved: "to keep containers running across Docker daemon updates"
  `-- unmodeled, unresolved: ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"
  note: 3 restrictions are unresolved: the words are attached, their meaning is not decided
  
  details:
  $ libri show ex.snapshot nr-docker-patch-only-11 | sed -n '/^sentence/,/^details/p'
  sentence [0,183): "Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades."
  
  allow [f1]
  |-- subject: "Live restore"
  |-- unmodeled, unresolved => participant(iobj): "you"
  |-- unmodeled, unresolved => complement: "to keep containers running across Docker daemon updates"
  |   `-- core reads, complement(to): keep
  |       |-- object: "containers"
  |       `-- complement: run
  |           `-- across: "across Docker daemon updates"
  `-- unmodeled, unresolved => contrast: ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"
      `-- core reads, but: support (passive)
          |-- auxiliary, as written: "is"
          |-- exclusive (what it singles out is not decided): "only"
          `-- time(when) left as written ("not for major (YY.MM) daemon upgrades" is negated on its own; what that negation covers is not decided here): "when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades"
  coverage: partial (3 restrictions not composed; the extractor reports material it did not model); scope composed by the core
  
  details:

A fixed query set, written as JSON for an evaluator that knows nothing about
the core's internals.

  $ libri run fixtures/queries.example.json ex.snapshot --no-timing -o full.json
  wrote full.json: 5 queries over 4 records
  $ libri run fixtures/queries.example.json ex.snapshot --no-timing --scope-removed -o noscope.json
  wrote noscope.json: 5 queries over 4 records
  $ grep -c '"record"' full.json noscope.json
  full.json:6
  noscope.json:6
  $ grep -E '"record"|"basis"' full.json > a.txt; grep -E '"record"|"basis"' noscope.json > b.txt; cmp a.txt b.txt
  $ sed -n '1,/"results"/p' full.json
  {
    "format": "libri-query-results",
    "version": 2,
    "view": "full",
    "scope_source": "core",
    "removed_restriction_kinds": null,
    "offsets": {
      "unit": "unicode_code_point",
      "interval": "half_open",
      "relative_to": "the record's paragraph, the extractor's input.text"
    },
    "collection": {
      "records": 4,
      "by_extraction_status": {
        "partial": 1,
        "pattern_covered": 2,
        "unsupported": 1
      },
      "bundles": [
        {
          "stable_digest": "755fbfcbcbdaa06e5e01e5d1899dc728a85cf70e0d673010030be7cab1deb07d",
          "schema_version": "libri-b-candidate-0.11-local",
          "rule_version": "libri-b-local-0.11"
        }
      ]
    },
    "queries": [
      {
        "id": "kw-policy",
        "kind": "keyword",
        "text": "policy",
        "with": null,
        "forms": [ [ "policy" ] ],
        "problem": null,
        "searched": 4,
        "matched": 2,
        "by_basis": { "source_only": 1, "structured": 1 },
        "neighbouring_sentence_only": [],
        "results": [

One result in full.

  $ libri run fixtures/queries.example.json ex.snapshot --no-timing | sed -n '/"id": "kw-patch-releases"/,/"id": "kw-not"/p'
        "id": "kw-patch-releases",
        "kind": "keyword",
        "text": "patch releases",
        "with": null,
        "forms": [ [ "patch" ], [ "releases", "release" ] ],
        "problem": null,
        "searched": 4,
        "matched": 1,
        "by_basis": { "attached_words": 1 },
        "neighbouring_sentence_only": [],
        "results": [
          {
            "record": "nr-docker-patch-only-11",
            "basis": "attached_words",
            "runtime_status": "ok",
            "extraction_status": "partial",
            "failure": null,
            "extractor_reports_complete": false,
            "unresolved_restrictions": 3,
            "source": {
              "file": "sources/new-real-v09-2026-11-07/live-restore.md",
              "file_sha256": "b6a26c1908d88ee141ed92f503e470b1bbc0f2dc57b98824eeefd457c363a76c",
              "raw_lines_inclusive": [ 53, 55 ],
              "raw_paragraph_sha256": "f12618451d405ec378aca37448a4103eecf698e24f2787c83a978704d582f1f1",
              "raw_paragraph_span": [ 1965, 2152 ],
              "raw_url": "https://raw.githubusercontent.com/docker/docs/dc98e192e7879ab36c55905844feda9685487324/content/manuals/engine/daemon/live-restore.md",
              "revision": "dc98e192e7879ab36c55905844feda9685487324",
              "section": "Live restore during upgrades",
              "url": "https://docs.docker.com/engine/daemon/live-restore/"
            },
            "sentence": {
              "text": "Live restore allows you to keep containers running across Docker daemon updates, but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades.",
              "span": [ 0, 183 ]
            },
            "paragraph_sha256": "c6e86680948eec689984b5301913cb36b73702860dec3814578af74e0b4f66dd",
            "matches": [
              {
                "text": "patch releases",
                "spans": [ [ 119, 133 ] ],
                "in": "restriction",
                "restriction": "q3",
                "interpretation": "unresolved"
              }
            ],
            "statement": {
              "frames": [
                {
                  "id": "f1",
                  "kind": "event",
                  "predicate": {
                    "lemma": "allow",
                    "text": "allows",
                    "spans": [ [ 13, 19 ] ]
                  },
                  "participants": [
                    {
                      "role": "subject",
                      "text": "Live restore",
                      "spans": [ [ 0, 12 ] ],
                      "mention_type": "nominal",
                      "reference_status": "source_mention_only",
                      "extractor_fields": {
                        "head_word_id": 2,
                        "syntactic_relation": "nsubj"
                      }
                    }
                  ],
                  "subject_status": "explicit",
                  "independent_statement": false,
                  "extractor_fields": {
                    "clause_form": "unspecified",
                    "head_word_id": 3,
                    "voice": "active"
                  }
                }
              ],
              "restrictions": [
                {
                  "id": "q1",
                  "kind": "unmodeled",
                  "text": "you",
                  "spans": [ [ 20, 23 ] ],
                  "applies_to": { "frame": "f1" },
                  "condition_frame": null,
                  "interpretation": "unresolved",
                  "core_reading": {
                    "kind": "participant",
                    "relation": "iobj",
                    "marker": "you",
                    "rule": "single-participant"
                  }
                },
                {
                  "id": "q2",
                  "kind": "unmodeled",
                  "text": "to keep containers running across Docker daemon updates",
                  "spans": [ [ 24, 79 ] ],
                  "applies_to": { "frame": "f1" },
                  "condition_frame": null,
                  "interpretation": "unresolved",
                  "core_reading": {
                    "kind": "complement",
                    "relation": null,
                    "marker": "to",
                    "rule": "to-verb-xcomp"
                  },
                  "core_clause": {
                    "joiner": null,
                    "relation": {
                      "kind": "complement",
                      "relation": null,
                      "marker": "to",
                      "rule": "to-verb-xcomp"
                    },
                    "text": "to keep containers running across Docker daemon updates",
                    "spans": [ [ 24, 79 ] ],
                    "outside_attached_words": false,
                    "read": {
                      "predicate": { "lemma": "keep", "spans": [ [ 27, 31 ] ] },
                      "passive": false,
                      "auxiliaries_as_written": [],
                      "negated_by": null,
                      "participants": [
                        {
                          "label": "object",
                          "text": "containers",
                          "spans": [ [ 32, 42 ] ]
                        }
                      ],
                      "modifiers": [],
                      "clauses": [
                        {
                          "joiner": null,
                          "relation": {
                            "kind": "complement",
                            "relation": null,
                            "marker": "",
                            "rule": "top-complement"
                          },
                          "text": "running across Docker daemon updates",
                          "spans": [ [ 43, 79 ] ],
                          "outside_attached_words": false,
                          "read": {
                            "predicate": {
                              "lemma": "run",
                              "spans": [ [ 43, 50 ] ]
                            },
                            "passive": false,
                            "auxiliaries_as_written": [],
                            "negated_by": null,
                            "participants": [],
                            "modifiers": [
                              {
                                "label": "across",
                                "text": "across Docker daemon updates",
                                "spans": [ [ 51, 79 ] ]
                              }
                            ],
                            "clauses": []
                          },
                          "left_as_written": null
                        }
                      ]
                    },
                    "left_as_written": null
                  }
                },
                {
                  "id": "q3",
                  "kind": "unmodeled",
                  "text": ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades",
                  "spans": [ [ 79, 182 ] ],
                  "applies_to": { "frame": "f1" },
                  "condition_frame": null,
                  "interpretation": "unresolved",
                  "core_reading": {
                    "kind": "contrast",
                    "relation": null,
                    "marker": "but",
                    "rule": "lead-but"
                  },
                  "core_clause": {
                    "joiner": "but",
                    "relation": null,
                    "text": ", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades",
                    "spans": [ [ 79, 182 ] ],
                    "outside_attached_words": false,
                    "read": {
                      "predicate": {
                        "lemma": "support",
                        "spans": [ [ 93, 102 ] ]
                      },
                      "passive": true,
                      "auxiliaries_as_written": [ "is" ],
                      "negated_by": null,
                      "participants": [],
                      "modifiers": [
                        {
                          "label": "exclusive",
                          "text": "only",
                          "spans": [ [ 88, 92 ] ]
                        }
                      ],
                      "clauses": [
                        {
                          "joiner": null,
                          "relation": {
                            "kind": "time",
                            "relation": "when",
                            "marker": "when",
                            "rule": "lead-when"
                          },
                          "text": "when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades",
                          "spans": [ [ 103, 182 ] ],
                          "outside_attached_words": false,
                          "read": null,
                          "left_as_written": {
                            "reason": "negation_inside_phrase",
                            "detail": "\"not for major (YY.MM) daemon upgrades\" is negated on its own; what that negation covers is not decided here"
                          }
                        }
                      ]
                    },
                    "left_as_written": null
                  }
                }
              ],
              "structure": null,
              "extractor_fields": {
                "assertion_policy": "source_required",
                "pp_candidates": []
              },
              "composed": {
                "claims": [ { "readings": [ { "frame": "f1" } ] } ],
                "whole_sentence": false,
                "core_sentence": null,
                "not_composed": [ "q1", "q2", "q3" ]
              }
            },
            "rendered": "allow [f1]\n|-- subject: \"Live restore\"\n|-- unmodeled, unresolved => participant(iobj): \"you\"\n|-- unmodeled, unresolved => complement: \"to keep containers running across Docker daemon updates\"\n|   `-- core reads, complement(to): keep\n|       |-- object: \"containers\"\n|       `-- complement: run\n|           `-- across: \"across Docker daemon updates\"\n`-- unmodeled, unresolved => contrast: \", but is only supported when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades\"   <== match\n    `-- core reads, but: support (passive)\n        |-- auxiliary, as written: \"is\"\n        |-- exclusive (what it singles out is not decided): \"only\"\n        `-- time(when) left as written (\"not for major (YY.MM) daemon upgrades\" is negated on its own; what that negation covers is not decided here): \"when installing patch releases (YY.MM.x), not for major (YY.MM) daemon upgrades\"\ncoverage: partial (3 restrictions not composed; the extractor reports material it did not model); scope composed by the core\n"
          }
        ]
      },
      {
        "id": "kw-not",

One process, many commands: load once, add a second bundle, query across
both, save.

  $ libri repl <<'END'
  > load ex.snapshot
  > import fixtures/constructed.valid.json
  > query predicate release
  > save both.snapshot
  > load fixtures/b-v0.11/examples.candidates.plain.json
  > stats
  > END
  loaded ex.snapshot
  records: 4  bundles: 1
    status: partial=1 pattern_covered=2 unsupported=1
    frames: 4  qualifiers: 8 (unresolved 3)  with structure: 2
  bundle 7a8c24acd3f0 schema=libri-b-candidate-0.11-local rule=hand-authored/1
    records: 5 (added 5, already present 0)
    status: ambiguous=1 partial=1 pattern_covered=3
    frames: 6  qualifiers: 8 (unresolved 0)  with structure: 3
    warnings: 0
  query: predicate "release"
  3 of 9 records matched
  
  [1] c-must-not  status=pattern_covered  basis=structured
    match: "release" [20,27): predicate of f1
    source: (not recorded)
    sentence: "The worker must not release memory."
    modal(necessity): "must"
    `-- negation: "not"
        `-- release [f1]   <== match
            |-- subject: "The worker"
            `-- object: "memory"
    coverage: whole sentence; scope composed by the core
  
  [2] c-not-required  status=pattern_covered  basis=structured
    match: "release" [30,37): predicate of f1
    source: (not recorded)
    sentence: "The worker is not required to release memory."
    negation: "not"
    `-- modal(necessity): "required"
        `-- release [f1]   <== match
            |-- subject: "The worker"
            `-- object: "memory"
    coverage: whole sentence; scope composed by the core
  
  [3] c-if-can  status=partial  basis=structured
    match: "release" [39,46): predicate of f1
    source: (not recorded)
    sentence: "If the worker stops, the scheduler can release memory."
    conditional if: "If"   (stated for the case where the condition holds)
    |-- condition
    |   `-- stop [f2]
    |       `-- subject: "the worker"
    `-- consequent
        `-- modal(possibility): "can"
            `-- release [f1]   <== match
                |-- subject: "the scheduler"
                `-- object: "memory"
    coverage: partial (the extractor reports material it did not model); scope composed by the core
  saved both.snapshot: 9 records from 2 bundle(s)
  error[snapshot.unknown_format] format: not a libri-core-snapshot file
  state unchanged
  records: 9  bundles: 2
    status: ambiguous=1 partial=2 pattern_covered=5 unsupported=1
    frames: 10  qualifiers: 16 (unresolved 3)  with structure: 5

A cross-check, not part of any answer: wherever the extractor proposed a
structure, composing its flat restrictions by fixed rules gives the same
tree.

  $ libri audit ex.snapshot
  docker-restart-prerequisite-001              pattern_covered  operators=1 readings=1 residual=0 whole    extractor: same tree
  git-add-default-001                          pattern_covered  operators=3 readings=1 residual=0 whole    extractor: same tree
  nr-docker-patch-only-11                      partial          operators=0 readings=1 residual=3 partial  extractor: no structure
  docker-policy-only-containers-003            unsupported      operators=0 readings=0 residual=0 partial  extractor: no structure
  records: 4
  extractor proposed a structure: 2 (same tree here: 2, different: 0)
  extractor proposed none, composed here with at least one operator: 0
  whole sentences: 2
  operators placed: 4
  restrictions the extractor left undecided: 3
    kind named from the introducing word: 3
    a clause, read by the core: 2
    a clause, returned as written: 0
    a phrase, kind named and nothing more to read: 1
    nothing added (the extractor's own cue, or no rule): 0
  sentences with no frame: 1 (read by the core: 0)
  clauses read in all, counting those inside others: 3
  regions returned as written, counting those inside read clauses: 2 (loose_clause 1, negation_inside_phrase 1)
  cross-check, the core's reader on the 4 clauses the extractor framed:
    read: 4; would be returned as written: 0
    same predicate: 3; different: 1 (take effect / take)
    the extractor's participants: 5; same words: 2; inside the core's longer phrase: 3; not found under that role: 0

A bundle with a broken reference is refused and no snapshot is written.

  $ sed 's/"target": "f1"/"target": "f9"/' $EX > broken.json
  $ libri import broken.json -o broken.snapshot 2>&1 | head -3
  error[ref.dangling] records[0].candidate.qualifiers[1].target (docker-restart-prerequisite-001): no frame or qualifier f9 in this record
  error[ref.dangling] records[1].candidate.qualifiers[0].target (git-add-default-001): no frame or qualifier f9 in this record
  error[ref.dangling] records[1].candidate.qualifiers[1].target (git-add-default-001): no frame or qualifier f9 in this record
  $ test -e broken.snapshot || echo "no snapshot written"
  no snapshot written

A different schema version is refused before anything is read.

  $ sed 's/libri-b-candidate-0.11-local/libri-b-candidate-0.12/' $EX > newer.json
  $ libri import newer.json
  error[bundle.unknown_profile] schema_version: this importer reads libri-b-candidate-0.11-local, not "libri-b-candidate-0.12"
  [1]

The core reads the clauses inside words the extractor left undecided. The
fixture below is written by hand, with a hand-written parse per sentence.

  $ P=fixtures/constructed.parsed.json
  $ libri show $P p-nested | sed -n '/^sentence/,/^coverage/p'
  sentence [0,76): "Docker provides policies to control whether containers start when they exit."
  
  provide [f1]
  |-- subject: "Docker"
  `-- unmodeled, unresolved => purpose: "to control whether containers start when they exit"
      `-- core reads, purpose(to): control
          `-- complement(whether): start
              |-- subject: "containers"
              `-- time(when): exit
                  `-- subject: "they"
  coverage: partial (1 restriction not composed; the extractor reports material it did not model); scope composed by the core

When the parse of those words does not hold together, nothing is read from
them: they come back as written, with the reason.

  $ libri show $P p-until-misattached | sed -n '/^sentence/,/^coverage/p'
  sentence [0,40): "The worker stops until the queue drains."
  
  stop [f1]
  |-- subject: "The worker"
  `-- unmodeled, unresolved => time(until): "until the queue drains"
      `-- core: left as written (the parser attached "until" to something other than the clause it introduces)
  coverage: partial (1 restriction not composed; the extractor reports material it did not model); scope composed by the core
  $ libri show $P p-code-grammar | sed -n '/^sentence/,/^coverage/p'
  sentence [0,21): "Use the --force flag."
  
  use [f1]
  |-- subject: (explicit)
  `-- unmodeled, unresolved: "the --force flag"
      `-- core: left as written (the parser read the inline code "--force" as grammar)
  coverage: partial (1 restriction not composed; the extractor reports material it did not model); scope composed by the core

A predicate read this way can be found. The result says it rests on the
core's reading; with --extractor-scope it is not counted.

  $ libri query $P predicate exit | grep -E '^\[|match:'
  [1] p-even-if-passive  status=partial  basis=structured
    match: "Exit" [0,4): predicate of f1
  [2] p-even-if-empty  status=partial  basis=structured
    match: "Exit" [0,4): predicate of f1
  [3] p-nested  status=partial  basis=read by the core from undecided words
    match: "exit" [71,75): predicate exit, read by the core inside restriction q1
  $ libri query $P predicate exit --extractor-scope | grep -E '^\[|match:'
  [1] p-even-if-passive  status=partial  basis=structured
    match: "Exit" [0,4): predicate of f1
  [2] p-even-if-empty  status=partial  basis=structured
    match: "Exit" [0,4): predicate of f1

A sentence the extractor gave nothing for: read if the parse holds, returned
as written if not.

  $ libri show $P p-sentence-read | sed -n '/^sentence/,/^coverage/p'
  sentence [0,19): "Restart the worker."
  
  (nothing was extracted from this sentence)
  core reads: restart
  `-- object: "the worker"
  coverage: partial (nothing was extracted from this sentence; the extractor reports material it did not model); scope composed by the core
  $ libri show ex.snapshot docker-policy-only-containers-003 | sed -n '/^sentence/,/^coverage/p'
  sentence [0,42): "Restart policies only apply to containers."
  
  (nothing was extracted from this sentence)
  core: left as written (the parser hung "policies only apply to containers" on this clause without a relation)
  coverage: partial (nothing was extracted from this sentence; the extractor reports material it did not model); scope composed by the core
  $ libri audit $P | sed -n '/^restrictions the extractor/,$p'
  restrictions the extractor left undecided: 13
    kind named from the introducing word: 11
    a clause, read by the core: 6
    a clause, returned as written: 6
    a phrase, kind named and nothing more to read: 1
    nothing added (the extractor's own cue, or no rule): 0
  sentences with no frame: 2 (read by the core: 1)
  clauses read in all, counting those inside others: 9
  regions returned as written, counting those inside read clauses: 7 (broken_phrase 1, code_as_grammar 1, marker_elsewhere 1, no_predicate 1, passive_without_auxiliary 1, several_heads 1, unplaced_words 1)
  cross-check, the core's reader on the 13 clauses the extractor framed:
    read: 12; would be returned as written: 1 (code_as_grammar)
    same predicate: 12; different: 0
    the extractor's participants: 10; same words: 10; inside the core's longer phrase: 0; not found under that role: 0

A bundle with a record the extractor failed on (B v0.13, mixed_batch). The
failed record is kept as source text and its neighbours are imported as usual.

  $ F=fixtures/b-v0.13/failures
  $ libri import $F/mixed_batch.json -o mixed.snapshot
  bundle 79d86bab7685 schema=libri-b-candidate-0.11-local rule=libri-b-local-0.13
    records: 3 (added 3, already present 0)
    status: not_extracted=1 partial=1 pattern_covered=1
    frames: 2  qualifiers: 6 (unresolved 1)  with structure: 1
    warnings: 0
  saved mixed.snapshot: 3 records from 1 bundle(s)
  $ libri list mixed.snapshot
  git-add-default-001	pattern_covered
  docker-restart-prerequisite-001	not_extracted	extraction_error
  git-ignore-errors-status-004	partial
  $ libri show mixed.snapshot docker-restart-prerequisite-001
  record: docker-restart-prerequisite-001
  status: not_extracted
  runtime: extraction_error
  error: RuntimeError: Explicit integration-fixture fault injection at extract_sentence; not an observed NLP failure.
  bundle: 79d86bab7685
  reasons: (none)
  source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
  sentence [0,73): "A restart policy only takes effect after a container starts successfully."
  
  (not extracted: extraction_error. Only the source text is available.)
  
  details:
    structure: (none proposed)
    frames: (none)
    restrictions: (none)

Its words are found as source text. Its saved parse is never read, so no
predicate query returns it.

  $ libri query mixed.snapshot keyword takes effect
  query: keyword "takes effect"
  1 of 3 records matched
  
  [1] docker-restart-prerequisite-001  status=not_extracted  basis=source text only
    match: "takes effect" [22,34): in the sentence, outside everything extracted
    source: https://docs.docker.com/engine/containers/start-containers-automatically/ @ dc98e192e787 section "Restart policy details"
    sentence: "A restart policy only takes effect after a container starts successfully."
    (not extracted: extraction_error. Only the source text is available.)
  $ libri query mixed.snapshot predicate take
  query: predicate "take"
  0 of 3 records matched. This does not show that the sources lack it.

When the extractor never confirmed a sentence, the record is its whole input.
The target it rejected is not used.

  $ libri show $F/invalid_target.json git-add-default-001 | sed -n '/^status/,/^$/p'
  status: not_extracted
  runtime: alignment_or_contract_error
  error: ValueError: Invalid nonempty Unicode character span: [0, 258]
  bundle: 8860ccf16310
  reasons: (none)
  source: https://git-scm.com/docs/git-add @ a018953688f1 section "DESCRIPTION"
  whole input [0,257): "The git add command will not add ignored files by default. You can use the --force option to add ignored files. If you specify the exact filename of an ignored file, git add will fail with a list of ignored files. Otherwise it will silently ignore the file."
  

The other four cases, each on its own because their record ids overlap.

  $ for c in parse_error alignment_error extraction_error missing_target_parse_error; do libri list $F/$c.json; done
  code-file-mwt	not_extracted	parse_error
  code-file-mwt	not_extracted	alignment_or_contract_error
  docker-restart-prerequisite-001	not_extracted	extraction_error
  git-add-default-001	not_extracted	parse_error

Every record has a line in the export, the failed one included.

  $ libri export mixed.snapshot --extractor-scope | sed 's/"source":{[^}]*}/"source":{...}/; s/"statement":.*/"statement": .../' | cut -c1-420
  {"format":"libri-record-export","version":2,"id":"git-add-default-001","view":"full","scope_source":"extractor","bundle":"79d86bab76859ec5353199b42c1762fe01e013aeaea6d453100c986c9c39ea55","runtime_status":"ok","extraction_status":"pattern_covered","failure":null,"extractor_reports_complete":true,"unresolved_restrictions":0,"source":{...},"sentence":{"text":"The git add command will not add ignored files by default.",
  {"format":"libri-record-export","version":2,"id":"docker-restart-prerequisite-001","view":"full","scope_source":"extractor","bundle":"79d86bab76859ec5353199b42c1762fe01e013aeaea6d453100c986c9c39ea55","runtime_status":"extraction_error","extraction_status":"not_extracted","failure":{"type":"RuntimeError","message":"Explicit integration-fixture fault injection at extract_sentence; not an observed NLP failure.","stands_
  {"format":"libri-record-export","version":2,"id":"git-ignore-errors-status-004","view":"full","scope_source":"extractor","bundle":"79d86bab76859ec5353199b42c1762fe01e013aeaea6d453100c986c9c39ea55","runtime_status":"ok","extraction_status":"partial","failure":null,"extractor_reports_complete":false,"unresolved_restrictions":1,"source":{...},"sentence":{"text":"The command shall still exit with non-zero status.","span"

A failed record that claims to have run is refused, with the whole bundle.

  $ sed 's/"runtime_status": "extraction_error"/"runtime_status": "ok"/' $F/extraction_error.json > claims-ok.json
  $ libri import claims-ok.json -o never.snapshot
  error[record.inconsistent] records[0].runtime_status (docker-restart-prerequisite-001): runtime_status is ok but the record has no candidate
  [1]
  $ test -e never.snapshot
  [1]

A state with a noun phrase as its predicate (B v0.13): the phrase is shown
whole, under the modal that qualifies it.

  $ N=fixtures/b-v0.13/nominal_pep8.json
  $ libri show $N nom-pep8-comments --extractor-scope | sed -n '/^sentence/,/^details/p'
  sentence [0,38): "Comments should be complete sentences."
  
  modal(weak_necessity): "should"
  `-- sentence: "complete sentences" [f1]
      |-- subject: "Comments"
      `-- grammatical_auxiliary: "be"
  
  details:
  $ libri query $N predicate sentence
  query: predicate "sentence"
  1 of 1 record matched
  
  [1] nom-pep8-comments  status=pattern_covered  basis=structured
    match: "complete sentences" [19,37): predicate of f1
    source: https://peps.python.org/pep-0008/#comments @ Rendered PEP section "Comments"
    sentence: "Comments should be complete sentences."
    modal(weak_necessity): "should"
    `-- sentence: "complete sentences" [f1]   <== match
        |-- subject: "Comments"
        `-- grammatical_auxiliary: "be"
    coverage: whole sentence; scope composed by the core

A saved collection grows: the second bundle is imported into the snapshot
and the file is written again. Adding the same bundle twice changes nothing,
and a bundle that is refused leaves the file as it was.

  $ libri import $EX -o grows.snapshot | tail -1
  saved grows.snapshot: 4 records from 1 bundle(s)
  $ libri add grows.snapshot $N
  bundle ea915f2b3101 schema=libri-b-candidate-0.11-local rule=libri-b-local-0.13
    records: 1 (added 1, already present 0)
    status: pattern_covered=1
    frames: 1  qualifiers: 2 (unresolved 0)  with structure: 1
    warnings: 0
  saved grows.snapshot: 5 records from 2 bundle(s), 1 more than before
  $ libri add grows.snapshot $N | tail -1
  saved grows.snapshot: 5 records from 2 bundle(s), 0 more than before
  $ libri add grows.snapshot claims-ok.json
  error[record.inconsistent] records[0].runtime_status (docker-restart-prerequisite-001): runtime_status is ok but the record has no candidate
  [1]
  $ libri stats grows.snapshot
  records: 5  bundles: 2
    status: partial=1 pattern_covered=3 unsupported=1
    frames: 5  qualifiers: 10 (unresolved 3)  with structure: 3

Questions that need the restrictions and not only the words: where is "add"
negated, which statements hold only under a condition, which carry something
whose meaning nobody decided.

  $ libri query grows.snapshot predicate add --with negation | sed -n '1,/^$/p;/^  default/,$p'
  query: predicate "add", on a frame restricted by a decided negation
  1 of 5 records matched
  
    default: "by default"
    `-- modal(prediction): "will"
        `-- negation: "not"
            `-- add [f1]   <== match
                |-- subject: "git add command"
                `-- object: "ignored files"
    coverage: whole sentence; scope composed by the core
  $ libri query grows.snapshot keyword policy --with condition | sed -n '1,2p;/^\[/p'
  query: keyword "policy", on a frame restricted by a decided condition
  1 of 5 records matched
  [1] docker-restart-prerequisite-001  status=pattern_covered  basis=structured
  $ libri query grows.snapshot keyword restore --with unresolved | sed -n '1,2p;/^\[/p'
  query: keyword "restore", on a frame with a restriction whose meaning is not decided
  1 of 5 records matched
  [1] nr-docker-patch-only-11  status=partial  basis=structured
  $ libri query grows.snapshot keyword comments --with negation
  query: keyword "comments", on a frame restricted by a decided negation
  0 of 5 records matched. This does not show that the sources lack it.
