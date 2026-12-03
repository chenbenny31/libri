open Model

let span (s : Text.span) = Printf.sprintf "[%d,%d)" s.start s.stop
let spans l = String.concat "+" (List.map span l)
let evidence (e : evidence) = Printf.sprintf "%s %s" (Json.quote e.text) (spans e.spans)
let fid (id : Id.Frame.t) = (id :> string)
let qid (id : Id.Qualifier.t) = (id :> string)
let plural n = if n = 1 then "" else "s"

let kept = function
  | [] -> ""
  | extra -> "  (kept, not interpreted: " ^ String.concat ", " (List.map fst extra) ^ ")"

(* ---- the chain: one tree per record ---- *)

type box = Box of string * box list

let draw buf pad (Box (label, kids)) =
  Buffer.add_string buf (pad ^ label ^ "\n");
  let rec go prefix kids =
    let n = List.length kids in
    List.iteri
      (fun i (Box (label, kids)) ->
        let last = i = n - 1 in
        Buffer.add_string buf (prefix ^ (if last then "`-- " else "|-- ") ^ label ^ "\n");
        go (prefix ^ if last then "    " else "|   ") kids)
      kids
  in
  go pad kids

let core_reading (x : Refine.t) =
  match Refine.relation x.kind with
  | Some rel -> Printf.sprintf "%s(%s)" (Refine.kind_name x.kind) rel
  | None -> Refine.kind_name x.kind

(* The extractor's verdict first; the core's reading, if any, after an arrow. *)
let qualifier_label ?reading (q : qualifier) =
  Printf.sprintf "%s%s%s: %s" q.qualifier_kind
    (match q.interpretation with
    | Supported -> ""
    | Unresolved -> ", unresolved"
    | Other_interpretation s -> ", " ^ s)
    (match reading with Some x -> " => " ^ core_reading x | None -> "")
    (Json.quote q.cue.text)

(* What the core read inside a restriction's words, or why it did not. *)
let rec link_box ?(top = false) origin (hits : Query.location list) (l : Clause.link) : box =
  let relation =
    String.concat " + "
      (Option.to_list l.joiner
      @
      match l.reading with
      | Some x when Refine.relation x.kind = None && x.marker <> "" ->
          (* "complement(whether)" and "complement(that)" are not the same. *)
          [ Printf.sprintf "%s(%s)" (core_reading x) (String.lowercase_ascii x.marker) ]
      | Some x -> [ core_reading x ]
      | None -> [])
  in
  let found =
    if l.beyond_cue then "   [the clause this word introduces: " ^ Json.quote l.text ^ "]" else ""
  in
  match l.body with
  | Words reason ->
      let why = Clause.reason_text reason in
      if top && not l.beyond_cue then
        Box (Printf.sprintf "core: left as written (%s)" why, [])
      else
        Box
          ( Printf.sprintf "%s%s left as written (%s): %s"
              (if top then "core: " else "")
              (if relation = "" then "clause" else relation)
              why (Json.quote l.text),
            [] )
  | Read c ->
      let mark =
        if List.mem (Query.Read_predicate (origin, c.lemma)) hits then "   <== match" else ""
      in
      let head =
        match (top, relation) with
        | true, "" -> "core reads: "
        | true, r -> Printf.sprintf "core reads, %s: " r
        | false, "" -> "clause: "
        | false, r -> r ^ ": "
      in
      let one (p : Clause.phrase) =
        let label =
          if p.label = "exclusive" then "exclusive (what it singles out is not decided)" else p.label
        in
        Box (Printf.sprintf "%s: %s" label (Json.quote p.text), [])
      in
      Box
        ( head ^ c.lemma ^ (if c.passive then " (passive)" else "") ^ mark ^ found,
          List.map one c.participants
          @ List.map (fun a -> Box ("auxiliary, as written: " ^ Json.quote a, [])) c.auxiliaries
          @ (match c.negation with
            | Some n -> [ Box ("negated by: " ^ Json.quote n, []) ]
            | None -> [])
          @ List.map one c.modifiers
          @ List.map (link_box origin hits) c.joined )

let reading_note : Scope.reading -> string = function
  | Guard -> "stated for the case where the condition holds"
  | Necessary -> "the condition is required; it is not stated to be enough"

let rec chain_box (hits : Query.location list) (t : Chain.t) : box =
  let mark loc = if List.mem loc hits then "   <== match" else "" in
  match t with
  | Reference id -> Box (Printf.sprintf "frame %s (shown elsewhere in this tree)" (fid id), [])
  | Operator { operator; cue; branches } ->
      let name =
        match operator with
        | Op_negation -> "negation"
        | Op_default -> "default"
        | Op_modal force -> Printf.sprintf "modal(%s)" force
        | Op_opaque kind -> Printf.sprintf "%s (kept, not interpreted)" kind
        | Op_conditional { relation; _ } | Op_condition { relation; _ } ->
            "conditional " ^ relation
      in
      let words =
        match cue with
        | Some q -> ": " ^ Json.quote q.cue.text ^ mark (Cue_of q.qualifier_id)
        | None -> ""
      in
      let note =
        match operator with
        | Op_conditional { direction; asserts_occurrence; _ } ->
            Printf.sprintf "   (%s%s)"
              (direction_to_string direction)
              (match asserts_occurrence with
              | Some false -> "; neither side is stated to occur"
              | Some true -> "; both sides are stated to occur"
              | None -> "")
        | Op_condition { reading; _ } -> "   (" ^ reading_note reading ^ ")"
        | _ -> ""
      in
      Box
        ( name ^ words ^ note,
          List.map
            (fun (role, child) ->
              match role with
              | None -> chain_box hits child
              | Some role -> Box (role, [ chain_box hits child ]))
            branches )
  | Statement { frame = f; attached } ->
      let subject =
        if List.exists (fun (ro : role) -> ro.role = "subject") f.roles then []
        else [ Box (Printf.sprintf "subject: (%s)" f.subject_status, []) ]
      in
      let roles =
        List.map
          (fun (ro : role) ->
            Box
              ( Printf.sprintf "%s: %s%s%s" ro.role (Json.quote ro.phrase.text)
                  (if ro.reference_status = "unresolved" then " (reference unresolved)" else "")
                  (mark (Role_of (f.frame_id, ro.role))),
                [] ))
          f.roles
      in
      (* A state's predicate can be a whole phrase ("the preferred installer
         program"); its head lemma alone would drop part of what is said. *)
      let predicate =
        match Tokens.words f.predicate.anchor.text with
        | _ :: _ :: _ when f.frame_kind = "state" ->
            Printf.sprintf "%s: %s" f.predicate.lemma (Json.quote f.predicate.anchor.text)
        | _ -> f.predicate.lemma
      in
      Box
        ( Printf.sprintf "%s [%s]%s" predicate (fid f.frame_id)
            (mark (Predicate_of f.frame_id)),
          subject @ roles @ List.map (attached_box hits) attached )

and attached_box hits (a : Chain.attached) : box =
  let mark =
    if List.mem (Query.Cue_of a.qualifier.qualifier_id) hits then "   <== match" else ""
  in
  Box
    ( qualifier_label ?reading:a.reading a.qualifier ^ mark,
      (match a.clause with
      | Some l -> [ link_box ~top:true (Clause.Restriction a.qualifier.qualifier_id) hits l ]
      | None -> [])
      @ List.map (attached_box hits) a.nested
      @
      match a.condition with
      | Some t -> [ Box ("condition", [ chain_box hits t ]) ]
      | None -> [] )

let view_note : Chain.view -> string option = function
  | Full -> None
  | Frames_only -> Some "(view: frames only; every restriction is left out)"
  | Without_kinds kinds ->
      Some
        (Printf.sprintf "(view: scope removed; left out: the proposed structure and %s)"
           (String.concat ", " kinds))

let coverage : Compose.coverage -> string = function
  | Whole -> "coverage: whole sentence"
  | Partial gaps ->
      "coverage: partial ("
      ^ String.concat "; "
          (List.map
             (function
               | Compose.Nothing_extracted -> "nothing was extracted from this sentence"
               | Residual n -> Printf.sprintf "%d restriction%s not composed" n (plural n)
               | Extractor_reports_gaps -> "the extractor reports material it did not model"
               | Several_readings -> "more than one reading"
               | Unconnected_frames -> "frames that nothing connects")
             gaps)
      ^ ")"

let failure_note (r : Record.t) (f : failure) =
  Printf.sprintf "(not extracted: %s. Only the source text is available%s.)" r.runtime_status
    (match f.stands_for with
    | Validated_sentence -> ""
    | Whole_input -> ", and no sentence was confirmed, so it is the whole input")

let rec chain ?(view = Chain.Full) ?(source = Chain.Core) buf pad hits (r : Record.t) =
  match r.failure with
  | Some f -> Buffer.add_string buf (pad ^ failure_note r f ^ "\n")
  | None -> chain_extracted ~view ~source buf pad hits r

and chain_extracted ~view ~source buf pad hits (r : Record.t) =
  let line fmt = Printf.ksprintf (fun x -> Buffer.add_string buf (pad ^ x ^ "\n")) fmt in
  let ch = Chain.of_record ~view ~source r in
  Option.iter (fun note -> line "%s" note) (view_note view);
  (match (ch.claims, ch.proposed, view) with
  | [], _, _ -> line "(nothing was extracted from this sentence)"
  | _, false, Full ->
      line "(no scope structure proposed; each restriction is under what it restricts)"
  | _ -> ());
  List.iteri
    (fun i (cl : Chain.claim) ->
      if i > 0 then line "(not connected to the above)";
      let n = List.length cl.readings in
      List.iteri
        (fun j t ->
          if n > 1 then line "reading %d of %d (the input does not decide between them):" (j + 1) n;
          draw buf pad (chain_box hits t))
        cl.readings)
    ch.claims;
  Option.iter (fun l -> draw buf pad (link_box ~top:true Clause.Whole_sentence hits l)) ch.sentence;
  match ch.coverage with
  | Some c -> line "%s; scope composed by the core" (coverage c)
  | None ->
      let unresolved =
        List.length
          (List.filter
             (fun (q : qualifier) -> q.interpretation = Unresolved && Chain.kept view q)
             r.candidate.qualifiers)
      in
      if unresolved > 0 then
        line "note: %d restriction%s unresolved: the words are attached, their meaning is not decided"
          unresolved
          (if unresolved = 1 then " is" else "s are")

let tree ?view ?source ?(hits = []) r =
  let buf = Buffer.create 512 in
  chain ?view ?source buf "" hits r;
  Buffer.contents buf

(* ---- details: every part with positions and kept fields ---- *)

let rec structure buf indent (s : structure) =
  let pad = String.make indent ' ' in
  let line fmt =
    Printf.ksprintf (fun x -> Buffer.add_string buf (pad ^ x ^ kept s.node_extra ^ "\n")) fmt
  in
  match s.node with
  | Frame_ref id -> line "frame %s" (fid id)
  | Negation c ->
      line "negation";
      structure buf (indent + 2) c
  | Default c ->
      line "default";
      structure buf (indent + 2) c
  | Modal { force; child } ->
      line "modal force=%s" force;
      structure buf (indent + 2) child
  | Conditional { relation; direction; condition; consequent; asserts_occurrence } ->
      line "conditional relation=%s direction=%s%s" relation
        (direction_to_string direction)
        (match asserts_occurrence with
        | Some false -> "; neither side is stated to occur"
        | Some true -> "; both sides are stated to occur"
        | None -> "");
      Buffer.add_string buf (pad ^ "  condition:\n");
      structure buf (indent + 4) condition;
      Buffer.add_string buf (pad ^ "  consequent:\n");
      structure buf (indent + 4) consequent
  | Opaque kind -> line "opaque kind=%s" kind

let step : Query.step -> string = function
  | Under_negation -> "negation"
  | Under_modal force -> Printf.sprintf "modal(%s)" force
  | Under_default -> "default"
  | As_condition { relation; direction } ->
      Printf.sprintf "condition of %s (%s)" relation (direction_to_string direction)
  | As_consequent { relation; direction } ->
      Printf.sprintf "consequent of %s (%s)" relation (direction_to_string direction)

(* Where a frame stands, in words. Never says or implies "asserted". *)
let position (c : candidate) (p : Query.placement) =
  let where =
    match (c.structure, p.paths) with
    | None, _ -> [ "no structure proposed for this sentence" ]
    | Some _, [] -> [ "not part of the proposed structure" ]
    | Some _, paths ->
        List.map
          (function
            | [] -> "root of the proposed structure"
            | steps -> String.concat " > " (List.map step steps @ [ fid p.frame ]))
          paths
  in
  let conditions = List.map (fun q -> "condition for restriction " ^ qid q) p.condition_for in
  String.concat "; " (where @ conditions)
  ^ if p.independent then "; offered as an independent statement" else "; not an independent statement"

let source (r : Record.t) =
  let group () =
    match List.assoc_opt "document_group" r.input_extra with
    | Some (`String g) when g <> "" -> Some g
    | _ -> None
  in
  match List.assoc_opt "source" r.input_extra with
  | Some (`Assoc kvs) ->
      let get k = match List.assoc_opt k kvs with Some (`String s) -> Some s | _ -> None in
      let short s = if String.length s > 12 then String.sub s 0 12 else s in
      (* A source without a URL is named by its file. One with neither is
         not recorded, which is different from an empty line. *)
      let where = match get "url" with Some u -> Some u | None -> get "file" in
      (match
         List.filter_map Fun.id
           [
             where;
             Option.map (fun s -> "@ " ^ short s) (get "revision");
             Option.map (fun s -> "section " ^ Json.quote s) (get "section");
           ]
       with
      | [] -> group ()
      | parts -> Some (String.concat " " parts))
  | _ -> group ()

let action : action -> string = function
  | Negation_cue -> "negation cue"
  | Default_cue -> "default cue"
  | Condition_cue relation -> "condition cue " ^ relation
  | Modifier -> "modifier"
  | Words_only -> "words only"
  | Modal_cue { force; order } ->
      Printf.sprintf "modal cue force=%s%s"
        (Option.value force ~default:"(none)")
        (match order with
        | Some Modal_over_negation -> " modal over negation"
        | Some Negation_over_modal -> " negation over modal"
        | None -> "")

let details buf pad (r : Record.t) =
  let line fmt = Printf.ksprintf (fun x -> Buffer.add_string buf (pad ^ x ^ "\n")) fmt in
  let c = r.candidate in
  let placements = Query.placements r in
  (match c.structure with
  | None -> line "structure: (none proposed)"
  | Some s ->
      line "structure:";
      structure buf (String.length pad + 2) s);
  if c.frames = [] then line "frames: (none)";
  List.iter
    (fun f ->
      line "frame %s [%s] %s %s subject=%s%s" (fid f.frame_id) f.frame_kind
        f.predicate.lemma (evidence f.predicate.anchor) f.subject_status
        (kept f.frame_extra);
      Option.iter
        (fun p -> line "  position: %s" (position c p))
        (List.find_opt
           (fun (p : Query.placement) -> Id.Frame.equal p.frame f.frame_id)
           placements);
      List.iter
        (fun (ro : role) ->
          line "  %s: %s %s/%s" ro.role (evidence ro.phrase) ro.mention_type
            ro.reference_status)
        f.roles)
    c.frames;
  if c.qualifiers = [] then line "restrictions: (none)";
  List.iter
    (fun q ->
      line "restriction %s [%s] -> %s (%s; %s)%s" (qid q.qualifier_id) q.qualifier_kind
        (match q.target with Frame id -> fid id | Qualifier id -> qid id)
        (interpretation_to_string q.interpretation)
        (action q.action)
        (match q.condition with Some id -> " condition=" ^ fid id | None -> "");
      line "  cue: %s" (evidence q.cue);
      if q.qualifier_extra <> [] then
        line "  kept, not interpreted: %s"
          (String.concat ", " (List.map fst q.qualifier_extra)))
    c.qualifiers

let target_name (r : Record.t) =
  match r.failure with
  | Some { stands_for = Whole_input; _ } -> "whole input"
  | _ -> "sentence"

let record ?source:from (r : Record.t) =
  let buf = Buffer.create 1024 in
  let line fmt = Printf.ksprintf (fun x -> Buffer.add_string buf (x ^ "\n")) fmt in
  let c = r.candidate in
  line "record: %s" (r.id :> string);
  line "status: %s" (status_to_string c.status);
  line "runtime: %s" r.runtime_status;
  Option.iter (fun (f : failure) -> line "error: %s: %s" f.error_type f.message) r.failure;
  line "bundle: %s" (String.sub r.bundle_digest 0 (min 12 (String.length r.bundle_digest)));
  line "reasons: %s" (if c.reasons = [] then "(none)" else String.concat "; " c.reasons);
  line "source: %s" (Option.value (source r) ~default:"(not recorded)");
  line "%s %s: %s" (target_name r) (span r.target_span) (Json.quote (Record.sentence r));
  line "";
  chain ?source:from buf "" [] r;
  line "";
  line "details:";
  details buf "  " r;
  Buffer.contents buf

let basis : Query.basis -> string = function
  | Structured -> "structured"
  | Core_read -> "read by the core from undecided words"
  | Attached_words -> "attached words only"
  | Source_only -> "source text only"

let hit (r : Record.t) (h : Query.hit) =
  let words =
    Json.quote (String.concat " " (List.filter_map (Text.slice r.paragraph) h.spans))
  in
  let where =
    match h.location with
    | Predicate_of id -> "predicate of " ^ fid id
    | Role_of (id, role) -> Printf.sprintf "%s of %s" role (fid id)
    | Cue_of id -> (
        "words of restriction " ^ qid id
        ^
        match Record.qualifier r id with
        | Some { interpretation = Unresolved; _ } -> " (unresolved)"
        | _ -> "")
    | Read_predicate (Restriction id, lemma) ->
        Printf.sprintf "predicate %s, read by the core inside restriction %s" lemma (qid id)
    | Read_predicate (Whole_sentence, lemma) ->
        Printf.sprintf "predicate %s, read by the core from the sentence" lemma
    | Sentence -> "in the sentence, outside everything extracted"
  in
  Printf.sprintf "%s %s: %s" words (spans h.spans) where

let request : Query.request -> string = function
  | Keyword s -> "keyword " ^ Json.quote s
  | Predicate s -> "predicate " ^ Json.quote s
  | Record s -> "record " ^ Json.quote s

let response ?(view = Chain.Full) ?source:from (resp : Query.response) =
  let buf = Buffer.create 1024 in
  let line fmt = Printf.ksprintf (fun x -> Buffer.add_string buf (x ^ "\n")) fmt in
  line "query: %s%s" (request resp.request)
    (match resp.restricted_by with
    | None -> ""
    | Some "unresolved" -> ", on a frame with a restriction whose meaning is not decided"
    | Some kind -> Printf.sprintf ", on a frame restricted by a decided %s" kind);
  (match resp.problem with
  | Some m -> line "cannot run: %s" m
  | None -> (
      let n = List.length resp.results in
      line "%d of %d record%s matched%s" n resp.searched (plural resp.searched)
        (if n = 0 then ". This does not show that the sources lack it." else "");
      match resp.neighbours with
      | [] -> ()
      | ids ->
          line "not counted, keyword only in a neighbouring sentence: %s"
            (String.concat ", " (List.map Id.Record.to_string ids))));
  List.iteri
    (fun i (res : Query.result) ->
      let r = res.record in
      line "";
      line "[%d] %s  status=%s  basis=%s" (i + 1)
        (r.id :> string)
        (status_to_string r.candidate.status)
        (basis res.basis);
      List.iter (fun h -> line "  match: %s" (hit r h)) res.hits;
      line "  source: %s" (Option.value (source r) ~default:"(not recorded)");
      line "  %s: %s" (target_name r) (Json.quote (Record.sentence r));
      chain ~view ?source:from buf "  " (List.map (fun (h : Query.hit) -> h.location) res.hits) r)
    resp.results;
  Buffer.contents buf
