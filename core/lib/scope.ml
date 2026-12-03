type reading = Guard | Necessary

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

let reading_of_relation = function
  | "if" -> Some Guard
  | "only_after" -> Some Necessary
  | _ -> None

let rec frames = function
  | Atom f -> [ f ]
  | Not { body; _ } | Modal { body; _ } | Default { body; _ } -> frames body
  | Conditional { condition; consequent; _ } -> frames condition @ frames consequent

let rec qualifiers = function
  | Atom _ -> []
  | Not { by; body } | Modal { by; body; _ } | Default { by; body } -> by :: qualifiers body
  | Conditional { by; condition; consequent; _ } ->
      (by :: qualifiers condition) @ qualifiers consequent

type shape =
  | S_atom of Id.Frame.t
  | S_not of shape
  | S_modal of string * shape
  | S_default of shape
  | S_conditional of string * shape * shape
  | S_other of string

let rec shape = function
  | Atom f -> S_atom f
  | Not { body; _ } -> S_not (shape body)
  | Modal { force; body; _ } -> S_modal (force, shape body)
  | Default { body; _ } -> S_default (shape body)
  | Conditional { relation; condition; consequent; _ } ->
      S_conditional (relation, shape condition, shape consequent)

let rec shape_of_proposal (s : Model.structure) =
  match s.node with
  | Frame_ref f -> S_atom f
  | Negation c -> S_not (shape_of_proposal c)
  | Modal { force; child } -> S_modal (force, shape_of_proposal child)
  | Default c -> S_default (shape_of_proposal c)
  | Conditional { relation; condition; consequent; _ } ->
      S_conditional (relation, shape_of_proposal condition, shape_of_proposal consequent)
  | Opaque kind -> S_other kind
