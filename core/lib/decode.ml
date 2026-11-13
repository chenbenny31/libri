(* Shared helpers for reading JSON objects while collecting every problem
   found, instead of stopping at the first. A decoder returns [None] when it
   could not build its value; the reason is in the context. *)

type ctx = { mutable diags : Diagnostic.t list; mutable record : string option }

let create () = { diags = []; record = None }

let error ctx ~code ~path msg =
  ctx.diags <- Diagnostic.error ?record:ctx.record ~code ~path msg :: ctx.diags

let warning ctx ~code ~path msg =
  ctx.diags <-
    Diagnostic.warning ?record:ctx.record ~code ~path msg :: ctx.diags

let add ctx ds = ctx.diags <- List.rev_append ds ctx.diags
let diagnostics ctx = List.rev ctx.diags
let has_errors ctx = List.exists Diagnostic.is_error ctx.diags
let ( let* ) = Option.bind
let sub path name = if path = "" then name else path ^ "." ^ name
let at path i = Printf.sprintf "%s[%d]" path i

let type_error ctx path expected =
  error ctx ~code:"type.mismatch" ~path ("expected " ^ expected)

let obj ctx path (j : Json.t) =
  match j with
  | `Assoc kvs -> Some kvs
  | _ ->
      type_error ctx path "an object";
      None

let str ctx path (j : Json.t) =
  match j with
  | `String s -> Some s
  | _ ->
      type_error ctx path "a string";
      None

let int ctx path (j : Json.t) =
  match j with
  | `Int i -> Some i
  | _ ->
      type_error ctx path "an integer";
      None

let bool ctx path (j : Json.t) =
  match j with
  | `Bool b -> Some b
  | _ ->
      type_error ctx path "true or false";
      None

let list ctx path (j : Json.t) =
  match j with
  | `List l -> Some l
  | _ ->
      type_error ctx path "an array";
      None

let field ctx path kvs name =
  match List.assoc_opt name kvs with
  | Some v -> Some v
  | None ->
      error ctx ~code:"field.missing" ~path:(sub path name)
        "required field is absent";
      None

let str_field ctx path kvs name =
  let* v = field ctx path kvs name in
  str ctx (sub path name) v

let int_field ctx path kvs name =
  let* v = field ctx path kvs name in
  int ctx (sub path name) v

let bool_field ctx path kvs name =
  let* v = field ctx path kvs name in
  bool ctx (sub path name) v

let list_field ctx path kvs name =
  let* v = field ctx path kvs name in
  list ctx (sub path name) v

let obj_field ctx path kvs name =
  let* v = field ctx path kvs name in
  obj ctx (sub path name) v

(* Decode every element, so that all problems are reported, then succeed
   only if every element did. *)
let all f xs =
  let rs = List.mapi f xs in
  if List.for_all Option.is_some rs then Some (List.filter_map Fun.id rs)
  else None

let without keys kvs = List.filter (fun (k, _) -> not (List.mem k keys)) kvs

let only ctx path keys kvs =
  List.iter
    (fun (k, _) ->
      if not (List.mem k keys) then
        error ctx ~code:"field.unexpected" ~path:(sub path k)
          "this object has a fixed set of fields")
    kvs

let span ctx path (j : Json.t) =
  match j with
  | `List [ `Int start; `Int stop ] -> Some { Text.start; stop }
  | _ ->
      type_error ctx path "a [start, stop] pair of integers";
      None

(* The {text, spans, word_ids} triple has the same shape in the extractor's
   output and in snapshots. [also] names sibling fields the caller reads. *)
let evidence ?(also = []) ctx path (j : Json.t) : Model.evidence option =
  let* kvs = obj ctx path j in
  only ctx path ("text" :: "spans" :: "word_ids" :: also) kvs;
  let text = str_field ctx path kvs "text" in
  let spans =
    let* l = list_field ctx path kvs "spans" in
    all (fun i x -> span ctx (at (sub path "spans") i) x) l
  in
  let word_ids =
    let* l = list_field ctx path kvs "word_ids" in
    all (fun i x -> int ctx (at (sub path "word_ids") i) x) l
  in
  let* text = text in
  let* spans = spans in
  let* word_ids = word_ids in
  Some { Model.text; spans; word_ids }

let strings ctx path kvs name =
  let* l = list_field ctx path kvs name in
  all (fun i x -> str ctx (at (sub path name) i) x) l
