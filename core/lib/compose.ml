type unused =
  | Not_decided
  | Not_a_scope_cue
  | Several_of_a_kind
  | Order_undecided
  | Modal_without_force
  | No_condition_frame
  | Unknown_relation
  | Not_reached

type claim = { root : Id.Frame.t; readings : Scope.t list }

type gap =
  | Nothing_extracted
  | Residual of int
  | Extractor_reports_gaps
  | Several_readings
  | Unconnected_frames

type coverage = Whole | Partial of gap list

type t = {
  claims : claim list;
  residual : (Id.Qualifier.t * unused) list;
  coverage : coverage;
}

let of_record (r : Record.t) : t =
  let c = r.candidate in
  let residual = ref [] in
  let is_left id = List.exists (fun (id', _) -> Id.Qualifier.equal id id') !residual in
  let leave (q : Model.qualifier) why =
    if not (is_left q.qualifier_id) then residual := (q.qualifier_id, why) :: !residual
  in
  List.iter
    (fun (q : Model.qualifier) ->
      match (q.interpretation, q.action) with
      | (Unresolved | Other_interpretation _), _ -> leave q Not_decided
      | Supported, Words_only -> leave q Not_a_scope_cue
      | Supported, _ -> ())
    c.qualifiers;
  (* Decided cues on frame [f], selected and unpacked by [pick]. *)
  let cues f pick =
    List.filter_map
      (fun (q : Model.qualifier) ->
        if q.interpretation = Supported && q.target = Model.Frame f then
          Option.map (fun x -> (q, x)) (pick q)
        else None)
      c.qualifiers
  in
  (* R6: exactly one cue of a kind is usable; several are all left. *)
  let one found =
    match found with
    | [] -> None
    | [ x ] -> Some x
    | many ->
        List.iter (fun (q, _) -> leave q Several_of_a_kind) many;
        None
  in
  let negation f =
    one (cues f (fun q -> match q.action with Negation_cue -> Some () | _ -> None))
  in
  let modal f =
    match
      one
        (cues f (fun q ->
             match q.action with
             | Modal_cue { force; order } -> Some (force, order)
             | _ -> None))
    with
    | Some (q, (None, _)) ->
        leave q Modal_without_force;
        None
    | Some (q, (Some force, order)) -> Some (q, force, order)
    | None -> None
  in
  let default f =
    one (cues f (fun q -> match q.action with Default_cue -> Some () | _ -> None))
  in
  let conditions f =
    cues f (fun q -> match q.action with Condition_cue relation -> Some relation | _ -> None)
  in
  (* Negations and modals on [f] that the extractor could not decide. *)
  let undecided f =
    List.filter
      (fun (q : Model.qualifier) ->
        q.target = Model.Frame f
        && q.interpretation <> Supported
        && match q.action with Negation_cue | Modal_cue _ -> true | _ -> false)
      c.qualifiers
  in
  (* R8: a lone undecided "may". *)
  let ambiguous_may f =
    match undecided f with
    | [ ({ action = Modal_cue _; _ } as q) ]
      when String.equal (String.lowercase_ascii q.cue.text) "may" ->
        Some q
    | _ -> None
  in
  (* R7. *)
  let blocked f = undecided f <> [] && ambiguous_may f = None in
  let leave_scope_cues f =
    List.iter
      (fun (q : Model.qualifier) ->
        if q.interpretation = Supported && q.target = Model.Frame f then
          match q.action with
          | Negation_cue | Modal_cue _ | Default_cue | Condition_cue _ -> leave q Order_undecided
          | Modifier | Words_only -> ())
      c.qualifiers
  in
  (* R1 to R4: everything on one frame except conditions. *)
  let local f : Scope.t list =
    let atom = Scope.Atom f in
    let by (q : Model.qualifier) = q.qualifier_id in
    if blocked f then (
      leave_scope_cues f;
      [ atom ])
    else
    let inner =
      match (ambiguous_may f, negation f, modal f) with
      | Some m, None, None ->
          [
            Scope.Modal { by = by m; force = "possibility"; body = atom };
            Scope.Modal { by = by m; force = "permission"; body = atom };
          ]
      | Some m, Some (n, ()), None ->
          [
            Scope.Modal
              { by = by m; force = "possibility"; body = Not { by = by n; body = atom } };
            Scope.Not
              { by = by n; body = Modal { by = by m; force = "permission"; body = atom } };
          ]
      | Some _, _, Some _ -> [ atom ]
      | None, negation, modal -> (
      match (negation, modal) with
      | None, None -> [ atom ]
      | Some (n, ()), None -> [ Scope.Not { by = by n; body = atom } ]
      | None, Some (m, force, _) -> [ Scope.Modal { by = by m; force; body = atom } ]
      | Some (n, ()), Some (m, force, order) -> (
          let modal_outside =
            Scope.Modal { by = by m; force; body = Not { by = by n; body = atom } }
          in
          let negation_outside =
            Scope.Not { by = by n; body = Modal { by = by m; force; body = atom } }
          in
          match order with
          | Some Modal_over_negation -> [ modal_outside ]
          | Some Negation_over_modal -> [ negation_outside ]
          | None -> [ modal_outside; negation_outside ]))
    in
    match default f with
    | Some (d, ()) -> List.map (fun body -> Scope.Default { by = by d; body }) inner
    | None -> inner
  in
  (* R5. *)
  let claim f : Scope.t list =
    let consequents = local f in
    match one (conditions f) with
    | None -> consequents
    | Some (q, relation) -> (
        match (q.condition, Scope.reading_of_relation relation) with
        | None, _ ->
            leave q No_condition_frame;
            consequents
        | Some cf, _ when Id.Frame.equal cf f ->
            leave q No_condition_frame;
            consequents
        | _, None ->
            leave q Unknown_relation;
            consequents
        | Some cf, _ when blocked f || blocked cf ->
            leave q Order_undecided;
            leave_scope_cues cf;
            consequents
        | Some cf, Some reading ->
            List.concat_map
              (fun consequent ->
                List.map
                  (fun condition ->
                    Scope.Conditional
                      { by = q.qualifier_id; relation; reading; condition; consequent })
                  (local cf))
              consequents)
  in
  let is_condition f =
    List.exists
      (fun (q : Model.qualifier) ->
        match q.condition with Some cf -> Id.Frame.equal cf f | None -> false)
      c.qualifiers
  in
  let roots =
    match List.filter (fun (f : Model.frame) -> not (is_condition f.frame_id)) c.frames with
    | [] -> ( match c.frames with f :: _ -> [ f ] | [] -> [])
    | roots -> roots
  in
  let claims =
    List.map (fun (f : Model.frame) -> { root = f.frame_id; readings = claim f.frame_id }) roots
  in
  (* Any decided scope cue that no tree uses is accounted for here. *)
  let used =
    List.concat_map (fun cl -> List.concat_map Scope.qualifiers cl.readings) claims
  in
  List.iter
    (fun (q : Model.qualifier) ->
      match (q.interpretation, q.action) with
      | Supported, (Negation_cue | Modal_cue _ | Default_cue | Condition_cue _)
        when not (List.exists (Id.Qualifier.equal q.qualifier_id) used) ->
          leave q Not_reached
      | _ -> ())
    c.qualifiers;
  (* A cue that ended up in a tree (R8) is not left over. *)
  let residual =
    List.filter_map
      (fun (q : Model.qualifier) ->
        if List.exists (Id.Qualifier.equal q.qualifier_id) used then None
        else List.find_opt (fun (id, _) -> Id.Qualifier.equal id q.qualifier_id) !residual)
      c.qualifiers
  in
  let gaps =
    List.concat
      [
        (if c.frames = [] then [ Nothing_extracted ] else []);
        (if residual <> [] then [ Residual (List.length residual) ] else []);
        (if c.status <> Pattern_covered then [ Extractor_reports_gaps ] else []);
        (if List.exists (fun cl -> List.length cl.readings > 1) claims then [ Several_readings ]
         else []);
        (if List.length claims > 1 then [ Unconnected_frames ] else []);
      ]
  in
  { claims; residual; coverage = (if gaps = [] then Whole else Partial gaps) }

type agreement = Same | Different | No_proposal

let agreement (r : Record.t) =
  match r.candidate.structure with
  | None -> No_proposal
  | Some proposal -> (
      match (of_record r).claims with
      | [ { readings = [ composed ]; _ } ]
        when Scope.shape composed = Scope.shape_of_proposal proposal ->
          Same
      | _ -> Different)
