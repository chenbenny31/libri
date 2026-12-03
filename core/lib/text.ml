type span = { start : int; stop : int }

(* bounds.(i) is the byte offset where code point i starts; the last entry
   is the byte length. *)
type t = { utf8 : string; bounds : int array }

let of_string s =
  let n = String.length s in
  let rec go i acc =
    if i >= n then Ok (List.rev (n :: acc))
    else
      let d = String.get_utf_8_uchar s i in
      if Uchar.utf_decode_is_valid d then
        go (i + Uchar.utf_decode_length d) (i :: acc)
      else Error (Printf.sprintf "invalid UTF-8 at byte %d" i)
  in
  match go 0 [] with
  | Ok bounds -> Ok { utf8 = s; bounds = Array.of_list bounds }
  | Error m -> Error m

let to_string t = t.utf8
let length t = Array.length t.bounds - 1

let valid_span t { start; stop } =
  0 <= start && start < stop && stop <= length t

let byte_range t span =
  if valid_span t span then Some (t.bounds.(span.start), t.bounds.(span.stop))
  else None

let slice t span =
  match byte_range t span with
  | Some (a, b) -> Some (String.sub t.utf8 a (b - a))
  | None -> None
