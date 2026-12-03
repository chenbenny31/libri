(** A loaded collection with its indexes, held in memory and queried many
    times. One writer at a time.

    State changes only when a whole operation has succeeded: a refused
    bundle or an unreadable snapshot leaves the runtime exactly as it was. *)

type t

val create : unit -> t
val collection : t -> Collection.t

val ingest : t -> Collection.batch -> (Collection.summary, Diagnostic.t list) result

val import_string :
  t -> string -> (Collection.batch * Collection.summary * Diagnostic.t list, Diagnostic.t list) result
(** Decode, validate and ingest one extractor bundle. The diagnostics in the
    [Ok] case are warnings. *)

val query : ?derived:bool -> ?restricted_by:string -> t -> Query.request -> Query.response

val forms : t -> string -> string list
(** {!Index.expand} on the current index: what a keyword is allowed to match. *)

val save : t -> string -> (unit, Diagnostic.t list) result

val load : t -> string -> (unit, Diagnostic.t list) result
(** Replaces the whole state with a snapshot. The snapshot is read,
    validated and indexed first; only then does it become the state. Nothing
    is re-extracted: no Python and no model runs. *)
