(** Query results for the benchmark, in plain JSON that does not use the
    core's internal representation. An evaluator needs only this file and
    its own annotations.

    One run takes a fixed set of queries and writes, for each, the complete
    statements returned: predicate and participants, every restriction with
    its words and whether the extractor decided its meaning, the extractor's
    scope structure if it proposed one, the source evidence, what the match
    rests on (structured extraction, attached words, or source text only),
    and how long the lookup took.

    The same run can be written with scope removed. The records returned
    and their order are identical in every view, because matching never
    looks at the view; only what is shown of each statement changes. *)

val format_name : string
val export_format_name : string
val version : int
(** Version 2 adds to each record [runtime_status], [failure], and, in the
    full view, [extractor_fields] on the statement and on each frame,
    participant and restriction: what the extractor wrote there and the
    core stores without interpreting, verbatim. *)

type query = { id : string; request : Query.request; restricted_by : string option }

val parse_queries : string -> (query list, Diagnostic.t list) result
(** Reads a query set:
    [{"queries": [{"id": "q1", "keyword": "store"}, {"id": "q2", "predicate": "add"}]}].
    A query may also have ["with": KIND], the filter of {!Query.run}. *)

val statement : ?source:Chain.source -> Chain.view -> Record.t -> Json.t
(** One record's statement as shown in the given view. With [Chain.Core]
    (the default) it also carries the core's composed scope under
    ["composed"] and, on each restriction the extractor left undecided, the
    core's reading under ["core_reading"]. The extractor's own verdicts and
    structure are always present and never altered, so the two can be
    scored separately. *)

val run :
  ?timing:int -> ?source:Chain.source -> view:Chain.view -> Runtime.t -> query list -> Json.t
(** [timing] is how many times each query is repeated to measure latency;
    without it no times are recorded and the output is a function of the
    collection and the queries only. *)

val export : ?source:Chain.source -> view:Chain.view -> Runtime.t -> string
(** Every record of the collection, in order of import, one JSON object per
    line: what a query result says about a record, without the query. A
    record the extractor failed on has its line like any other, with
    [failure] set and an empty statement, so a scorer's denominator is the
    collection. *)

val to_string : Json.t -> string
(** Indented, for people and for diffs. *)
