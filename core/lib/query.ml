type request = Keyword of string | Predicate of string | Record of string

type location =
  | Predicate_of of Id.Frame.t
  | Role_of of Id.Frame.t * string
  | Cue_of of Id.Qualifier.t
  | Read_predicate of Clause.origin * string
  | Sentence

type hit = { location : location; spans : Text.span list }
type basis = Structured | Core_read | Attached_words | Source_only

type step =
  | Under_negation
  | Under_modal of string
  | Under_default
  | As_condition of { relation : string; direction : Model.direction }
  | As_consequent of { relation : string; direction : Model.direction }

type placement = {
  frame : Id.Frame.t;
  paths : step list list;
  condition_for : Id.Qualifier.t list;
  independent : bool;
}

type result = { position : int; record : Record.t; basis : basis; hits : hit list }

type response = {
  request : request;
  results : result list;
  neighbours : Id.Record.t list;
  searched : int;
  problem : string option;
  restricted_by : string option;
}

(* Every path from the root of a structure to a reference to [id]. *)
let rec paths_to id (s : Model.structure) : step list list =
  let under step child = List.map (fun p -> step :: p) (paths_to id child) in
  match s.node with
  | Frame_ref f -> if Id.Frame.equal f id then [ [] ] else []
  | Negation c -> under Under_negation c
  | Default c -> under Under_default c
  | Modal { force; child } -> under (Under_modal force) child
  | Conditional { relation; direction; condition; consequent; _ } ->
      under (As_condition { relation; direction }) condition
      @ under (As_consequent { relation; direction }) consequent
  | Opaque _ -> []

let placements (r : Record.t) =
  let c = r.candidate in
  List.map
    (fun (f : Model.frame) ->
      {
        frame = f.frame_id;
        paths = (match c.structure with None -> [] | Some s -> paths_to f.frame_id s);
        condition_for =
          List.filter_map
            (fun (q : Model.qualifier) ->
              match q.condition with
              | Some id when Id.Frame.equal id f.frame_id -> Some q.qualifier_id
              | _ -> None)
            c.qualifiers;
        independent = f.independent_assertion;
      })
    c.frames

(* A phrase can run across two extracted parts ("release memory": predicate
   then object), so the test is overlap, not containment. *)
let covers (e : Model.evidence) (s : Text.span) =
  List.exists (fun (x : Text.span) -> x.start < s.stop && s.start < x.stop) e.spans

let inside (outer : Text.span) (s : Text.span) = outer.start <= s.start && s.stop <= outer.stop

(* Every extracted part of the record whose words overlap the span, or
   [Sentence] when none does. *)
let overlaps (spans : Text.span list) (s : Text.span) =
  List.exists (fun (x : Text.span) -> x.start < s.stop && s.start < x.stop) spans

let locate clauses (r : Record.t) (s : Text.span) : location list =
  let c = r.candidate in
  let in_frames =
    List.concat_map
      (fun (f : Model.frame) ->
        (if covers f.predicate.anchor s then [ Predicate_of f.frame_id ] else [])
        @ List.filter_map
            (fun (ro : Model.role) ->
              if covers ro.phrase s then Some (Role_of (f.frame_id, ro.role)) else None)
            f.roles)
      c.frames
  in
  let in_cues =
    List.filter_map
      (fun (q : Model.qualifier) ->
        if covers q.cue s then Some (Cue_of q.qualifier_id) else None)
      c.qualifiers
  in
  let in_read =
    List.concat_map
      (fun (origin, link) ->
        List.filter_map
          (fun (lemma, anchor) ->
            if overlaps anchor s then Some (Read_predicate (origin, lemma)) else None)
          (Clause.predicates link))
      clauses
  in
  match in_frames @ in_cues @ in_read with [] -> [ Sentence ] | found -> found

let basis_of (r : Record.t) hits =
  let decided id =
    match Record.qualifier r id with
    | Some q -> q.interpretation = Model.Supported
    | None -> false
  in
  if
    List.exists
      (fun h ->
        match h.location with
        | Predicate_of _ | Role_of _ -> true
        | Cue_of id -> decided id
        | Read_predicate _ | Sentence -> false)
      hits
  then Structured
  else if List.exists (fun h -> match h.location with Read_predicate _ -> true | _ -> false) hits
  then Core_read
  else if List.exists (fun h -> match h.location with Cue_of _ -> true | _ -> false) hits then
    Attached_words
  else Source_only

let rank = function Structured -> 0 | Core_read -> 1 | Attached_words -> 2 | Source_only -> 3

let order results =
  List.stable_sort
    (fun a b -> compare (rank a.basis, a.position) (rank b.basis, b.position))
    results

let restricted (r : Record.t) kind frame =
  List.exists
    (fun (q : Model.qualifier) ->
      (match q.target with Frame id -> Id.Frame.equal id frame | Qualifier _ -> false)
      &&
      if kind = "unresolved" then q.interpretation <> Model.Supported
      else
        q.interpretation = Model.Supported
        && (String.equal q.qualifier_kind kind
           ||
           match (kind, q.action) with
           | "negation", Negation_cue
           | "modal", Modal_cue _
           | "default", Default_cue
           | "condition", Condition_cue _ -> true
           | _ -> false))
    r.candidate.qualifiers

let frame_of_hit (r : Record.t) (h : hit) =
  match h.location with
  | Predicate_of id | Role_of (id, _) -> Some id
  | Cue_of q -> (
      match Record.qualifier r q with Some { target = Frame id; _ } -> Some id | _ -> None)
  | Read_predicate _ | Sentence -> None

let passes kind (res : result) =
  let r = res.record in
  let frames =
    match res.hits with
    | [] -> List.map (fun (f : Model.frame) -> f.frame_id) r.candidate.frames
    | hits -> List.filter_map (frame_of_hit r) hits
  in
  List.exists (restricted r kind) frames

let run ?(derived = true) ?restricted_by collection index request =
  let respond ?problem ?(neighbours = []) results =
    let results =
      match restricted_by with
      | None -> results
      | Some kind -> List.filter (passes kind) results
    in
    {
      request;
      results = order results;
      neighbours;
      searched = Collection.size collection;
      problem;
      restricted_by;
    }
  in
  match request with
  | Record id -> (
      let id = Id.Record.of_string id in
      match Collection.position collection id with
      | Some p ->
          respond
            (let record = Collection.get collection p in
             let basis = if record.candidate.frames = [] then Source_only else Structured in
             [ { position = p; record; basis; hits = [] } ])
      | None -> respond [])
  | Predicate lemma ->
      if Index.normalize_lemma lemma = "" then respond ~problem:"empty predicate" []
      else
        let found = Index.frames_with_lemma index lemma in
        let read = if derived then Index.read_with_lemma index lemma else [] in
        let wanted = Index.normalize_lemma lemma in
        respond
          (List.map
             (fun p ->
               let r = Collection.get collection p in
               let in_frames =
                 List.filter_map
                   (fun (p', id) ->
                     if p' <> p then None
                     else
                       Option.map
                         (fun (f : Model.frame) ->
                           { location = Predicate_of id; spans = f.predicate.anchor.spans })
                         (Record.frame r id))
                   found
               in
               let in_read =
                 if not (List.exists (fun (p', _) -> p' = p) read) then []
                 else
                   List.concat_map
                     (fun (origin, link) ->
                       List.filter_map
                         (fun (l, anchor) ->
                           if String.equal (Index.normalize_lemma l) wanted then
                             Some { location = Read_predicate (origin, l); spans = anchor }
                           else None)
                         (Clause.predicates link))
                     (Index.clauses index p)
               in
               {
                 position = p;
                 record = r;
                 basis = (if in_frames <> [] then Structured else Core_read);
                 hits = in_frames @ in_read;
               })
             (List.sort_uniq compare (List.map fst found @ List.map fst read)))
  | Keyword phrase -> (
      match Tokens.words phrase with
      | [] -> respond ~problem:"no words to search for" []
      | words ->
          let expanded = List.map (fun w -> (w, Index.expand index w)) words in
          let test (w, forms) (tok : Tokens.token) =
            String.equal tok.word w || List.mem tok.lemma forms
          in
          (* Records containing each keyword in some form; start from the
             rarest keyword, then read each candidate record. *)
          let candidates (_, forms) =
            List.sort_uniq compare (List.concat_map (Index.records_with_term index) forms)
          in
          let shortest =
            List.fold_left
              (fun best e ->
                let l = candidates e in
                match best with
                | Some b when List.compare_lengths b l <= 0 -> best
                | _ -> Some l)
              None expanded
          in
          let results, neighbours =
            List.fold_left
              (fun (results, neighbours) p ->
                let r = Collection.get collection p in
                match Tokens.occurrences r.tokens (List.map test expanded) with
                | [] -> (results, neighbours)
                | spans -> (
                    (* Only occurrences inside the sentence this record is about. *)
                    match List.filter (inside r.target_span) spans with
                    | [] -> (results, r.id :: neighbours)
                    | spans ->
                        let clauses = if derived then Index.clauses index p else [] in
                        let hits =
                          List.concat_map
                            (fun s ->
                              List.map
                                (fun location -> { location; spans = [ s ] })
                                (locate clauses r s))
                            spans
                        in
                        ( { position = p; record = r; basis = basis_of r hits; hits } :: results,
                          neighbours )))
              ([], [])
              (Option.value shortest ~default:[])
          in
          respond ~neighbours:(List.rev neighbours) (List.rev results))
