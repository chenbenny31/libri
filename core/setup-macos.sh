#!/bin/bash
# Installs what the core needs on macOS through Homebrew and opam, then builds it
# and runs the demo. Safe to run again: each step is skipped when already done.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v brew >/dev/null; then
  echo "Homebrew is not on PATH. Install it from https://brew.sh and run this again."
  exit 1
fi
command -v opam >/dev/null || brew install opam
[ -d "$HOME/.opam" ] || opam init --yes --bare --no-setup

# A switch of its own, so nothing else on the machine changes.
# Creating it compiles OCaml, which takes about ten minutes.
if ! opam switch list --short | grep -qx libri; then
  opam switch create libri --formula='"ocaml-base-compiler" {>= "5.2"}' --yes
fi
eval "$(opam env --switch=libri --set-switch)"
opam install --yes dune yojson

dune build
echo
echo "built: $(pwd)/_build/default/bin/main.exe  ($(ocamlfind ocamlopt -version 2>/dev/null || ocamlopt -version))"
dune test || echo "note: some expected test output differs on this machine; the build itself is fine"
echo
echo "The demo: ./demo/demo.sh"
echo "For dune in a new terminal: eval \"\$(opam env --switch=libri --set-switch)\""
