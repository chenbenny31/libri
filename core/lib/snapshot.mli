(** The core's own saved form of a collection. It is a separate format from
    the extractor's bundle: versioned, strict, and written deterministically.

    Loading never runs Python or a model. It re-checks everything the
    importer checked (spans, references, text hashes), so a damaged or
    hand-edited snapshot is refused rather than half-loaded.

    Guarantees, for any collection [c]:
    - [of_string (to_string c)] is [Ok c'] with [Collection.equal c c']
    - [to_string] is a function of [c] only: same collection, same bytes

    Indexes are not saved. They are derived data and are rebuilt on load.

    Additional reason codes: [snapshot.unknown_format],
    [snapshot.unsupported_version], [snapshot.text_hash_mismatch],
    [snapshot.verify_failed], [snapshot.io], and those of
    {!Collection.of_parts}. *)

val format_name : string
val version : int
val to_string : Collection.t -> string
val of_string : string -> (Collection.t, Diagnostic.t list) result

val save : Collection.t -> string -> (unit, Diagnostic.t list) result
(** Encodes, reads the result back and compares it with the collection,
    writes a temporary file next to the destination, then renames it over
    the destination. If any step fails the previous file is left as it was.
    This does not fsync: it protects against a failed save, not power loss. *)

val load : string -> (Collection.t, Diagnostic.t list) result
