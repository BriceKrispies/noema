import Noema.Query.Facts
/-!
# The queries (WG-6596)

Every answer is a list of text lines computed from an `Index` (one snapshot's constructs and facts), in a fixed order, so
the committed expected outputs are the lines themselves.  Nothing here knows a language: a construct is a name, a fact is
a relation between names with a site.

* `callers`: the constructs that call the named ones, with the call site; a construct that provides an endpoint (an HTTP
  route, a C ABI symbol) is also reached by every construct that consumes that endpoint, whatever language it is in.
* `users`: every construct that reads, writes or defines a SQL table or column.
* `readers`: every construct that reads a settings key.
* `effects`: what a construct does, itself and through everything it calls (and every provider of an endpoint it
  consumes): the reads, writes and other effects, each with the construct it happens in, the site and the chain of calls.
* In each answer, **unresolved** lists the unknown facts that can reach what was asked: a relation the link steps could not
  resolve (dynamic dispatch, reflection, a statement with a runtime text, a construct with no layer-1 node), with its reason.
  An answer with nothing unresolved says so; no fact is ever omitted.
-/
namespace Noema.Query

/-- The dialect part of a construct name (before the first `:`). -/
def dialectOf (name : String) : String := (name.splitOn ":").headD name

/-- A key without its parameter list: `M:A.B.C(System.Int32)` is `M:A.B.C`. -/
def keyHead (k : String) : String := (k.splitOn "(").headD k

def isSep (c : Char) : Bool := c == ':' || c == '.' || c == '/' || c == '#' || c == '>' || c == ' '

/-- Whether `s` ends with `q` after a separator (or is `q`). -/
def endsAtBoundary (s q : String) : Bool :=
  s == q || (s.endsWith q && ((s.dropEnd q.length).toString.back?.map isSep).getD false)

/-- The constructs a user-given name picks: the full name, the key, or a key ending (after a separator) with the name. -/
def Index.matches (ix : Index) (q : String) : List Construct :=
  let exact := ix.constructs.toList.filter fun c => c.name == q || c.key == q
  if !exact.isEmpty then exact
  else ix.constructs.toList.filter fun c => endsAtBoundary (keyHead c.key) q

def sortStrings (xs : List String) : List String := (xs.toArray.qsort (· < ·)).toList

def dedup (xs : List String) : List String :=
  sortStrings xs |>.foldl (fun acc s => if acc.getLast? == some s then acc else acc ++ [s]) []

def whereIs (c : Construct) : String :=
  if c.file.isEmpty then s!"unlinked: {c.reason}" else s!"{c.file}:{c.sl}:{c.sc}-{c.el}:{c.ec}"

/-- Whether an unknown's hint can reach the entity `names` (patterns `a;b`, `prefix*`; empty means anything of `dialect`). -/
def hintReaches (hint srcDialect : String) (names : List String) (dialects : List String) : Bool :=
  if hint.isEmpty then dialects.contains srcDialect
  else
    (hint.splitOn ";").any fun p =>
      if p.endsWith "*" then names.any fun n => n.startsWith (p.dropEnd 1).toString
      else names.contains p

/-- One unknown as a line: its construct, its first site, what it could reach and why. -/
def unknownLine (f : Fact) : Option String :=
  match f with
  | .unknown rel src hint reason a =>
    some s!"  {src}  {a.pos}  {rel}{if hint.isEmpty then "" else " (could reach " ++ hint ++ ")"}: {reason}"
  | _ => none

/-- Unknown lines that differ only in the site are one line: the first site and the count of the others. -/
def groupUnknowns (lines : List String) : List String :=
  let key (l : String) : String :=
    -- the line without its site: `  src  site  rest` -> `src` ++ rest
    match l.splitOn "  " with
    | _ :: src :: _ :: rest => src ++ "  " ++ "  ".intercalate rest
    | _ => l
  let ls := dedup lines
  ls.foldl (fun (acc : List (String × Nat)) l =>
    match acc.getLast? with
    | some (p, n) => if key p == key l then acc.dropLast ++ [(p, n + 1)] else acc ++ [(l, 1)]
    | none => [(l, 1)]) []
    |>.map fun (l, n) => if n == 1 then l else l ++ s!"  [+{n - 1} more sites of the same kind]"

def unresolvedSection (lines : List String) : List String :=
  if lines.isEmpty then ["unresolved: none recorded"]
  else s!"unresolved ({lines.length} sites):" :: groupUnknowns lines

/-- Direct callers of one construct: `(caller, site, how, via)`. -/
def Index.directCallers (ix : Index) (target : String) : List (String × Site × String × String) :=
  let endpoints := ix.facts.toList.filterMap fun f => match f with
    | .edge "provides" s d _ _ => if s == target then some d else none
    | _ => none
  ix.facts.toList.filterMap fun f => match f with
    | .edge "calls" s d how a => if d == target then some (s, a, how, "") else none
    | .edge "consumes" s d how a => if endpoints.contains d then some (s, a, how, "via " ++ d) else none
    | _ => none

/-- What an unknown can reach that is about a target: names it can be reached by (its own name, key and endpoints). -/
def Index.reachNames (ix : Index) (name : String) : List String :=
  [name] ++ ((ix.get? name).map (·.key) |>.toList) ++ (ix.facts.toList.filterMap fun f => match f with
    | .edge "provides" s d _ _ => if s == name then some d else none
    | _ => none)

/-- A source a link step or rule names itself (an endpoint handler `route:...`, a file holding code no construct covers,
an anonymous function `lambda:<node>` that a rule treats as a function). -/
def isPseudoSource (n : String) : Bool := n.startsWith "route:" || n.startsWith "file:" || n.startsWith "lambda:"

def callers (ix : Index) (q : String) (depth : Nat) : List String := Id.run do
  let targets := ix.matches q
  if targets.isEmpty then
    return [s!"callers of {q}: no construct of this name in the store",
            "unresolved: the name itself (no layer-2 construct matches; a name the language resolves at run time is not a construct)"]
  let mut out : List String := []
  for t in targets do
    out := out ++ [s!"callers of {t.name}  (defined {whereIs t})"]
    let mut seen : List String := [t.name]
    let mut frontier : List String := [t.name]
    let mut rows : List String := []
    let mut unres : List String := []
    for lvl in [1:depth + 1] do
      let mut next : List String := []
      for c in frontier do
        for (s, a, how, via) in ix.directCallers c do
          rows := rows ++ [s!"  {lvl}. {s}  {a.pos}  [{how}]{if via.isEmpty then "" else "  " ++ via}  (calls {c})"]
          if !seen.contains s then
            seen := seen ++ [s]
            if (ix.get? s).isSome || isPseudoSource s then next := next ++ [s]
            else unres := unres ++ [s!"  {s}  {a.pos}  calls: the caller is not a layer-2 construct of the store"]
        let names := ix.reachNames c
        for f in ix.facts do
          if f.rel == "calls" || f.rel == "consumes" then
            match f with
            | .unknown _ s hint _ _ =>
              if hintReaches hint (dialectOf s) names [dialectOf c] then
                if let some l := unknownLine f then unres := unres ++ [l]
            | _ => pure ()
      frontier := next
    out := out ++ (if rows.isEmpty then ["  none found"] else dedup rows) ++ unresolvedSection unres
  return out

/-- The entity names a `users` question is about: a table (`t`) or a column (`t.c`). -/
def entityMatches (q : String) (dst : String) : Bool :=
  let q := if q.startsWith "sql." then (q.splitOn ":").getLast?.getD q else q
  if q.contains '.' then dst == "sql.column:" ++ q
  else dst == "sql.table:" ++ q || dst == "sqlite-sql:" ++ q || dst.startsWith ("sql.column:" ++ q ++ ".")

def accessRows (ix : Index) (rels : List String) (m : String → Bool) : List (String × String) :=
  ix.facts.toList.filterMap fun f => match f with
    | .edge rel s d how a => if rels.contains rel && m d then some (rel, s!"  {d}  {s}  {a.pos}  [{how}]") else none
    | _ => none

def entityUnknowns (ix : Index) (names : List String) (rels : List String) : List String :=
  ix.facts.toList.filterMap fun f => match f with
    | .unknown rel _ hint _ _ => if rels.contains rel && !hint.isEmpty && hintReaches hint "" names [] then unknownLine f else none
    | _ => none

def users (ix : Index) (q : String) : List String :=
  let names := [q, "sql.table:" ++ q, "sqlite-sql:" ++ q, "sql.column:" ++ q]
  let rows := accessRows ix ["reads", "writes", "defines"] (entityMatches q)
  let sect (rel : String) : List String :=
    let rs := (rows.filter (·.1 == rel)).map (·.2)
    s!"{rel} ({rs.length}):" :: (if rs.isEmpty then ["  none found"] else dedup rs)
  let unknownNames := names ++ (if q.contains '.' then ["sql.table:" ++ (q.splitOn ".").headD q] else [])
  [s!"users of {q}"] ++ sect "defines" ++ sect "reads" ++ sect "writes"
    ++ unresolvedSection (entityUnknowns ix unknownNames ["reads", "writes", "defines"])

def readers (ix : Index) (key : String) : List String :=
  let name := "setting:" ++ key
  let rs := accessRows ix ["reads"] (· == name)
  [s!"readers of settings key {key}", s!"reads ({rs.length}):"] ++ (if rs.isEmpty then ["  none found"] else dedup (rs.map (·.2)))
    ++ unresolvedSection (entityUnknowns ix [name] ["reads"])

/-- The effects of a construct: BFS over calls and endpoints, each construct found once, with the chain that reached it. -/
def effects (ix : Index) (q : String) : List String := Id.run do
  let targets := ix.matches q
  if targets.isEmpty then
    return [s!"effects of {q}: no construct of this name in the store",
            "unresolved: the name itself (no layer-2 construct matches)"]
  let mut out : List String := []
  for t in targets do
    out := out ++ [s!"effects of {t.name}  (defined {whereIs t})"]
    let mut order : List (String × List String) := [(t.name, [])]
    let mut i := 0
    for _ in [0:ix.constructs.size + 1] do
      if let some (cur, chain) := order[i]? then
        i := i + 1
        let endpoints := ix.facts.toList.filterMap fun f => match f with
          | .edge "consumes" s d _ _ => if s == cur then some d else none
          | _ => none
        for f in ix.facts do
          match f with
          | .edge "calls" s d _ _ =>
            if s == cur && (ix.get? d).isSome && !(order.any (·.1 == d)) then order := order ++ [(d, chain ++ [cur])]
          | .edge "provides" s d _ _ =>
            if endpoints.contains d && !(order.any (·.1 == s)) then order := order ++ [(s, chain ++ [cur ++ " ~" ++ d])]
          | _ => pure ()
    let mut rows : List String := []
    let mut unres : List String := []
    for (c, chain) in order do
      let via := if chain.isEmpty then "" else "  via " ++ " -> ".intercalate (chain ++ [c])
      for f in ix.facts do
        match f with
        | .edge rel s d how a =>
          if s == c && (rel == "effect" || rel == "reads" || rel == "writes" || rel == "consumes") then
            rows := rows ++ [s!"  {rel} {d}  in {c}  {a.pos}  [{how}]{via}"]
        | .unknown rel s _ _ _ =>
          if s == c && rel != "defines" then
            if let some l := unknownLine f then unres := unres ++ [l ++ via]
    out := out ++ (if rows.isEmpty then ["  none found"] else dedup rows) ++ unresolvedSection unres
  return out

/-- Every unknown of the store, grouped by relation. -/
def unknowns (ix : Index) : List String :=
  let ls := ix.facts.toList.filterMap unknownLine
  s!"unknowns ({ls.length}):" :: dedup ls

/-- Counts of what the store holds for queries. -/
def stats (ix : Index) : List String :=
  let rels := dedup (ix.facts.toList.map fun f => (match f with | .edge r .. => "edge " ++ r | .unknown r .. => "unknown " ++ r))
  let count (r : String) : Nat := ix.facts.toList.filter (fun f => (match f with | .edge x .. => "edge " ++ x | .unknown x .. => "unknown " ++ x) == r) |>.length
  let dialects := dedup (ix.constructs.toList.map (·.dialect))
  [s!"constructs: {ix.constructs.size}"] ++ dialects.map (fun d => s!"  {d}: {(ix.constructs.toList.filter (·.dialect == d)).length}")
    ++ [s!"facts: {ix.facts.size}"] ++ rels.map (fun r => s!"  {r}: {count r}") ++ [s!"files in layer 1: {ix.files.size}"]

/-- The relations of the store that name a construct that is not there: `calls` ends, `provides`, and the source of any
relation that is a construct name of a dialect with constructs. -/
def check (ix : Index) : List String :=
  let dialects := dedup (ix.constructs.toList.map (·.dialect))
  let isNamed (n : String) : Bool := dialects.contains (dialectOf n)
  ix.facts.toList.filterMap fun f => match f with
    | .edge rel s d _ a =>
      if isNamed s && (ix.get? s).isNone then some s!"{a.pos}: {rel}: source {s} is not a construct of the store"
      else if rel == "calls" && (ix.get? d).isNone then some s!"{a.pos}: calls: target {d} is not a construct of the store"
      else none
    | .unknown rel s _ _ a =>
      if isNamed s && (ix.get? s).isNone then some s!"{a.pos}: unknown {rel}: source {s} is not a construct of the store" else none

end Noema.Query
