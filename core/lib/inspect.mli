(** Plain-text views. Used by the CLI and REPL, and by tests that compare a
    record or a query answer before saving and after loading.

    A frame is never printed alone. Each view draws the record as one tree
    ({!Chain}): the extractor's scope operators outside, the frame inside,
    every restriction under what it restricts, with unresolved ones marked.

    Every function takes [?source], which defaults to [Chain.Core]: scope
    composed by the core, alternative readings shown side by side, and the
    core's reading beside each restriction the extractor left undecided.
    [Chain.Extractor] shows exactly what the extractor emitted. *)

val record : ?source:Chain.source -> Record.t -> string
(** One record in full: the tree, then every part with its source positions
    and the fields that were kept without being interpreted. *)

val tree :
  ?view:Chain.view -> ?source:Chain.source -> ?hits:Query.location list -> Record.t -> string
(** Just the tree, with the given match locations marked. *)

val response : ?view:Chain.view -> ?source:Chain.source -> Query.response -> string
(** A query answer: for each record, where the match is and what the result
    rests on, then the tree with the matched nodes marked. *)

val basis : Query.basis -> string
val source : Record.t -> string option
