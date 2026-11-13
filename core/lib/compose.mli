(** Scope composition: from the flat list of qualifiers the extractor
    attached to each frame, build the tree that says what applies to what.

    The extractor decides {e what} each cue is and {e which frame} it is
    attached to. This module decides how the decided cues nest, and keeps a
    full account of everything it did not use.

    {2 Rules}

    Only qualifiers whose interpretation is [Supported] are composed.

    - R1 negation: a negation on frame F gives [Not F].
    - R2 modal: a modal on F gives [Modal F].
    - R3 order: with both on F, the order is the one the extractor recorded
      on the modal. If it recorded none, {e both} orders are returned as
      separate readings. They are alternatives; no part of one is ever
      combined with a part of the other.
    - R4 default: a default on F goes outside F's negation and modal.
    - R5 condition: an "if" or "only_after" on F whose condition is frame C
      goes outermost, with C's own negation and modal on the condition side.
    - R6 one of each: two negations, two modals, two defaults or two
      conditions on the same frame are left uncomposed. Their order would
      be a guess.
    - R7 no building around an undecided cue: if a frame has a negation or
      modal whose interpretation is unresolved, nothing is composed on that
      frame, and no conditional is built with it on either side. Where the
      undecided cue belongs is unknown, so any tree drawn around it could
      put a decided operator on the wrong side of it.

    - R8 "may": the extractor leaves "may" undecided because it can mean
      "possibly" or "is permitted to". When "may" is the only undecided
      cue on a frame, both are returned as separate readings. With a
      negation they are the two standard ones: possibly-not
      ([Modal possibility (Not F)]) and not-permitted
      ([Not (Modal permission F)]). Nothing chooses between them.

    {2 Accounting}

    Every qualifier of a record ends up in exactly one place: used by an
    operator in every reading, attached as a local modifier, or listed in
    [residual] with the reason. Nothing is dropped. A sentence is [Whole]
    only when nothing is residual, there is one reading and one tree, and
    the extractor itself reported full coverage. *)

(** Why a qualifier is not part of the tree. *)
type unused =
  | Not_decided  (** Its interpretation is unresolved. *)
  | Not_a_scope_cue  (** Words only: nothing to compose. *)
  | Several_of_a_kind  (** R6. *)
  | Order_undecided  (** R7: its place depends on a cue that is unresolved. *)
  | Modal_without_force
  | No_condition_frame  (** A condition cue that names no usable frame. *)
  | Unknown_relation  (** A condition relation the core has no reading for. *)
  | Not_reached
      (** A scope cue on something the rules do not compose: another
          qualifier, or a frame that is itself a condition. *)

type claim = {
  root : Id.Frame.t;
  readings : Scope.t list;
      (** Never empty. More than one: alternatives the input does not decide
          between. *)
}

type gap =
  | Nothing_extracted
  | Residual of int  (** That many qualifiers are attached but not composed. *)
  | Extractor_reports_gaps
      (** The extractor's own status says it did not model everything in
          the sentence. The core cannot see what is missing. *)
  | Several_readings
  | Unconnected_frames
      (** More than one tree: frames of one sentence that nothing connects.
          They may still bear on each other. *)

type coverage = Whole | Partial of gap list

type t = {
  claims : claim list;  (** One per root frame, in frame order. *)
  residual : (Id.Qualifier.t * unused) list;  (** In qualifier order. *)
  coverage : coverage;
}

val of_record : Record.t -> t

(** Whether the tree composed here is the one the extractor proposed. *)
type agreement =
  | Same
  | Different
  | No_proposal  (** The extractor proposed no structure for this sentence. *)

val agreement : Record.t -> agreement
