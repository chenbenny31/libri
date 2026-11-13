(** JSON values in a single normal form.

    Every value handed out by this module has its object keys sorted
    bytewise and unique, so structural equality on [t] is meaningful. *)

type t = Yojson.Safe.t

val parse : string -> (t, string) result
(** Parses JSON text and normalizes it. Syntax errors and duplicate object
    keys are errors: a duplicate key has no single meaning to preserve. *)

val normalize : t -> (t, string) result

val to_canonical_string : t -> string
(** Deterministic bytes: sorted keys, no whitespace, non-ASCII written as
    UTF-8. For values without floats this is byte-identical to Python's
    [json.dumps(v, ensure_ascii=False, sort_keys=True, separators=(",", ":"))],
    which is what the Python extractor hashes. Floats use the shortest
    representation that reads back to the same value. *)

val quote : string -> string
(** One JSON string literal, with the same escaping as above. *)

val equal : t -> t -> bool
