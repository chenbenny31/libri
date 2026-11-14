type reason =
  | No_predicate of string
  | Several_heads
  | Code_as_grammar of string
  | Marker_elsewhere of string
  | Passive_without_auxiliary
  | Loose_clause of string
  | Unplaced of (string * string) list
  | Broken_phrase of string
  | Negation_inside of string

type phrase = { label : string; text : string; spans : Text.span list }

type clause = {
  lemma : string;
  anchor : Text.span list;
  passive : bool;
  auxiliaries : string list;
  negation : string option;
  participants : phrase list;
  modifiers : phrase list;
  joined : link list;
}

and link = {
  joiner : string option;
  reading : Refine.t option;
  text : string;
  spans : Text.span list;
  beyond_cue : bool;
  body : body;
}

and body = Read of clause | Words of reason

type origin = Restriction of Id.Qualifier.t | Whole_sentence

let reason_code = function
  | No_predicate _ -> "no_predicate"
  | Several_heads -> "several_heads"
  | Code_as_grammar _ -> "code_as_grammar"
  | Marker_elsewhere _ -> "marker_elsewhere"
  | Passive_without_auxiliary -> "passive_without_auxiliary"
  | Loose_clause _ -> "loose_clause"
  | Unplaced _ -> "unplaced_words"
  | Broken_phrase _ -> "broken_phrase"
  | Negation_inside _ -> "negation_inside_phrase"

let reason_text = function
  | No_predicate upos ->
      Printf.sprintf "its head is not a verb or a predicate adjective (the parser says %s)" upos
  | Several_heads -> "the words are not one phrase in the parse"
  | Code_as_grammar code ->
      Printf.sprintf "the parser read the inline code %s as grammar" (Json.quote code)
  | Marker_elsewhere word ->
      Printf.sprintf "the parser attached %s to something other than the clause it introduces"
        (Json.quote word)
  | Passive_without_auxiliary ->
      "the parser marks the subject as passive but there is no passive auxiliary"
  | Loose_clause text ->
      Printf.sprintf "the parser hung %s on this clause without a relation" (Json.quote text)
  | Unplaced words ->
      "no place in the clause for "
      ^ String.concat ", "
          (List.map (fun (w, rel) -> Printf.sprintf "%s (%s)" (Json.quote w) rel) words)
  | Broken_phrase label -> Printf.sprintf "the %s is not one run of words" label
  | Negation_inside text ->
      Printf.sprintf "%s is negated on its own; what that negation covers is not decided here"
        (Json.quote text)

exception Give_up of reason

(* One word, or the words of one inline code mention taken as a unit. Code
   is not prose: whatever the parser made of its inside is ignored, and
   only the unit's own attachment is used. *)
type node = {
  rep : Model.word;  (* the word whose head and relation stand for the node *)
  members : Model.word list;
  code : Text.span option;
  split : bool;  (* a code mention whose parts hang from different words *)
}

type ctx = { record : Record.t; mentions : Text.span list }

let within (outer : Text.span) (s : Text.span) = outer.start <= s.start && s.stop <= outer.stop
let lemma (w : Model.word) = String.lowercase_ascii w.lemma
let by_position (a : Model.word) (b : Model.word) = compare a.word_span.start b.word_span.start

let code_spans (r : Record.t) : Text.span list =
  match List.assoc_opt "code_mentions" r.record_extra with
  | Some (`List mentions) ->
      List.filter_map
        (function
          | `Assoc kvs -> (
              match List.assoc_opt "span" kvs with
              | Some (`List [ `Int start; `Int stop ]) when start < stop ->
                  Some { Text.start; stop }
              | _ -> None)
          | _ -> None)
        mentions
  | _ -> []

let slice ctx (s : Text.span) = Option.value (Text.slice ctx.record.paragraph s) ~default:""

let nodes_of ctx (scope : Model.word list) : node list =
  let mention (w : Model.word) = List.find_opt (fun m -> within m w.word_span) ctx.mentions in
  let rec go seen = function
    | [] -> []
    | (w : Model.word) :: tl -> (
        match mention w with
        | None -> { rep = w; members = [ w ]; code = None; split = false } :: go seen tl
        | Some m when List.mem m seen -> go seen tl
        | Some m ->
            let members = List.filter (fun x -> mention x = Some m) scope in
            let inside i = List.exists (fun (x : Model.word) -> x.index = i) members in
            let tops = List.filter (fun (x : Model.word) -> not (inside x.head)) members in
            let rep = match tops with t :: _ -> t | [] -> w in
            let split = List.exists (fun (t : Model.word) -> t.head <> rep.head) tops in
            { rep; members; code = Some m; split } :: go (m :: seen) tl)
  in
  go [] scope

let has (n : node) index = List.exists (fun (w : Model.word) -> w.index = index) n.members
let children nodes n = List.filter (fun k -> k != n && has n k.rep.head) nodes

let subtree nodes n =
  let rec go seen n =
    if List.memq n seen then seen else List.fold_left go (n :: seen) (children nodes n)
  in
  List.rev (go [] n)

let words_of ns = List.sort by_position (List.concat_map (fun n -> n.members) ns)

(* From the first word to the last. A code mention at either end is taken
   whole when only punctuation separates its edge from the words ("--" in
   "--restart"). *)
let extent ctx (ns : node list) : Text.span =
  let ws = words_of ns in
  let first = List.hd ws and last = List.nth ws (List.length ws - 1) in
  let clear (s : Text.span) =
    s.start >= s.stop
    || not
         (List.exists
            (fun (w : Model.word) -> w.upos <> "PUNCT" && within s w.word_span)
            ctx.record.words)
  in
  let edges = List.filter_map (fun n -> n.code) ns in
  let start =
    List.fold_left
      (fun acc (m : Text.span) ->
        if m.start < acc && within m first.word_span && clear { start = m.start; stop = acc }
        then m.start
        else acc)
      first.word_span.start edges
  in
  let stop =
    List.fold_left
      (fun acc (m : Text.span) ->
        if m.stop > acc && within m last.word_span && clear { start = acc; stop = m.stop } then
          m.stop
        else acc)
      last.word_span.stop edges
  in
  (* "(YY.MM.x" keeps its closing bracket. *)
  let count c text = String.fold_left (fun n x -> if x = c then n + 1 else n) 0 text in
  let rec close stop =
    let text = slice ctx { start; stop } in
    match Text.slice ctx.record.paragraph { start = stop; stop = stop + 1 } with
    | Some ")" when count '(' text > count ')' text -> close (stop + 1)
    | Some "]" when count '[' text > count ']' text -> close (stop + 1)
    | _ -> stop
  in
  { start; stop = close stop }

(* Whether some word of the scope lies inside the extent without belonging
   to these nodes: then the nodes are not one run of text. *)
let broken scope ns (s : Text.span) =
  List.exists
    (fun n ->
      (not (List.memq n ns))
      && List.exists (fun (w : Model.word) -> within s w.word_span) n.members)
    scope

let phrase ctx scope label ns : phrase =
  let s = extent ctx ns in
  if broken scope ns s then raise (Give_up (Broken_phrase label));
  (* "not for major upgrades": a phrase negated on its own is a contrast
     with something else in the sentence, and the parse does not say what. *)
  (match List.filter (fun (w : Model.word) -> w.upos <> "PUNCT") (words_of ns) with
  | first :: _ :: _ when lemma first = "not" -> raise (Give_up (Negation_inside (slice ctx s)))
  | _ -> ());
  { label; text = slice ctx s; spans = [ s ] }

let core_argument rel =
  List.mem rel
    [ "nsubj"; "nsubj:pass"; "obj"; "iobj"; "csubj"; "csubj:pass"; "aux"; "aux:pass"; "cop"; "mark"; "expl" ]

let oblique rel = rel = "obl" || (String.length rel > 4 && String.sub rel 0 4 = "obl:")

(* Code may stand where a name could. It cannot govern a subject, an
   object, an auxiliary or a subordinator: if the parser says it does, the
   parser read the code as a verb. *)
let check_code ctx nodes (n : node) =
  match n.code with
  | Some m when n.split || List.exists (fun k -> core_argument k.rep.deprel) (children nodes n)
    ->
      raise (Give_up (Code_as_grammar (slice ctx m)))
  | _ -> ()

let rec take n = function x :: tl when n > 0 -> x :: take (n - 1) tl | _ -> []

(* [scope] is what the clause may draw on; [around] is what surrounds it,
   against which it must be one run of text. *)
let rec link_of ctx ~depth ?(plain = false) ?around ~scope (top : node) : link =
  let sub = subtree scope top in
  let s = extent ctx sub in
  let words = List.filter (fun (w : Model.word) -> w.upos <> "PUNCT") (words_of sub) in
  let joiner, rest =
    match words with
    | w :: tl when (not plain) && w.deprel = "cc" && has top w.head -> (Some w, tl)
    | _ -> (None, words)
  in
  let reading = if plain then None else Refine.classify ~words:rest ~top:top.rep in
  let markers = take (match reading with Some x -> x.lead | None -> 0) rest in
  let body =
    try
      if depth > 16 then raise (Give_up Several_heads);
      if broken (Option.value around ~default:scope) sub s then
        raise (Give_up (Broken_phrase "clause"));
      Read (clause_of ctx ~depth sub top (Option.to_list joiner @ markers))
    with Give_up reason -> Words reason
  in
  {
    joiner = Option.map (fun (w : Model.word) -> String.lowercase_ascii w.surface) joiner;
    reading;
    text = slice ctx s;
    spans = [ s ];
    beyond_cue = false;
    body;
  }

(* [nodes] is the clause: [p] and everything below it. [function_words]
   are the joiner and the introducing words, already accounted for. *)
and clause_of ctx ~depth nodes (p : node) (function_words : Model.word list) : clause =
  (match p.code with Some m -> raise (Give_up (Code_as_grammar (slice ctx m))) | None -> ());
  let is_function (n : node) = n.code = None && List.memq n.rep function_words in
  List.iter
    (fun (w : Model.word) ->
      if
        not
          (has p w.head
          || List.exists (fun (o : Model.word) -> o != w && o.index = w.head) function_words)
      then raise (Give_up (Marker_elsewhere w.surface)))
    function_words;
  let w = p.rep in
  let kids = List.filter (fun k -> not (is_function k)) (children nodes p) in
  let rel (k : node) = k.rep.deprel in
  if not (w.upos = "VERB" || (w.upos = "ADJ" && List.exists (fun k -> rel k = "cop") kids)) then
    raise (Give_up (No_predicate w.upos));
  (* Every word must end up somewhere. *)
  let reached =
    p :: (List.filter is_function nodes @ List.concat_map (fun k -> subtree nodes k) kids)
  in
  (match List.filter (fun n -> not (List.memq n reached)) nodes with
  | [] -> ()
  | lost -> raise (Give_up (Unplaced (List.map (fun n -> (n.rep.surface, n.rep.deprel)) lost))));
  let auxiliaries = ref [] and negation = ref None and particles = ref [] in
  let participants = ref [] and modifiers = ref [] and joined = ref [] and unplaced = ref [] in
  let passive = ref false and passive_subject = ref false in
  let push cell x = cell := x :: !cell in
  let leaf k = children nodes k = [] in
  let whole label k = phrase ctx nodes label (subtree nodes k) in
  let preposition k =
    match List.find_opt (fun c -> rel c = "case") (children nodes k) with
    | Some c -> lemma c.rep
    | None -> "(no preposition)"
  in
  let below k = link_of ctx ~depth:(depth + 1) ~around:nodes ~scope:(subtree nodes k) k in
  List.iter
    (fun (k : node) ->
      check_code ctx nodes k;
      let d = rel k and u = k.rep.upos in
      match (k.code, d) with
      | _, "nsubj" -> push participants (whole "subject" k)
      | _, "nsubj:pass" ->
          passive_subject := true;
          push participants (whole "subject" k)
      | _, "obj" -> push participants (whole "object" k)
      | _, "iobj" -> push participants (whole "indirect object" k)
      | _, _ when oblique d -> push modifiers (whole (preposition k) k)
      | Some _, ("xcomp" | "ccomp") -> push participants (whole "complement" k)
      | Some m, _ -> raise (Give_up (Code_as_grammar (slice ctx m)))
      | None, ("aux" | "aux:pass" | "cop") when leaf k ->
          if d = "aux:pass" then passive := true;
          push auxiliaries k.rep.surface
      | None, "advmod" when lemma k.rep = "not" && leaf k && !negation = None ->
          negation := Some k.rep.surface
      | None, "advmod" when List.mem (lemma k.rep) [ "only"; "just"; "merely"; "solely" ] && leaf k
        ->
          push modifiers (whole "exclusive" k)
      | None, "advmod" when u = "ADV" -> push modifiers (whole "adverb" k)
      | None, "compound:prt" when leaf k -> push particles k.rep
      | None, "xcomp" when u <> "VERB" -> push participants (whole "complement" k)
      | None, ("xcomp" | "ccomp" | "advcl" | "csubj" | "csubj:pass") -> push joined (below k)
      | None, "conj" when u = "VERB" || u = w.upos -> push joined (below k)
      | None, "parataxis" ->
          raise (Give_up (Loose_clause (slice ctx (extent ctx (subtree nodes k)))))
      | None, _ -> push unplaced (k.rep.surface, d))
    kids;
  if !unplaced <> [] then raise (Give_up (Unplaced (List.rev !unplaced)));
  if !passive_subject && not !passive then raise (Give_up Passive_without_auxiliary);
  let particles = List.sort by_position !particles in
  {
    lemma = String.concat " " (lemma w :: List.map lemma particles);
    anchor = List.map (fun (x : Model.word) -> x.word_span) (List.sort by_position (w :: particles));
    passive = !passive;
    auxiliaries = List.rev !auxiliaries;
    negation = !negation;
    participants = List.rev !participants;
    modifiers = List.rev !modifiers;
    joined = List.rev !joined;
  }

let clausal_relation rel =
  List.mem rel
    [ "advcl"; "ccomp"; "xcomp"; "csubj"; "csubj:pass"; "conj"; "parataxis"; "acl"; "acl:relcl"; "root" ]

let clause_kind : Refine.kind -> bool = function
  | Condition _ | Concession | Time _ | Purpose | Complement | Subordinate _ -> true
  | _ -> false

let of_restriction (r : Record.t) (q : Model.qualifier) : link option =
  if q.interpretation = Model.Supported || q.action <> Model.Words_only then None
  else
    let ctx = { record = r; mentions = code_spans r } in
    let in_cue (w : Model.word) = List.exists (fun s -> within s w.word_span) q.cue.spans in
    let fragment = List.filter (fun (w : Model.word) -> in_cue w && w.upos <> "PUNCT") r.words in
    match fragment with
    | [] -> None
    | first :: _ -> (
        let same_sentence (w : Model.word) = w.sentence = first.sentence in
        let inside i = List.exists (fun (w : Model.word) -> w.index = i) fragment in
        let nodes = nodes_of ctx fragment in
        let tops = List.filter (fun n -> n.split || not (inside n.rep.head)) nodes in
        let verbal (n : node) =
          match n.code with
          | Some _ ->
              List.exists
                (fun (w : Model.word) -> w.upos = "VERB" && clausal_relation w.deprel)
                n.members
          | None ->
              clausal_relation n.rep.deprel
              && (n.rep.upos = "VERB"
                 || (n.rep.upos = "ADJ" && List.exists (fun k -> k.rep.deprel = "cop") (children nodes n))
                 )
        in
        let as_cue (l : link) = { l with text = q.cue.text; spans = q.cue.spans } in
        (* Only the introducing word was attached ("even if"): the clause is
           what that word hangs from. *)
        let introduced () =
          let function_word (w : Model.word) =
            List.mem w.upos [ "SCONJ"; "ADV"; "PART"; "ADP" ]
            && List.mem w.deprel [ "mark"; "advmod"; "fixed"; "case" ]
          in
          let heads =
            List.sort_uniq compare
              (List.filter_map
                 (fun (w : Model.word) -> if inside w.head then None else Some w.head)
                 fragment)
          in
          match heads with
          | [ h ] when q.condition = None && List.for_all function_word fragment -> (
              let sentence =
                List.filter (fun (w : Model.word) -> same_sentence w && w.upos <> "PUNCT") r.words
              in
              let scope = nodes_of ctx sentence in
              match List.find_opt (fun n -> has n h) scope with
              | Some top
                when within r.target_span top.rep.word_span
                     && (top.rep.upos = "VERB" || top.rep.upos = "ADJ")
                     && not
                          (List.exists
                             (fun (f : Model.frame) ->
                               List.exists
                                 (fun (s : Text.span) ->
                                   s.start < top.rep.word_span.stop && top.rep.word_span.start < s.stop)
                                 f.predicate.anchor.spans)
                             r.candidate.frames) -> (
                  let l = link_of ctx ~depth:0 ~scope top in
                  let lead =
                    take (List.length fragment)
                      (List.filter
                         (fun (w : Model.word) -> w.upos <> "PUNCT")
                         (words_of (subtree scope top)))
                  in
                  match l.reading with
                  | Some x
                    when l.joiner = None && x.lead = List.length fragment
                         && List.for_all2 ( == ) lead fragment
                         && clause_kind x.kind ->
                      Some { l with beyond_cue = true }
                  | _ -> None)
              | _ -> None)
          | _ -> None
        in
        match tops with
        | [ top ] when verbal top -> Some (as_cue (link_of ctx ~depth:0 ~scope:nodes top))
        | _ :: _ :: _ when List.exists verbal tops ->
            Some
              {
                joiner = None;
                reading = None;
                text = q.cue.text;
                spans = q.cue.spans;
                beyond_cue = false;
                body = Words Several_heads;
              }
        | _ -> introduced ())

let of_sentence (r : Record.t) : link option =
  if r.candidate.frames <> [] then None
  else
    let ctx = { record = r; mentions = code_spans r } in
    let words =
      List.filter
        (fun (w : Model.word) -> within r.target_span w.word_span && w.upos <> "PUNCT")
        r.words
    in
    let whole body =
      {
        joiner = None;
        reading = None;
        text = Record.sentence r;
        spans = [ r.target_span ];
        beyond_cue = false;
        body;
      }
    in
    match words with
    | [] -> None
    | _ -> (
        let nodes = nodes_of ctx words in
        match List.filter (fun n -> n.rep.head = 0) nodes with
        | [ root ] -> Some (whole (link_of ctx ~depth:0 ~plain:true ~scope:nodes root).body)
        | _ -> Some (whole (Words Several_heads)))

let of_frame (r : Record.t) (f : Model.frame) : link option =
  let ctx = { record = r; mentions = code_spans r } in
  let in_anchor (w : Model.word) =
    w.upos <> "PUNCT" && List.exists (fun s -> within s w.word_span) f.predicate.anchor.spans
  in
  match List.filter in_anchor r.words with
  | [] -> None
  | (first :: _ as anchor) -> (
      let scope =
        nodes_of ctx
          (List.filter
             (fun (w : Model.word) -> w.sentence = first.sentence && w.upos <> "PUNCT")
             r.words)
      in
      (* "takes effect": the word the other hangs from. *)
      let head =
        match
          List.filter
            (fun (w : Model.word) ->
              not (List.exists (fun (o : Model.word) -> o.index = w.head) anchor))
            anchor
        with
        | w :: _ -> w
        | [] -> first
      in
      match List.find_opt (fun n -> has n head.index) scope with
      | None -> None
      | Some top -> Some (link_of ctx ~depth:0 ~plain:(top.rep.head = 0) ~scope top))

let of_record (r : Record.t) : (origin * link) list =
  (match of_sentence r with Some l -> [ (Whole_sentence, l) ] | None -> [])
  @ List.filter_map
      (fun (q : Model.qualifier) ->
        Option.map (fun l -> (Restriction q.qualifier_id, l)) (of_restriction r q))
      r.candidate.qualifiers

let rec predicates (l : link) =
  match l.body with
  | Words _ -> []
  | Read c -> (c.lemma, c.anchor) :: List.concat_map predicates c.joined

let rec tally (l : link) =
  match l.body with
  | Words reason -> (0, [ (reason, l.text) ])
  | Read c ->
      List.fold_left
        (fun (n, back) j ->
          let n', back' = tally j in
          (n + n', back @ back'))
        (1, []) c.joined
