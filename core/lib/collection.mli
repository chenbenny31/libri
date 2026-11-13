(** The committed set of records: an immutable value. Adding a batch returns
    a new collection or refuses; the old one is never changed. *)

type t

type batch = { bundle : Model.bundle; incoming : Record.t list }
(** One validated bundle, not yet part of a collection. *)

type summary = {
  added : int;
  already_present : int;
      (** Records whose id and digest were already in the collection. *)
  bundle_already_present : bool;
}

val empty : t

val add : t -> batch -> (t * summary, Diagnostic.t list) result
(** Importing the same input again changes nothing. A record whose id is
    already present with different content is a conflict
    ([collection.record_conflict]) and the whole batch is refused. Nothing
    is replaced silently. *)

val of_parts : Model.bundle list -> Record.t list -> (t, Diagnostic.t list) result
(** Rebuilds a collection, for loading. Refuses repeated record ids
    ([collection.duplicate_record_id]) and records naming a bundle that is
    not listed ([collection.unknown_bundle]). *)

val size : t -> int
val bundles : t -> Model.bundle list

val records : t -> Record.t list
(** In order of first import. This order is stable: adding records never
    renumbers earlier ones. *)

val find : t -> Id.Record.t -> Record.t option

val get : t -> int -> Record.t
(** By position, [0 <= i < size]. Positions are what indexes store. *)

val position : t -> Id.Record.t -> int option
val equal : t -> t -> bool
