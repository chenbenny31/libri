type token = { word : string; lemma : string; span : Text.span }

let is_word_char code =
  if code < 128 then
    (code >= 48 && code <= 57)
    || (code >= 65 && code <= 90)
    || (code >= 97 && code <= 122)
    || code = 95
  else
    (* Non-ASCII counts as a word character, except the blocks that are
       mostly punctuation: Latin-1 symbols, general punctuation, CJK
       punctuation, fullwidth ASCII punctuation. *)
    not
      ((code >= 0x80 && code <= 0xBF)
      || (code >= 0x2000 && code <= 0x206F)
      || (code >= 0x3000 && code <= 0x303F)
      || (code >= 0xFF00 && code <= 0xFF0F))

let lowercase s = String.lowercase_ascii s

let of_string s =
  let n = String.length s in
  let out = ref [] in
  let buf = Buffer.create 16 in
  let start = ref 0 in
  let flush stop =
    if Buffer.length buf > 0 then (
      let word = Buffer.contents buf in
      out := { word; lemma = word; span = { Text.start = !start; stop } } :: !out;
      Buffer.clear buf)
  in
  (* [i] counts bytes and [cp] counts code points. *)
  let rec go i cp =
    if i >= n then flush cp
    else
      let d = String.get_utf_8_uchar s i in
      let len = Uchar.utf_decode_length d in
      let code = Uchar.to_int (Uchar.utf_decode_uchar d) in
      if Uchar.utf_decode_is_valid d && is_word_char code then (
        if Buffer.length buf = 0 then start := cp;
        if code < 128 then Buffer.add_char buf (Char.lowercase_ascii (Char.chr code))
        else Buffer.add_string buf (String.sub s i len))
      else flush cp;
      go (i + len) (cp + 1)
  in
  go 0 0;
  Array.of_list (List.rev !out)

let words s = Array.to_list (Array.map (fun t -> t.word) (of_string s))

let of_parsed parsed =
  let shift (base : Text.span) (t : token) =
    { t with span = { Text.start = base.start + t.span.start; stop = base.start + t.span.stop } }
  in
  List.concat_map
    (fun (surface, lemma, (span : Text.span)) ->
      match (Array.to_list (of_string surface), words lemma) with
      | [], _ -> []
      | [ t ], [ l ] -> [ { (shift span t) with lemma = l } ]
      | [ t ], _ -> [ shift span t ]
      | _ :: _ :: _, [ l ] -> [ { word = lowercase surface; lemma = l; span } ]
      | pieces, _ -> List.map (shift span) pieces)
    parsed
  |> Array.of_list

let occurrences tokens tests =
  let q = Array.of_list tests in
  let k = Array.length q and n = Array.length tokens in
  if k = 0 then []
  else
    let found = ref [] in
    for i = n - k downto 0 do
      let rec matches j = j = k || (q.(j) tokens.(i + j) && matches (j + 1)) in
      if matches 0 then
        found :=
          { Text.start = tokens.(i).span.start; stop = tokens.(i + k - 1).span.stop }
          :: !found
    done;
    !found
