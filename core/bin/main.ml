open Libri_core

let fail ds =
  List.iter (fun d -> prerr_endline (Diagnostic.to_string d)) ds;
  exit 1

let ok = function Ok x -> x | Error ds -> fail ds

(* A file is either one of our snapshots or an extractor bundle. *)
let open_any path : Runtime.t =
  let rt = Runtime.create () in
  let text = ok (Repl.read_file path) in
  let is_snapshot =
    match Json.parse text with
    | Ok (`Assoc kvs) -> List.mem_assoc "format" kvs
    | _ -> false
  in
  if is_snapshot then ok (Runtime.load rt path)
  else ignore (ok (Runtime.import_string rt text));
  rt

(* Options may appear anywhere; what is left are the positional arguments. *)
type options = {
  view : Chain.view;
  source : Chain.source;
  out : string option;
  timing : int option;
  restricted_by : string option;
}

let rec options acc = function
  | "--scope-removed" :: tl ->
      let o, rest = options acc tl in
      ({ o with view = Chain.Without_kinds Import_b.scope_operator_kinds }, rest)
  | "--frames-only" :: tl ->
      let o, rest = options acc tl in
      ({ o with view = Chain.Frames_only }, rest)
  | "--extractor-scope" :: tl ->
      let o, rest = options acc tl in
      ({ o with source = Chain.Extractor }, rest)
  | "--no-timing" :: tl ->
      let o, rest = options acc tl in
      ({ o with timing = None }, rest)
  | "--timing" :: n :: tl when int_of_string_opt n <> None ->
      let o, rest = options acc tl in
      ({ o with timing = int_of_string_opt n }, rest)
  | "-o" :: path :: tl ->
      let o, rest = options acc tl in
      ({ o with out = Some path }, rest)
  | "--with" :: kind :: tl ->
      let o, rest = options acc tl in
      ({ o with restricted_by = Some kind }, rest)
  | x :: tl ->
      let o, rest = options acc tl in
      (o, x :: rest)
  | [] -> (acc, [])

let cmd_import (o : options) bundles =
  if bundles = [] then (
    prerr_endline "import: no bundle given";
    exit 2);
  let rt = Runtime.create () in
  List.iter
    (fun path ->
      let batch, summary, warnings = ok (Runtime.import_string rt (ok (Repl.read_file path))) in
      print_string (Repl.import_report batch summary warnings))
    bundles;
  match o.out with
  | None -> ()
  | Some path ->
      ok (Runtime.save rt path);
      let c = Runtime.collection rt in
      Printf.printf "saved %s: %d records from %d bundle(s)\n" path (Collection.size c)
        (List.length (Collection.bundles c))

(* Grow a saved collection: load it, import, and write it back in one step.
   The file is replaced only after everything was accepted. *)
let cmd_add snapshot bundles =
  if bundles = [] then (
    prerr_endline "add: no bundle given";
    exit 2);
  let rt = Runtime.create () in
  ok (Runtime.load rt snapshot);
  let before = Collection.size (Runtime.collection rt) in
  List.iter
    (fun path ->
      let batch, summary, warnings = ok (Runtime.import_string rt (ok (Repl.read_file path))) in
      print_string (Repl.import_report batch summary warnings))
    bundles;
  ok (Runtime.save rt snapshot);
  let c = Runtime.collection rt in
  Printf.printf "saved %s: %d records from %d bundle(s), %d more than before\n" snapshot
    (Collection.size c)
    (List.length (Collection.bundles c))
    (Collection.size c - before)

let cmd_run (o : options) queries_path file =
  let queries = ok (Results.parse_queries (ok (Repl.read_file queries_path))) in
  let rt = open_any file in
  let text =
    Results.to_string (Results.run ?timing:o.timing ~source:o.source ~view:o.view rt queries)
  in
  match o.out with
  | None -> print_string text
  | Some path ->
      Out_channel.with_open_bin path (fun oc -> Out_channel.output_string oc text);
      Printf.printf "wrote %s: %d queries over %d records\n" path (List.length queries)
        (Collection.size (Runtime.collection rt))

let cmd_export (o : options) file =
  let rt = open_any file in
  let text = Results.export ~source:o.source ~view:o.view rt in
  match o.out with
  | None -> print_string text
  | Some path ->
      Out_channel.with_open_bin path (fun oc -> Out_channel.output_string oc text);
      Printf.printf "wrote %s: %d records, one per line\n" path
        (Collection.size (Runtime.collection rt))

let usage =
  "usage:\n\
  \  libri import BUNDLE.json... [-o SNAPSHOT]    validate bundles, optionally save\n\
  \  libri add SNAPSHOT BUNDLE.json...            import into a saved collection and save it again\n\
  \  libri query FILE keyword WORDS               statements containing the word, in any form\n\
  \  libri query FILE predicate LEMMA             statements whose predicate is this\n\
  \  libri run QUERIES.json FILE [-o OUT.json]    run a query set; results as JSON for scoring\n\
  \  libri export FILE [-o OUT.jsonl]             every record's statement, one JSON object per line\n\
  \  libri show FILE RECORD_ID                    one record in full\n\
  \  libri list FILE                              record ids and extraction status\n\
  \  libri stats FILE                             counts\n\
  \  libri audit FILE                             cross-check proposed structures against their qualifiers\n\
  \  libri repl [FILE]                            load once, then read commands\n\
  \  libri digest BUNDLE.json                     stable digest, as the extractor's replay check\n\
   FILE is an extractor bundle or a snapshot.\n\
   query, run and export also take: --scope-removed | --frames-only   (same records, less of each shown)\n\
   query, run, export and show also take: --extractor-scope   (show only what the extractor emitted;\n\
  \                  the default adds the core's composed scope and readings)\n\
   query also takes: --with KIND   (only matches on a frame restricted that way: negation, modal,\n\
  \                  default, condition, any kind the extractor names, or unresolved)\n\
   run also takes: --timing N (default 20 runs per query) | --no-timing"

let () =
  let run rt line = match Repl.execute rt line with Some s -> print_string s | None -> () in
  let o, args =
    options
      { view = Chain.Full; source = Chain.Core; out = None; timing = Some 20; restricted_by = None }
      (List.tl (Array.to_list Sys.argv))
  in
  match args with
  | "import" :: bundles -> cmd_import o bundles
  | "add" :: snapshot :: bundles -> cmd_add snapshot bundles
  | "query" :: path :: (("keyword" | "predicate") as kind) :: (_ :: _ as words) ->
      let q = String.concat " " words in
      let request = if kind = "predicate" then Query.Predicate q else Query.Keyword q in
      print_string
        (Inspect.response ~view:o.view ~source:o.source (Runtime.query ~derived:(o.source = Chain.Core) ?restricted_by:o.restricted_by (open_any path) request))
  | [ "run"; queries; file ] -> cmd_run o queries file
  | [ "export"; file ] -> cmd_export o file
  | [ "show"; path; id ] -> (
      match Collection.find (Runtime.collection (open_any path)) (Id.Record.of_string id) with
      | Some r -> print_string (Inspect.record ~source:o.source r)
      | None ->
          Printf.eprintf "no record %s in %s\n" id path;
          exit 1)
  | [ "list"; path ] -> run (open_any path) "list"
  | [ "stats"; path ] -> run (open_any path) "stats"
  | [ "audit"; path ] -> run (open_any path) "audit"
  | [ "repl" ] -> Repl.run ~prompt:(In_channel.isatty stdin) (Runtime.create ()) stdin stdout
  | [ "repl"; path ] -> Repl.run ~prompt:(In_channel.isatty stdin) (open_any path) stdin stdout
  | [ "digest"; path ] -> (
      match Json.parse (ok (Repl.read_file path)) with
      | Ok j -> print_endline (Import_b.stable_digest j)
      | Error m -> fail [ Diagnostic.error ~code:"json.invalid" ~path m ])
  | _ ->
      prerr_endline usage;
      exit 2
