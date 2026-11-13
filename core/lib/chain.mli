(** One record as a single tree a person can read: scope operators on the
    outside, the frame they govern on the inside, and every restriction
    hanging from the thing it restricts. This is the form a query answers
    with.

    Nothing is invented to make the tree look complete. The operators are
    the ones in the structure the extractor proposed; when it proposed
    none, the tree is the frame with its restrictions. An unresolved
    restriction stays in the tree as words, marked unresolved. A frame that
    only serves as the condition of a restriction appears under that
    restriction, not as a statement of its own.

    The extractor reports an operator ("negation") and the words that
    signalled it (a restriction of kind ["negation"] with cue "not")
    separately and does not link them. They are shown together only when
    the pairing is unambiguous: exactly one restriction of that kind targets
    a frame beneath that operator. Otherwise the operator is shown without
    words and the restrictions stay under their frame. *)

(** How much of the extractor's output to show. The ablations exist so that
    the same query results can be scored with and without scope. *)
type view =
  | Full
  | Without_kinds of string list
      (** The proposed structure and every restriction of these kinds are
          left out. Frames stay, including a frame that was only a
          condition: it now stands alone, which is the loss being measured. *)
  | Frames_only  (** Predicates and participants; no restriction at all. *)

(** Where the scope operators of a tree come from. *)
type source =
  | Extractor
      (** The structure the extractor proposed, and nothing when it proposed
          none. Restrictions it left undecided are shown as words. *)
  | Core
      (** The tree {!Compose} builds from the extractor's decided cues, with
          alternative readings where the order is open, and with
          {!Refine}'s reading beside each restriction the extractor left
          undecided. *)

type operator =
  | Op_negation
  | Op_modal of string
  | Op_default
  | Op_conditional of {
      relation : string;
      direction : Model.direction;
      asserts_occurrence : bool option;
    }
  | Op_opaque of string
  | Op_condition of { relation : string; reading : Scope.reading }
      (** A conditional composed by the core. *)

type t =
  | Operator of {
      operator : operator;
      cue : Model.qualifier option;  (** The words that signalled it, if paired. *)
      branches : (string option * t) list;
          (** Named for a conditional: ["condition"], ["consequent"]. *)
    }
  | Statement of { frame : Model.frame; attached : attached list }
  | Reference of Id.Frame.t
      (** A frame already shown elsewhere in the same tree. *)

and attached = {
  qualifier : Model.qualifier;
  reading : Refine.t option;
      (** The core's reading of a restriction the extractor left undecided.
          Only with [Core]. *)
  clause : Clause.link option;
      (** What the core read inside the words of an undecided restriction,
          or the reason it handed them back. Only with [Core]. *)
  nested : attached list;  (** Restrictions on this restriction. *)
  condition : t option;  (** The frame this restriction uses as its condition. *)
}

type claim = {
  readings : t list;
      (** One tree, or several alternatives. Each alternative is complete
          in itself; nothing in one is to be combined with another. *)
}

type chain = {
  view : view;
  source : source;
  proposed : bool;  (** Whether a scope structure is shown. *)
  claims : claim list;
      (** Usually one. More than one means frames of the same sentence that
          nothing shown connects; they may still bear on each other. *)
  coverage : Compose.coverage option;  (** With [Core] in the full view. *)
  sentence : Clause.link option;
      (** With [Core] in the full view, for a sentence from which the
          extractor produced no frame: the core's reading of it, or the
          reason it is returned as written. *)
}

val kept : view -> Model.qualifier -> bool

val of_record : ?view:view -> ?source:source -> Record.t -> chain
(** [source] defaults to [Extractor]. *)
