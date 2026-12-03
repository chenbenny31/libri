(* Rough scaling check, run by hand:

     dune exec bench/scale.exe -- [--lean] COPIES BUNDLE.json...

   --lean drops each record's parser output and baseline variants before
   importing, to show how much of the footprint they account for.

   Each bundle is imported COPIES times with its record ids renamed, through
   the same path as a real import. This multiplies the same sentences, so it
   measures the machinery, not behaviour on a larger corpus. Times are CPU
   seconds on one core. *)

open Libri_core

let read path = In_channel.with_open_bin path In_channel.input_all

let timed f =
  let t0 = Sys.time () in
  let x = f () in
  (x, Sys.time () -. t0)

let lean = ref false

let rename k (j : Json.t) : Json.t =
  let suffix (s : Json.t) : Json.t =
    match s with `String s -> `String (Printf.sprintf "%s#%d" s k) | j -> j
  in
  let in_record (r : Json.t) : Json.t =
    match r with
    | `Assoc kvs ->
        let kvs =
          if !lean then List.filter (fun (k, _) -> k <> "syntax" && k <> "variants") kvs
          else kvs
        in
        `Assoc
          (List.map
             (fun (key, v) ->
               match (key, v) with
               | "id", v -> (key, suffix v)
               | "input", `Assoc input ->
                   (key, `Assoc (List.map (fun (k', v') -> if k' = "id" then (k', suffix v') else (k', v')) input))
               | _ -> (key, v))
             kvs)
    | j -> j
  in
  match j with
  | `Assoc kvs ->
      `Assoc
        (List.map
           (fun (key, v) ->
             match (key, v) with
             | "records", `List rs -> (key, `List (List.map in_record rs))
             | _ -> (key, v))
           kvs)
  | j -> j

let heap_mb () =
  Gc.full_major ();
  float_of_int ((Gc.quick_stat ()).heap_words * (Sys.word_size / 8)) /. 1e6

let () =
  let args =
    match List.tl (Array.to_list Sys.argv) with
    | "--lean" :: rest ->
        lean := true;
        rest
    | rest -> rest
  in
  match args with
  | copies :: (_ :: _ as paths) ->
      let copies = int_of_string copies in
      let bundles = List.map (fun p -> Result.get_ok (Json.parse (read p))) paths in
      let rt = Runtime.create () in
      let ingest = ref 0.0 in
      for k = 1 to copies do
        List.iter
          (fun b ->
            let text = Json.to_canonical_string (rename k b) in
            let r, dt = timed (fun () -> Runtime.import_string rt text) in
            assert (Result.is_ok r);
            ingest := !ingest +. dt)
          bundles
      done;
      let n = Collection.size (Runtime.collection rt) in
      Printf.printf "records: %d\n" n;
      Printf.printf "ingest (parse, validate, index): %.2f s, %.2f ms per record\n" !ingest
        (1000.0 *. !ingest /. float_of_int n);
      Printf.printf "heap after ingest: %.0f MB\n" (heap_mb ());
      List.iter
        (fun (label, q) ->
          let reps = 20 in
          let resp, dt =
            timed (fun () ->
                let last = ref (Runtime.query rt q) in
                for _ = 2 to reps do
                  last := Runtime.query rt q
                done;
                !last)
          in
          Printf.printf "query %-28s %6d results, %.3f ms\n" label
            (List.length resp.results)
            (1000.0 *. dt /. float_of_int reps))
        [
          ("predicate add", Query.Predicate "add");
          ("keyword \"restart policy\"", Query.Keyword "restart policy");
          ("keyword \"kubernetes\" (absent)", Query.Keyword "kubernetes");
        ];
      let path = Filename.temp_file "libri" ".snapshot" in
      let r, dt = timed (fun () -> Runtime.save rt path) in
      assert (r = Ok ());
      Printf.printf "save (encode, read back, compare, write): %.2f s, %.1f MB\n" dt
        (float_of_int (In_channel.with_open_bin path In_channel.length |> Int64.to_int) /. 1e6);
      let rt2 = Runtime.create () in
      let r, dt = timed (fun () -> Runtime.load rt2 path) in
      assert (r = Ok ());
      Printf.printf "load (parse, validate, rebuild index): %.2f s\n" dt;
      Sys.remove path
  | _ ->
      prerr_endline "usage: scale [--lean] COPIES BUNDLE.json...";
      exit 2
