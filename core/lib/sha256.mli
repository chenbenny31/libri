(** SHA-256 (FIPS 180-4), needed to check and reproduce the hashes the
    Python extractor records. The standard library has no SHA-256. *)

val hex : string -> string
(** Lowercase hex digest of the bytes of the argument. *)
