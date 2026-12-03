(** Structural checks on one candidate against its paragraph. Passing them
    says the candidate is well-formed and self-consistent; it says nothing
    about whether the extraction is right.

    Reason codes:
    - [span.out_of_range]: a span is empty or leaves the paragraph
    - [span.order]: spans of one phrase overlap or are not ascending
    - [span.text_mismatch]: reported words differ from the source slice
    - [id.duplicate]: two frames, or two qualifiers, share a local id
    - [ref.dangling]: a local id points at nothing in the same record
    - [ref.inconsistent]: [frame.qualifier_ids] disagrees with the
      qualifiers whose target is that frame
    - [ref.cycle]: qualifiers target each other in a loop *)

val candidate :
  ?prefix:string ->
  record:string ->
  paragraph:Text.t ->
  target_span:Text.span ->
  Model.candidate ->
  Diagnostic.t list
(** Empty list means valid. [prefix] is prepended to diagnostic paths and
    [record] is the record id reported with each diagnostic. *)
