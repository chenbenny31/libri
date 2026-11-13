(* Postings are kept newest-first because adding at the head is O(1) and
   positions only grow; lookups reverse them. *)
type t = {
  terms : (string, int list) Hashtbl.t;
  forms : (string, string list) Hashtbl.t;  (* word as written -> its lemmas *)
  predicates : (string, (int * Id.Frame.t) list) Hashtbl.t;
}

let create () =
  { terms = Hashtbl.create 1024; forms = Hashtbl.create 1024; predicates = Hashtbl.create 256 }

let normalize_lemma s = String.concat " " (Tokens.words s)
let find table key = Option.value (Hashtbl.find_opt table key) ~default:[]
let push table key v = Hashtbl.replace table key (v :: find table key)

let add t ~position (r : Record.t) =
  let terms = ref [] in
  Array.iter
    (fun (tok : Tokens.token) ->
      terms := tok.word :: tok.lemma :: !terms;
      if (not (String.equal tok.word tok.lemma)) && not (List.mem tok.lemma (find t.forms tok.word))
      then push t.forms tok.word tok.lemma)
    r.tokens;
  List.iter (fun term -> push t.terms term position) (List.sort_uniq String.compare !terms);
  List.iter
    (fun (f : Model.frame) ->
      push t.predicates (normalize_lemma f.predicate.lemma) (position, f.frame_id))
    r.candidate.frames

let expand t word = word :: List.filter (fun l -> not (String.equal l word)) (find t.forms word)
let records_with_term t term = List.rev (find t.terms term)
let frames_with_lemma t lemma = List.rev (find t.predicates (normalize_lemma lemma))
