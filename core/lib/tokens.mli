(** Splitting text into words for search. Deliberately simple: no stemmer
    and no Unicode tables of its own. Lemmas, when there are any, come from
    the extractor's parse.

    A word is a run of ASCII letters, digits, underscore, or non-ASCII
    characters other than common punctuation. ASCII letters are lowercased.
    So ["--restart"] gives [restart] and ["YY.MM.x"] gives [yy], [mm], [x]. *)

type token = {
  word : string;  (** As written, lowercased. *)
  lemma : string;  (** Dictionary form, lowercased; equal to [word] when unknown. *)
  span : Text.span;  (** In code points of the text. *)
}

val of_string : string -> token array
(** Tokens of a plain string. Every lemma equals its word. *)

val words : string -> string list

val of_parsed : (string * string * Text.span) list -> token array
(** Tokens from parser output: [(surface, lemma, span)] per parsed word, in
    text order. Punctuation is dropped. A parsed word that is one search
    word keeps the parser's lemma (["stores"] / [store]). A contraction
    piece such as ["n't"] becomes one token with the parser's lemma [not].
    Anything else (["YY.MM.x"]) is split as plain text. *)

val occurrences : token array -> (token -> bool) list -> Text.span list
(** Every place where consecutive tokens satisfy the given tests in order.
    Each result runs from the start of the first token to the end of the
    last. *)
