(** The parts of an imported extraction candidate.

    Vocabulary follows what the v0.11 extractor actually emits. Nothing here
    is a judgment that an extraction is correct: [status] is the extractor's
    own report of rule coverage.

    Every object keeps an [*_extra] list: the fields of the original object
    that the core does not interpret, verbatim, sorted by key. Import is
    therefore lossless, and saving preserves them.

    These types can describe an inconsistent candidate (a reference to a
    frame that does not exist, a span outside the text). {!Record.t} is the
    type that cannot. *)

type json = Json.t
type extra = (string * json) list

type evidence = {
  text : string;  (** The words, as the extractor reported them. *)
  spans : Text.span list;
      (** Where they are in the record's paragraph. Several spans mean a
          discontinuous phrase; they are ascending and do not overlap. *)
  word_ids : int list;
      (** Parser word ids in the target sentence. Extractor metadata; the
          core does not interpret them. *)
}

(** Rule coverage reported by the extractor. Not a correctness label. *)
type status =
  | Pattern_covered
  | Partial
  | Ambiguous
  | Unsupported
  | Not_extracted
      (** The extractor failed on this record and delivered no candidate.
          Set by the importer, never read from a candidate. See {!failure}. *)
  | Other_status of string  (** A label this version does not know. *)

type interpretation =
  | Supported
  | Unresolved  (** The words are kept; their meaning is not decided. *)
  | Other_interpretation of string

(** Which side of a conditional depends on the other. The core never
    reverses or strengthens this. *)
type direction =
  | Main_requires_condition
      (** The condition is necessary for the main clause. It is not stated
          to be sufficient. *)
  | Direction_not_stated  (** The extractor gave no direction. *)
  | Other_direction of string

(** A scope structure proposed by the extractor. The core composes its own
    ({!Compose}) from the qualifiers and uses this one only to check that
    the two agree. Order of nesting is meaning: [Modal (Negation f)] and
    [Negation (Modal f)] are different. *)
type structure = { node : node; node_extra : extra }

and node =
  | Frame_ref of Id.Frame.t
  | Negation of structure
  | Modal of { force : string; child : structure }
  | Default of structure
  | Conditional of {
      relation : string;  (** For example ["only_after"]. *)
      direction : direction;
      condition : structure;
      consequent : structure;
      asserts_occurrence : bool option;
          (** [Some false]: the extractor states that neither side is
              claimed to have happened. [None]: it did not say. *)
    }
  | Opaque of string
      (** A node kind this version does not know. Its fields are all in
          [node_extra]; it is displayed and saved but never interpreted. *)

type role = {
  role : string;  (** Syntactic role as given: ["subject"], ["object"]. *)
  phrase : evidence;
  mention_type : string;
  reference_status : string;
  role_extra : extra;
}

type predicate = { lemma : string; anchor : evidence }

type frame = {
  frame_id : Id.Frame.t;
  frame_kind : string;  (** ["event"] or ["state"] so far. *)
  predicate : predicate;
  roles : role list;
  qualifier_ids : Id.Qualifier.t list;
  subject_status : string;
  independent_assertion : bool;
      (** Whether the extractor offers this frame as a statement that
          stands on its own. When false, the frame must be shown with the
          structure and qualifiers around it. *)
  frame_extra : extra;
}

type target = Frame of Id.Frame.t | Qualifier of Id.Qualifier.t

(** When one frame has both a modal and a negation, which contains which. *)
type scope_order = Modal_over_negation | Negation_over_modal

(** What a qualifier's words do. This decides whether the qualifier can take
    part in scope composition; whether it {e does} also needs its
    interpretation to be [Supported]. *)
type action =
  | Negation_cue
  | Modal_cue of { force : string option; order : scope_order option }
      (** [order] is the extractor's decision about a negation on the same
          frame, when it made one. *)
  | Default_cue
  | Condition_cue of string
      (** The relation word: ["if"], ["only_after"]. The condition is the
          qualifier's [condition] frame. *)
  | Modifier
      (** Restricts its frame locally without changing scope: manner,
          destination, frequency... *)
  | Words_only  (** Kept as text. No part in composition. *)

type qualifier = {
  qualifier_id : Id.Qualifier.t;
  qualifier_kind : string;
      (** Open vocabulary: ["unmodeled"], ["modal"], ["negation"], ["if"]... *)
  cue : evidence;
  target : target;  (** What this qualifier restricts. *)
  action : action;
  condition : Id.Frame.t option;
      (** A second frame that this qualifier uses as its condition, as in
          "if <condition>, <target>". That frame is not a statement of its
          own. *)
  interpretation : interpretation;
  qualifier_extra : extra;
}

type candidate = {
  status : status;
  reasons : string list;
  target_evidence : evidence;
  structure : structure option;
      (** [None] means the extractor proposed no structure. It does not mean
          "true", "empty" or "unrestricted". *)
  frames : frame list;
  qualifiers : qualifier list;
  candidate_extra : extra;
}

(** What a failed record stands for. The core never works out a sentence
    range of its own. *)
type failed_target =
  | Validated_sentence
      (** The extractor had confirmed the target sentence before it failed. *)
  | Whole_input
      (** No confirmed sentence: the record stands for its whole paragraph. *)

type failure = {
  error_type : string;  (** As the extractor named it, e.g. ["ValueError"]. *)
  message : string;
  stands_for : failed_target;
  failure_extra : extra;  (** The rest of the extractor's [error] object. *)
}
(** Why a record has no candidate. Such a record is kept as source text:
    it has no frame and no restriction, and its parse is not used. *)

type word = {
  surface : string;
  lemma : string;  (** The parser's dictionary form, e.g. ["store"] for ["stores"]. *)
  word_span : Text.span;
  upos : string;  (** Universal part of speech, e.g. ["VERB"], ["ADP"]. *)
  deprel : string;  (** Dependency relation to its head, e.g. ["advcl"], ["obl"]. *)
  sentence : int;
  index : int;  (** Word number within its sentence. *)
  head : int;  (** [index] of the head word; 0 for the root. *)
}
(** One word of the paragraph as the extractor's parser saw it. Used to
    match keywords, and by {!Refine} to read restrictions the extractor
    left as words. *)

type bundle = {
  schema_version : string;
  rule_version : string;
  stable_digest : string;
      (** SHA-256 of the bundle in canonical JSON without the fields that
          change on every run (timestamps, durations, file hashes). *)
  header : extra;  (** Every top-level field except [records], verbatim. *)
}

let status_to_string = function
  | Pattern_covered -> "pattern_covered"
  | Partial -> "partial"
  | Ambiguous -> "ambiguous"
  | Unsupported -> "unsupported"
  | Not_extracted -> "not_extracted"
  | Other_status s -> s

let status_of_string = function
  | "pattern_covered" -> Pattern_covered
  | "partial" -> Partial
  | "ambiguous" -> Ambiguous
  | "unsupported" -> Unsupported
  | "not_extracted" -> Not_extracted
  | s -> Other_status s

let interpretation_to_string = function
  | Supported -> "supported"
  | Unresolved -> "unresolved"
  | Other_interpretation s -> s

let interpretation_of_string = function
  | "supported" -> Supported
  | "unresolved" -> Unresolved
  | s -> Other_interpretation s

let direction_to_string = function
  | Main_requires_condition -> "main_requires_condition"
  | Direction_not_stated -> "direction not stated"
  | Other_direction s -> s

let direction_of_string = function
  | "main_requires_condition" -> Main_requires_condition
  | s -> Other_direction s
