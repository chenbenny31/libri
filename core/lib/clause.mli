(** Reading the clauses inside words the extractor left undecided, and
    handing the words back when the parse cannot be trusted.

    The extractor keeps "until the daemon restarts" or "to control whether
    your containers start automatically" as words attached to a frame.
    {!Refine} names the kind of such a restriction from its first word.
    This module goes one step further where the words are a clause: it
    reads the predicate and its participants from the extractor's own
    parse, and the clauses inside it in turn.

    A clause is read only when every word in it has a place: the
    predicate, an auxiliary, a participant, a modifier, or a clause below.
    When the parse of the region does not hold together (inline code read
    as a verb, a subject marked passive with no passive auxiliary, an
    introducing word attached to something else, a word with no place)
    nothing is read from it. The result is then {!Words} with the reason,
    and the caller shows the source words unchanged. A clause that cannot
    be read inside one that can is handed back the same way without
    affecting the outer one.

    Nothing here is interpreted beyond the grammar. Auxiliaries are kept as
    written ("must", "will"), not turned into modal force. "only" is listed
    as a word of the clause; what it focuses on is not decided. A
    participant is the whole phrase as written, including any relative
    clause inside it. *)

(** Why a region was not read. *)
type reason =
  | No_predicate of string
      (** The head is not a verb, or an adjective with a copula; the
          parser's part of speech for it. *)
  | Several_heads  (** The words are not one phrase in the parse. *)
  | Code_as_grammar of string
      (** The parser gave inline code a grammatical job (a predicate, a
          coordinated verb, a loose clause); the code as written. *)
  | Marker_elsewhere of string
      (** The introducing word is attached to something other than the
          clause it introduces. *)
  | Passive_without_auxiliary
      (** The parser marks the subject as passive but the clause has no
          passive auxiliary. *)
  | Loose_clause of string
      (** A clause hung on this one with no stated relation (parataxis). *)
  | Unplaced of (string * string) list
      (** Words with no place in the clause, each with its relation. *)
  | Broken_phrase of string
      (** A participant or clause whose words are not one run of text. *)
  | Negation_inside of string
      (** A phrase negated on its own ("not for major upgrades"). It
          contrasts with something else in the sentence; the parse does not
          say with what, so it is not hung on this clause. *)

type phrase = {
  label : string;
      (** ["subject"], ["object"], ["indirect object"], ["complement"] for a
          participant; the preposition, ["adverb"], ["exclusive"] or
          ["(no preposition)"] for a modifier. *)
  text : string;
  spans : Text.span list;
}

type clause = {
  lemma : string;  (** With its particle: ["shut down"]. *)
  anchor : Text.span list;  (** The predicate's words. *)
  passive : bool;
  auxiliaries : string list;  (** As written, in order. Not interpreted. *)
  negation : string option;  (** The negating word, as written. *)
  participants : phrase list;
  modifiers : phrase list;
  joined : link list;  (** Clauses below this one. *)
}

and link = {
  joiner : string option;  (** ["or"], ["and"], ["but"]. *)
  reading : Refine.t option;
      (** What the introducing word says about the clause. [None] when
          there is no such word or no rule for it. *)
  text : string;
  spans : Text.span list;
  beyond_cue : bool;
      (** The extractor attached only the introducing word ("even if");
          the clause was found by following that word to its head. *)
  body : body;
}

and body = Read of clause | Words of reason

(** What a reading belongs to. *)
type origin =
  | Restriction of Id.Qualifier.t
  | Whole_sentence
      (** A sentence from which the extractor produced no frame. *)

val of_restriction : Record.t -> Model.qualifier -> link option
(** [None] when the extractor decided the restriction itself, or when its
    words are a phrase and not a clause; there is then nothing to read and
    nothing wrong. *)

val of_sentence : Record.t -> link option
(** The target sentence, when the extractor produced no frame for it. *)

val of_frame : Record.t -> Model.frame -> link option
(** The same reading applied to a clause the extractor did frame. Not part
    of any answer: it exists so the reader can be checked against the
    extractor where both have something to say ([libri audit]). *)

val of_record : Record.t -> (origin * link) list

val predicates : link -> (string * Text.span list) list
(** Every predicate that was read, with its words. *)

val tally : link -> int * (reason * string) list
(** Clauses read, and each region handed back with its words. *)

val reason_code : reason -> string
(** Stable: ["code_as_grammar"], ["unplaced_words"]... *)

val reason_text : reason -> string
