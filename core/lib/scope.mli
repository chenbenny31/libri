(** A scope tree composed by the core: which operators apply to a frame, in
    which order. Every operator records the qualifier whose words put it
    there, so each node can be traced to the source text.

    Nesting order is meaning. [Modal (Not f)] is "must not f";
    [Not (Modal f)] is "not required to f". They are different values and
    nothing in the core converts one into the other.

    A tree states what the document says. It is not a logical formula: the
    core never derives a contrapositive, never turns a necessary condition
    into a sufficient one, and never concludes that either side of a
    conditional happened. *)

(** How a conditional is to be read. *)
type reading =
  | Guard
      (** "if C, M": M is stated for the case where C holds. Nothing is said
          about the other cases. *)
  | Necessary
      (** "M only after C": C is required for M. C is not stated to be
          enough for M. *)

type t =
  | Atom of Id.Frame.t
  | Not of { by : Id.Qualifier.t; body : t }
  | Modal of { by : Id.Qualifier.t; force : string; body : t }
  | Default of { by : Id.Qualifier.t; body : t }
  | Conditional of {
      by : Id.Qualifier.t;
      relation : string;
      reading : reading;
      condition : t;
      consequent : t;
    }

val reading_of_relation : string -> reading option
(** [None] for a relation the core has no reading for; such a condition is
    left uncomposed. *)

val frames : t -> Id.Frame.t list
val qualifiers : t -> Id.Qualifier.t list

(** The same tree without provenance, for comparing with the extractor's. *)
type shape =
  | S_atom of Id.Frame.t
  | S_not of shape
  | S_modal of string * shape
  | S_default of shape
  | S_conditional of string * shape * shape
  | S_other of string

val shape : t -> shape
val shape_of_proposal : Model.structure -> shape
