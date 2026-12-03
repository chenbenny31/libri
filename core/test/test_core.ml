open Libri_core

let failures = ref 0

let check name ok =
  Printf.printf "%s %s\n" (if ok then "PASS" else "FAIL") name;
  if not ok then incr failures

let read p = In_channel.with_open_bin p In_channel.input_all
let examples = read "fixtures/b-v0.11/examples.candidates.plain.json"
let constructed = read "fixtures/constructed.valid.json"
let parsed = read "fixtures/constructed.parsed.json"

let json s = match Json.parse s with Ok j -> j | Error m -> failwith m

let import_ok s =
  match Import_b.import_string s with
  | Ok x -> x
  | Error ds ->
      List.iter (fun d -> prerr_endline (Diagnostic.to_string d)) ds;
      failwith "expected the import to succeed"

let collection_of s =
  match Collection.add Collection.empty (fst (import_ok s)) with
  | Ok (c, _) -> c
  | Error _ -> failwith "expected the batch to be added"

let runtime_of s =
  let rt = Runtime.create () in
  (match Runtime.import_string rt s with Ok _ -> () | Error _ -> failwith "import");
  rt

let fr = Id.Frame.of_string
let qu = Id.Qualifier.of_string
let ids (resp : Query.response) =
  List.map (fun (r : Query.result) -> (r.record.id :> string)) resp.results
let locations (resp : Query.response) id =
  List.concat_map
    (fun (r : Query.result) ->
      if (r.record.id :> string) = id then List.map (fun (h : Query.hit) -> h.location) r.hits
      else [])
    resp.results
let placement (r : Record.t) f =
  List.find (fun (p : Query.placement) -> Id.Frame.equal p.frame (fr f)) (Query.placements r)

let codes = function
  | Ok _ -> []
  | Error ds -> List.map (fun (d : Diagnostic.t) -> d.code) ds

let get c id = Option.get (Collection.find c (Id.Record.of_string id))

(* Edit one place in a JSON tree, to derive bad inputs from a good one. *)
type step = K of string | I of int

let rec edit (j : Json.t) path (f : Json.t option -> Json.t option) : Json.t =
  match (path, j) with
  | [ K k ], `Assoc kvs -> (
      let rest = List.remove_assoc k kvs in
      match f (List.assoc_opt k kvs) with
      | Some v -> `Assoc ((k, v) :: rest)
      | None -> `Assoc rest)
  | K k :: tl, `Assoc kvs ->
      `Assoc (List.map (fun (k', v) -> if k' = k then (k', edit v tl f) else (k', v)) kvs)
  | I i :: tl, `List xs ->
      `List
        (List.mapi
           (fun n x ->
             if n <> i then x
             else if tl = [] then Option.get (f (Some x))
             else edit x tl f)
           xs)
  | _ -> failwith "bad edit path"

let set path v j = edit j path (fun _ -> Some v)
let remove path j = edit j path (fun _ -> None)
let text_of j = Json.to_canonical_string j
let ex = json examples

(* Index of each record in the examples file. *)
let prerequisite = 0
let default_ = 1
let patch_only = 2
let policy_only = 3
let q3 = [ K "records"; I patch_only; K "candidate"; K "qualifiers"; I 2 ]

let rejects name code j =
  check name (List.mem code (codes (Import_b.import_string (text_of j))))

let () =
  (* --- building blocks --- *)
  check "sha256: empty string"
    (Sha256.hex "" = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
  check "sha256: abc"
    (Sha256.hex "abc" = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  check "sha256: 56-byte message crosses the padding boundary"
    (Sha256.hex "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
    = "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
  let t = Result.get_ok (Text.of_string "A\xf0\x9f\x99\x82\xe4\xb8\xad") in
  check "text: three code points in eight bytes" (Text.length t = 3);
  check "text: code points [1,3) are bytes [1,8)"
    (Text.byte_range t { start = 1; stop = 3 } = Some (1, 8));
  check "text: slice by code point"
    (Text.slice t { start = 1; stop = 3 } = Some "\xf0\x9f\x99\x82\xe4\xb8\xad");
  check "text: empty span is not valid" (not (Text.valid_span t { start = 1; stop = 1 }));
  check "text: span past the end is not valid" (not (Text.valid_span t { start = 0; stop = 4 }));
  check "text: invalid UTF-8 is refused" (Result.is_error (Text.of_string "ab\xff"));
  check "json: canonical form sorts keys and keeps UTF-8"
    (text_of (json "{\"b\": 1, \"a\": [true, null, \"\xc3\xa9\\n\"]}")
    = "{\"a\":[true,null,\"\xc3\xa9\\n\"],\"b\":1}");
  check "json: duplicate key is refused" (Result.is_error (Json.parse "{\"a\":1,\"a\":2}"));

  (* --- real extractor output: the four example records --- *)
  let batch, warnings = import_ok examples in
  let c = collection_of examples in
  check "examples: four records, no warnings"
    (List.length batch.incoming = 4 && warnings = []);
  let r = get c "nr-docker-patch-only-11" in
  let q = List.nth r.candidate.qualifiers 2 in
  check "q3: record is partial and has no proposed structure"
    (r.candidate.status = Model.Partial && r.candidate.structure = None);
  check "q3: kind unmodeled, unresolved, attached to f1"
    (q.qualifier_id = qu "q3" && q.qualifier_kind = "unmodeled"
    && q.interpretation = Model.Unresolved && q.target = Model.Frame (fr "f1"));
  check "q3: f1 exists in the same record and lists q3"
    (List.exists
       (fun (f : Model.frame) -> f.frame_id = fr "f1" && List.mem (qu "q3") f.qualifier_ids)
       r.candidate.frames);
  check "q3: cue is code points [79,182) and equals the source slice"
    (q.cue.spans = [ { start = 79; stop = 182 } ]
    && Text.slice r.paragraph { start = 79; stop = 182 } = Some q.cue.text
    && String.length q.cue.text = 103);
  check "q3: sentence-final period is outside the cue"
    (Text.slice r.paragraph { start = 182; stop = 183 } = Some ".");
  check "q3: source metadata is kept" (List.mem_assoc "source" r.input_extra);
  check "q3: parser output and baselines are kept"
    (List.mem_assoc "syntax" r.record_extra && List.mem_assoc "variants" r.record_extra);

  (* --- save and reload --- *)
  let bytes = Snapshot.to_string c in
  let back = Snapshot.of_string bytes in
  check "roundtrip: reloaded collection equals the original"
    (match back with Ok c' -> Collection.equal c' c | Error _ -> false);
  check "roundtrip: saving the reloaded collection gives the same bytes"
    (match back with Ok c' -> Snapshot.to_string c' = bytes | Error _ -> false);
  check "roundtrip: every record renders identically after reload"
    (match back with
    | Ok c' ->
        List.for_all2
          (fun a b -> Inspect.record a = Inspect.record b)
          (Collection.records c) (Collection.records c')
    | Error _ -> false);
  check "roundtrip: save to a file and load it"
    (Snapshot.save c "roundtrip.snapshot" = Ok ()
    &&
    match Snapshot.load "roundtrip.snapshot" with
    | Ok c' -> Collection.equal c' c
    | Error _ -> false);
  check "roundtrip: a save that cannot be written reports it and writes nothing"
    (codes (Snapshot.save c "no-such-directory/x.snapshot") = [ "snapshot.io" ]
    && not (Sys.file_exists "no-such-directory"));
  let reloaded = Result.get_ok back in
  let q' = List.nth (get reloaded "nr-docker-patch-only-11").candidate.qualifiers 2 in
  check "roundtrip: q3 text, span, target and status survive" (q' = q);

  (* --- necessary condition keeps its direction --- *)
  let p = get reloaded "docker-restart-prerequisite-001" in
  check "prerequisite: f1 requires f2, never the reverse"
    (match p.candidate.structure with
    | Some
        {
          node =
            Conditional
              {
                relation = "only_after";
                direction = Main_requires_condition;
                condition = { node = Frame_ref c; _ };
                consequent = { node = Frame_ref m; _ };
                asserts_occurrence = Some false;
              };
          _;
        } ->
        c = fr "f2" && m = fr "f1"
    | _ -> false);
  check "prerequisite: discontinuous cue 'only after' keeps both spans"
    (List.exists
       (fun (q : Model.qualifier) ->
         q.cue.text = "only after" && List.length q.cue.spans = 2)
       p.candidate.qualifiers);

  (* --- a record with nothing extracted is still a record --- *)
  let u = get reloaded "docker-policy-only-containers-003" in
  check "unsupported: kept with zero frames and its source text"
    (u.candidate.status = Model.Unsupported
    && u.candidate.frames = [] && u.candidate.qualifiers = []
    && Text.length u.paragraph > 0);

  (* --- local ids do not leak across records --- *)
  let d = get reloaded "git-add-default-001" in
  let kind_of (r : Record.t) id =
    (List.find (fun (q : Model.qualifier) -> q.qualifier_id = qu id) r.candidate.qualifiers)
      .qualifier_kind
  in
  check "local ids: q3 means different things in two records"
    (kind_of d "q3" = "default" && kind_of r "q3" = "unmodeled");

  (* --- importing the same input again changes nothing --- *)
  check "idempotent: second import adds nothing"
    (match Collection.add c batch with
    | Ok (c2, s) ->
        Collection.equal c2 c && s.added = 0 && s.already_present = 4
        && s.bundle_already_present
    | Error _ -> false);
  let changed =
    set [ K "records"; I policy_only; K "candidate"; K "status" ] (`String "partial") ex
  in
  check "conflict: same record id with different content is refused"
    (match Import_b.import_string (text_of changed) with
    | Ok (b, _) -> codes (Collection.add c b) = [ "collection.record_conflict" ]
    | Error _ -> false);
  check "digest: run timestamp does not change bundle or record identity"
    (let stamped = set [ K "created_at_utc" ] (`String "2030-01-01T00:00:00+00:00") ex in
     let b2, _ = import_ok (text_of stamped) in
     b2.bundle.stable_digest = batch.bundle.stable_digest
     && List.map (fun (r : Record.t) -> r.digest) b2.incoming
        = List.map (fun (r : Record.t) -> r.digest) batch.incoming);

  (* --- bad input is refused whole --- *)
  rejects "reject: unknown profile" "bundle.unknown_profile"
    (set [ K "schema_version" ] (`String "libri-b-candidate-9.9") ex);
  rejects "reject: qualifier target that does not exist" "ref.dangling"
    (set (q3 @ [ K "target" ]) (`String "f9") ex);
  rejects "reject: structure pointing at a missing frame" "ref.dangling"
    (set
       [ K "records"; I prerequisite; K "candidate"; K "candidate_structure"; K "consequent"; K "frame" ]
       (`String "f7") ex);
  rejects "reject: frame.qualifier_ids disagreeing with targets" "ref.inconsistent"
    (set
       [ K "records"; I patch_only; K "candidate"; K "frames"; I 0; K "qualifier_ids" ]
       (`List [ `String "q1"; `String "q2" ])
       ex);
  rejects "reject: qualifiers targeting each other" "ref.cycle"
    (ex
    |> set [ K "records"; I patch_only; K "candidate"; K "qualifiers"; I 0; K "target" ] (`String "q2")
    |> set [ K "records"; I patch_only; K "candidate"; K "qualifiers"; I 1; K "target" ] (`String "q1")
    |> set
         [ K "records"; I patch_only; K "candidate"; K "frames"; I 0; K "qualifier_ids" ]
         (`List [ `String "q3" ]));
  rejects "reject: span past the end of the paragraph" "span.out_of_range"
    (set (q3 @ [ K "cue"; K "spans" ]) (`List [ `List [ `Int 79; `Int 999 ] ]) ex);
  rejects "reject: empty span" "span.out_of_range"
    (set (q3 @ [ K "cue"; K "spans" ]) (`List [ `List [ `Int 79; `Int 79 ] ]) ex);
  rejects "reject: cue words that are not what the source says" "span.text_mismatch"
    (set (q3 @ [ K "cue"; K "text" ]) (`String "for all releases") ex);
  rejects "reject: paragraph text that no longer matches its hash" "source.text_hash_mismatch"
    (edit ex
       [ K "records"; I patch_only; K "input"; K "text" ]
       (function Some (`String s) -> Some (`String (s ^ " Always.")) | _ -> None));
  rejects "reject: candidate_structure key absent (null is allowed, absent is not)"
    "field.missing"
    (remove [ K "records"; I patch_only; K "candidate"; K "candidate_structure" ] ex);
  rejects "reject: wrong type" "type.mismatch"
    (set [ K "records"; I patch_only; K "candidate"; K "frames" ] (`String "none") ex);
  rejects "reject: two records with one id" "bundle.duplicate_record_id"
    (ex
    |> set [ K "records"; I policy_only; K "id" ] (`String "nr-docker-patch-only-11")
    |> set [ K "records"; I policy_only; K "input"; K "id" ] (`String "nr-docker-patch-only-11"));
  check "reject: not JSON" (codes (Import_b.import_string "{\"records\": [") = [ "json.invalid" ]);

  (* --- unknown labels are kept as written, with a warning --- *)
  let odd =
    ex
    |> set [ K "records"; I policy_only; K "candidate"; K "status" ] (`String "experimental")
    |> set
         [ K "records"; I default_; K "candidate"; K "candidate_structure" ]
         (`Assoc [ ("kind", `String "sequence"); ("items", `List [ `Int 1; `Int 2 ]) ])
  in
  let ob, ow = import_ok (text_of odd) in
  let oc = Result.get_ok (Collection.add Collection.empty ob) |> fst in
  check "unknown: two warnings, nothing refused"
    (List.sort compare (List.map (fun (d : Diagnostic.t) -> d.code) ow)
    = [ "enum.unknown"; "structure.unknown_kind" ]);
  check "unknown: status label kept, not mapped to a known one"
    ((get oc "docker-policy-only-containers-003").candidate.status
    = Model.Other_status "experimental");
  check "unknown: structure kept opaque with its fields"
    (match (get oc "git-add-default-001").candidate.structure with
    | Some { node = Opaque "sequence"; node_extra = [ ("items", _) ] } -> true
    | _ -> false);
  check "unknown: both survive save and reload"
    (match Snapshot.of_string (Snapshot.to_string oc) with
    | Ok oc' -> Collection.equal oc' oc
    | Error _ -> false);

  (* --- hand-written records --- *)
  let k = collection_of constructed in
  let uni = get k "c-unicode-code-identifier" in
  let obj =
    List.find (fun (ro : Model.role) -> ro.role = "object")
      (List.hd uni.candidate.frames).roles
  in
  let obj_span = List.hd obj.phrase.spans in
  check "unicode: code-point span selects the identifier after an accented word"
    (Text.slice uni.paragraph obj_span = Some "\xe9\x98\x9f\xe5\x88\x97\xf0\x9f\x99\x82");
  check "unicode: its byte range is different from its code-point range"
    (match Text.byte_range uni.paragraph obj_span with
    | Some (a, b) -> a = obj_span.start + 1 && b - a = 10 && obj_span.stop - obj_span.start = 3
    | None -> false);
  let must_not = (get k "c-must-not").candidate.structure in
  let not_required = (get k "c-not-required").candidate.structure in
  check "scope: 'must not' is modal over negation"
    (match must_not with
    | Some { node = Modal { child = { node = Negation { node = Frame_ref _; _ }; _ }; _ }; _ } -> true
    | _ -> false);
  check "scope: 'not required' is negation over modal"
    (match not_required with
    | Some { node = Negation { node = Modal { child = { node = Frame_ref _; _ }; _ }; _ }; _ } -> true
    | _ -> false);
  let k' = Result.get_ok (Snapshot.of_string (Snapshot.to_string k)) in
  check "scope: the two stay different after save and reload"
    (Collection.equal k' k
    && (get k' "c-must-not").candidate.structure
       <> (get k' "c-not-required").candidate.structure);

  (* --- a damaged snapshot is refused --- *)
  let snap = json bytes in
  let snapshot_rejects name code j =
    check name (List.mem code (codes (Snapshot.of_string (text_of j))))
  in
  snapshot_rejects "snapshot: edited text is caught by its hash" "snapshot.text_hash_mismatch"
    (set [ K "records"; I patch_only; K "text" ] (`String "Live restore is always supported.") snap);
  snapshot_rejects "snapshot: dangling reference is caught on load" "ref.dangling"
    (set
       [ K "records"; I patch_only; K "candidate"; K "qualifiers"; I 2; K "target"; K "frame" ]
       (`String "f9") snap);
  snapshot_rejects "snapshot: newer version is refused" "snapshot.unsupported_version"
    (set [ K "version" ] (`Int 99) snap);
  snapshot_rejects "snapshot: unknown field is refused" "field.unexpected"
    (set [ K "records"; I patch_only; K "confidence" ] (`Float 0.95) snap);
  check "snapshot: an extractor bundle is not a snapshot"
    (codes (Snapshot.of_string examples) = [ "snapshot.unknown_format" ]);

  (* --- keyword queries: what matched, in which form, and what it rests on --- *)
  let rt = runtime_of examples in
  let ask q = Runtime.query rt q in
  let bases (resp : Query.response) = List.map (fun (r : Query.result) -> r.basis) resp.results in
  let neighbours (resp : Query.response) =
    List.map (fun (id : Id.Record.t) -> (id :> string)) resp.neighbours
  in
  let by_add = ask (Query.Predicate "add") in
  check "query: predicate finds the frame by lemma"
    (ids by_add = [ "git-add-default-001" ]
    && locations by_add "git-add-default-001" = [ Query.Predicate_of (fr "f1") ]);
  check "query: the matched frame sits under default > modal > negation"
    ((placement (get c "git-add-default-001") "f1").paths
    = [ [ Query.Under_default; Under_modal "prediction"; Under_negation ] ]);
  let by_start = ask (Query.Predicate "start") in
  let pre = get c "docker-restart-prerequisite-001" in
  check "query: a frame that is only a condition comes back as a condition"
    (ids by_start = [ "docker-restart-prerequisite-001" ]
    && (placement pre "f2").paths
       = [ [ Query.As_condition { relation = "only_after"; direction = Main_requires_condition } ] ]
    && (placement pre "f2").condition_for = [ qu "q2" ]
    && not (placement pre "f2").independent);
  check "query: the result is the whole statement, both frames and both restrictions"
    (match by_start.results with
    | [ r ] ->
        List.length r.record.candidate.frames = 2
        && List.length r.record.candidate.qualifiers = 2
        && r.record.candidate.structure <> None
    | _ -> false);
  check "query: multi-word lemma, any case and spacing"
    (ids (ask (Query.Predicate "Take  Effect")) = [ "docker-restart-prerequisite-001" ]);
  let by_policy = ask (Query.Keyword "policy") in
  check "keyword: finds other forms of the word through the parser's lemma"
    (ids by_policy = [ "docker-restart-prerequisite-001"; "docker-policy-only-containers-003" ]
    && List.mem (Query.Role_of (fr "f1", "subject")) (locations by_policy "docker-restart-prerequisite-001"));
  check "keyword: structured results first; nothing extracted is reported as source only"
    (bases by_policy = [ Query.Structured; Source_only ]
    && locations by_policy "docker-policy-only-containers-003" = [ Query.Sentence ]);
  check "keyword: an inflected keyword finds the base form too"
    (ids (ask (Query.Keyword "policies")) = ids by_policy
    && Runtime.forms rt "policies" = [ "policies"; "policy" ]);
  let by_patch = ask (Query.Keyword "patch releases") in
  check "keyword: words kept only in an unresolved restriction are found and labelled as such"
    (locations by_patch "nr-docker-patch-only-11" = [ Query.Cue_of (qu "q3") ]
    && bases by_patch = [ Query.Attached_words ]);
  let by_not = ask (Query.Keyword "not") in
  check "keyword: a decided restriction counts as structured, an undecided one does not"
    (ids by_not = [ "git-add-default-001"; "nr-docker-patch-only-11" ]
    && bases by_not = [ Query.Structured; Attached_words ]);
  check "keyword: a match only in a neighbouring sentence is not a result"
    (neighbours by_not = [ "docker-restart-prerequisite-001" ]
    && ids (ask (Query.Keyword "seconds")) = []
    && neighbours (ask (Query.Keyword "seconds")) = [ "docker-restart-prerequisite-001" ]);
  check "keyword: whole words only" (ids (ask (Query.Keyword "restar")) = []);
  check "keyword: nothing found is an empty answer, not an error"
    (let resp = ask (Query.Keyword "kubernetes") in
     resp.results = [] && resp.problem = None && resp.searched = 4);
  check "keyword: a request with no words is refused"
    ((ask (Query.Keyword " -- ")).problem <> None);
  check "query: by record id"
    (ids (ask (Query.Record "nr-docker-patch-only-11")) = [ "nr-docker-patch-only-11" ]);
  check "keyword: works without a parse, on the plain text"
    (let rt = runtime_of constructed in
     ids (Runtime.query rt (Query.Keyword "release memory")) = [ "c-must-not"; "c-not-required"; "c-if-can" ]
     && Runtime.forms rt "stops" = [ "stops" ]);

  (* --- scope composition --- *)
  let all_records = Collection.records c @ Collection.records k in
  let readings (r : Record.t) =
    List.concat_map (fun (cl : Compose.claim) -> cl.readings) (Compose.of_record r).claims
  in
  let shapes r = List.map Scope.shape (readings r) in
  let left (r : Record.t) =
    List.map (fun (id, why) -> ((id : Id.Qualifier.t :> string), why)) (Compose.of_record r).residual
  in
  let f1 = Scope.S_atom (fr "f1") and f2 = Scope.S_atom (fr "f2") in
  check "compose: same tree as the extractor wherever the extractor proposed one"
    (List.for_all
       (fun (r : Record.t) ->
         match Compose.agreement r with Same | No_proposal -> true | Different -> false)
       all_records
    && List.length (List.filter (fun r -> Compose.agreement r = Compose.Same) all_records) = 5);
  check "compose: default over modal over negation, built from the flat qualifiers"
    (shapes (get c "git-add-default-001") = [ S_default (S_modal ("prediction", S_not f1)) ]);
  check "compose: only-after is a necessary condition with the main clause as consequent"
    (match readings (get c "docker-restart-prerequisite-001") with
    | [ Conditional { reading = Necessary; condition = Atom cf; consequent = Atom mf; _ } ] ->
        cf = fr "f2" && mf = fr "f1"
    | _ -> false);
  check "compose: 'must not' and 'not required' follow the recorded order"
    (shapes (get k "c-must-not") = [ S_modal ("necessity", S_not f1) ]
    && shapes (get k "c-not-required") = [ S_not (S_modal ("necessity", f1)) ]);
  check "compose: with no recorded order, both orders are kept as separate readings"
    (shapes (get k "c-may-not")
     = [ S_modal ("possibility", S_not f1); S_not (S_modal ("possibility", f1)) ]
    &&
    match (Compose.of_record (get k "c-may-not")).coverage with
    | Partial gaps -> List.mem Compose.Several_readings gaps
    | Whole -> false);
  check "compose: each reading is complete in itself; none borrows from another"
    (List.for_all
       (fun s -> List.sort compare (Scope.qualifiers s) = [ qu "q1"; qu "q2" ])
       (readings (get k "c-may-not")));
  check "compose: a condition goes outermost, the modal stays on the consequent"
    (shapes (get k "c-if-can") = [ S_conditional ("if", f2, S_modal ("possibility", f1)) ]
    &&
    match readings (get k "c-if-can") with
    | [ Conditional { reading = Guard; _ } ] -> true
    | _ -> false);
  check "compose: unresolved qualifiers are never composed and are all listed"
    (shapes r = [ f1 ]
    && left r = [ ("q1", Compose.Not_decided); ("q2", Not_decided); ("q3", Not_decided) ]);
  let mutated path v =
    get (collection_of (text_of (set ([ K "records"; I default_; K "candidate" ] @ path) v ex)))
      "git-add-default-001"
  in
  let two_negations = mutated [ K "qualifiers"; I 2; K "kind" ] (`String "negation") in
  check "compose: two negations on one frame are left alone, not ordered by guess"
    (shapes two_negations = [ S_modal ("prediction", f1) ]
    && left two_negations = [ ("q2", Compose.Several_of_a_kind); ("q3", Several_of_a_kind) ]);
  let undecided_modal =
    mutated [ K "qualifiers"; I 0; K "interpretation_status" ] (`String "unresolved")
  in
  check "compose: nothing is built around an undecided modal"
    (shapes undecided_modal = [ f1 ]
    && left undecided_modal
       = [ ("q1", Compose.Not_decided); ("q2", Order_undecided); ("q3", Order_undecided) ]);
  check "compose: whole only when nothing is left over and the extractor reports full coverage"
    (List.for_all
       (fun (r : Record.t) ->
         let comp = Compose.of_record r in
         (comp.coverage = Whole)
         = (r.candidate.status = Model.Pattern_covered
           && comp.residual = []
           && List.length comp.claims = 1))
       all_records
    && (Compose.of_record two_negations).coverage <> Whole);
  (* Every qualifier is in exactly one place: an operator in every reading,
     a local modifier, or the residual list. *)
  let accounted (r : Record.t) =
    let comp = Compose.of_record r in
    let rs = readings r in
    List.for_all
      (fun (q : Model.qualifier) ->
        let is id = Id.Qualifier.equal id q.qualifier_id in
        let in_residual = List.exists (fun (id, _) -> is id) comp.residual in
        let used_any = List.exists (fun s -> List.exists is (Scope.qualifiers s)) rs in
        let used_all = rs <> [] && List.for_all (fun s -> List.exists is (Scope.qualifiers s)) rs in
        let modifier = q.interpretation = Supported && q.action = Modifier in
        used_any = used_all
        && List.length (List.filter Fun.id [ in_residual; used_all; modifier ]) = 1)
      r.candidate.qualifiers
  in
  check "compose: every qualifier is an operator, a modifier or listed as left over, exactly one"
    (List.for_all accounted (two_negations :: undecided_modal :: all_records));

  (* --- the chain: the extractor's structure as one tree --- *)
  let chain ?view ?source id c = Chain.of_record ?view ?source (get c id) in
  let roots (ch : Chain.chain) = List.concat_map (fun (cl : Chain.claim) -> cl.readings) ch.claims in
  let cue_id (q : Model.qualifier option) =
    Option.map (fun (q : Model.qualifier) -> (q.qualifier_id :> string)) q
  in
  let scope_removed = Chain.Without_kinds Import_b.scope_operator_kinds in
  check "chain: operators outside, frame inside, each paired with the words that signalled it"
    (match roots (chain "git-add-default-001" c) with
    | [
     Operator
       {
         operator = Op_default;
         cue = d;
         branches =
           [
             ( None,
               Operator
                 {
                   operator = Op_modal "prediction";
                   cue = m;
                   branches =
                     [
                       ( None,
                         Operator
                           {
                             operator = Op_negation;
                             cue = n;
                             branches = [ (None, Statement { frame; attached = [] }) ];
                           } );
                     ];
                 } );
           ];
       };
    ] ->
        cue_id d = Some "q3" && cue_id m = Some "q1" && cue_id n = Some "q2"
        && frame.frame_id = fr "f1"
    | _ -> false);
  check "chain: a conditional carries both sides, each with its own restrictions"
    (match roots (chain "docker-restart-prerequisite-001" c) with
    | [
     Operator
       {
         operator =
           Op_conditional { relation = "only_after"; direction = Main_requires_condition; _ };
         cue;
         branches =
           [
             (Some "condition", Statement { frame = cond; attached = [ manner ] });
             (Some "consequent", Statement { frame = main; attached = [] });
           ];
       };
    ] ->
        cue_id cue = Some "q2" && cond.frame_id = fr "f2" && main.frame_id = fr "f1"
        && manner.qualifier.qualifier_kind = "manner"
    | _ -> false);
  check "chain: the extractor's view invents no operator and adds no reading"
    (let ch = chain "nr-docker-patch-only-11" c in
     (not ch.proposed)
     &&
     match roots ch with
     | [ Statement { attached; _ } ] ->
         List.length attached = 3
         && List.for_all
              (fun (a : Chain.attached) ->
                a.qualifier.interpretation = Model.Unresolved && a.reading = None)
              attached
     | _ -> false);
  check "chain: nothing extracted gives an empty tree, not an error"
    (roots (chain "docker-policy-only-containers-003" c) = []);
  (* The same record with the proposed structure taken away: the condition
     frame must hang under the restriction that uses it. *)
  let unstructured =
    collection_of
      (text_of
         (set [ K "records"; I prerequisite; K "candidate"; K "candidate_structure" ] `Null ex))
  in
  check "chain: a frame used only as a condition hangs under its restriction"
    (match roots (chain "docker-restart-prerequisite-001" unstructured) with
    | [ Statement { frame; attached = [ { qualifier; condition = Some (Statement cond); _ } ] } ] ->
        frame.frame_id = fr "f1"
        && qualifier.qualifier_kind = "only_after"
        && cond.frame.frame_id = fr "f2"
        && List.length cond.attached = 1
    | _ -> false);
  check "chain: 'must not' and 'not required' give different trees"
    (match (roots (chain "c-must-not" k), roots (chain "c-not-required" k)) with
    | ( [ Operator { operator = Op_modal _; branches = [ (_, Operator { operator = Op_negation; _ }) ]; _ } ],
        [ Operator { operator = Op_negation; branches = [ (_, Operator { operator = Op_modal _; _ }) ]; _ } ] ) ->
        true
    | _ -> false);
  check "view: with scope removed, the condition frame stands alone and other restrictions stay"
    (match roots (chain ~view:scope_removed "docker-restart-prerequisite-001" c) with
    | [ Statement { frame = a; attached = [] }; Statement { frame = b; attached = [ manner ] } ] ->
        a.frame_id = fr "f1" && b.frame_id = fr "f2" && manner.qualifier.qualifier_kind = "manner"
    | _ -> false);
  check "view: frames only drops every restriction"
    (match roots (chain ~view:Frames_only "nr-docker-patch-only-11" c) with
    | [ Statement { attached = []; _ } ] -> true
    | _ -> false);

  (* --- the core's own scope and readings --- *)
  check "core: where the extractor proposed a structure, the core's tree has the same shape"
    (match (roots (chain ~source:Core "git-add-default-001" c), roots (chain "git-add-default-001" c)) with
    | ( [ Operator { operator = Op_default; cue = Some _; branches = [ (_, Operator { operator = Op_modal _; _ }) ] } ],
        [ Operator { operator = Op_default; branches = [ (_, Operator { operator = Op_modal _; _ }) ]; _ } ] ) ->
        (chain ~source:Core "git-add-default-001" c).coverage = Some Compose.Whole
    | _ -> false);
  check "core: a condition the extractor decided becomes the outermost operator"
    (match roots (chain ~source:Core "c-if-can" k) with
    | [
     Operator
       {
         operator = Op_condition { relation = "if"; reading = Guard };
         branches =
           [
             (Some "condition", Statement _);
             (Some "consequent", Operator { operator = Op_modal "possibility"; _ });
           ];
         _;
       };
    ] ->
        true
    | _ -> false);
  check "core: an open order gives separate trees, one claim"
    (match (chain ~source:Core "c-may-not" k).claims with
    | [ { readings = [ Operator { operator = Op_modal _; _ }; Operator { operator = Op_negation; _ } ] } ] ->
        true
    | _ -> false);
  (* "may" left undecided by the extractor, next to a negation. *)
  let may_undecided =
    get
      (collection_of
         (text_of
            (json constructed
            |> set [ K "records"; I 3; K "candidate"; K "qualifiers"; I 0; K "interpretation_status" ]
                 (`String "unresolved")
            |> remove [ K "records"; I 3; K "candidate"; K "qualifiers"; I 0; K "modal_force" ])))
      "c-may-not"
  in
  check "core: undecided 'may' with a negation gives possibly-not and not-permitted"
    (shapes may_undecided
     = [ S_modal ("possibility", S_not f1); S_not (S_modal ("permission", f1)) ]
    && left may_undecided = [] && accounted may_undecided);
  let reading id n =
    Option.map
      (fun (x : Refine.t) -> x.kind)
      (Refine.restriction (get c id) (List.nth (get c id).candidate.qualifiers n))
  in
  check "refine: what 'allows' governs is read as its complement"
    (reading "nr-docker-patch-only-11" 1 = Some Refine.Complement);
  check "refine: a clause joined by 'but' is a contrast, an unbound 'you' a participant"
    (reading "nr-docker-patch-only-11" 2 = Some Refine.Contrast
    && reading "nr-docker-patch-only-11" 0 = Some (Refine.Participant "iobj"));
  check "refine: restrictions the extractor decided are left alone"
    (reading "docker-restart-prerequisite-001" 0 = None
    && reading "git-add-default-001" 1 = None);
  check "refine: the extractor's verdict is not changed by a reading"
    (match roots (chain ~source:Core "nr-docker-patch-only-11" c) with
    | [ Statement { attached; _ } ] ->
        List.for_all
          (fun (a : Chain.attached) ->
            a.qualifier.interpretation = Model.Unresolved && a.reading <> None)
          attached
    | _ -> false);
  check "refine: without a parse there is nothing to read from"
    (List.for_all
       (fun (r : Record.t) ->
         List.for_all (fun q -> Refine.restriction r q = None) r.candidate.qualifiers)
       (Collection.records k));

  (* --- clauses inside words the extractor left undecided --- *)
  let p = collection_of parsed in
  let first_restriction (r : Record.t) = List.hd r.candidate.qualifiers in
  let link id = Clause.of_restriction (get p id) (first_restriction (get p id)) in
  let clause_of id = match link id with Some { body = Read cl; _ } -> Some cl | _ -> None in
  let sent_back id =
    match link id with Some { body = Words r; _ } -> Some (Clause.reason_code r) | _ -> None
  in
  let parts (cl : Clause.clause) =
    List.map (fun (x : Clause.phrase) -> (x.label, x.text)) cl.participants
  in
  check "clause: a clause is read with its predicate and participants"
    (match clause_of "p-until" with
    | Some cl -> cl.lemma = "drain" && parts cl = [ ("subject", "the queue") ] && cl.joined = []
    | None -> false);
  check "clause: an introducing word the parser hung elsewhere sends the words back"
    (clause_of "p-until-misattached" = None
    && sent_back "p-until-misattached" = Some "marker_elsewhere");
  check "clause: inline code stands as one participant, whatever the parser made of its inside"
    (match clause_of "p-code-object" with
    | Some cl -> parts cl = [ ("subject", "you"); ("object", "git gc") ]
    | None -> false);
  check "clause: inline code read as a verb sends the words back"
    (sent_back "p-code-grammar" = Some "code_as_grammar");
  check "clause: a passive subject without a passive auxiliary sends the words back"
    (sent_back "p-even-if-passive" = Some "passive_without_auxiliary");
  check "clause: from the introducing word alone, the clause is found and marked as outside the cue"
    (match link "p-even-if-empty" with
    | Some { beyond_cue = true; text; body = Read cl; _ } ->
        text = "even if the queue is empty" && cl.lemma = "empty" && cl.auxiliaries = [ "is" ]
    | _ -> false);
  check "clause: a word with no place sends the whole clause back, not the clause without it"
    (sent_back "p-but-not-if" = Some "unplaced_words");
  check "clause: negation and auxiliary are kept as written"
    (match clause_of "p-negated" with
    | Some cl -> cl.negation = Some "not" && cl.auxiliaries = [ "does" ]
    | None -> false);
  check "clause: clauses inside clauses, each with the word that introduces it"
    (match clause_of "p-nested" with
    | Some
        {
          lemma = "control";
          joined =
            [
              {
                reading = Some { kind = Complement; marker = "whether"; _ };
                body =
                  Read
                    {
                      lemma = "start";
                      joined =
                        [ { reading = Some { kind = Time "when"; _ }; body = Read { lemma = "exit"; _ }; _ } ];
                      _;
                    };
                _;
              };
            ];
          _;
        } ->
        true
    | _ -> false);
  check "clause: a phrase is not a clause: nothing to read and nothing wrong"
    (link "p-phrase" = None && Refine.restriction (get p "p-phrase") (first_restriction (get p "p-phrase")) <> None);
  check "clause: words that are not one phrase are sent back"
    (sent_back "p-two-heads" = Some "several_heads");
  check "clause: a participant that is not one run of words sends the clause back"
    (sent_back "p-broken" = Some "broken_phrase");
  check "clause: a particle belongs to the predicate"
    (match clause_of "p-particle" with
    | Some cl -> cl.lemma = "shut down" && List.length cl.anchor = 2
    | None -> false);
  check "clause: a sentence with no frame is read when its parse holds together, sent back when not"
    ((match Clause.of_sentence (get p "p-sentence-read") with
     | Some { body = Read cl; _ } -> cl.lemma = "restart" && parts cl = [ ("object", "the worker") ]
     | _ -> false)
    && (match Clause.of_sentence (get p "p-sentence-pronoun") with
       | Some { body = Words (No_predicate "PRON"); _ } -> true
       | _ -> false)
    && Clause.of_sentence (get p "p-until") = None);
  check "clause: extractor's example: a phrase negated on its own is not hung on a clause"
    (match
       Clause.of_restriction (get c "nr-docker-patch-only-11")
         (List.nth (get c "nr-docker-patch-only-11").candidate.qualifiers 2)
     with
    | Some
        {
          joiner = Some "but";
          body =
            Read { lemma = "support"; passive = true; joined = [ { body = Words (Negation_inside _); _ } ]; _ };
          _;
        } ->
        true
    | _ -> false);
  check "clause: extractor's example: a loosely hung clause sends the whole sentence back"
    (match Clause.of_sentence (get c "docker-policy-only-containers-003") with
    | Some { body = Words (Loose_clause _); _ } -> true
    | _ -> false);
  check "clause: read on what the extractor framed, it finds the same clause"
    (let r = get c "docker-restart-prerequisite-001" in
     match List.map (Clause.of_frame r) r.candidate.frames with
     | [ Some { body = Read main; _ }; Some { reading = Some { kind = Time "after"; _ }; body = Read cond; _ } ] ->
         (* The extractor treats "take effect" as one predicate; the parse has a verb and its object. *)
         main.lemma = "take"
         && parts main = [ ("subject", "A restart policy"); ("object", "effect") ]
         && cond.lemma = "start"
         && parts cond = [ ("subject", "a container") ]
     | _ -> false);
  check "clause: restrictions the extractor decided are not read again"
    (List.for_all
       (fun (r : Record.t) ->
         List.for_all
           (fun (q : Model.qualifier) ->
             q.interpretation <> Model.Supported || Clause.of_restriction r q = None)
           r.candidate.qualifiers)
       (Collection.records c @ Collection.records k));
  (* Whatever is returned says exactly what the source says at the spans it
     gives, lies inside the sentence, and no two parts of a clause share a
     word. *)
  let hull (spans : Text.span list) : Text.span =
    {
      start = List.fold_left (fun a (x : Text.span) -> min a x.start) max_int spans;
      stop = List.fold_left (fun a (x : Text.span) -> max a x.stop) 0 spans;
    }
  in
  let rec sound (r : Record.t) (outer : Text.span) (l : Clause.link) =
    let says text spans =
      String.concat " " (List.filter_map (Text.slice r.paragraph) spans) = text
    in
    let within (x : Text.span) = outer.start <= x.start && x.stop <= outer.stop in
    let apart (a : Text.span) (b : Text.span) = a.stop <= b.start || b.stop <= a.start in
    let rec disjoint = function
      | [] -> true
      | x :: tl -> List.for_all (apart x) tl && disjoint tl
    in
    says l.text l.spans && l.spans <> []
    && List.for_all within l.spans
    &&
    match l.body with
    | Words _ -> true
    | Read cl ->
        let mine = hull l.spans in
        let inside (x : Text.span) = mine.start <= x.start && x.stop <= mine.stop in
        let phrases = cl.participants @ cl.modifiers in
        let below =
          List.filter
            (fun (j : Clause.link) -> match j.body with Words (Broken_phrase _) -> false | _ -> true)
            cl.joined
        in
        cl.lemma <> ""
        && List.for_all (fun (x : Clause.phrase) -> says x.text x.spans && List.for_all inside x.spans) phrases
        && List.for_all inside cl.anchor
        && disjoint
             (cl.anchor
             @ List.concat_map (fun (x : Clause.phrase) -> x.spans) phrases
             @ List.concat_map (fun (j : Clause.link) -> j.spans) below)
        && List.for_all (sound r mine) cl.joined
  in
  let all_sound (r : Record.t) =
    List.for_all (fun (_, l) -> sound r r.target_span l) (Clause.of_record r)
  in
  check "clause: every reading quotes the source exactly, inside the sentence, with no word used twice"
    (List.for_all all_sound (Collection.records c @ Collection.records p @ Collection.records k)
    && List.exists (fun r -> Clause.of_record r <> []) (Collection.records c));
  check "clause: each read clause and each region sent back is counted once"
    (let read, back =
       List.fold_left
         (fun (n, b) (_, l) ->
           let n', b' = Clause.tally l in
           (n + n', b + List.length b'))
         (0, [] |> List.length)
         (List.concat_map Clause.of_record (Collection.records p))
     in
     read = 9 && back = 7);
  let prt = runtime_of parsed in
  check "query: a predicate the core read is found, after what the extractor framed, and named as such"
    (let resp = Runtime.query prt (Query.Predicate "exit") in
     ids resp = [ "p-even-if-passive"; "p-even-if-empty"; "p-nested" ]
     && List.map (fun (r : Query.result) -> r.basis) resp.results
        = [ Structured; Structured; Core_read ]
     && locations resp "p-nested" = [ Read_predicate (Restriction (qu "q1"), "exit") ]);
  check "query: with the core's readings switched off, only the extractor's frames answer"
    (ids (Runtime.query ~derived:false prt (Query.Predicate "exit"))
     = [ "p-even-if-passive"; "p-even-if-empty" ]
    && ids (Runtime.query ~derived:false prt (Query.Predicate "shut down")) = []
    && ids (Runtime.query prt (Query.Predicate "shut down")) = [ "p-particle" ]);
  check "query: a sentence the extractor gave nothing for is found through the core's reading"
    (let resp = Runtime.query prt (Query.Predicate "restart") in
     ids resp = [ "p-but-not-if"; "p-sentence-read" ]
     && locations resp "p-sentence-read" = [ Read_predicate (Whole_sentence, "restart") ]);
  check "query: a keyword in a read clause ranks above the same keyword in words sent back"
    (let resp = Runtime.query prt (Query.Keyword "drains") in
     ids resp = [ "p-until"; "p-negated"; "p-until-misattached"; "p-broken" ]
     && List.map (fun (r : Query.result) -> r.basis) resp.results
        = [ Core_read; Core_read; Attached_words; Attached_words ]);
  check "clause: readings are the same after save and reload"
    (match Snapshot.of_string (Snapshot.to_string p) with
    | Ok p' ->
        List.for_all
          (fun (r : Record.t) ->
            Inspect.record r = Inspect.record (get p' (r.id :> string)))
          (Collection.records p)
    | Error _ -> false);
  (* A parse damaged at random: wrong heads, cycles, wrong relations. Every
     reading that still comes out must be sound; nothing may raise or loop. *)
  let parse_rng = Random.State.make [| 6120 |] in
  let relations =
    [ "nsubj"; "nsubj:pass"; "obj"; "obl"; "advcl"; "ccomp"; "xcomp"; "conj"; "cc"; "mark"; "advmod";
      "aux"; "aux:pass"; "cop"; "case"; "det"; "amod"; "parataxis"; "root"; "compound:prt"; "punct" ]
  in
  let damaged () =
    let j = json parsed in
    let n_records = match j with `Assoc kvs -> (match List.assoc "records" kvs with `List l -> List.length l | _ -> 0) | _ -> 0 in
    let rec hit j times =
      if times = 0 then j
      else
        let ri = Random.State.int parse_rng n_records in
        let wi = Random.State.int parse_rng 6 in
        let at_word = [ K "records"; I ri; K "syntax"; I 0; K "words"; I wi ] in
        let j =
          match Random.State.int parse_rng 3 with
          | 0 -> set (at_word @ [ K "head" ]) (`Int (Random.State.int parse_rng 9)) j
          | 1 ->
              set (at_word @ [ K "deprel" ])
                (`String (List.nth relations (Random.State.int parse_rng (List.length relations))))
                j
          | _ ->
              set (at_word @ [ K "upos" ])
                (`String (List.nth [ "VERB"; "NOUN"; "ADJ"; "ADV"; "SCONJ"; "AUX"; "PUNCT" ] (Random.State.int parse_rng 7)))
                j
        in
        hit j (times - 1)
    in
    hit j (1 + Random.State.int parse_rng 4)
  in
  check "robust: 400 randomly damaged parses, every reading still sound, none crashes"
    (List.for_all Fun.id
       (List.init 400 (fun _ ->
            match Import_b.import_string (text_of (damaged ())) with
            | Ok (b, _) -> (
                match Collection.add Collection.empty b with
                | Ok (col, _) -> (
                    match List.for_all all_sound (Collection.records col) with
                    | ok -> ok
                    | exception _ -> false)
                | Error _ -> true)
            | Error _ -> true)));

  (* --- results for the benchmark --- *)
  let rec at (j : Json.t) path : Json.t =
    match (path, j) with
    | [], j -> j
    | K k :: tl, `Assoc kvs -> (
        match List.assoc_opt k kvs with Some v -> at v tl | None -> `Null)
    | I i :: tl, `List l -> at (List.nth l i) tl
    | _ -> `Null
  in
  let queries = Result.get_ok (Results.parse_queries (read "fixtures/queries.example.json")) in
  let full = Results.run ~view:Full rt queries in
  let records_of (out : Json.t) =
    match at out [ K "queries" ] with
    | `List qs ->
        List.map
          (fun q ->
            match at q [ K "results" ] with
            | `List rs -> List.map (fun r -> at r [ K "record" ]) rs
            | _ -> [])
          qs
    | _ -> []
  in
  check "results: five queries read from the example set" (List.length queries = 5);
  check "results: without timing, the output is a function of collection and queries"
    (Results.to_string full = Results.to_string (Results.run ~view:Full rt queries));
  check "results: every view returns the same records in the same order"
    (records_of (Results.run ~view:scope_removed rt queries) = records_of full
    && records_of (Results.run ~view:Frames_only rt queries) = records_of full
    && List.exists (fun l -> l <> []) (records_of full));
  check "results: a result names what it rests on and whether the extractor calls it complete"
    (at full [ K "queries"; I 0; K "results"; I 0; K "basis" ] = `String "structured"
    && at full [ K "queries"; I 0; K "results"; I 0; K "extractor_reports_complete" ] = `Bool true
    && at full [ K "queries"; I 0; K "results"; I 1; K "basis" ] = `String "source_only"
    && at full [ K "queries"; I 1; K "results"; I 0; K "unresolved_restrictions" ] = `Int 3);
  check "results: the statement carries participants, restrictions and the proposed structure"
    (at full [ K "queries"; I 4; K "results"; I 0; K "statement"; K "structure"; K "operator" ]
     = `String "conditional"
    && at full [ K "queries"; I 4; K "results"; I 0; K "statement"; K "frames"; I 0; K "participants"; I 0; K "role" ]
       = `String "subject"
    && at full [ K "queries"; I 4; K "results"; I 0; K "statement"; K "restrictions"; I 1; K "condition_frame" ]
       = `String "f2");
  check "results: with scope removed the structure and scope restrictions are gone, the rest stays"
    (let out = Results.run ~view:scope_removed rt queries in
     at out [ K "view" ] = `String "scope_removed"
     && at out [ K "queries"; I 4; K "results"; I 0; K "statement"; K "structure" ] = `Null
     && at out [ K "queries"; I 4; K "results"; I 0; K "statement"; K "restrictions" ]
        |> (function `List [ q ] -> at q [ K "kind" ] = `String "manner" | _ -> false));
  check "results: the core's scope and readings sit beside the extractor's, never in place of them"
    (at full [ K "scope_source" ] = `String "core"
    && at full [ K "queries"; I 1; K "results"; I 0; K "statement"; K "restrictions"; I 1; K "interpretation" ]
       = `String "unresolved"
    && at full [ K "queries"; I 1; K "results"; I 0; K "statement"; K "restrictions"; I 1; K "core_reading"; K "kind" ]
       = `String "complement"
    && at full [ K "queries"; I 4; K "results"; I 0; K "statement"; K "composed"; K "whole_sentence" ]
       = `Bool true
    &&
    let plain = Results.run ~source:Extractor ~view:Full rt queries in
    at plain [ K "scope_source" ] = `String "extractor"
    && at plain [ K "queries"; I 1; K "results"; I 0; K "statement"; K "composed" ] = `Null
    && records_of plain = records_of full);
  check "results: the forms a keyword was allowed to match are recorded"
    (at full [ K "queries"; I 0; K "forms" ] = `List [ `List [ `String "policy" ] ]);
  check "results: timing adds latency and nothing else"
    (match at (Results.run ~timing:3 ~view:Full rt queries) [ K "queries"; I 0; K "latency_ms"; K "runs" ] with
    | `Int 3 -> true
    | _ -> false);
  check "results: a bad query set is refused with a reason"
    (codes (Results.parse_queries "{\"queries\": [{\"keyword\": \"a\", \"predicate\": \"b\"}]}")
     = [ "queries.invalid" ]
    && codes (Results.parse_queries "{\"queries\": [{\"id\": \"x\", \"keyword\": \"a\"}, {\"id\": \"x\", \"keyword\": \"b\"}]}")
       = [ "queries.invalid" ]);

  (* --- the runtime: same answers after reload, unchanged after a refusal --- *)
  let requests =
    [
      Query.Predicate "add"; Predicate "start"; Keyword "patch releases"; Keyword "restart";
      Keyword "containers"; Keyword "kubernetes"; Record "git-add-default-001";
    ]
  in
  let answers rt = List.map (fun q -> Inspect.response (Runtime.query rt q)) requests in
  let before = answers rt in
  let rt2 = Runtime.create () in
  check "runtime: every query answers the same after save and load"
    (Runtime.save rt "runtime.snapshot" = Ok ()
    && Runtime.load rt2 "runtime.snapshot" = Ok ()
    && answers rt2 = before);
  check "runtime: a conflicting bundle is refused and answers do not change"
    (Result.is_error (Runtime.import_string rt (text_of changed)) && answers rt = before);
  check "runtime: an unreadable snapshot is refused and answers do not change"
    (Result.is_error (Runtime.load rt "fixtures/b-v0.11/examples.candidates.plain.json")
    && answers rt = before);
  check "runtime: importing the same bundle again does not duplicate answers"
    (Result.is_ok (Runtime.import_string rt examples) && answers rt = before);
  check "repl: bad commands answer in text and never raise"
    (List.for_all
       (fun line -> Repl.execute rt line <> None)
       [ ""; "query"; "query keyword"; "show"; "show nope"; "load /no/such/file"; "import /no/such"; "\"unterminated" ]
    && Repl.execute rt "quit" = None);

  (* --- records the extractor failed on (B v0.13 failure bundles) --- *)
  let failure_case name = read ("fixtures/b-v0.13/failures/" ^ name ^ ".json") in
  let cases =
    [ "parse_error"; "alignment_error"; "extraction_error"; "mixed_batch";
      "missing_target_parse_error"; "invalid_target" ]
  in
  let failed_of name =
    List.filter (fun (r : Record.t) -> r.failure <> None)
      (Collection.records (collection_of (failure_case name)))
  in
  check "failure: each of the six bundles is imported"
    (List.for_all (fun n -> Result.is_ok (Import_b.import_string (failure_case n))) cases);
  check "failure: a failed record has no frame, no restriction, no structure and no parse"
    (List.for_all
       (fun n ->
         let l = failed_of n in
         l <> []
         && List.for_all
              (fun (r : Record.t) ->
                r.candidate.status = Model.Not_extracted
                && r.candidate.frames = [] && r.candidate.qualifiers = []
                && r.candidate.structure = None && r.words = []
                && r.runtime_status <> "ok")
              l)
       cases);
  let whole (r : Record.t) =
    r.target_span.start = 0 && r.target_span.stop = Text.length r.paragraph
  in
  let stands name =
    match failed_of name with
    | [ ({ failure = Some f; _ } as r) ] -> Some (f.stands_for, whole r, r.runtime_status)
    | _ -> None
  in
  check "failure: a sentence the extractor confirmed is kept"
    (match failed_of "extraction_error" with
    | [ ({ failure = Some { stands_for = Validated_sentence; error_type = "RuntimeError"; _ }; _ } as r) ] ->
        r.target_span = { Text.start = 0; stop = 73 }
        && Record.sentence r
           = "A restart policy only takes effect after a container starts successfully."
    | _ -> false);
  check "failure: without a confirmed sentence the record is its whole input"
    (stands "invalid_target" = Some (Whole_input, true, "alignment_or_contract_error")
    && stands "missing_target_parse_error" = Some (Whole_input, true, "parse_error")
    && stands "parse_error" = Some (Whole_input, true, "parse_error")
    && stands "alignment_error" = Some (Whole_input, true, "alignment_or_contract_error"));
  check "failure: the target the extractor rejected stays in the input as written"
    (match failed_of "invalid_target" with
    | [ r ] -> List.assoc_opt "target_span" r.input_extra = Some (`List [ `Int 0; `Int 258 ])
    | _ -> false);
  check "failure: the saved parse of a failed record is kept verbatim"
    (match failed_of "extraction_error" with
    | [ r ] -> (
        match List.assoc_opt "syntax" r.record_extra with Some (`List (_ :: _)) -> true | _ -> false)
    | _ -> false);
  let mixed = json (failure_case "mixed_batch") in
  let mixed_c = collection_of (failure_case "mixed_batch") in
  check "failure: the healthy neighbours stay, in order"
    (List.map (fun (r : Record.t) -> ((r.id :> string), r.failure <> None)) (Collection.records mixed_c)
    = [ ("git-add-default-001", false); ("docker-restart-prerequisite-001", true);
        ("git-ignore-errors-status-004", false) ]);
  check "failure: healthy neighbours are what they are without the failed record"
    (let alone =
       collection_of
         (text_of
            (edit mixed [ K "records" ] (function
              | Some (`List [ a; _; b ]) -> Some (`List [ a; b ])
              | _ -> failwith "expected three records")))
     in
     List.for_all
       (fun id ->
         let a = get mixed_c id and b = get alone id in
         a.candidate = b.candidate && a.words = b.words && a.digest = b.digest
         && Results.statement Full a = Results.statement Full b)
       [ "git-add-default-001"; "git-ignore-errors-status-004" ]);
  let mixed_rt = runtime_of (failure_case "mixed_batch") in
  check "failure: a keyword finds the failed record as source text only"
    (let resp = Runtime.query mixed_rt (Keyword "takes effect") in
     match resp.results with
     | [ { basis = Source_only; hits = [ { location = Sentence; _ } ]; record; _ } ] ->
         (record.id :> string) = "docker-restart-prerequisite-001"
     | _ -> false);
  check "failure: no predicate query returns a failed record, with or without core readings"
    (List.for_all
       (fun lemma ->
         List.for_all
           (fun derived ->
             not
               (List.mem "docker-restart-prerequisite-001"
                  (ids (Runtime.query ~derived mixed_rt (Predicate lemma)))))
           [ true; false ])
       [ "take"; "take effect"; "start"; "takes"; "starts" ]);
  check "failure: asking for the record by id answers with source text only"
    (match (Runtime.query mixed_rt (Record "docker-restart-prerequisite-001")).results with
    | [ { basis = Source_only; _ } ] -> true
    | _ -> false);
  check "failure: save and reload keep every failed record as it was"
    (List.for_all
       (fun n ->
         let c = collection_of (failure_case n) in
         match Snapshot.of_string (Snapshot.to_string c) with
         | Ok c' -> Collection.equal c c'
         | Error _ -> false)
       cases);
  let lines text = List.filter (fun l -> l <> "") (String.split_on_char '\n' text) in
  check "failure: the export has a line for every record, failed ones included"
    (let out = lines (Results.export ~view:Full mixed_rt) in
     List.length out = 3
     &&
     match json (List.nth out 1) with
     | `Assoc kvs -> (
         List.assoc_opt "extraction_status" kvs = Some (`String "not_extracted")
         && List.assoc_opt "runtime_status" kvs = Some (`String "extraction_error")
         && (match List.assoc_opt "failure" kvs with
            | Some (`Assoc f) -> List.assoc_opt "stands_for" f = Some (`String "sentence")
            | _ -> false)
         &&
         match List.assoc_opt "statement" kvs with
         | Some (`Assoc st) -> List.assoc_opt "frames" st = Some (`List [])
         | _ -> false)
     | _ -> false);
  check "failure: the view shows the error and never a frame"
    (match failed_of "invalid_target" with
    | [ r ] ->
        let text = Inspect.record r in
        let has needle =
          let n = String.length needle and m = String.length text in
          let rec go i = i + n <= m && (String.sub text i n = needle || go (i + 1)) in
          go 0
        in
        has "error: ValueError: Invalid nonempty Unicode character span: [0, 258]"
        && has "whole input [0,257)" && has "frames: (none)" && not (has "sentence [")
    | _ -> false);
  let extraction_error = json (failure_case "extraction_error") in
  let failed_record = [ K "records"; I 0 ] in
  rejects "failure: reject a null candidate on a record that ran ok" "record.inconsistent"
    (set (failed_record @ [ K "runtime_status" ]) (`String "ok") extraction_error);
  rejects "failure: reject a null candidate with no error" "field.missing"
    (remove (failed_record @ [ K "error" ]) extraction_error);
  rejects "failure: reject a failed record whose text does not match its hash"
    "source.text_hash_mismatch"
    (set (failed_record @ [ K "input"; K "text" ]) (`String "Another paragraph entirely, long enough to hold the sentence span it had.") extraction_error);
  rejects "failure: reject a confirmed sentence outside the text" "span.out_of_range"
    (set (failed_record @ [ K "target_span" ]) (`List [ `Int 0; `Int 100000 ]) extraction_error);
  rejects "failure: not_extracted is not a status a candidate can claim" "record.inconsistent"
    (set [ K "records"; I default_; K "candidate"; K "status" ] (`String "not_extracted") ex);
  check "failure: a healthy bundle is still refused whole for one corrupt record"
    (List.mem "span.text_mismatch"
       (codes
          (Import_b.import_string
             (text_of
                (set [ K "records"; I 0; K "candidate"; K "evidence"; K "text" ] (`String "other words") mixed)))));
  check "failure: a snapshot cannot give a failed record a frame or a parse"
    (let snap = json (Snapshot.to_string (collection_of (failure_case "extraction_error"))) in
     let bad path v = codes (Snapshot.of_string (text_of (set ([ K "records"; I 0 ] @ path) v snap))) in
     List.mem "record.inconsistent"
       (bad [ K "words" ]
          (`List [ `List [ `Int 0; `Int 1; `String "a"; `String "DET"; `String "det"; `Int 0; `Int 1; `Int 2 ] ]))
     && List.mem "record.inconsistent" (bad [ K "candidate"; K "status" ] (`String "partial"))
     && List.mem "record.inconsistent" (bad [ K "failure"; K "stands_for" ] (`String "whole_input")));

  (* --- nominal predicates (B v0.13) and what reaches the results --- *)
  let pep8 = read "fixtures/b-v0.13/nominal_pep8.json" in
  let pep8_rt = runtime_of pep8 in
  let comments = get (Runtime.collection pep8_rt) "nom-pep8-comments" in
  let contains text needle =
    let n = String.length needle and m = String.length text in
    let rec go i = i + n <= m && (String.sub text i n = needle || go (i + 1)) in
    go 0
  in
  check "nominal: a state is shown with its whole predicate phrase, under its modal"
    (let tree = Inspect.tree comments in
     contains tree "modal(weak_necessity): \"should\""
     && contains tree "sentence: \"complete sentences\" [f1]"
     && contains (Inspect.tree ~source:Extractor comments) "sentence: \"complete sentences\" [f1]");
  check "nominal: found by the head lemma of its predicate, as structured"
    (match (Runtime.query pep8_rt (Predicate "sentence")).results with
    | [ { basis = Structured; _ } ] -> true
    | _ -> false);
  check "nominal: the results carry the phrase and the modal, before and after reload"
    (let st c = Results.statement Full (get c "nom-pep8-comments") in
     let c = Runtime.collection pep8_rt in
     let text = text_of (st c) in
     contains text "\"text\":\"complete sentences\""
     && contains text "\"force\":\"weak_necessity\""
     &&
     match Snapshot.of_string (Snapshot.to_string c) with
     | Ok c' -> st c' = st c
     | Error _ -> false);
  check "results: what the extractor wrote and the core does not interpret is passed on"
    (let r = get (collection_of examples) "git-add-default-001" in
     let rec fields (j : Json.t) : (string * Json.t) list list =
       match j with
       | `Assoc kvs ->
           (match List.assoc_opt "extractor_fields" kvs with Some (`Assoc f) -> [ f ] | _ -> [])
           @ List.concat_map (fun (_, v) -> fields v) kvs
       | `List l -> List.concat_map fields l
       | _ -> []
     in
     let full = fields (Results.statement Full r) in
     List.for_all
       (fun (q : Model.qualifier) -> q.qualifier_extra = [] || List.mem q.qualifier_extra full)
       r.candidate.qualifiers
     && List.for_all (fun (f : Model.frame) -> List.mem f.frame_extra full) r.candidate.frames
     && List.mem r.candidate.candidate_extra full
     && fields (Results.statement Frames_only r) = []
     && fields (Results.statement (Without_kinds Import_b.scope_operator_kinds) r) = []);

  (* --- queries that need the restrictions: "where is this negated" --- *)
  let ex_rt = runtime_of examples in
  let with_ kind request = ids (Runtime.query ~restricted_by:kind ex_rt request) in
  check "filter: add is found where it is negated, and where it has a default"
    (with_ "negation" (Predicate "add") = [ "git-add-default-001" ]
    && with_ "default" (Predicate "add") = [ "git-add-default-001" ]
    && with_ "modal" (Keyword "ignored files") = [ "git-add-default-001" ]);
  check "filter: a condition is found by its general name and by the extractor's own"
    (with_ "condition" (Predicate "take effect") = [ "docker-restart-prerequisite-001" ]
    && with_ "only_after" (Predicate "take effect") = [ "docker-restart-prerequisite-001" ]
    && with_ "negation" (Predicate "take effect") = []);
  check "filter: a restriction kept as words does not count as decided, and is found as unresolved"
    (with_ "unmodeled" (Predicate "allow") = []
    && with_ "unresolved" (Predicate "allow") = [ "nr-docker-patch-only-11" ]
    && with_ "unresolved" (Predicate "add") = []);
  check "filter: a match outside every frame cannot pass"
    (ids (Runtime.query ex_rt (Keyword "policies")) <> []
    && List.for_all
         (fun kind -> not (List.mem "docker-policy-only-containers-003" (with_ kind (Keyword "policies"))))
         [ "negation"; "modal"; "condition"; "default"; "unresolved" ]);
  check "filter: it only ever removes results, and keeps their order"
    (List.for_all
       (fun request ->
         let all = ids (Runtime.query ex_rt request) in
         List.for_all
           (fun kind ->
             let kept = with_ kind request in
             kept = List.filter (fun id -> List.mem id kept) all)
           [ "negation"; "modal"; "condition"; "default"; "unresolved"; "no such kind" ])
       [ Keyword "restart"; Keyword "the"; Predicate "add"; Predicate "start"; Record "git-add-default-001" ]);
  check "filter: a record the extractor failed on passes none"
    (List.for_all
       (fun kind -> Runtime.query ~restricted_by:kind mixed_rt (Keyword "takes effect") |> ids = [])
       [ "negation"; "condition"; "unresolved" ]);
  check "filter: a query set can carry it"
    (match Results.parse_queries "{\"queries\": [{\"id\": \"a\", \"predicate\": \"add\", \"with\": \"negation\"}]}" with
    | Ok [ { restricted_by = Some "negation"; request = Predicate "add"; _ } ] -> true
    | _ -> false);

  (* --- damaged input never crashes: it is accepted whole or refused whole --- *)
  let rng = Random.State.make [| 20261112 |] in
  let rec mutate (j : Json.t) : Json.t =
    let pick l = List.nth l (Random.State.int rng (List.length l)) in
    let scalar () : Json.t =
      pick [ `Null; `Bool true; `Int (-1); `Int 100000; `String ""; `String "f1"; `String "q9"; `List []; `Assoc [] ]
    in
    match j with
    | `Assoc ((_ :: _) as kvs) -> (
        let k, v = pick kvs in
        match Random.State.int rng 6 with
        | 0 -> `Assoc (List.remove_assoc k kvs)
        | 1 -> `Assoc ((k, scalar ()) :: List.remove_assoc k kvs)
        | _ -> `Assoc ((k, mutate v) :: List.remove_assoc k kvs))
    | `List ((_ :: _) as xs) ->
        let i = Random.State.int rng (List.length xs) in
        if Random.State.int rng 8 = 0 then `List (List.filteri (fun n _ -> n <> i) xs)
        else `List (List.mapi (fun n x -> if n = i then mutate x else x) xs)
    | _ -> scalar ()
  in
  let survives f j = match f (text_of (mutate j)) with _ -> true | exception _ -> false in
  let accepted = ref 0 in
  let bundle_ok =
    List.for_all Fun.id
      (List.init 400 (fun _ ->
           survives
             (fun s ->
               match Import_b.import_string s with
               | Ok (b, _) ->
                   incr accepted;
                   (* Anything accepted must also survive a save and reload. *)
                   let c = fst (Result.get_ok (Collection.add Collection.empty b)) in
                   (* ...and composition must still account for every qualifier. *)
                   assert (List.for_all accounted (Collection.records c));
                   assert (List.for_all all_sound (Collection.records c));
                   assert (
                     match Snapshot.of_string (Snapshot.to_string c) with
                     | Ok c' -> Collection.equal c c'
                     | Error _ -> false)
               | Error ds -> assert (List.exists Diagnostic.is_error ds))
             ex))
  in
  check
    (Printf.sprintf "robust: 400 randomly damaged bundles, none crashes (%d still valid)" !accepted)
    bundle_ok;
  check "robust: 400 randomly damaged snapshots, none crashes"
    (List.for_all Fun.id
       (List.init 400 (fun _ -> survives (fun s -> ignore (Snapshot.of_string s)) snap)));

  if !failures > 0 then (
    Printf.printf "%d FAILED\n" !failures;
    exit 1)
  else print_endline "all passed"
