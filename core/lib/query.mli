(** Finding statements by keyword, and saying honestly what was found.

    A result is always a whole record: the complete statement the extractor
    produced for one sentence, with every restriction it attached. The core
    never returns a frame without them.

    An empty result means these records, searched this way, had no match.
    It does not mean the source documents lack the information. *)

type request =
  | Keyword of string
      (** One word, or several that must appear consecutively. Matches a
          token written that way, or one whose lemma is the keyword or a
          lemma of the keyword ({!Index.expand}): [store] finds "stores",
          and "stores" finds "stored" once the collection has seen that
          "stores" is a form of [store]. *)
  | Predicate of string
      (** Frames whose predicate has this lemma, e.g. ["add"], ["take effect"];
          and, unless switched off, clauses with that predicate which the
          core read inside words the extractor left undecided. *)
  | Record of string  (** One record by id. *)

(** Where a match is. *)
type location =
  | Predicate_of of Id.Frame.t
  | Role_of of Id.Frame.t * string  (** Inside a participant; the role name. *)
  | Cue_of of Id.Qualifier.t  (** Inside the words of a restriction. *)
  | Read_predicate of Clause.origin * string
      (** The predicate of a clause the core read ({!Clause}); the lemma. *)
  | Sentence
      (** In the target sentence but outside everything extracted from it. *)

type hit = { location : location; spans : Text.span list }

(** What a result rests on. This is the distinction between structured
    extraction and falling back to source text. *)
type basis =
  | Structured
      (** A match in a predicate, a participant, or a restriction whose
          interpretation the extractor decided. *)
  | Core_read
      (** Nothing the extractor decided, but the predicate of a clause the
          core read from words the extractor left undecided. The extractor
          did not vouch for it. *)
  | Attached_words
      (** Only in restrictions the extractor kept as words without deciding
          what they mean. *)
  | Source_only
      (** Only in the sentence text. Nothing extracted covers the match. *)

(** One step from the root of the extractor's proposed structure towards a
    frame. *)
type step =
  | Under_negation
  | Under_modal of string
  | Under_default
  | As_condition of { relation : string; direction : Model.direction }
  | As_consequent of { relation : string; direction : Model.direction }

type placement = {
  frame : Id.Frame.t;
  paths : step list list;
      (** One path per occurrence of the frame in the proposed structure.
          Empty: the frame is in no proposed structure. A path that is
          itself empty: the frame is the root. *)
  condition_for : Id.Qualifier.t list;
      (** Restrictions that use this frame as their condition. *)
  independent : bool;
}

type result = {
  position : int;
  record : Record.t;
  basis : basis;
  hits : hit list;  (** In text order. Empty for a [Record] request. *)
}

type response = {
  request : request;
  results : result list;
      (** [Structured] first, then [Core_read], [Attached_words],
          [Source_only]; within each, order of import. *)
  neighbours : Id.Record.t list;
      (** Records where the keyword occurs only in a neighbouring sentence
          of the paragraph. Their statements are about a different sentence,
          so they are not results. *)
  searched : int;  (** Number of records in the collection. *)
  problem : string option;  (** Why the request could not be run, if so. *)
  restricted_by : string option;  (** The filter the results passed, if one was given. *)
}

val placements : Record.t -> placement list
val restricted : Record.t -> string -> Id.Frame.t -> bool
(** Whether the frame carries a restriction of this kind whose meaning the
    extractor decided. The kind is the extractor's own label (["negation"],
    ["modal"], ["default"], ["if"], ["only_after"], ["manner"]...), or
    ["condition"] for any condition cue, or ["unresolved"] for a restriction
    of any kind whose meaning it left open. *)

val run :
  ?derived:bool -> ?restricted_by:string -> Collection.t -> Index.t -> request -> response
(** [derived] (default [true]) lets clauses read by the core count as
    matches. With [false] the answer rests on the extractor's output alone.

    [restricted_by] keeps a result only when a frame the match is in (as
    predicate, participant or restriction) is {!restricted} that way; for a
    [Record] request, any frame of the record. A match outside every frame
    cannot pass. This is what a store of bare triples cannot answer: "where
    is [add] negated", "which statements about [restart] hold only under a
    condition". *)
