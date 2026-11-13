(** Lookup tables from search terms and predicate lemmas to records.

    Derived data: everything here can be rebuilt from the collection, so it
    is never saved and is never the authority on what a record says. A
    lookup only narrows down which records to read. *)

type t

val create : unit -> t

val add : t -> position:int -> Record.t -> unit
(** [position] is the record's position in its collection. *)

val expand : t -> string -> string list
(** The keyword itself plus every lemma under which the collection has seen
    it written. With ["stores"] seen as a form of [store], [expand "stores"]
    is [["stores"; "store"]], so the query also finds "stored". The core
    has no lemmatizer; this is everything it knows about word forms. *)

val records_with_term : t -> string -> int list
(** Positions of records containing a token whose word or lemma is the
    term, ascending. *)

val frames_with_lemma : t -> string -> (int * Id.Frame.t) list
(** Frames whose predicate lemma is the given one, compared as words
    (case and spacing do not matter). Ascending by record position. *)

val clauses : t -> int -> (Clause.origin * Clause.link) list
(** {!Clause.of_record} for the record at this position, computed once
    when the record was added. *)

val read_with_lemma : t -> string -> (int * Clause.origin) list
(** Where the core read a predicate with this lemma inside words the
    extractor left undecided. Ascending by record position. *)

val normalize_lemma : string -> string
