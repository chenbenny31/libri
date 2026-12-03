open Decode

let profile = "libri-b-candidate-0.11-local"

let scope_operator_kinds =
  [ "default"; "if"; "modal"; "negation"; "only_after"; "purpose"; "unresolved_condition" ]

let volatile =
  [ "created_at_utc"; "extract_seconds_total"; "input_file_sha256"; "observed_file_sha256" ]

let stable_digest (j : Json.t) =
  let j = match j with `Assoc kvs -> `Assoc (without volatile kvs) | j -> j in
  Sha256.hex (Json.to_canonical_string j)

let unknown_enum ctx path what label =
  warning ctx ~code:"enum.unknown" ~path
    (Printf.sprintf "unknown %s %s kept as written" what (Json.quote label))

let asserts_key = "does_not_assert_condition_or_main_occurrence"

let rec structure ctx path (j : Json.t) : Model.structure option =
  let* kvs = obj ctx path j in
  let* kind = str_field ctx path kvs "kind" in
  let child name =
    let* v = field ctx path kvs name in
    structure ctx (sub path name) v
  in
  let make node used =
    Some { Model.node; node_extra = without ("kind" :: used) kvs }
  in
  match kind with
  | "frame" ->
      let* id = str_field ctx path kvs "frame" in
      make (Model.Frame_ref (Id.Frame.of_string id)) [ "frame" ]
  | "negation" ->
      let* c = child "child" in
      make (Model.Negation c) [ "child" ]
  | "default" ->
      let* c = child "child" in
      make (Model.Default c) [ "child" ]
  | "modal" ->
      let force = str_field ctx path kvs "force" in
      let c = child "child" in
      let* force = force in
      let* c = c in
      make (Model.Modal { force; child = c }) [ "force"; "child" ]
  | "conditional" ->
      let relation = str_field ctx path kvs "relation" in
      (* Present for "only_after"; the extractor gives none for a plain "if". *)
      let direction =
        match List.assoc_opt "direction" kvs with
        | None -> Some Model.Direction_not_stated
        | Some v ->
            let* s = str ctx (sub path "direction") v in
            Some (Model.direction_of_string s)
      in
      let condition = child "condition_structure" in
      let consequent = child "consequent" in
      (* The extractor states this negatively; absent means it did not say. *)
      let asserts_occurrence =
        match List.assoc_opt asserts_key kvs with
        | None -> Some None
        | Some v ->
            let* b = bool ctx (sub path asserts_key) v in
            Some (Some (not b))
      in
      let* relation = relation in
      let* direction = direction in
      let* condition = condition in
      let* consequent = consequent in
      let* asserts_occurrence = asserts_occurrence in
      (match direction with
      | Model.Other_direction s ->
          unknown_enum ctx (sub path "direction") "conditional direction" s
      | Model.Main_requires_condition | Model.Direction_not_stated -> ());
      make
        (Model.Conditional
           { relation; direction; condition; consequent; asserts_occurrence })
        [ "relation"; "direction"; "condition_structure"; "consequent"; asserts_key ]
  | other ->
      warning ctx ~code:"structure.unknown_kind" ~path
        (Printf.sprintf "scope node kind %s is kept but not interpreted"
           (Json.quote other));
      make (Model.Opaque other) []

let role ctx path (j : Json.t) : Model.role option =
  let* kvs = obj ctx path j in
  let role = str_field ctx path kvs "role" in
  let phrase =
    let* v = field ctx path kvs "phrase" in
    evidence ctx (sub path "phrase") v
  in
  let mention_type = str_field ctx path kvs "mention_type" in
  let reference_status = str_field ctx path kvs "reference_status" in
  let* role = role in
  let* phrase = phrase in
  let* mention_type = mention_type in
  let* reference_status = reference_status in
  Some
    {
      Model.role;
      phrase;
      mention_type;
      reference_status;
      role_extra =
        without [ "role"; "phrase"; "mention_type"; "reference_status" ] kvs;
    }

let frame ctx path (j : Json.t) : Model.frame option =
  let* kvs = obj ctx path j in
  let frame_id = str_field ctx path kvs "id" in
  let frame_kind = str_field ctx path kvs "kind" in
  let predicate =
    let* v = field ctx path kvs "predicate" in
    let ppath = sub path "predicate" in
    let anchor = evidence ~also:[ "lemma" ] ctx ppath v in
    let lemma =
      let* pk = obj ctx ppath v in
      str_field ctx ppath pk "lemma"
    in
    let* anchor = anchor in
    let* lemma = lemma in
    Some { Model.lemma; anchor }
  in
  let roles =
    let* l = list_field ctx path kvs "roles" in
    all (fun i x -> role ctx (at (sub path "roles") i) x) l
  in
  let qualifier_ids = strings ctx path kvs "qualifier_ids" in
  let subject_status = str_field ctx path kvs "subject_status" in
  let independent_assertion = bool_field ctx path kvs "is_independent_assertion" in
  let* frame_id = frame_id in
  let* frame_kind = frame_kind in
  let* predicate = predicate in
  let* roles = roles in
  let* qualifier_ids = qualifier_ids in
  let* subject_status = subject_status in
  let* independent_assertion = independent_assertion in
  Some
    {
      Model.frame_id = Id.Frame.of_string frame_id;
      frame_kind;
      predicate;
      roles;
      qualifier_ids = List.map Id.Qualifier.of_string qualifier_ids;
      subject_status;
      independent_assertion;
      frame_extra =
        without
          [
            "id"; "kind"; "predicate"; "roles"; "qualifier_ids"; "subject_status";
            "is_independent_assertion";
          ]
          kvs;
    }

(* In the extractor's output a target is a bare id. Which kind of thing it
   names is decided here, once, from the ids present in the record. *)
let qualifier ctx ~frame_ids ~qualifier_ids path (j : Json.t) : Model.qualifier option =
  let* kvs = obj ctx path j in
  let qualifier_id = str_field ctx path kvs "id" in
  let qualifier_kind = str_field ctx path kvs "kind" in
  let cue =
    let* v = field ctx path kvs "cue" in
    evidence ctx (sub path "cue") v
  in
  let target =
    let* s = str_field ctx path kvs "target" in
    match (List.mem s frame_ids, List.mem s qualifier_ids) with
    | true, false -> Some (Model.Frame (Id.Frame.of_string s))
    | false, true -> Some (Model.Qualifier (Id.Qualifier.of_string s))
    | true, true ->
        error ctx ~code:"ref.ambiguous" ~path:(sub path "target")
          (Printf.sprintf "%s names both a frame and a qualifier" s);
        None
    | false, false ->
        error ctx ~code:"ref.dangling" ~path:(sub path "target")
          (Printf.sprintf "no frame or qualifier %s in this record" s);
        None
  in
  (* [condition_frame] may be absent or null; only a string is a reference,
     and only then is the field taken out of the uninterpreted remainder. *)
  let condition, condition_keys =
    match List.assoc_opt "condition_frame" kvs with
    | Some (`String s) -> (Some (Some (Id.Frame.of_string s)), [ "condition_frame" ])
    | Some `Null | None -> (Some None, [])
    | Some _ ->
        type_error ctx (sub path "condition_frame") "a frame id or null";
        (None, [])
  in
  let interpretation = str_field ctx path kvs "interpretation_status" in
  let* qualifier_id = qualifier_id in
  let* qualifier_kind = qualifier_kind in
  let* cue = cue in
  let* target = target in
  let* condition = condition in
  let* interpretation = interpretation in
  (* This profile's kinds, mapped to what the core can compose. A kind not
     listed here is kept as words only: it is never guessed into a role. *)
  let action, action_keys =
    match qualifier_kind with
    | "negation" -> (Model.Negation_cue, [])
    | "default" -> (Model.Default_cue, [])
    | "if" | "only_after" -> (Model.Condition_cue qualifier_kind, [])
    | "modal" ->
        let force, k1 =
          match List.assoc_opt "modal_force" kvs with
          | Some (`String s) -> (Some s, [ "modal_force" ])
          | _ -> (None, [])
        in
        let order, k2 =
          match List.assoc_opt "negation_scope" kvs with
          | Some (`String "modal_over_negation") ->
              (Some Model.Modal_over_negation, [ "negation_scope" ])
          | Some (`String "negation_over_modal") ->
              (Some Model.Negation_over_modal, [ "negation_scope" ])
          | _ -> (None, [])
        in
        (Model.Modal_cue { force; order }, k1 @ k2)
    | "manner" | "destination" | "frequency" | "temporal_before" | "result_status"
    | "passive_auxiliary" | "grammatical_auxiliary" ->
        (Model.Modifier, [])
    | _ -> (Model.Words_only, [])
  in
  let interpretation = Model.interpretation_of_string interpretation in
  (match interpretation with
  | Model.Other_interpretation s ->
      unknown_enum ctx (sub path "interpretation_status") "interpretation status" s
  | Model.Supported | Model.Unresolved -> ());
  Some
    {
      Model.qualifier_id = Id.Qualifier.of_string qualifier_id;
      qualifier_kind;
      cue;
      target;
      action;
      condition;
      interpretation;
      qualifier_extra =
        without
          ([ "id"; "kind"; "cue"; "target"; "interpretation_status" ]
          @ condition_keys @ action_keys)
          kvs;
    }

let ids_of (l : Json.t list) =
  List.filter_map
    (fun (j : Json.t) ->
      match j with
      | `Assoc kvs -> (
          match List.assoc_opt "id" kvs with Some (`String s) -> Some s | _ -> None)
      | _ -> None)
    l

let candidate ctx path (j : Json.t) : Model.candidate option =
  let* kvs = obj ctx path j in
  let status = str_field ctx path kvs "status" in
  let reasons = strings ctx path kvs "reasons" in
  let target_evidence =
    let* v = field ctx path kvs "evidence" in
    evidence ctx (sub path "evidence") v
  in
  (* The key must be present; null is a value and means "no structure". *)
  let structure =
    let* v = field ctx path kvs "candidate_structure" in
    match v with
    | `Null -> Some None
    | v ->
        let* s = structure ctx (sub path "candidate_structure") v in
        Some (Some s)
  in
  let frame_list = list_field ctx path kvs "frames" in
  let qualifier_list = list_field ctx path kvs "qualifiers" in
  let frames =
    let* l = frame_list in
    all (fun i x -> frame ctx (at (sub path "frames") i) x) l
  in
  let qualifiers =
    let* fl = frame_list in
    let* ql = qualifier_list in
    let frame_ids = ids_of fl and qualifier_ids = ids_of ql in
    all
      (fun i x ->
        qualifier ctx ~frame_ids ~qualifier_ids (at (sub path "qualifiers") i) x)
      ql
  in
  let* status = status in
  let* reasons = reasons in
  let* target_evidence = target_evidence in
  let* structure = structure in
  let* frames = frames in
  let* qualifiers = qualifiers in
  let status = Model.status_of_string status in
  (match status with
  | Model.Other_status s -> unknown_enum ctx (sub path "status") "candidate status" s
  | _ -> ());
  Some
    {
      Model.status;
      reasons;
      target_evidence;
      structure;
      frames;
      qualifiers;
      candidate_extra =
        without
          [ "status"; "reasons"; "evidence"; "candidate_structure"; "frames"; "qualifiers" ]
          kvs;
    }

(* The parse stays in the record verbatim. From it the core takes only each
   word's spelling, lemma and position, for keyword matching. *)
let parsed_words ctx path kvs : Model.word list option =
  match List.assoc_opt "syntax" kvs with
  | None -> Some []
  | Some v ->
      let spath = sub path "syntax" in
      let* sentences = list ctx spath v in
      let* per_sentence =
        all
          (fun i s ->
            let p = at spath i in
            let* skvs = obj ctx p s in
            let sentence =
              match List.assoc_opt "sentence_id" skvs with Some (`Int n) -> n | _ -> i + 1
            in
            let* ws = list_field ctx p skvs "words" in
            all
              (fun k w ->
                let wp = at (sub p "words") k in
                let* wk = obj ctx wp w in
                let surface = str_field ctx wp wk "text" in
                let start = int_field ctx wp wk "start_char" in
                let stop = int_field ctx wp wk "end_char" in
                let lemma =
                  match List.assoc_opt "lemma" wk with
                  | Some (`String l) -> Some (Some l)
                  | Some `Null | None -> Some None
                  | Some _ ->
                      type_error ctx (sub wp "lemma") "a string or null";
                      None
                in
                let* surface = surface in
                let* start = start in
                let* stop = stop in
                let* lemma = lemma in
                let text k = match List.assoc_opt k wk with Some (`String v) -> v | _ -> "" in
                let number k = match List.assoc_opt k wk with Some (`Int v) -> v | _ -> 0 in
                Some
                  {
                    Model.surface;
                    lemma = Option.value lemma ~default:surface;
                    word_span = { Text.start; stop };
                    upos = text "upos";
                    deprel = text "deprel";
                    sentence;
                    index = number "id";
                    head = number "head";
                  })
              ws)
          sentences
      in
      Some (List.concat per_sentence)

(* The extractor's [error] object on a record it failed on. *)
let failure ctx path kvs ~stands_for : Model.failure option =
  let epath = sub path "error" in
  let* e = obj_field ctx path kvs "error" in
  let error_type = str_field ctx epath e "type" in
  let message = str_field ctx epath e "message" in
  let* error_type = error_type in
  let* message = message in
  Some
    { Model.error_type; message; stands_for; failure_extra = without [ "type"; "message" ] e }

let record ctx ~bundle_digest i (j : Json.t) : Record.t option =
  let path = Printf.sprintf "records[%d]" i in
  ctx.record <- None;
  let* kvs = obj ctx path j in
  let* id = str_field ctx path kvs "id" in
  ctx.record <- Some id;
  let ipath = sub path "input" in
  let input = obj_field ctx path kvs "input" in
  let paragraph =
    let* input = input in
    let* s = str_field ctx ipath input "text" in
    match Text.of_string s with
    | Ok t -> Some t
    | Error m ->
        error ctx ~code:"text.invalid_utf8" ~path:(sub ipath "text") m;
        None
  in
  let runtime_status = str_field ctx path kvs "runtime_status" in
  (* A null candidate is the extractor saying it failed on this record. The
     record is kept as source text; its neighbours are not affected. *)
  let failed = List.assoc_opt "candidate" kvs = Some `Null in
  let confirmed_span =
    match List.assoc_opt "target_span" kvs with
    | Some `Null | None when failed -> Some None
    | _ ->
        let* v = field ctx path kvs "target_span" in
        let* s = span ctx (sub path "target_span") v in
        Some (Some s)
  in
  let outcome =
    if not failed then
      let* v = field ctx path kvs "candidate" in
      let* c = candidate ctx (sub path "candidate") v in
      Some (fun ~paragraph:_ ~target_span:_ -> (c, None))
    else (
      (match runtime_status with
      | Some "ok" ->
          error ctx ~code:"record.inconsistent" ~path:(sub path "runtime_status")
            "runtime_status is ok but the record has no candidate"
      | _ -> ());
      let* confirmed = confirmed_span in
      let stands_for =
        if confirmed = None then Model.Whole_input else Model.Validated_sentence
      in
      let* f = failure ctx path kvs ~stands_for in
      Some (fun ~paragraph ~target_span -> (Record.not_extracted ~paragraph ~target_span, Some f)))
  in
  (* The parse of a failed record stays in the record verbatim and is not
     read: nothing in it can become a match. *)
  let words = if failed then Some [] else parsed_words ctx path kvs in
  let* words = words in
  let* input = input in
  let* paragraph = paragraph in
  let* confirmed_span = confirmed_span in
  let target_span =
    match confirmed_span with
    | Some s -> s
    | None -> { Text.start = 0; stop = Text.length paragraph }
  in
  let* runtime_status = runtime_status in
  let* outcome = outcome in
  let cand, failure = outcome ~paragraph ~target_span in
  (* The extractor repeats some values inside [input]; they must agree. *)
  (match List.assoc_opt "id" input with
  | Some (`String s) when not (String.equal s id) ->
      error ctx ~code:"record.inconsistent" ~path:(sub ipath "id")
        "input.id differs from the record id"
  | _ -> ());
  (* Without a confirmed sentence, input.target_span is what the extractor
     rejected or never had; it is kept as written and not compared. *)
  (match (confirmed_span, List.assoc_opt "target_span" input) with
  | Some _, Some (`List [ `Int a; `Int b ])
    when a <> target_span.Text.start || b <> target_span.Text.stop ->
      error ctx ~code:"record.inconsistent" ~path:(sub ipath "target_span")
        "input.target_span differs from the record target_span"
  | _ -> ());
  (match List.assoc_opt "preparation" input with
  | Some (`Assoc prep) -> (
      match List.assoc_opt "text_sha256" prep with
      | Some (`String expected) ->
          let actual = Sha256.hex (Text.to_string paragraph) in
          if not (String.equal expected actual) then
            error ctx ~code:"source.text_hash_mismatch"
              ~path:(sub ipath "preparation.text_sha256")
              (Printf.sprintf "recorded %s but input.text hashes to %s" expected actual)
      | _ -> ())
  | _ -> ());
  match
    Record.make ~prefix:(path ^ ".") ~id:(Id.Record.of_string id)
      ~digest:(Sha256.hex (Json.to_canonical_string j))
      ~bundle_digest ~paragraph ~target_span ~runtime_status ?failure ~candidate:cand ~words
      ~input_extra:(without [ "text" ] input)
      ~record_extra:
        (without
           ([ "id"; "input"; "target_span"; "runtime_status"; "candidate" ]
           @ if failed then [ "error" ] else [])
           kvs)
      ()
  with
  | Ok r -> Some r
  | Error ds ->
      add ctx ds;
      None

let import_json (j : Json.t) =
  let ctx = create () in
  let finish result =
    let ds = diagnostics ctx in
    match result with
    | Some batch when not (has_errors ctx) -> Ok (batch, ds)
    | _ -> Error ds
  in
  match obj ctx "" j with
  | None -> finish None
  | Some kvs -> (
      match str_field ctx "" kvs "schema_version" with
      | None -> finish None
      | Some v when not (String.equal v profile) ->
          error ctx ~code:"bundle.unknown_profile" ~path:"schema_version"
            (Printf.sprintf "this importer reads %s, not %s" profile (Json.quote v));
          finish None
      | Some schema_version ->
          let rule_version = str_field ctx "" kvs "rule_version" in
          let digest = stable_digest j in
          let records =
            let* l = list_field ctx "" kvs "records" in
            all (fun i x -> record ctx ~bundle_digest:digest i x) l
          in
          ctx.record <- None;
          (match records with
          | Some rs ->
              let ids =
                List.sort String.compare
                  (List.map (fun (r : Record.t) -> (r.id :> string)) rs)
              in
              let rec dup = function
                | a :: (b :: _ as tl) -> if String.equal a b then Some a else dup tl
                | _ -> None
              in
              Option.iter
                (fun id ->
                  error ctx ~code:"bundle.duplicate_record_id" ~path:"records"
                    (Printf.sprintf "record id %s appears more than once" (Json.quote id)))
                (dup ids)
          | None -> ());
          finish
            (let* rule_version = rule_version in
             let* incoming = records in
             Some
               {
                 Collection.bundle =
                   {
                     Model.schema_version;
                     rule_version;
                     stable_digest = digest;
                     header = without [ "records" ] kvs;
                   };
                 incoming;
               }))

let import_string s =
  match Json.parse s with
  | Error m -> Error [ Diagnostic.error ~code:"json.invalid" ~path:"" m ]
  | Ok j -> import_json j
