type t = { mutable collection : Collection.t; mutable index : Index.t }

let create () = { collection = Collection.empty; index = Index.create () }
let collection t = t.collection

let ingest t batch =
  match Collection.add t.collection batch with
  | Error ds -> Error ds
  | Ok (next, summary) ->
      (* New records take the positions after the existing ones. Indexing
         cannot fail, so the two fields change together. *)
      for p = Collection.size t.collection to Collection.size next - 1 do
        Index.add t.index ~position:p (Collection.get next p)
      done;
      t.collection <- next;
      Ok summary

let import_string t text =
  match Import_b.import_string text with
  | Error ds -> Error ds
  | Ok (batch, warnings) -> (
      match ingest t batch with
      | Error ds -> Error ds
      | Ok summary -> Ok (batch, summary, warnings))

let query ?derived ?restricted_by t request =
  Query.run ?derived ?restricted_by t.collection t.index request
let forms t word = Index.expand t.index word
let save t path = Snapshot.save t.collection path

let load t path =
  match Snapshot.load path with
  | Error ds -> Error ds
  | Ok c ->
      let index = Index.create () in
      List.iteri (fun p r -> Index.add index ~position:p r) (Collection.records c);
      t.collection <- c;
      t.index <- index;
      Ok ()
