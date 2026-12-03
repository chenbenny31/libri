module type S = sig
  type t = private string

  val of_string : string -> t
  val to_string : t -> string
  val equal : t -> t -> bool
  val compare : t -> t -> int
end

module Make () : S = struct
  type t = string

  let of_string s = s
  let to_string s = s
  let equal = String.equal
  let compare = String.compare
end

module Record = Make ()
module Frame = Make ()
module Qualifier = Make ()
