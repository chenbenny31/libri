type t = {
  id : Id.Record.t;
  digest : string;
  bundle_digest : string;
  paragraph : Text.t;
  target_span : Text.span;
  runtime_status : string;
  failure : Model.failure option;
  candidate : Model.candidate;
  words : Model.word list;
  tokens : Tokens.token array;
  input_extra : Model.extra;
  record_extra : Model.extra;
}

let check_words ?(prefix = "") ~record ~paragraph (words : Model.word list) =
  List.concat
    (List.mapi
       (fun i (w : Model.word) ->
         let path = Printf.sprintf "%swords[%d]" prefix i in
         match Text.slice paragraph w.word_span with
         | None ->
             [
               Diagnostic.error ~record ~code:"span.out_of_range" ~path
                 "parsed word lies outside the paragraph";
             ]
         | Some s when not (String.equal s w.surface) ->
             [
               Diagnostic.error ~record ~code:"span.text_mismatch" ~path
                 (Printf.sprintf "parser has %s but the source has %s"
                    (Json.quote w.surface) (Json.quote s));
             ]
         | Some _ -> [])
       words)

let not_extracted ~paragraph ~target_span : Model.candidate =
  {
    status = Not_extracted;
    reasons = [];
    target_evidence =
      {
        text = Option.value (Text.slice paragraph target_span) ~default:"";
        spans = [ target_span ];
        word_ids = [];
      };
    structure = None;
    frames = [];
    qualifiers = [];
    candidate_extra = [];
  }

(* A failed record is source text only, and nothing else claims that status. *)
let check_failure ?(prefix = "") ~record ~paragraph ~target_span ~failure ~words
    (c : Model.candidate) =
  let err path msg =
    [ Diagnostic.error ~record ~code:"record.inconsistent" ~path:(prefix ^ path) msg ]
  in
  match (failure, c.status) with
  | None, Model.Not_extracted ->
      err "candidate.status" "not_extracted is reserved for records the extractor failed on"
  | None, _ -> []
  | Some (f : Model.failure), _ ->
      (if
         c.status <> Model.Not_extracted || c.frames <> [] || c.qualifiers <> []
         || c.structure <> None || c.reasons <> [] || c.candidate_extra <> []
       then err "candidate" "a failed record carries no extraction"
       else [])
      @ (if words <> [] then err "words" "the parse of a failed record is not used" else [])
      @
      if
        f.stands_for = Model.Whole_input
        && (target_span.Text.start <> 0 || target_span.stop <> Text.length paragraph)
      then err "target_span" "without a confirmed sentence the target is the whole paragraph"
      else []

let make ?prefix ~id ~digest ~bundle_digest ~paragraph ~target_span
    ~runtime_status ?failure ~candidate ~words ~input_extra ~record_extra () =
  let record = Id.Record.to_string id in
  match
    Validate.candidate ?prefix ~record ~paragraph ~target_span candidate
    @ check_words ?prefix ~record ~paragraph words
    @ check_failure ?prefix ~record ~paragraph ~target_span ~failure ~words candidate
  with
  | [] ->
      Ok
        {
          id;
          digest;
          bundle_digest;
          paragraph;
          target_span;
          runtime_status;
          failure;
          candidate;
          words;
          tokens =
            (match words with
            | [] -> Tokens.of_string (Text.to_string paragraph)
            | words ->
                Tokens.of_parsed
                  (List.map (fun (w : Model.word) -> (w.surface, w.lemma, w.word_span)) words));
          input_extra;
          record_extra;
        }
  | ds -> Error ds

let frame t id =
  List.find_opt
    (fun (f : Model.frame) -> Id.Frame.equal f.frame_id id)
    t.candidate.frames

let qualifier t id =
  List.find_opt
    (fun (q : Model.qualifier) -> Id.Qualifier.equal q.qualifier_id id)
    t.candidate.qualifiers

let sentence t =
  (* target_span was validated in [make]. *)
  Option.value (Text.slice t.paragraph t.target_span) ~default:""
