(** Adapter for one extractor output profile: [libri-b-candidate-0.11-local].

    This is the only module that knows the extractor's field names. It reads
    a bundle, keeps everything it does not interpret, and either returns a
    whole validated batch or returns the reasons and no batch at all.

    Accepted with a warning (the record is kept as the extractor wrote it):
    - [enum.unknown]: an unknown [status], [interpretation_status] or
      conditional [direction]; the label is preserved, not approximated
    - [structure.unknown_kind]: an unknown scope node kind, kept opaque

    Rejected (the whole bundle; nothing is imported):
    - [json.invalid], [bundle.unknown_profile], [bundle.duplicate_record_id]
    - [field.missing], [field.unexpected], [type.mismatch]
    - [text.invalid_utf8], [source.text_hash_mismatch], [record.inconsistent]
    - [ref.ambiguous]: a target names both a frame and a qualifier
    - every code listed in {!Validate}

    A record that the extractor itself marked partial, ambiguous or
    unsupported is ordinary valid input and is imported.

    So is a record the extractor failed on: [candidate] is null and [error]
    says why. It is imported as source text ({!Record.t.failure}) and the
    rest of the bundle is unaffected. Its sentence is the record's own
    [target_span] when the extractor got as far as confirming one, and the
    whole paragraph otherwise; [input.target_span] is kept as written and
    never used. Its [syntax] is kept verbatim and not read. A failed record
    must still pass every check above that applies to it, and one whose
    [runtime_status] is ["ok"] is [record.inconsistent]. *)

val profile : string

val scope_operator_kinds : string list
(** The restriction kinds this extractor's own [scope_operators_removed]
    ablation takes out. Used to write query results with scope removed in
    the same sense as the extractor's ablation. *)

val stable_digest : Json.t -> string
(** SHA-256 of the bundle without [created_at_utc], [extract_seconds_total],
    [input_file_sha256] and [observed_file_sha256]. Equal to the
    [stable_bundle_sha256] that the extractor's replay check records. *)

val import_string :
  string -> (Collection.batch * Diagnostic.t list, Diagnostic.t list) result
(** [Ok (batch, warnings)] or [Error diagnostics] with at least one error. *)
