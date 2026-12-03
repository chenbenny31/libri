type t = Yojson.Safe.t

let rec normalize (j : t) : (t, string) result =
  match j with
  | `Assoc kvs -> (
      let sorted =
        List.stable_sort (fun (a, _) (b, _) -> String.compare a b) kvs
      in
      let rec duplicate = function
        | (a, _) :: ((b, _) :: _ as tl) ->
            if String.equal a b then Some a else duplicate tl
        | _ -> None
      in
      match duplicate sorted with
      | Some k -> Error (Printf.sprintf "duplicate object key %S" k)
      | None ->
          let rec go acc = function
            | [] -> Ok (`Assoc (List.rev acc))
            | (k, v) :: tl -> (
                match normalize v with
                | Ok v -> go ((k, v) :: acc) tl
                | Error m -> Error m)
          in
          go [] sorted)
  | `List xs ->
      let rec go acc = function
        | [] -> Ok (`List (List.rev acc))
        | x :: tl -> (
            match normalize x with
            | Ok x -> go (x :: acc) tl
            | Error m -> Error m)
      in
      go [] xs
  | v -> Ok v

let parse s =
  match Yojson.Safe.from_string s with
  | j -> normalize j
  | exception Yojson.Json_error m -> Error m
  | exception e -> Error (Printexc.to_string e)

let add_quoted buf s =
  Buffer.add_char buf '"';
  String.iter
    (fun c ->
      match c with
      | '"' -> Buffer.add_string buf "\\\""
      | '\\' -> Buffer.add_string buf "\\\\"
      | '\n' -> Buffer.add_string buf "\\n"
      | '\r' -> Buffer.add_string buf "\\r"
      | '\t' -> Buffer.add_string buf "\\t"
      | '\b' -> Buffer.add_string buf "\\b"
      | '\012' -> Buffer.add_string buf "\\f"
      | c when Char.code c < 0x20 ->
          Buffer.add_string buf (Printf.sprintf "\\u%04x" (Char.code c))
      | c -> Buffer.add_char buf c)
    s;
  Buffer.add_char buf '"'

let quote s =
  let buf = Buffer.create (String.length s + 2) in
  add_quoted buf s;
  Buffer.contents buf

let float_repr f =
  if Float.is_nan f then "NaN"
  else if f = Float.infinity then "Infinity"
  else if f = Float.neg_infinity then "-Infinity"
  else
    let shortest =
      let s15 = Printf.sprintf "%.15g" f in
      if float_of_string s15 = f then s15
      else
        let s16 = Printf.sprintf "%.16g" f in
        if float_of_string s16 = f then s16 else Printf.sprintf "%.17g" f
    in
    if String.exists (fun c -> c = '.' || c = 'e') shortest then shortest
    else shortest ^ ".0"

let to_canonical_string (j : t) =
  let buf = Buffer.create 4096 in
  let rec go (j : t) =
    match j with
    | `Null -> Buffer.add_string buf "null"
    | `Bool b -> Buffer.add_string buf (if b then "true" else "false")
    | `Int i -> Buffer.add_string buf (string_of_int i)
    | `Intlit s -> Buffer.add_string buf s
    | `Float f -> Buffer.add_string buf (float_repr f)
    | `String s -> add_quoted buf s
    | `List xs ->
        Buffer.add_char buf '[';
        List.iteri
          (fun i x ->
            if i > 0 then Buffer.add_char buf ',';
            go x)
          xs;
        Buffer.add_char buf ']'
    | `Assoc kvs ->
        let kvs =
          List.stable_sort (fun (a, _) (b, _) -> String.compare a b) kvs
        in
        Buffer.add_char buf '{';
        List.iteri
          (fun i (k, v) ->
            if i > 0 then Buffer.add_char buf ',';
            add_quoted buf k;
            Buffer.add_char buf ':';
            go v)
          kvs;
        Buffer.add_char buf '}'
  in
  go j;
  Buffer.contents buf

let equal a b = String.equal (to_canonical_string a) (to_canonical_string b)
