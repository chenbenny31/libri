type t = {
  id : Id.Record.t;
  digest : string;
  bundle_digest : string;
  paragraph : Text.t;
  target_span : Text.span;
  runtime_status : string;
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

let make ?prefix ~id ~digest ~bundle_digest ~paragraph ~target_span
    ~runtime_status ~candidate ~words ~input_extra ~record_extra () =
  let record = Id.Record.to_string id in
  match
    Validate.candidate ?prefix ~record ~paragraph ~target_span candidate
    @ check_words ?prefix ~record ~paragraph words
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
