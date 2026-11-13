type view = Full | Without_kinds of string list | Frames_only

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

type t =
  | Operator of {
      operator : operator;
      cue : Model.qualifier option;
      branches : (string option * t) list;
    }
  | Statement of { frame : Model.frame; attached : attached list }
  | Reference of Id.Frame.t

and attached = {
  qualifier : Model.qualifier;
  nested : attached list;
  condition : t option;
}

type chain = { view : view; proposed : bool; roots : t list }

let kept view (q : Model.qualifier) =
  match view with
  | Full -> true
  | Frames_only -> false
  | Without_kinds kinds -> not (List.mem q.qualifier_kind kinds)

let rec frames_under (s : Model.structure) =
  match s.node with
  | Frame_ref f -> [ f ]
  | Negation c | Default c | Modal { child = c; _ } -> frames_under c
  | Conditional { condition; consequent; _ } ->
      frames_under condition @ frames_under consequent
  | Opaque _ -> []

let of_record ?(view = Full) (r : Record.t) : chain =
  let c = r.candidate in
  let qualifiers = List.filter (kept view) c.qualifiers in
  let structure = match view with Full -> c.structure | _ -> None in
  let mem id ids = List.exists (Id.Frame.equal id) ids in
  let in_structure = match structure with None -> [] | Some s -> frames_under s in
  (* Restrictions shown on an operator line, so not repeated under a frame. *)
  let claimed = ref [] in
  let is_claimed (q : Model.qualifier) =
    List.exists (Id.Qualifier.equal q.qualifier_id) !claimed
  in
  let claim kind (s : Model.structure) =
    let beneath = frames_under s in
    let candidates =
      List.filter
        (fun (q : Model.qualifier) ->
          String.equal q.qualifier_kind kind
          && (not (is_claimed q))
          && match q.target with Frame f -> mem f beneath | Qualifier _ -> false)
        qualifiers
    in
    match candidates with
    | [ q ] ->
        claimed := q.qualifier_id :: !claimed;
        Some q
    | _ -> None
  in
  (* Frames shown under a restriction as its condition. *)
  let consumed = ref [] in
  let rec statement path (f : Model.frame) : t =
    let path = f.frame_id :: path in
    let rec attach (target : Model.target) =
      List.filter_map
        (fun (q : Model.qualifier) ->
          if q.target = target && not (is_claimed q) then
            Some
              {
                qualifier = q;
                nested = attach (Qualifier q.qualifier_id);
                condition = Option.map (condition path) q.condition;
              }
          else None)
        qualifiers
    in
    Statement { frame = f; attached = attach (Frame f.frame_id) }
  and condition path id =
    (* Not inside itself, and not twice when the structure already places it. *)
    if mem id path || mem id in_structure then Reference id
    else
      match Record.frame r id with
      | None -> Reference id
      | Some f ->
          consumed := id :: !consumed;
          statement path f
  in
  let rec tree (s : Model.structure) : t =
    let unary operator kind child =
      let cue = claim kind s in
      Operator { operator; cue; branches = [ (None, tree child) ] }
    in
    match s.node with
    | Frame_ref id -> (
        match Record.frame r id with Some f -> statement [] f | None -> Reference id)
    | Negation child -> unary Op_negation "negation" child
    | Default child -> unary Op_default "default" child
    | Modal { force; child } -> unary (Op_modal force) "modal" child
    | Conditional { relation; direction; condition; consequent; asserts_occurrence } ->
        let cue = claim relation s in
        let condition = tree condition in
        let consequent = tree consequent in
        Operator
          {
            operator = Op_conditional { relation; direction; asserts_occurrence };
            cue;
            branches = [ (Some "condition", condition); (Some "consequent", consequent) ];
          }
    | Opaque kind -> Operator { operator = Op_opaque kind; cue = None; branches = [] }
  in
  let main = match structure with Some s -> [ tree s ] | None -> [] in
  let loose =
    List.filter (fun (f : Model.frame) -> not (mem f.frame_id in_structure)) c.frames
    |> List.map (fun (f : Model.frame) -> (f.frame_id, statement [] f))
  in
  let roots = List.filter (fun (id, _) -> not (mem id !consumed)) loose in
  (* Two frames that are each other's condition would both be consumed. *)
  let roots = match (roots, loose) with [], first :: _ -> [ first ] | _ -> roots in
  { view; proposed = structure <> None; roots = main @ List.map snd roots }
