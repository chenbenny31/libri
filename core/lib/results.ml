let format_name = "libri-query-results"
let export_format_name = "libri-record-export"
let version = 2

type query = { id : string; request : Query.request; restricted_by : string option }

let s x : Json.t = `String x
let opt f = function None -> `Null | Some x -> f x
let fid (id : Id.Frame.t) = s (id :> string)
let qid (id : Id.Qualifier.t) = s (id :> string)

let spans (l : Text.span list) : Json.t =
  `List (List.map (fun (x : Text.span) -> `List [ `Int x.start; `Int x.stop ]) l)

let phrase (e : Model.evidence) = [ ("text", s e.text); ("spans", spans e.spans) ]

(* What the extractor wrote on an object and the core stores without
   interpreting, passed on verbatim so that nothing it said is lost between
   the bundle and the scorer. Only in the full view: an ablated view must
   not carry scope in through a side field. *)
let passed_on ~fields (extra : Model.extra) =
  if fields && extra <> [] then [ ("extractor_fields", `Assoc extra) ] else []

let frame ~fields (f : Model.frame) : Json.t =
  `Assoc
    ([
      ("id", fid f.frame_id);
      ("kind", s f.frame_kind);
      ("predicate", `Assoc (("lemma", s f.predicate.lemma) :: phrase f.predicate.anchor));
      ( "participants",
        `List
          (List.map
             (fun (ro : Model.role) ->
               `Assoc
                 ((("role", s ro.role) :: phrase ro.phrase)
                 @ [
                     ("mention_type", s ro.mention_type);
                     ("reference_status", s ro.reference_status);
                   ]
                 @ passed_on ~fields ro.role_extra))
             f.roles) );
      ("subject_status", s f.subject_status);
      ("independent_statement", `Bool f.independent_assertion);
    ]
    @ passed_on ~fields f.frame_extra)

let core_reading (x : Refine.t option) : Json.t =
  match x with
  | None -> `Null
  | Some x ->
      `Assoc
        [
          ("kind", s (Refine.kind_name x.kind));
          ("relation", opt s (Refine.relation x.kind));
          ("marker", s x.marker);
          ("rule", s x.rule);
        ]

let phrase_of (p : Clause.phrase) : Json.t =
  `Assoc [ ("label", s p.label); ("text", s p.text); ("spans", spans p.spans) ]

(* A clause the core read inside undecided words, or the words handed back
   with the reason. Exactly one of "read" and "left_as_written" is set. *)
let rec core_clause (l : Clause.link) : Json.t =
  `Assoc
    [
      ("joiner", opt s l.joiner);
      ("relation", core_reading l.reading);
      ("text", s l.text);
      ("spans", spans l.spans);
      ("outside_attached_words", `Bool l.beyond_cue);
      ( "read",
        match l.body with
        | Words _ -> `Null
        | Read c ->
            `Assoc
              [
                ("predicate", `Assoc [ ("lemma", s c.lemma); ("spans", spans c.anchor) ]);
                ("passive", `Bool c.passive);
                ("auxiliaries_as_written", `List (List.map s c.auxiliaries));
                ("negated_by", opt s c.negation);
                ("participants", `List (List.map phrase_of c.participants));
                ("modifiers", `List (List.map phrase_of c.modifiers));
                ("clauses", `List (List.map core_clause c.joined));
              ] );
      ( "left_as_written",
        match l.body with
        | Read _ -> `Null
        | Words reason ->
            `Assoc
              [
                ("reason", s (Clause.reason_code reason));
                ("detail", s (Clause.reason_text reason));
              ] );
    ]

let rec composed (x : Scope.t) : Json.t =
  match x with
  | Atom id -> `Assoc [ ("frame", fid id) ]
  | Not { by; body } ->
      `Assoc [ ("operator", s "negation"); ("by", qid by); ("child", composed body) ]
  | Default { by; body } ->
      `Assoc [ ("operator", s "default"); ("by", qid by); ("child", composed body) ]
  | Modal { by; force; body } ->
      `Assoc
        [ ("operator", s "modal"); ("force", s force); ("by", qid by); ("child", composed body) ]
  | Conditional { by; relation; reading; condition; consequent } ->
      `Assoc
        [
          ("operator", s "conditional");
          ("relation", s relation);
          ("reading", s (match reading with Guard -> "guard" | Necessary -> "necessary"));
          ("by", qid by);
          ("condition", composed condition);
          ("consequent", composed consequent);
        ]

let restriction ?reading ?clause ~fields (q : Model.qualifier) : Json.t =
  `Assoc
    ([ ("id", qid q.qualifier_id); ("kind", s q.qualifier_kind) ]
    @ phrase q.cue
    @ [
        ( "applies_to",
          match q.target with
          | Frame id -> `Assoc [ ("frame", fid id) ]
          | Qualifier id -> `Assoc [ ("restriction", qid id) ] );
        ("condition_frame", opt fid q.condition);
        ("interpretation", s (Model.interpretation_to_string q.interpretation));
      ]
    @ (match reading with Some x -> [ ("core_reading", core_reading x) ] | None -> [])
    @ (match clause with Some l -> [ ("core_clause", core_clause l) ] | None -> [])
    @ passed_on ~fields q.qualifier_extra
    @
    match q.action with
    | Modal_cue { force; order } ->
        [
          ("modal_force", opt s force);
          ( "order_with_negation",
            opt
              (fun o ->
                s
                  (match o with
                  | Model.Modal_over_negation -> "modal_over_negation"
                  | Model.Negation_over_modal -> "negation_over_modal"))
              order );
        ]
    | _ -> [])

let rec structure (x : Model.structure) : Json.t =
  match x.node with
  | Frame_ref id -> `Assoc [ ("frame", fid id) ]
  | Negation c -> `Assoc [ ("operator", s "negation"); ("child", structure c) ]
  | Default c -> `Assoc [ ("operator", s "default"); ("child", structure c) ]
  | Modal { force; child } ->
      `Assoc [ ("operator", s "modal"); ("force", s force); ("child", structure child) ]
  | Conditional { relation; direction; condition; consequent; asserts_occurrence } ->
      `Assoc
        [
          ("operator", s "conditional");
          ("relation", s relation);
          ( "direction",
            match direction with
            | Direction_not_stated -> `Null
            | d -> s (Model.direction_to_string d) );
          ("condition", structure condition);
          ("consequent", structure consequent);
          ("asserts_occurrence", opt (fun b -> `Bool b) asserts_occurrence);
        ]
  | Opaque kind -> `Assoc [ ("operator", s "other"); ("kind", s kind) ]

let statement ?(source = Chain.Core) view (r : Record.t) : Json.t =
  let c = r.candidate in
  let fields = view = Chain.Full in
  let one (q : Model.qualifier) =
    match source with
    | Chain.Core ->
        restriction ~reading:(Refine.restriction r q) ?clause:(Clause.of_restriction r q)
          ~fields q
    | Chain.Extractor -> restriction ~fields q
  in
  `Assoc
    ([
       ("frames", `List (List.map (frame ~fields) c.frames));
       ("restrictions", `List (List.map one (List.filter (Chain.kept view) c.qualifiers)));
       (* What the extractor proposed, whichever source is shown. *)
       ( "structure",
         match (view, c.structure) with Chain.Full, Some x -> structure x | _ -> `Null );
     ]
    @ passed_on ~fields c.candidate_extra
    @
    match (source, view) with
    | Chain.Core, Chain.Full ->
        let comp = Compose.of_record r in
        [
          ( "composed",
            `Assoc
              [
                ( "claims",
                  `List
                    (List.map
                       (fun (cl : Compose.claim) ->
                         `Assoc [ ("readings", `List (List.map composed cl.readings)) ])
                       comp.claims) );
                ("whole_sentence", `Bool (comp.coverage = Whole));
                (* Only for a sentence the extractor produced no frame for. *)
                ( "core_sentence",
                  match Clause.of_sentence r with Some l -> core_clause l | None -> `Null );
                ( "not_composed",
                  `List (List.map (fun ((id : Id.Qualifier.t), _) -> qid id) comp.residual) );
              ] );
        ]
    | _ -> [])

let basis : Query.basis -> string = function
  | Structured -> "structured"
  | Core_read -> "core_read"
  | Attached_words -> "attached_words"
  | Source_only -> "source_only"

let hit (r : Record.t) (h : Query.hit) : Json.t =
  let text = String.concat " " (List.filter_map (Text.slice r.paragraph) h.spans) in
  `Assoc
    ([ ("text", s text); ("spans", spans h.spans) ]
    @
    match h.location with
    | Predicate_of id -> [ ("in", s "predicate"); ("frame", fid id) ]
    | Role_of (id, role) -> [ ("in", s "participant"); ("frame", fid id); ("role", s role) ]
    | Cue_of id ->
        [
          ("in", s "restriction");
          ("restriction", qid id);
          ( "interpretation",
            opt
              (fun (q : Model.qualifier) -> s (Model.interpretation_to_string q.interpretation))
              (Record.qualifier r id) );
        ]
    | Read_predicate (origin, lemma) ->
        [
          ("in", s "core_clause_predicate");
          ("lemma", s lemma);
          ( "restriction",
            match origin with Restriction id -> qid id | Whole_sentence -> `Null );
        ]
    | Sentence -> [ ("in", s "sentence") ])

(* Everything about one record that does not depend on a query. *)
let about ?source ?(hits = []) view (r : Record.t) =
  let c = r.candidate in
  let shown = List.filter (Chain.kept view) c.qualifiers in
  let undecided (q : Model.qualifier) = q.interpretation <> Model.Supported in
  ( [
      ("runtime_status", s r.runtime_status);
      ("extraction_status", s (Model.status_to_string c.status));
      (* Set when the extractor failed on the record. Then there is no
         statement, and "sentence" is the whole input unless the extractor
         had confirmed a sentence before it failed. *)
      ( "failure",
        opt
          (fun (f : Model.failure) ->
            `Assoc
              [
                ("type", s f.error_type);
                ("message", s f.message);
                ( "stands_for",
                  s
                    (match f.stands_for with
                    | Validated_sentence -> "sentence"
                    | Whole_input -> "whole_input") );
              ])
          r.failure );
      (* The extractor's own claim, read off its output; not a judgment. *)
      ( "extractor_reports_complete",
        `Bool (c.status = Model.Pattern_covered && not (List.exists undecided c.qualifiers)) );
      ("unresolved_restrictions", `Int (List.length (List.filter undecided shown)));
      ( "source",
        match List.assoc_opt "source" r.input_extra with Some j -> j | None -> `Null );
      ( "sentence",
        `Assoc
          [
            ("text", s (Record.sentence r));
            ("span", `List [ `Int r.target_span.start; `Int r.target_span.stop ]);
          ] );
      ("paragraph_sha256", s (Sha256.hex (Text.to_string r.paragraph)));
    ],
    [
      ("statement", statement ?source view r);
      ("rendered", s (Inspect.tree ~view ?source ~hits r));
    ] )

let result ?source view (res : Query.result) : Json.t =
  let r = res.record in
  let hits = List.map (fun (h : Query.hit) -> h.location) res.hits in
  let head, tail = about ?source ~hits view r in
  `Assoc
    ([ ("record", s (r.id :> string)); ("basis", s (basis res.basis)) ]
    @ head
    @ [ ("matches", `List (List.map (hit r) res.hits)) ]
    @ tail)

let view_name : Chain.view -> string = function
  | Full -> "full"
  | Without_kinds _ -> "scope_removed"
  | Frames_only -> "frames_only"

let scope_source : Chain.source -> string = function Core -> "core" | Extractor -> "extractor"

let count_by f xs : Json.t =
  let tally =
    List.fold_left
      (fun acc x ->
        let k = f x in
        (k, 1 + Option.value (List.assoc_opt k acc) ~default:0) :: List.remove_assoc k acc)
      [] xs
  in
  `Assoc (List.map (fun (k, n) -> (k, `Int n)) (List.sort compare tally))

let milliseconds x : Json.t = `Float (Float.round (x *. 1e7) /. 1e4)

let time_query ~derived rt (q : query) runs : Json.t =
  let samples =
    List.init runs (fun _ ->
        let t0 = Unix.gettimeofday () in
        ignore (Runtime.query ~derived ?restricted_by:q.restricted_by rt q.request);
        Unix.gettimeofday () -. t0)
    |> List.sort compare
  in
  `Assoc
    [
      ("median", milliseconds (List.nth samples (runs / 2)));
      ("min", milliseconds (List.hd samples));
      ("max", milliseconds (List.nth samples (runs - 1)));
      ("runs", `Int runs);
    ]

let run ?timing ?(source = Chain.Core) ~view rt (queries : query list) : Json.t =
  let c = Runtime.collection rt in
  (* The extractor-only answer does not count what the core read. *)
  let derived = source = Chain.Core in
  let one (q : query) : Json.t =
    let resp = Runtime.query ~derived ?restricted_by:q.restricted_by rt q.request in
    let kind, text =
      match q.request with
      | Keyword t -> ("keyword", t)
      | Predicate t -> ("predicate", t)
      | Record t -> ("record", t)
    in
    `Assoc
      ([ ("id", s q.id); ("kind", s kind); ("text", s text); ("with", opt s q.restricted_by) ]
      @ (match q.request with
        | Keyword t ->
            (* Which written forms and lemmas the keyword was allowed to match. *)
            [
              ( "forms",
                `List
                  (List.map
                     (fun w -> `List (List.map s (Runtime.forms rt w)))
                     (Tokens.words t)) );
            ]
        | _ -> [])
      @ [
          ("problem", opt s resp.problem);
          ("searched", `Int resp.searched);
          ("matched", `Int (List.length resp.results));
          ("by_basis", count_by (fun (r : Query.result) -> basis r.basis) resp.results);
          ( "neighbouring_sentence_only",
            `List (List.map (fun (id : Id.Record.t) -> s (id :> string)) resp.neighbours) );
        ]
      @ (match timing with
        | Some runs when runs > 0 -> [ ("latency_ms", time_query ~derived rt q runs) ]
        | _ -> [])
      @ [ ("results", `List (List.map (result ~source view) resp.results)) ])
  in
  `Assoc
    [
      ("format", s format_name);
      ("version", `Int version);
      ("view", s (view_name view));
      (* Whose scope the statements carry: the extractor's as emitted, or the
         core's composition and readings on top of it. *)
      ("scope_source", s (scope_source source));
      ( "removed_restriction_kinds",
        match view with
        | Without_kinds kinds -> `List (List.map s kinds)
        | Full | Frames_only -> `Null );
      ( "offsets",
        `Assoc
          [
            ("unit", s "unicode_code_point");
            ("interval", s "half_open");
            ("relative_to", s "the record's paragraph, the extractor's input.text");
          ] );
      ( "collection",
        `Assoc
          [
            ("records", `Int (Collection.size c));
            ( "by_extraction_status",
              count_by
                (fun (r : Record.t) -> Model.status_to_string r.candidate.status)
                (Collection.records c) );
            ( "bundles",
              `List
                (List.map
                   (fun (b : Model.bundle) ->
                     `Assoc
                       [
                         ("stable_digest", s b.stable_digest);
                         ("schema_version", s b.schema_version);
                         ("rule_version", s b.rule_version);
                       ])
                   (Collection.bundles c)) );
          ] );
      ("queries", `List (List.map one queries));
    ]

let to_string j = Yojson.Safe.pretty_to_string j ^ "\n"

let export ?(source = Chain.Core) ~view rt =
  let b = Buffer.create 65536 in
  List.iter
    (fun (r : Record.t) ->
      let head, tail = about ~source view r in
      let line : Json.t =
        `Assoc
          ([
             ("format", s export_format_name);
             ("version", `Int version);
             ("id", s (r.id :> string));
             ("view", s (view_name view));
             ("scope_source", s (scope_source source));
             ("bundle", s r.bundle_digest);
           ]
          @ head @ tail)
      in
      Buffer.add_string b (Yojson.Safe.to_string line);
      Buffer.add_char b '\n')
    (Collection.records (Runtime.collection rt));
  Buffer.contents b

let parse_queries text =
  let bad path msg = Error [ Diagnostic.error ~code:"queries.invalid" ~path msg ] in
  match Json.parse text with
  | Error m -> bad "" m
  | Ok j -> (
      let items =
        match j with
        | `Assoc kvs -> ( match List.assoc_opt "queries" kvs with Some (`List l) -> Some l | _ -> None)
        | `List l -> Some l
        | _ -> None
      in
      match items with
      | None -> bad "queries" "expected {\"queries\": [...]}"
      | Some items ->
          let parsed =
            List.mapi
              (fun i (item : Json.t) ->
                let path = Printf.sprintf "queries[%d]" i in
                match item with
                | `Assoc kvs -> (
                    let str k = match List.assoc_opt k kvs with Some (`String v) -> Some v | _ -> None in
                    let id = Option.value (str "id") ~default:(Printf.sprintf "q%d" (i + 1)) in
                    let restricted_by = str "with" in
                    match (str "keyword", str "predicate") with
                    | Some k, None -> Ok { id; request = Keyword k; restricted_by }
                    | None, Some p -> Ok { id; request = Predicate p; restricted_by }
                    | _ -> bad path "each query needs exactly one of \"keyword\" or \"predicate\"")
                | _ -> bad path "expected an object")
              items
          in
          let errors = List.concat_map (function Error ds -> ds | Ok _ -> []) parsed in
          if errors <> [] then Error errors
          else
            let queries = List.filter_map Result.to_option parsed in
            let ids = List.sort compare (List.map (fun q -> q.id) queries) in
            let rec dup = function
              | a :: (b :: _ as tl) -> if a = b then Some a else dup tl
              | _ -> None
            in
            match dup ids with
            | Some id -> bad "queries" (Printf.sprintf "query id %s is used twice" (Json.quote id))
            | None -> Ok queries)
