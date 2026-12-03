open Model

let candidate ?(prefix = "") ~record ~paragraph ~target_span (c : candidate) =
  let ds = ref [] in
  let err code path msg =
    ds := Diagnostic.error ~record ~code ~path:(prefix ^ path) msg :: !ds
  in
  let span_ok path (s : Text.span) =
    if Text.valid_span paragraph s then true
    else (
      err "span.out_of_range" path
        (Printf.sprintf
           "[%d,%d) is empty or outside the %d code points of the paragraph"
           s.start s.stop (Text.length paragraph));
      false)
  in
  let evidence path (e : evidence) =
    let oks =
      List.mapi
        (fun i s -> span_ok (Printf.sprintf "%s.spans[%d]" path i) s)
        e.spans
    in
    if List.for_all Fun.id oks then
      let rec ascending = function
        | (a : Text.span) :: ((b : Text.span) :: _ as tl) ->
            a.stop <= b.start && ascending tl
        | _ -> true
      in
      if not (ascending e.spans) then
        err "span.order" path "spans must be ascending and must not overlap"
      else
        (* Observed convention in v0.11: the words of a discontinuous phrase
           are its slices joined by one space. *)
        let joined =
          String.concat " " (List.filter_map (Text.slice paragraph) e.spans)
        in
        if not (String.equal joined e.text) then
          err "span.text_mismatch" path
            (Printf.sprintf "reported %s but the source has %s"
               (Json.quote e.text) (Json.quote joined))
  in
  ignore (span_ok "target_span" target_span);
  evidence "candidate.evidence" c.target_evidence;
  let duplicates what ids =
    let rec go = function
      | a :: (b :: _ as tl) -> if String.equal a b then a :: go tl else go tl
      | _ -> []
    in
    List.iter
      (fun id ->
        err "id.duplicate" "candidate"
          (Printf.sprintf "%s id %s is used more than once in this record" what id))
      (List.sort_uniq String.compare (go (List.sort String.compare ids)))
  in
  duplicates "frame" (List.map (fun f -> (f.frame_id :> string)) c.frames);
  duplicates "qualifier"
    (List.map (fun q -> (q.qualifier_id :> string)) c.qualifiers);
  let is_frame id = List.exists (fun f -> Id.Frame.equal f.frame_id id) c.frames in
  let find_qualifier id =
    List.find_opt (fun q -> Id.Qualifier.equal q.qualifier_id id) c.qualifiers
  in
  let frame_ref path (id : Id.Frame.t) =
    if not (is_frame id) then
      err "ref.dangling" path
        (Printf.sprintf "no frame %s in this record" (id :> string))
  in
  let strings ids = String.concat ", " (List.map Id.Qualifier.to_string ids) in
  List.iteri
    (fun i f ->
      let p = Printf.sprintf "candidate.frames[%d]" i in
      evidence (p ^ ".predicate") f.predicate.anchor;
      List.iteri
        (fun j (ro : role) ->
          evidence (Printf.sprintf "%s.roles[%d].phrase" p j) ro.phrase)
        f.roles;
      List.iteri
        (fun j id ->
          if find_qualifier id = None then
            err "ref.dangling"
              (Printf.sprintf "%s.qualifier_ids[%d]" p j)
              (Printf.sprintf "no qualifier %s in this record" (id :> string)))
        f.qualifier_ids;
      let targeting =
        List.filter_map
          (fun q ->
            match q.target with
            | Frame id when Id.Frame.equal id f.frame_id -> Some q.qualifier_id
            | _ -> None)
          c.qualifiers
      in
      if
        List.sort Id.Qualifier.compare f.qualifier_ids
        <> List.sort Id.Qualifier.compare targeting
      then
        err "ref.inconsistent" (p ^ ".qualifier_ids")
          (Printf.sprintf
             "frame %s lists [%s] but the qualifiers targeting it are [%s]"
             (f.frame_id :> string)
             (strings f.qualifier_ids) (strings targeting)))
    c.frames;
  List.iteri
    (fun i q ->
      let p = Printf.sprintf "candidate.qualifiers[%d]" i in
      evidence (p ^ ".cue") q.cue;
      Option.iter (frame_ref (p ^ ".condition")) q.condition;
      match q.target with
      | Frame id -> frame_ref (p ^ ".target") id
      | Qualifier id ->
          (* Follow qualifier -> qualifier targets. A chain longer than the
             number of qualifiers has revisited one. *)
          let rec walk (id : Id.Qualifier.t) steps =
            if steps > List.length c.qualifiers then
              err "ref.cycle" (p ^ ".target")
                (Printf.sprintf "qualifier %s reaches itself through targets"
                   (q.qualifier_id :> string))
            else
              match find_qualifier id with
              | None ->
                  if steps = 0 then
                    err "ref.dangling" (p ^ ".target")
                      (Printf.sprintf "no qualifier %s in this record"
                         (id :> string))
              | Some next -> (
                  match next.target with
                  | Qualifier id' -> walk id' (steps + 1)
                  | Frame _ -> ())
          in
          walk id 0)
    c.qualifiers;
  let rec structure path (s : structure) =
    match s.node with
    | Frame_ref id -> frame_ref (path ^ ".frame") id
    | Negation child | Default child | Modal { child; _ } ->
        structure (path ^ ".child") child
    | Conditional { condition; consequent; _ } ->
        structure (path ^ ".condition") condition;
        structure (path ^ ".consequent") consequent
    | Opaque _ -> ()
  in
  Option.iter (structure "candidate.structure") c.structure;
  List.rev !ds
