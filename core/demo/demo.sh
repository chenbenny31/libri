#!/bin/bash
# The core on real documentation: a store that is saved, reloaded and grown, and queries
# that return whole statements. Prints each command before running it.
#
#   LIBRI=path/to/libri  DOCS_A=bundle.json  DOCS_B=bundle.json  ./demo.sh
#
# DOCS_A and DOCS_B are bundles written by the Part B extractor. The defaults are the two
# runs kept beside the repository: 60 sentences from Git, Docker and Linux documentation,
# and 105 from Kubernetes documentation, PEP 8 and The Elements of Style.
set -u
here=$(cd "$(dirname "$0")" && pwd)
: "${LIBRI:=$here/../_build/default/bin/main.exe}"
: "${DOCS_A:=$here/../../handoff-2026-12-03/dev/bundle.json}"
: "${DOCS_B:=$here/../../e2e-run/bundle.stanza.json}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cd "$work"; cp "$DOCS_A" docs-a.json; cp "$DOCS_B" docs-b.json; cp "$here/queries.json" .
libri() { "$LIBRI" "$@"; }
say() { printf '\n\n### %s\n' "$*"; }
run() { printf '\n$ %s\n' "$*"; eval "$*"; }
TIMEFORMAT='  [%R s]'

say "1. Persistence: build the store once, from the extractor's output"
run 'time libri import docs-a.json -o docs.snapshot'
run 'ls -l docs-a.json docs.snapshot | awk "{print \$5, \$9}"'

say "2. A new process reads the store. No Python, no parser, no model."
run 'time libri stats docs.snapshot'

say "3. The store grows. Importing the same bundle again adds nothing."
run 'libri add docs.snapshot docs-b.json'
run 'libri add docs.snapshot docs-b.json | tail -1'

say "4. Query: a keyword in any of its forms returns the whole statement"
run 'libri query docs.snapshot keyword restart policy --with condition'

say "5. The same statement with its restrictions left out: what a store of bare frames would answer"
run 'libri query docs.snapshot keyword restart policy --with condition --frames-only --extractor-scope | sed -n "/^\[1\]/,/^\$/p"'

say "6. Questions that need the restrictions: where is \"add\" negated?"
run 'libri query docs.snapshot predicate add --with negation'
run 'libri query docs.snapshot keyword container | sed -n 2p'
run 'libri query docs.snapshot keyword container --with negation | sed -n 2p'
run 'libri query docs.snapshot keyword container --with unresolved | sed -n 2p'

say "7. What the store does not know, it says"
run 'libri query docs.snapshot keyword kubelet scheduler'
run 'libri query docs.snapshot keyword acquire | sed -n "1,/^\$/p;/^\[1\]/,\$p" | cut -c1-200'

say "8. The saved store answers exactly as the freshly imported one"
run 'libri run queries.json docs.snapshot --no-timing -o from-snapshot.json'
run 'libri repl <<< "import docs-a.json docs-b.json
save fresh.snapshot" | tail -1'
run 'libri run queries.json fresh.snapshot --no-timing -o from-bundles.json'
run 'cmp from-snapshot.json from-bundles.json && echo "identical: $(( $(wc -c < from-snapshot.json) )) bytes of answers to $(grep -c "\"id\"" queries.json) queries"'
run 'cmp docs.snapshot fresh.snapshot && echo "the two snapshot files are identical too"'

say "9. A damaged store is refused, not half-read"
run 'sed "s/takes effect after a container starts/takes effect before a container starts/" docs.snapshot > edited.snapshot'
run 'libri stats edited.snapshot'

say "10. Latency: each query 200 times on the reloaded store (milliseconds)"
run 'libri run queries.json docs.snapshot --timing 200 -o timed.json'
run 'python3 "$here/latency.py" timed.json'
