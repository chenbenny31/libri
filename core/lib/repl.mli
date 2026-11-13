(** The command language shared by the interactive prompt and by scripts.

    {v
    import PATH...          read extractor bundles
    load PATH               replace the state with a snapshot
    save PATH               write a snapshot
    query keyword WORDS     statements containing the word, in any form
    query predicate LEMMA   statements whose predicate is this
    show ID                 one record in full
    list                    record ids and extraction status
    stats                   counts
    audit                   composition result for every record
    help, quit
    v} *)

val execute : Runtime.t -> string -> string option
(** Runs one line and returns what to print. [None] means quit. Never
    raises on bad input: problems come back as text. *)

val run : prompt:bool -> Runtime.t -> In_channel.t -> Out_channel.t -> unit
(** Reads lines until end of input or [quit]. *)

val read_file : string -> (string, Diagnostic.t list) result
val stats : Collection.t -> string

val audit : Collection.t -> string
(** One line per record: what composition produced, whether it covers the
    sentence, and whether it matches the extractor's own structure where
    the extractor proposed one. Then totals. *)

val import_report : Collection.batch -> Collection.summary -> Diagnostic.t list -> string
