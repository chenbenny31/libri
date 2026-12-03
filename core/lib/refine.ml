type kind =
  | Condition of string
  | Concession
  | Time of string
  | Purpose
  | Complement
  | Exclusive
  | Contrast
  | Alternative
  | Circumstance of string
  | Adverb of string
  | Particle
  | Participant of string
  | Separate_clause
  | Subordinate of string

type t = { kind : kind; marker : string; rule : string; lead : int }

let kind_name = function
  | Condition _ -> "condition"
  | Concession -> "concession"
  | Time _ -> "time"
  | Purpose -> "purpose"
  | Complement -> "complement"
  | Exclusive -> "exclusive"
  | Contrast -> "contrast"
  | Alternative -> "alternative"
  | Circumstance _ -> "circumstance"
  | Adverb _ -> "adverb"
  | Particle -> "particle"
  | Participant _ -> "participant"
  | Separate_clause -> "separate_clause"
  | Subordinate _ -> "subordinate"

let relation = function
  | Condition r | Time r | Circumstance r | Adverb r | Participant r | Subordinate r -> Some r
  | _ -> None

let lemma (w : Model.word) = String.lowercase_ascii w.lemma

let classify ~(words : Model.word list) ~(top : Model.word) : t option =
  let found ?(lead = 1) kind marker rule = Some { kind; marker; rule; lead } in
  match words with
  | [] -> None
  | first :: rest -> (
      let second = match rest with w :: _ -> Some w | [] -> None in
      let l1 = lemma first in
      let l2 = Option.map lemma second in
      let third = match rest with _ :: w :: _ -> Some (lemma w) | _ -> None in
      match (l1, l2, rest) with
      (* A whole clause the parser attached loosely is not a restriction. *)
      | _ when top.deprel = "parataxis" -> found ~lead:0 Separate_clause "" "top-parataxis"
      | "even", Some "if", _ -> found ~lead:2 Concession "even if" "lead-even-if"
      | ("if" | "unless"), _, _ -> found (Condition l1) first.surface "lead-condition"
      | ("when" | "whenever"), _, _ -> found (Time "when") first.surface "lead-when"
      | ("until" | "before" | "after" | "while" | "once" | "since" | "during"), _, _ ->
          found (Time l1) first.surface "lead-time"
      | "at", Some "the", _ when third = Some "time" ->
          found ~lead:3 (Time "at the time") "at the time" "lead-at-the-time"
      | "so", Some "that", _ -> found ~lead:2 Purpose "so that" "lead-so"
      | "so", _, _ -> found Purpose first.surface "lead-so"
      | "to", Some _, _ when (Option.get second).upos = "VERB" ->
          if top.deprel = "xcomp" then found Complement "to" "to-verb-xcomp"
          else found Purpose "to" "to-verb"
      | ("that" | "whether"), _, _ when top.deprel = "ccomp" ->
          found Complement first.surface "that-ccomp"
      | "but", _, _ -> found Contrast first.surface "lead-but"
      | "or", _, _ -> found Alternative first.surface "lead-or"
      | ("only" | "just"), _, [] -> found Exclusive first.surface "single-only"
      | _, _, [] when first.deprel = "compound:prt" -> found Particle first.surface "single-particle"
      | _, _, [] when first.upos = "ADV" -> found (Adverb l1) first.surface "single-adverb"
      | _, _, [] when List.mem first.deprel [ "iobj"; "obj"; "nsubj" ] ->
          found (Participant first.deprel) first.surface "single-participant"
      (* Any other word the parser calls a subordinator: it introduces the
         clause, and which relation it expresses is not decided here. *)
      | _ when first.upos = "SCONJ" && first.deprel = "mark" ->
          found (Subordinate l1) first.surface "lead-subordinator"
      | _ when first.upos = "ADP" -> found (Circumstance l1) first.surface "lead-preposition"
      | _ when top.deprel = "xcomp" || top.deprel = "ccomp" ->
          found ~lead:0 Complement "" "top-complement"
      | _ when top.deprel = "csubj" -> found ~lead:0 (Participant "csubj") "" "top-csubj"
      | _ -> None)

let restriction (r : Record.t) (q : Model.qualifier) : t option =
  if q.interpretation = Model.Supported || q.action <> Model.Words_only then None
  else
    let inside (w : Model.word) =
      List.exists
        (fun (s : Text.span) -> s.start <= w.word_span.start && w.word_span.stop <= s.stop)
        q.cue.spans
    in
    (* The words of the restriction as the parser saw them, without punctuation. *)
    let words = List.filter (fun (w : Model.word) -> inside w && w.upos <> "PUNCT") r.words in
    (* The word the rest of the phrase hangs from: its head lies outside. *)
    let top =
      List.find_opt
        (fun (w : Model.word) ->
          not
            (List.exists
               (fun (o : Model.word) -> o.sentence = w.sentence && o.index = w.head)
               words))
        words
    in
    match top with None -> None | Some top -> classify ~words ~top
