(** A second reading of what the extractor left as words.

    When the extractor cannot model a piece of the sentence it keeps the
    words, attaches them to a frame, and marks them unresolved. This module
    looks at those words in the extractor's own parse and says what {e kind}
    of restriction they are, from the word that introduces them: "until ..."
    is a time limit, "to keep ..." after "allows" is what is allowed.

    It says no more than that. It does not break the words into frames, does
    not decide what an "only" focuses on, and returns nothing when the
    introducing word is not one it knows. The extractor's own verdict
    (unresolved) is never changed; this reading is carried beside it and
    named as the core's. *)

type kind =
  | Condition of string  (** "if", "unless". *)
  | Concession  (** "even if": holds whether or not. *)
  | Time of string
      (** "until", "before", "after", "while", "during"... and "when",
          which may also be a condition; the word is kept so a reader can
          tell. *)
  | Purpose  (** "to obtain ...", "so that ...". *)
  | Complement
      (** What the predicate governs: "to keep ..." after "allows",
          "that you use ..." after "recommends". Without it the frame says
          very little. *)
  | Exclusive  (** "only", "just". What it focuses on is not decided. *)
  | Contrast  (** A clause joined by "but". *)
  | Alternative  (** A clause joined by "or". *)
  | Circumstance of string  (** A prepositional phrase; the preposition. *)
  | Adverb of string  (** "also", "still", "actually". *)
  | Particle  (** Part of the verb: "down" in "shuts down". *)
  | Participant of string
      (** A participant the extractor did not bind; the grammatical relation. *)
  | Separate_clause
      (** A clause of its own that the parser hung on this frame. It is not
          a restriction on the frame. *)
  | Subordinate of string
      (** A clause introduced by some other subordinator ("though",
          "because"); the word. Which relation it expresses is not decided. *)

type t = {
  kind : kind;
  marker : string;  (** The word or words that decided the kind, as written. *)
  rule : string;
  lead : int;  (** How many leading words of the phrase make up the marker. *)
}

val classify : words:Model.word list -> top:Model.word -> t option
(** The same reading for any run of parsed words: [words] in text order
    without punctuation, [top] the word the others hang from. {!Clause}
    uses this for the clauses inside a restriction. *)

val restriction : Record.t -> Model.qualifier -> t option
(** [None] when the extractor decided the restriction itself, when it is
    one of the extractor's own scope cues, or when no rule applies. *)

val kind_name : kind -> string
(** A short label: ["time"], ["purpose"]... *)

val relation : kind -> string option
(** The relation word, where the kind carries one. *)
