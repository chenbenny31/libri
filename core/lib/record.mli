(** One imported record that has passed every structural check.

    The type is private: the fields can be read and pattern-matched, but the
    only way to obtain a value is {!make}, which validates. So any [Record.t]
    in the program has spans inside its paragraph, words that match the
    source, and local references that resolve. Code that receives one does
    not need to check again. *)

type t = private {
  id : Id.Record.t;
  digest : string;
      (** SHA-256 of the original record in canonical JSON. Two records with
          the same id and digest are the same input. *)
  bundle_digest : string;  (** The bundle this record was imported from. *)
  paragraph : Text.t;  (** All spans in the record index into this text. *)
  target_span : Text.span;
      (** The sentence the candidate is about. For a failed record with no
          confirmed sentence, the whole paragraph ({!Model.Whole_input}). *)
  runtime_status : string;
  failure : Model.failure option;
      (** [Some] when the extractor failed on this record. Then [candidate]
          has status {!Model.Not_extracted} and nothing in it, and [words]
          is empty: the record is source text and nothing else. *)
  candidate : Model.candidate;
  words : Model.word list;
      (** The paragraph's words with the parser's lemmas, in text order.
          Empty when the bundle carries no parse. *)
  tokens : Tokens.token array;
      (** What keyword search matches against. Derived from [words], or
          from the paragraph text when there are none. Not saved. *)
  input_extra : Model.extra;  (** The rest of [input]: source, preparation... *)
  record_extra : Model.extra;  (** The rest of the record: syntax, variants... *)
}

val make :
  ?prefix:string ->
  id:Id.Record.t ->
  digest:string ->
  bundle_digest:string ->
  paragraph:Text.t ->
  target_span:Text.span ->
  runtime_status:string ->
  ?failure:Model.failure ->
  candidate:Model.candidate ->
  words:Model.word list ->
  input_extra:Model.extra ->
  record_extra:Model.extra ->
  unit ->
  (t, Diagnostic.t list) result
(** Runs {!Validate.candidate}, and checks that every parsed word lies in
    the paragraph and is spelled as the paragraph spells it
    ([span.out_of_range], [span.text_mismatch]). A record with a [failure]
    must be empty as described above, and only such a record may have the
    status [Not_extracted] ([record.inconsistent]). [prefix] is prepended
    to diagnostic paths. *)

val not_extracted : paragraph:Text.t -> target_span:Text.span -> Model.candidate
(** The empty candidate of a failed record. *)

val frame : t -> Id.Frame.t -> Model.frame option
val qualifier : t -> Id.Qualifier.t -> Model.qualifier option

val sentence : t -> string
(** The target sentence. *)
