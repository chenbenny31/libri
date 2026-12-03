type view = Full | Without_kinds of string list | Frames_only

type source = Extractor | Core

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
  reading : Refine.t option;
  clause : Clause.link option;
  nested : attached list;
  condition : t option;
}

type claim = { readings : t list }

type chain = {
  view : view;
  source : source;
  proposed : bool;
  claims : claim list;
  coverage : Compose.coverage option;
  sentence : Clause.link option;
}

let rec shown = function
  | Reference _ -> []
  | Operator { branches; _ } -> List.concat_map (fun (_, t) -> shown t) branches
  | Statement { frame; attached } -> frame.frame_id :: List.concat_map shown_attached attached

and shown_attached a =
  List.concat_map shown_attached a.nested
  @ match a.condition with Some t -> shown t | None -> []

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

let of_record ?(view = Full) ?(source = Extractor) (r : Record.t) : chain =
  let c = r.candidate in
  let qualifiers = List.filter (kept view) c.qualifiers in
  let mem id ids = List.exists (Id.Frame.equal id) ids in
  let consumed = ref [] in
  (* [hidden q]: the restriction is drawn as an operator, so not under its
     frame. [placed]: frames the scope tree already contains. *)
  let rec statement ~hidden ~placed path (f : Model.frame) : t =
    let path = f.frame_id :: path in
    let rec attach (target : Model.target) =
      List.filter_map
        (fun (q : Model.qualifier) ->
          if q.target = target && not (hidden q) then
            Some
              {
                qualifier = q;
                reading = (match source with Core -> Refine.restriction r q | Extractor -> None);
                clause = (match source with Core -> Clause.of_restriction r q | Extractor -> None);
                nested = attach (Qualifier q.qualifier_id);
                condition =
                  Option.map
                    (fun id ->
                      (* Not inside itself, and not twice. *)
                      if mem id path || mem id placed then Reference id
                      else
                        match Record.frame r id with
                        | None -> Reference id
                        | Some cf ->
                            consumed := id :: !consumed;
                            statement ~hidden ~placed path cf)
                    q.condition;
              }
          else None)
        qualifiers
    in
    Statement { frame = f; attached = attach (Frame f.frame_id) }
  in
  (* Frames outside the scope tree, as statements of their own, except
     those already drawn as some restriction's condition. *)
  let loose ~hidden ~placed =
    let all =
      List.filter (fun (f : Model.frame) -> not (mem f.frame_id placed)) c.frames
      |> List.map (fun (f : Model.frame) -> (f.frame_id, statement ~hidden ~placed [] f))
    in
    match (List.filter (fun (id, _) -> not (mem id !consumed)) all, all) with
    (* Two frames that are each other's condition would both be consumed. *)
    | [], first :: _ -> [ snd first ]
    | rest, _ -> List.map snd rest
  in
  match (source, view) with
  | Core, Full ->
      let composition = Compose.of_record r in
      let reading (scope : Scope.t) : t =
        let used = Scope.qualifiers scope and placed = Scope.frames scope in
        let hidden (q : Model.qualifier) = List.exists (Id.Qualifier.equal q.qualifier_id) used in
        (* Ids in a composed tree come from this record's own restrictions. *)
        let words id = Record.qualifier r id in
        let rec go : Scope.t -> t = function
          | Atom id -> (
              match Record.frame r id with
              | Some f -> statement ~hidden ~placed [] f
              | None -> Reference id)
          | Not { by; body } ->
              Operator { operator = Op_negation; cue = words by; branches = [ (None, go body) ] }
          | Modal { by; force; body } ->
              Operator { operator = Op_modal force; cue = words by; branches = [ (None, go body) ] }
          | Default { by; body } ->
              Operator { operator = Op_default; cue = words by; branches = [ (None, go body) ] }
          | Conditional { by; relation; reading; condition; consequent } ->
              let condition = go condition in
              let consequent = go consequent in
              Operator
                {
                  operator = Op_condition { relation; reading };
                  cue = words by;
                  branches = [ (Some "condition", condition); (Some "consequent", consequent) ];
                }
        in
        go scope
      in
      let claims =
        List.map
          (fun (cl : Compose.claim) -> { readings = List.map reading cl.readings })
          composition.claims
      in
      (* Safety net: a frame that no tree reached is still shown. *)
      let seen = List.concat_map (fun cl -> List.concat_map shown cl.readings) claims in
      let missed =
        List.map (fun t -> { readings = [ t ] }) (loose ~hidden:(fun _ -> false) ~placed:seen)
      in
      let missed = if List.length seen = List.length c.frames then [] else missed in
      {
        view;
        source;
        proposed = true;
        claims = claims @ missed;
        coverage = Some composition.coverage;
        sentence = Clause.of_sentence r;
      }
  | _ ->
      let structure = match view with Full -> c.structure | _ -> None in
      let placed = match structure with None -> [] | Some s -> frames_under s in
      (* Restrictions shown on an operator line, so not repeated under a frame. *)
      let claimed = ref [] in
      let hidden (q : Model.qualifier) = List.exists (Id.Qualifier.equal q.qualifier_id) !claimed in
      let claim kind (s : Model.structure) =
        let beneath = frames_under s in
        let candidates =
          List.filter
            (fun (q : Model.qualifier) ->
              String.equal q.qualifier_kind kind
              && (not (hidden q))
              && match q.target with Frame f -> mem f beneath | Qualifier _ -> false)
            qualifiers
        in
        match candidates with
        | [ q ] ->
            claimed := q.qualifier_id :: !claimed;
            Some q
        | _ -> None
      in
      let rec tree (s : Model.structure) : t =
        let unary operator kind child =
          let cue = claim kind s in
          Operator { operator; cue; branches = [ (None, tree child) ] }
        in
        match s.node with
        | Frame_ref id -> (
            match Record.frame r id with
            | Some f -> statement ~hidden ~placed [] f
            | None -> Reference id)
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
      let roots = main @ loose ~hidden ~placed in
      {
        view;
        source;
        proposed = structure <> None;
        claims = List.map (fun t -> { readings = [ t ] }) roots;
        coverage = None;
        sentence = None;
      }
