type severity = Error | Warning

type t = {
  severity : severity;
  code : string;
  path : string;
  record : string option;
  message : string;
}

let error ?record ~code ~path message =
  { severity = Error; code; path; record; message }

let warning ?record ~code ~path message =
  { severity = Warning; code; path; record; message }

let is_error d = d.severity = Error

let to_string d =
  Printf.sprintf "%s[%s] %s%s: %s"
    (match d.severity with Error -> "error" | Warning -> "warning")
    d.code
    (if d.path = "" then "(top level)" else d.path)
    (match d.record with Some r -> " (" ^ r ^ ")" | None -> "")
    d.message
