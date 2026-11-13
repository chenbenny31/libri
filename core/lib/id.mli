(** Identifiers that cannot be mixed up.

    A frame id, a qualifier id and a record id are all strings in the
    extractor's output. Here each is its own type, so passing a qualifier id
    where a frame id is expected is a compile error. Each is still readable
    as a string: [(id :> string)] or [to_string]. *)

module type S = sig
  type t = private string

  val of_string : string -> t
  val to_string : t -> string
  val equal : t -> t -> bool
  val compare : t -> t -> int
end

module Record : S
(** The extractor's record id; the key of a record in a collection. *)

module Frame : S
(** Local to one record, e.g. ["f1"]. Meaningless outside its record. *)

module Qualifier : S
(** Local to one record, e.g. ["q3"]. Meaningless outside its record. *)
