let read_file path =
  match In_channel.with_open_bin path In_channel.input_all with
  | text -> Ok text
  | exception Sys_error m -> Error [ Diagnostic.error ~code:"io" ~path m ]

let diagnostics ds = String.concat "" (List.map (fun d -> Diagnostic.to_string d ^ "\n") ds)
let short d = String.sub d 0 (min 12 (String.length d))

let counts (records : Record.t list) =
  let tally =
    List.fold_left
      (fun acc (r : Record.t) ->
        let k = Model.status_to_string r.candidate.status in
        let n = Option.value (List.assoc_opt k acc) ~default:0 in
        (k, n + 1) :: List.remove_assoc k acc)
      [] records
    |> List.sort compare
  in
  let frames = List.concat_map (fun (r : Record.t) -> r.candidate.frames) records in
  let qualifiers = List.concat_map (fun (r : Record.t) -> r.candidate.qualifiers) records in
  let unresolved =
    List.filter (fun (q : Model.qualifier) -> q.interpretation = Model.Unresolved) qualifiers
  in
  let structured =
    List.filter (fun (r : Record.t) -> r.candidate.structure <> None) records
  in
  Printf.sprintf "  status: %s\n  frames: %d  qualifiers: %d (unresolved %d)  with structure: %d\n"
    (String.concat " " (List.map (fun (k, n) -> Printf.sprintf "%s=%d" k n) tally))
    (List.length frames) (List.length qualifiers) (List.length unresolved)
    (List.length structured)

let stats c =
  Printf.sprintf "records: %d  bundles: %d\n%s" (Collection.size c)
    (List.length (Collection.bundles c))
    (counts (Collection.records c))

let audit c =
  let buf = Buffer.create 1024 in
  let same = ref 0 and different = ref 0 and whole = ref 0 and operators = ref 0 in
  let composed_without_proposal = ref 0 in
  List.iter
    (fun (r : Record.t) ->
      let comp = Compose.of_record r in
      let readings = List.concat_map (fun (cl : Compose.claim) -> cl.readings) comp.claims in
      let ops = List.fold_left (fun n s -> max n (List.length (Scope.qualifiers s))) 0 readings in
      let agreement = Compose.agreement r in
      (match agreement with
      | Same -> incr same
      | Different -> incr different
      | No_proposal -> if ops > 0 then incr composed_without_proposal);
      if comp.coverage = Whole then incr whole;
      operators := !operators + ops;
      Buffer.add_string buf
        (Printf.sprintf "%-44s %-16s operators=%d readings=%d residual=%d %-8s %s\n"
           (r.id :> string)
           (Model.status_to_string r.candidate.status)
           ops (List.length readings) (List.length comp.residual)
           (match comp.coverage with Whole -> "whole" | Partial _ -> "partial")
           (match agreement with
           | Same -> "extractor: same tree"
           | Different -> "extractor: DIFFERENT tree"
           | No_proposal -> "extractor: no structure")))
    (Collection.records c);
  Buffer.add_string buf
    (Printf.sprintf
       "records: %d\nextractor proposed a structure: %d (same tree here: %d, different: %d)\nextractor proposed none, composed here with at least one operator: %d\nwhole sentences: %d\noperators placed: %d\n"
       (Collection.size c) (!same + !different) !same !different !composed_without_proposal
       !whole !operators);
  (* What became of each restriction the extractor left undecided. *)
  let undecided = ref 0 and named = ref 0 and read = ref 0 and back = ref 0 and phrase = ref 0 in
  let untouched = ref 0 and clauses = ref 0 and reasons = ref [] in
  let no_frame = ref 0 and sentences_read = ref 0 in
  let note (reason, _) =
    let code = Clause.reason_code reason in
    reasons := (code, 1 + Option.value (List.assoc_opt code !reasons) ~default:0)
               :: List.remove_assoc code !reasons
  in
  List.iter
    (fun (r : Record.t) ->
      (match Clause.of_sentence r with
      | None -> ()
      | Some l ->
          incr no_frame;
          let n, handed = Clause.tally l in
          clauses := !clauses + n;
          List.iter note handed;
          if (match l.body with Read _ -> true | Words _ -> false) then incr sentences_read);
      List.iter
        (fun (q : Model.qualifier) ->
          if q.interpretation <> Model.Supported then (
            incr undecided;
            let kind = Refine.restriction r q in
            if kind <> None then incr named;
            match Clause.of_restriction r q with
            | Some l ->
                let n, handed = Clause.tally l in
                clauses := !clauses + n;
                List.iter note handed;
                (match l.body with Read _ -> incr read | Words _ -> incr back)
            | None -> if kind <> None then incr phrase else incr untouched))
        r.candidate.qualifiers)
    (Collection.records c);
  Buffer.add_string buf
    (Printf.sprintf
       "restrictions the extractor left undecided: %d\n\
       \  kind named from the introducing word: %d\n\
       \  a clause, read by the core: %d\n\
       \  a clause, returned as written: %d\n\
       \  a phrase, kind named and nothing more to read: %d\n\
       \  nothing added (the extractor's own cue, or no rule): %d\n\
        sentences with no frame: %d (read by the core: %d)\n\
        clauses read in all, counting those inside others: %d\n\
        regions returned as written, counting those inside read clauses: %s\n"
       !undecided !named !read !back !phrase !untouched !no_frame !sentences_read !clauses
       (match List.sort compare !reasons with
       | [] -> "0"
       | l ->
           Printf.sprintf "%d (%s)"
             (List.fold_left (fun n (_, k) -> n + k) 0 l)
             (String.concat ", " (List.map (fun (code, k) -> Printf.sprintf "%s %d" code k) l))));
  (* The same reader on clauses the extractor framed: the one place where
     its output can be set beside someone else's. *)
  let framed = ref 0 and read_too = ref 0 and same_predicate = ref 0 in
  let not_read = ref [] and other_predicate = ref [] in
  let roles = ref 0 and same_words = ref 0 and wider = ref 0 and elsewhere = ref 0 in
  List.iter
    (fun (r : Record.t) ->
      List.iter
        (fun (f : Model.frame) ->
          match Clause.of_frame r f with
          | None -> ()
          | Some { body = Words reason; _ } ->
              incr framed;
              not_read := Clause.reason_code reason :: !not_read
          | Some { body = Read cl; _ } ->
              incr framed;
              incr read_too;
              if String.equal cl.lemma f.predicate.lemma then incr same_predicate
              else
                other_predicate :=
                  Printf.sprintf "%s / %s" f.predicate.lemma cl.lemma :: !other_predicate;
              List.iter
                (fun (ro : Model.role) ->
                  incr roles;
                  match
                    List.find_opt (fun (p : Clause.phrase) -> p.label = ro.role) cl.participants
                  with
                  | Some p when String.equal p.text ro.phrase.text -> incr same_words
                  | Some p
                    when List.for_all
                           (fun (s : Text.span) ->
                             List.exists
                               (fun (o : Text.span) -> o.start <= s.start && s.stop <= o.stop)
                               p.spans)
                           ro.phrase.spans ->
                      incr wider
                  | _ -> incr elsewhere)
                f.roles)
        r.candidate.frames)
    (Collection.records c);
  let listed = function [] -> "" | l -> " (" ^ String.concat ", " (List.rev l) ^ ")" in
  Buffer.add_string buf
    (Printf.sprintf
       "cross-check, the core's reader on the %d clauses the extractor framed:\n\
       \  read: %d; would be returned as written: %d%s\n\
       \  same predicate: %d; different: %d%s\n\
       \  the extractor's participants: %d; same words: %d; inside the core's longer phrase: %d; not found under that role: %d\n"
       !framed !read_too (List.length !not_read) (listed !not_read) !same_predicate
       (List.length !other_predicate) (listed !other_predicate) !roles !same_words !wider !elsewhere);
  Buffer.contents buf

let import_report (batch : Collection.batch) (summary : Collection.summary) warnings =
  Printf.sprintf "bundle %s schema=%s rule=%s\n  records: %d (added %d, already present %d)\n%s  warnings: %d\n%s"
    (short batch.bundle.stable_digest) batch.bundle.schema_version batch.bundle.rule_version
    (List.length batch.incoming) summary.added summary.already_present
    (counts batch.incoming) (List.length warnings)
    (String.concat ""
       (List.map (fun d -> "    " ^ Diagnostic.to_string d ^ "\n") warnings))

(* Split on blanks; double quotes group words. *)
let split line =
  let out = ref [] and buf = Buffer.create 16 and quoted = ref false and pending = ref false in
  let flush () =
    if !pending then (
      out := Buffer.contents buf :: !out;
      Buffer.clear buf;
      pending := false)
  in
  String.iter
    (fun c ->
      match c with
      | '"' ->
          quoted := not !quoted;
          pending := true
      | (' ' | '\t' | '\r' | '\n') when not !quoted -> flush ()
      | c ->
          Buffer.add_char buf c;
          pending := true)
    line;
  flush ();
  List.rev !out

let help =
  "import PATH...          read extractor bundles\n\
   load PATH               replace the state with a snapshot\n\
   save PATH               write a snapshot\n\
   query keyword WORDS     statements containing the word, in any form\n\
   query predicate LEMMA   statements whose predicate is this\n\
   show ID                 one record in full\n\
   list                    record ids and extraction status\n\
   stats                   counts\n\
   audit                   composition result for every record\n\
   help, quit\n"

let execute rt line =
  match split line with
  | [] -> Some ""
  | [ ("quit" | "exit") ] -> None
  | [ "help" ] -> Some help
  | "import" :: (_ :: _ as paths) ->
      Some
        (String.concat ""
           (List.map
              (fun path ->
                match read_file path with
                | Error ds -> diagnostics ds
                | Ok text -> (
                    match Runtime.import_string rt text with
                    | Error ds -> diagnostics ds ^ "nothing imported from " ^ path ^ "\n"
                    | Ok (batch, summary, warnings) -> import_report batch summary warnings))
              paths))
  | [ "load"; path ] -> (
      match Runtime.load rt path with
      | Error ds -> Some (diagnostics ds ^ "state unchanged\n")
      | Ok () -> Some (Printf.sprintf "loaded %s\n%s" path (stats (Runtime.collection rt))))
  | [ "save"; path ] -> (
      match Runtime.save rt path with
      | Error ds -> Some (diagnostics ds)
      | Ok () ->
          let c = Runtime.collection rt in
          Some
            (Printf.sprintf "saved %s: %d records from %d bundle(s)\n" path (Collection.size c)
               (List.length (Collection.bundles c))))
  | "query" :: "predicate" :: (_ :: _ as words) ->
      Some (Inspect.response (Runtime.query rt (Query.Predicate (String.concat " " words))))
  | "query" :: "keyword" :: (_ :: _ as words) ->
      Some (Inspect.response (Runtime.query rt (Query.Keyword (String.concat " " words))))
  | [ "show"; id ] -> (
      match Collection.find (Runtime.collection rt) (Id.Record.of_string id) with
      | Some r -> Some (Inspect.record r)
      | None -> Some (Printf.sprintf "no record %s\n" id))
  | [ "list" ] ->
      Some
        (String.concat ""
           (List.map
              (fun (r : Record.t) ->
                Printf.sprintf "%s\t%s%s\n"
                  (r.id :> string)
                  (Model.status_to_string r.candidate.status)
                  (if r.failure = None then "" else "\t" ^ r.runtime_status))
              (Collection.records (Runtime.collection rt))))
  | [ "stats" ] -> Some (stats (Runtime.collection rt))
  | [ "audit" ] -> Some (audit (Runtime.collection rt))
  | _ -> Some "not understood; try: help\n"

let run ~prompt rt ic oc =
  let rec loop () =
    if prompt then (
      Out_channel.output_string oc "libri> ";
      Out_channel.flush oc);
    match In_channel.input_line ic with
    | None -> ()
    | Some line -> (
        match execute rt line with
        | None -> ()
        | Some text ->
            Out_channel.output_string oc text;
            Out_channel.flush oc;
            loop ())
  in
  loop ()
