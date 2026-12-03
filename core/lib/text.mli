(** A paragraph of source text and positions inside it.

    The Python extractor addresses text by Unicode code point. OCaml strings
    are UTF-8 bytes, so every paragraph carries a table from code point
    boundary to byte boundary, built once when the text is accepted. *)

type span = { start : int; stop : int }
(** Half-open range of Unicode code points, zero-based. This is the unit the
    extractor uses; it is never rewritten to bytes in place. *)

type t

val of_string : string -> (t, string) result
(** Fails if the bytes are not valid UTF-8. *)

val to_string : t -> string

val length : t -> int
(** Number of code points. *)

val valid_span : t -> span -> bool
(** [0 <= start < stop <= length]. Empty spans are not valid. *)

val slice : t -> span -> string option
(** The text covered by a span; [None] if the span is not valid. *)

val byte_range : t -> span -> (int * int) option
(** The same range as UTF-8 byte offsets, half-open. Derived data. *)
