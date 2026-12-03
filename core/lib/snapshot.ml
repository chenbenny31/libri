open Decode

let format_name = "libri-core-snapshot"
let version = 1

(* ---- encode ---- *)

let s x : Json.t = `String x
let extra (e : Model.extra) : Json.t = `Assoc e
let span (x : Text.span) : Json.t = `List [ `Int x.start; `Int x.stop ]

let evidence (e : Model.evidence) : Json.t =
  `Assoc
    [
      ("text", s e.text);
      ("spans", `List (List.map span e.spans));
      ("word_ids", `List (List.map (fun i -> `Int i) e.word_ids));
    ]

let rec structure (x : Model.structure) : Json.t =
  let fields =
    match x.node with
    | Frame_ref id -> [ ("node", s "frame"); ("frame", s (id :> string)) ]
    | Negation c -> [ ("node", s "negation"); ("child", structure c) ]
    | Default c -> [ ("node", s "default"); ("child", structure c) ]
    | Modal { force; child } ->
        [ ("node", s "modal"); ("force", s force); ("child", structure child) ]
    | Conditional { relation; direction; condition; consequent; asserts_occurrence } ->
        [
          ("node", s "conditional");
          ("relation", s relation);
          ( "direction",
            match direction with
            | Direction_not_stated -> `Null
            | d -> s (Model.direction_to_string d) );
          ("condition", structure condition);
          ("consequent", structure consequent);
          ( "asserts_occurrence",
            match asserts_occurrence with None -> `Null | Some b -> `Bool b );
        ]
    | Opaque kind -> [ ("node", s "opaque"); ("kind", s kind) ]
  in
  `Assoc (fields @ [ ("extra", extra x.node_extra) ])

let role (r : Model.role) : Json.t =
  `Assoc
    [
      ("role", s r.role);
      ("phrase", evidence r.phrase);
      ("mention_type", s r.mention_type);
      ("reference_status", s r.reference_status);
      ("extra", extra r.role_extra);
    ]

let frame (f : Model.frame) : Json.t =
  `Assoc
    [
      ("id", s (f.frame_id :> string));
      ("kind", s f.frame_kind);
      ("lemma", s f.predicate.lemma);
      ("predicate", evidence f.predicate.anchor);
      ("roles", `List (List.map role f.roles));
      ("qualifier_ids", `List (List.map (fun (q : Id.Qualifier.t) -> s (q :> string)) f.qualifier_ids));
      ("subject_status", s f.subject_status);
      ("independent_assertion", `Bool f.independent_assertion);
      ("extra", extra f.frame_extra);
    ]

let qualifier (q : Model.qualifier) : Json.t =
  `Assoc
    [
      ("id", s (q.qualifier_id :> string));
      ("kind", s q.qualifier_kind);
      ("cue", evidence q.cue);
      ( "target",
        match q.target with
        | Frame id -> `Assoc [ ("frame", s (id :> string)) ]
        | Qualifier id -> `Assoc [ ("qualifier", s (id :> string)) ] );
      ( "action",
        let opt = function None -> `Null | Some x -> s x in
        match q.action with
        | Negation_cue -> `Assoc [ ("cue", s "negation") ]
        | Default_cue -> `Assoc [ ("cue", s "default") ]
        | Modifier -> `Assoc [ ("cue", s "modifier") ]
        | Words_only -> `Assoc [ ("cue", s "words_only") ]
        | Condition_cue relation -> `Assoc [ ("cue", s "condition"); ("relation", s relation) ]
        | Modal_cue { force; order } ->
            `Assoc
              [
                ("cue", s "modal");
                ("force", opt force);
                ( "order",
                  opt
                    (Option.map
                       (function
                         | Model.Modal_over_negation -> "modal_over_negation"
                         | Model.Negation_over_modal -> "negation_over_modal")
                       order) );
              ] );
      ( "condition",
        match q.condition with None -> `Null | Some id -> s (id :> string) );
      ("interpretation", s (Model.interpretation_to_string q.interpretation));
      ("extra", extra q.qualifier_extra);
    ]

let candidate (c : Model.candidate) : Json.t =
  `Assoc
    [
      ("status", s (Model.status_to_string c.status));
      ("reasons", `List (List.map s c.reasons));
      ("evidence", evidence c.target_evidence);
      ("structure", match c.structure with None -> `Null | Some x -> structure x);
      ("frames", `List (List.map frame c.frames));
      ("qualifiers", `List (List.map qualifier c.qualifiers));
      ("extra", extra c.candidate_extra);
    ]

let record (r : Record.t) : Json.t =
  let text = Text.to_string r.paragraph in
  `Assoc
    ([
      ("id", s (r.id :> string));
      ("digest", s r.digest);
      ("bundle", s r.bundle_digest);
      ("text", s text);
      ("text_sha256", s (Sha256.hex text));
      ("target_span", span r.target_span);
      ("runtime_status", s r.runtime_status);
    ]
    (* Written only for a record the extractor failed on, so snapshots of
       collections without one are unchanged. *)
    @ (match r.failure with
      | None -> []
      | Some f ->
          [
            ( "failure",
              `Assoc
                [
                  ("type", s f.error_type);
                  ("message", s f.message);
                  ( "stands_for",
                    s
                      (match f.stands_for with
                      | Validated_sentence -> "sentence"
                      | Whole_input -> "whole_input") );
                  ("extra", extra f.failure_extra);
                ] );
          ])
    @ [
      ("candidate", candidate r.candidate);
      (* Spelling is the text itself, so only position and lemma are kept. *)
      ( "words",
        `List
          (List.map
             (fun (w : Model.word) ->
               `List
                 [
                   `Int w.word_span.start; `Int w.word_span.stop; s w.lemma; s w.upos;
                   s w.deprel; `Int w.sentence; `Int w.index; `Int w.head;
                 ])
             r.words) );
      ("input_extra", extra r.input_extra);
      ("extra", extra r.record_extra);
    ])

let bundle (b : Model.bundle) : Json.t =
  `Assoc
    [
      ("schema_version", s b.schema_version);
      ("rule_version", s b.rule_version);
      ("stable_digest", s b.stable_digest);
      ("header", extra b.header);
    ]

let encode (c : Collection.t) : Json.t =
  `Assoc
    [
      ("format", s format_name);
      ("version", `Int version);
      ("offset_unit", s "unicode_code_point");
      ("interval", s "half_open");
      ("bundles", `List (List.map bundle (Collection.bundles c)));
      ("records", `List (List.map record (Collection.records c)));
    ]

let to_string c = Json.to_canonical_string (encode c) ^ "\n"

(* ---- decode ---- *)

let extra_field ctx path kvs name = obj_field ctx path kvs name

let evidence_field ctx path kvs name =
  let* v = field ctx path kvs name in
  Decode.evidence ctx (sub path name) v

let rec d_structure ctx path (j : Json.t) : Model.structure option =
  let* kvs = obj ctx path j in
  let* node = str_field ctx path kvs "node" in
  let child name =
    let* v = field ctx path kvs name in
    d_structure ctx (sub path name) v
  in
  let node_extra = extra_field ctx path kvs "extra" in
  let make keys node =
    only ctx path ("node" :: "extra" :: keys) kvs;
    let* node = node in
    let* node_extra = node_extra in
    Some { Model.node; node_extra }
  in
  match node with
  | "frame" ->
      make [ "frame" ]
        (let* id = str_field ctx path kvs "frame" in
         Some (Model.Frame_ref (Id.Frame.of_string id)))
  | "negation" ->
      make [ "child" ]
        (let* c = child "child" in
         Some (Model.Negation c))
  | "default" ->
      make [ "child" ]
        (let* c = child "child" in
         Some (Model.Default c))
  | "modal" ->
      make [ "force"; "child" ]
        (let force = str_field ctx path kvs "force" in
         let c = child "child" in
         let* force = force in
         let* c = c in
         Some (Model.Modal { force; child = c }))
  | "conditional" ->
      make
        [ "relation"; "direction"; "condition"; "consequent"; "asserts_occurrence" ]
        (let relation = str_field ctx path kvs "relation" in
         let direction =
           let* v = field ctx path kvs "direction" in
           match v with
           | `Null -> Some Model.Direction_not_stated
           | v ->
               let* d = str ctx (sub path "direction") v in
               Some (Model.direction_of_string d)
         in
         let condition = child "condition" in
         let consequent = child "consequent" in
         let asserts_occurrence =
           let* v = field ctx path kvs "asserts_occurrence" in
           match v with
           | `Null -> Some None
           | v ->
               let* b = bool ctx (sub path "asserts_occurrence") v in
               Some (Some b)
         in
         let* relation = relation in
         let* direction = direction in
         let* condition = condition in
         let* consequent = consequent in
         let* asserts_occurrence = asserts_occurrence in
         Some
           (Model.Conditional
              {
                relation;
                direction;
                condition;
                consequent;
                asserts_occurrence;
              }))
  | "opaque" ->
      make [ "kind" ]
        (let* kind = str_field ctx path kvs "kind" in
         Some (Model.Opaque kind))
  | other ->
      error ctx ~code:"field.unexpected" ~path:(sub path "node")
        (Printf.sprintf "unknown node %s" (Json.quote other));
      None

let d_role ctx path (j : Json.t) : Model.role option =
  let* kvs = obj ctx path j in
  only ctx path [ "role"; "phrase"; "mention_type"; "reference_status"; "extra" ] kvs;
  let role = str_field ctx path kvs "role" in
  let phrase = evidence_field ctx path kvs "phrase" in
  let mention_type = str_field ctx path kvs "mention_type" in
  let reference_status = str_field ctx path kvs "reference_status" in
  let role_extra = extra_field ctx path kvs "extra" in
  let* role = role in
  let* phrase = phrase in
  let* mention_type = mention_type in
  let* reference_status = reference_status in
  let* role_extra = role_extra in
  Some { Model.role; phrase; mention_type; reference_status; role_extra }

let d_frame ctx path (j : Json.t) : Model.frame option =
  let* kvs = obj ctx path j in
  only ctx path
    [
      "id"; "kind"; "lemma"; "predicate"; "roles"; "qualifier_ids"; "subject_status";
      "independent_assertion"; "extra";
    ]
    kvs;
  let frame_id = str_field ctx path kvs "id" in
  let frame_kind = str_field ctx path kvs "kind" in
  let lemma = str_field ctx path kvs "lemma" in
  let anchor = evidence_field ctx path kvs "predicate" in
  let roles =
    let* l = list_field ctx path kvs "roles" in
    all (fun i x -> d_role ctx (at (sub path "roles") i) x) l
  in
  let qualifier_ids = strings ctx path kvs "qualifier_ids" in
  let subject_status = str_field ctx path kvs "subject_status" in
  let independent_assertion = bool_field ctx path kvs "independent_assertion" in
  let frame_extra = extra_field ctx path kvs "extra" in
  let* frame_id = frame_id in
  let* frame_kind = frame_kind in
  let* lemma = lemma in
  let* anchor = anchor in
  let* roles = roles in
  let* qualifier_ids = qualifier_ids in
  let* subject_status = subject_status in
  let* independent_assertion = independent_assertion in
  let* frame_extra = frame_extra in
  Some
    {
      Model.frame_id = Id.Frame.of_string frame_id;
      frame_kind;
      predicate = { lemma; anchor };
      roles;
      qualifier_ids = List.map Id.Qualifier.of_string qualifier_ids;
      subject_status;
      independent_assertion;
      frame_extra;
    }

let d_qualifier ctx path (j : Json.t) : Model.qualifier option =
  let* kvs = obj ctx path j in
  only ctx path
    [ "id"; "kind"; "cue"; "target"; "action"; "condition"; "interpretation"; "extra" ]
    kvs;
  let qualifier_id = str_field ctx path kvs "id" in
  let qualifier_kind = str_field ctx path kvs "kind" in
  let cue = evidence_field ctx path kvs "cue" in
  let target =
    let tpath = sub path "target" in
    let* v = field ctx path kvs "target" in
    match v with
    | `Assoc [ ("frame", `String id) ] -> Some (Model.Frame (Id.Frame.of_string id))
    | `Assoc [ ("qualifier", `String id) ] ->
        Some (Model.Qualifier (Id.Qualifier.of_string id))
    | _ ->
        type_error ctx tpath "{\"frame\": id} or {\"qualifier\": id}";
        None
  in
  let action =
    let apath = sub path "action" in
    let* a = obj_field ctx path kvs "action" in
    let* cue = str_field ctx apath a "cue" in
    let optional name =
      let* v = field ctx apath a name in
      match v with
      | `Null -> Some None
      | v ->
          let* x = str ctx (sub apath name) v in
          Some (Some x)
    in
    match cue with
    | "negation" -> Some Model.Negation_cue
    | "default" -> Some Model.Default_cue
    | "modifier" -> Some Model.Modifier
    | "words_only" -> Some Model.Words_only
    | "condition" ->
        let* relation = str_field ctx apath a "relation" in
        Some (Model.Condition_cue relation)
    | "modal" -> (
        let force = optional "force" in
        let order = optional "order" in
        let* force = force in
        let* order = order in
        match order with
        | None -> Some (Model.Modal_cue { force; order = None })
        | Some "modal_over_negation" ->
            Some (Model.Modal_cue { force; order = Some Modal_over_negation })
        | Some "negation_over_modal" ->
            Some (Model.Modal_cue { force; order = Some Negation_over_modal })
        | Some _ ->
            type_error ctx (sub apath "order") "a known scope order or null";
            None)
    | _ ->
        type_error ctx (sub apath "cue") "a known cue";
        None
  in
  let condition =
    let* v = field ctx path kvs "condition" in
    match v with
    | `Null -> Some None
    | `String id -> Some (Some (Id.Frame.of_string id))
    | _ ->
        type_error ctx (sub path "condition") "a frame id or null";
        None
  in
  let interpretation = str_field ctx path kvs "interpretation" in
  let qualifier_extra = extra_field ctx path kvs "extra" in
  let* qualifier_id = qualifier_id in
  let* qualifier_kind = qualifier_kind in
  let* cue = cue in
  let* target = target in
  let* action = action in
  let* condition = condition in
  let* interpretation = interpretation in
  let* qualifier_extra = qualifier_extra in
  Some
    {
      Model.qualifier_id = Id.Qualifier.of_string qualifier_id;
      qualifier_kind;
      cue;
      target;
      action;
      condition;
      interpretation = Model.interpretation_of_string interpretation;
      qualifier_extra;
    }

let d_candidate ctx path (j : Json.t) : Model.candidate option =
  let* kvs = obj ctx path j in
  only ctx path
    [ "status"; "reasons"; "evidence"; "structure"; "frames"; "qualifiers"; "extra" ]
    kvs;
  let status = str_field ctx path kvs "status" in
  let reasons = strings ctx path kvs "reasons" in
  let target_evidence = evidence_field ctx path kvs "evidence" in
  let structure =
    let* v = field ctx path kvs "structure" in
    match v with
    | `Null -> Some None
    | v ->
        let* x = d_structure ctx (sub path "structure") v in
        Some (Some x)
  in
  let frames =
    let* l = list_field ctx path kvs "frames" in
    all (fun i x -> d_frame ctx (at (sub path "frames") i) x) l
  in
  let qualifiers =
    let* l = list_field ctx path kvs "qualifiers" in
    all (fun i x -> d_qualifier ctx (at (sub path "qualifiers") i) x) l
  in
  let candidate_extra = extra_field ctx path kvs "extra" in
  let* status = status in
  let* reasons = reasons in
  let* target_evidence = target_evidence in
  let* structure = structure in
  let* frames = frames in
  let* qualifiers = qualifiers in
  let* candidate_extra = candidate_extra in
  Some
    {
      Model.status = Model.status_of_string status;
      reasons;
      target_evidence;
      structure;
      frames;
      qualifiers;
      candidate_extra;
    }

let d_record ctx i (j : Json.t) : Record.t option =
  let path = Printf.sprintf "records[%d]" i in
  ctx.record <- None;
  let* kvs = obj ctx path j in
  let* id = str_field ctx path kvs "id" in
  ctx.record <- Some id;
  only ctx path
    [
      "id"; "digest"; "bundle"; "text"; "text_sha256"; "target_span";
      "runtime_status"; "failure"; "candidate"; "words"; "input_extra"; "extra";
    ]
    kvs;
  let digest = str_field ctx path kvs "digest" in
  let bundle_digest = str_field ctx path kvs "bundle" in
  let paragraph =
    let* text = str_field ctx path kvs "text" in
    let* expected = str_field ctx path kvs "text_sha256" in
    if not (String.equal expected (Sha256.hex text)) then (
      error ctx ~code:"snapshot.text_hash_mismatch" ~path:(sub path "text")
        "the text does not match its recorded hash";
      None)
    else
      match Text.of_string text with
      | Ok t -> Some t
      | Error m ->
          error ctx ~code:"text.invalid_utf8" ~path:(sub path "text") m;
          None
  in
  let target_span =
    let* v = field ctx path kvs "target_span" in
    Decode.span ctx (sub path "target_span") v
  in
  let runtime_status = str_field ctx path kvs "runtime_status" in
  let candidate =
    let* v = field ctx path kvs "candidate" in
    d_candidate ctx (sub path "candidate") v
  in
  let failure =
    match List.assoc_opt "failure" kvs with
    | None -> Some None
    | Some v ->
        let fpath = sub path "failure" in
        let* f = obj ctx fpath v in
        only ctx fpath [ "type"; "message"; "stands_for"; "extra" ] f;
        let error_type = str_field ctx fpath f "type" in
        let message = str_field ctx fpath f "message" in
        let stands_for =
          let* x = str_field ctx fpath f "stands_for" in
          match x with
          | "sentence" -> Some Model.Validated_sentence
          | "whole_input" -> Some Model.Whole_input
          | _ ->
              type_error ctx (sub fpath "stands_for") "\"sentence\" or \"whole_input\"";
              None
        in
        let failure_extra = extra_field ctx fpath f "extra" in
        let* error_type = error_type in
        let* message = message in
        let* stands_for = stands_for in
        let* failure_extra = failure_extra in
        Some (Some { Model.error_type; message; stands_for; failure_extra })
  in
  let input_extra = extra_field ctx path kvs "input_extra" in
  let record_extra = extra_field ctx path kvs "extra" in
  let* digest = digest in
  let* bundle_digest = bundle_digest in
  let* paragraph = paragraph in
  let* words =
    let wpath = sub path "words" in
    let* l = list_field ctx path kvs "words" in
    all
      (fun i (w : Json.t) ->
        match w with
        | `List
            [
              `Int start; `Int stop; `String lemma; `String upos; `String deprel;
              `Int sentence; `Int index; `Int head;
            ] -> (
            let word_span = { Text.start; stop } in
            match Text.slice paragraph word_span with
            | Some surface ->
                Some { Model.surface; lemma; word_span; upos; deprel; sentence; index; head }
            | None ->
                error ctx ~code:"span.out_of_range" ~path:(at wpath i)
                  "word lies outside the paragraph";
                None)
        | _ ->
            type_error ctx (at wpath i)
              "[start, stop, lemma, upos, deprel, sentence, index, head]";
            None)
      l
  in
  let* target_span = target_span in
  let* runtime_status = runtime_status in
  let* candidate = candidate in
  let* failure = failure in
  let* input_extra = input_extra in
  let* record_extra = record_extra in
  match
    Record.make ~prefix:(path ^ ".") ~id:(Id.Record.of_string id) ~digest ~bundle_digest
      ~paragraph ~target_span ~runtime_status ?failure ~candidate ~words ~input_extra
      ~record_extra ()
  with
  | Ok r -> Some r
  | Error ds ->
      add ctx ds;
      None

let d_bundle ctx i (j : Json.t) : Model.bundle option =
  let path = Printf.sprintf "bundles[%d]" i in
  let* kvs = obj ctx path j in
  only ctx path [ "schema_version"; "rule_version"; "stable_digest"; "header" ] kvs;
  let schema_version = str_field ctx path kvs "schema_version" in
  let rule_version = str_field ctx path kvs "rule_version" in
  let stable_digest = str_field ctx path kvs "stable_digest" in
  let header = extra_field ctx path kvs "header" in
  let* schema_version = schema_version in
  let* rule_version = rule_version in
  let* stable_digest = stable_digest in
  let* header = header in
  Some { Model.schema_version; rule_version; stable_digest; header }

let decode (j : Json.t) : (Collection.t, Diagnostic.t list) result =
  let ctx = create () in
  let fail () = Error (diagnostics ctx) in
  match obj ctx "" j with
  | None -> fail ()
  | Some kvs -> (
      match List.assoc_opt "format" kvs with
      | Some (`String f) when String.equal f format_name -> (
          match List.assoc_opt "version" kvs with
          | Some (`Int v) when v = version -> (
              only ctx ""
                [ "format"; "version"; "offset_unit"; "interval"; "bundles"; "records" ]
                kvs;
              let bundles =
                let* l = list_field ctx "" kvs "bundles" in
                all (d_bundle ctx) l
              in
              let records =
                let* l = list_field ctx "" kvs "records" in
                all (d_record ctx) l
              in
              ctx.record <- None;
              match (bundles, records) with
              | Some bundles, Some records when not (has_errors ctx) ->
                  Collection.of_parts bundles records
              | _ -> fail ())
          | _ ->
              error ctx ~code:"snapshot.unsupported_version" ~path:"version"
                (Printf.sprintf "this build reads snapshot version %d" version);
              fail ())
      | _ ->
          error ctx ~code:"snapshot.unknown_format" ~path:"format"
            (Printf.sprintf "not a %s file" format_name);
          fail ())

let of_string str =
  match Json.parse str with
  | Error m -> Error [ Diagnostic.error ~code:"json.invalid" ~path:"" m ]
  | Ok j -> decode j

let io_error path m =
  [ Diagnostic.error ~code:"snapshot.io" ~path m ]

let save c path =
  let bytes = to_string c in
  match of_string bytes with
  | Error ds -> Error ds
  | Ok back when not (Collection.equal back c) ->
      Error
        [
          Diagnostic.error ~code:"snapshot.verify_failed" ~path
            "the encoded snapshot does not read back as the same collection";
        ]
  | Ok _ -> (
      let tmp = path ^ ".tmp" in
      try
        Out_channel.with_open_bin tmp (fun oc -> Out_channel.output_string oc bytes);
        Sys.rename tmp path;
        Ok ()
      with Sys_error m -> Error (io_error path m))

let load path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error m -> Error (io_error path m)
  | str -> of_string str
