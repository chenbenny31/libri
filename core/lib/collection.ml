module Ids = Map.Make (Id.Record)
module Ints = Map.Make (Int)

type t = {
  bundles : Model.bundle list;  (* in order of first import *)
  by_id : int Ids.t;
  by_position : Record.t Ints.t;
  size : int;
}

type batch = { bundle : Model.bundle; incoming : Record.t list }
type summary = { added : int; already_present : int; bundle_already_present : bool }

let empty = { bundles = []; by_id = Ids.empty; by_position = Ints.empty; size = 0 }
let size t = t.size
let bundles t = t.bundles
let records t = List.map snd (Ints.bindings t.by_position)
let get t i = Ints.find i t.by_position
let position t id = Ids.find_opt id t.by_id
let find t id = Option.map (get t) (position t id)

let has_bundle t digest =
  List.exists (fun (b : Model.bundle) -> String.equal b.stable_digest digest) t.bundles

let append t (r : Record.t) =
  {
    t with
    by_id = Ids.add r.id t.size t.by_id;
    by_position = Ints.add t.size r t.by_position;
    size = t.size + 1;
  }

let add t (b : batch) =
  let conflicts, next, present =
    List.fold_left
      (fun (conflicts, next, present) (r : Record.t) ->
        match find t r.id with
        | None -> (conflicts, append next r, present)
        | Some old when String.equal old.digest r.digest ->
            (conflicts, next, present + 1)
        | Some old ->
            ( Diagnostic.error
                ~record:(r.id :> string)
                ~code:"collection.record_conflict" ~path:"records"
                (Printf.sprintf
                   "already imported with different content (existing digest %s, incoming %s)"
                   old.digest r.digest)
              :: conflicts,
              next,
              present ))
      ([], t, 0) b.incoming
  in
  if conflicts <> [] then Error (List.rev conflicts)
  else
    let bundle_already_present = has_bundle t b.bundle.stable_digest in
    Ok
      ( {
          next with
          bundles = (if bundle_already_present then t.bundles else t.bundles @ [ b.bundle ]);
        },
        { added = next.size - t.size; already_present = present; bundle_already_present } )

let of_parts bundles records =
  let t = { empty with bundles } in
  let t, errors =
    List.fold_left
      (fun (t, errors) (r : Record.t) ->
        let id = (r.id :> string) in
        let errors =
          if has_bundle t r.bundle_digest then errors
          else
            Diagnostic.error ~record:id ~code:"collection.unknown_bundle" ~path:"records"
              "names a bundle that is not listed"
            :: errors
        in
        if Ids.mem r.id t.by_id then
          ( t,
            Diagnostic.error ~record:id ~code:"collection.duplicate_record_id"
              ~path:"records" "record id appears more than once"
            :: errors )
        else (append t r, errors))
      (t, []) records
  in
  if errors = [] then Ok t else Error (List.rev errors)

let equal a b = compare a.bundles b.bundles = 0 && compare (records a) (records b) = 0
