(** What went wrong, where, in a form that tests and tools can match on. *)

type severity = Error | Warning

type t = {
  severity : severity;
  code : string;  (** Stable reason code, e.g. ["ref.dangling"]. *)
  path : string;  (** Location in the input, e.g. ["records[2].candidate.qualifiers[0].target"]. *)
  record : string option;  (** Record id, when the problem is inside one. *)
  message : string;
}

val error : ?record:string -> code:string -> path:string -> string -> t
val warning : ?record:string -> code:string -> path:string -> string -> t
val is_error : t -> bool
val to_string : t -> string
