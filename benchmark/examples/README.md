# Scored example

`pilot_svo_illustration.jsonl` is **synthetic**, made from the pilot reference to show the scorer's input format and output. It imitates a subject-verb-object extractor: main clauses only, actor and theme roles shortened to their last two words, no restrictions, and one abstention. It is not a baseline result.

```sh
python3 score.py pilot/pilot.jsonl examples/pilot_svo_illustration.jsonl --bootstrap 500
```

Output (2026-12-02):

```text
metric                           head    exact
semantic_retention              0.050    0.000
restriction_retention           0.000    0.000
overclaim_rate                  0.632    0.474
coverage                        0.929    0.929
unsupported (needs review)          6       10
```

- Retention is near zero because every pilot claim carries at least one required restriction (one concession clause has none, so head matching keeps it).
- Under exact matching, "git add command" no longer equals "The git add command", so more system claims match nothing. They move from overclaim to "unsupported (needs review)", which is why exact overclaim is *lower*. Report both columns and the unsupported count together.
- The confidence intervals resample documents, not sentences: the pilot has only four documents, so they are wide.

`python3 score.py --selftest pilot/pilot.jsonl` checks three synthetic systems: a perfect copy (retention 1, overclaim 0), restrictions dropped with embedded clauses asserted (overclaim near 1), and abstaining everywhere (coverage 0).
