import Noema.Query.Link
import Noema.Query.Facts
/-!
# Rust facts for cross-language queries (WG-6596)

The pure part of `noema-rust-graph facts`: what the MIR graph does not hold and the layer-1 trees do.

* `effectOf`: the effect class of a call into a library the graph holds no body for, by the callee's crate and path
  (`std::fs`, `std::net`, `rusqlite`, ...).  A callee with no row is not an effect; it is not listed.
* `routes`: the HTTP routes a server registers, read from the layer-1 token stream of a file.  Two shapes of the web
  framework in use are recognised, both literal:
  * a table of `VERB "path" => handler` lines in a macro call (`route_table!`),
  * a `.route("path", verb(handler))` call whose handler is a path.
  A route whose handler is not a path (a closure) is returned with no handler, so the caller can name it unknown.
  The token patterns are the rule `axum-route-literal`; a route built any other way is not seen, and is not claimed.
-/
namespace RustGraph.Query
open Noema Noema.Query

/-- The effect class of a callee that has no body in the graph, by its path prefix. -/
def effectOf (callee : String) : Option String :=
  let table : List (String × String) :=
    [("std::fs::", "fs"), ("std::net::", "net"), ("tokio::net::", "net"), ("std::env::", "env"),
     ("std::process::", "process"), ("std::thread::", "thread"), ("std::time::SystemTime", "clock"),
     ("std::time::Instant", "clock"), ("std::io::stdio::", "stdio"), ("std::io::_print", "stdio"),
     ("std::io::_eprint", "stdio"), ("std::io::stdio", "stdio"),
     ("rusqlite::", "db"), ("axum::serve", "net"), ("tokio::spawn", "thread"), ("tokio::task::", "thread"),
     ("std::sync::Mutex", "lock"), ("std::sync::mutex::", "lock")]
  (table.find? fun (p, _) => callee.startsWith p).map (·.2)

/-- One registered route: the verb, the path as written, the handler as a path of names (empty for a closure), where. -/
structure Route where
  verb : String
  path : String
  handler : List String
  tok : Tok
  deriving Repr

def verbs : List String := ["GET", "POST", "PUT", "DELETE", "PATCH", "HEAD"]

/-- The names of a path starting at `i` (`a :: b :: c`), and the index after it. -/
def pathAt (ts : Array Tok) (i : Nat) : List String × Nat := Id.run do
  let mut names : List String := []
  let mut j := i
  let mut expectName := true
  for _ in [0:32] do
    match ts[j]? with
    | some t =>
      if expectName && t.kind == "identifier" then
        names := names ++ [t.text]
        expectName := false
        j := j + 1
      else if !expectName && t.text == "::" then
        expectName := true
        j := j + 1
      else break
    | none => break
  return (names, j)

/-- The routes of a token stream. -/
def routes (ts : Array Tok) : List Route := Id.run do
  let mut out : List Route := []
  for i in [0:ts.size] do
    match ts[i]?, ts[i + 1]?, ts[i + 2]?, ts[i + 3]?, ts[i + 4]? with
    -- VERB "path" => handler
    | some v, some q1, some c, some q2, some arrow =>
      if verbs.contains v.text && q1.text == "\"" && q2.text == "\"" && arrow.text == "=>" && c.kind == "string_content" then
        let (names, _) := pathAt ts (i + 5)
        out := out ++ [⟨v.text, c.text, names, c⟩]
    | _, _, _, _, _ => pure ()
    -- .route("path", verb(handler))
    match ts[i]?, ts[i + 1]?, ts[i + 2]?, ts[i + 3]?, ts[i + 4]?, ts[i + 5]?, ts[i + 6]? with
    | some d, some r, some lp, some q1, some c, some q2, some comma =>
      if d.text == "." && r.text == "route" && lp.text == "(" && q1.text == "\"" && q2.text == "\"" && comma.text == ","
          && c.kind == "string_content" then
        match ts[i + 7]?, ts[i + 8]? with
        | some verb, some lp2 =>
          if lp2.text == "(" && (verbs.contains verb.text.toUpper) then
            let (names, _) := pathAt ts (i + 9)
            out := out ++ [⟨verb.text.toUpper, c.text, names, c⟩]
        | _, _ => pure ()
    | _, _, _, _, _, _, _ => pure ()
  return out

end RustGraph.Query
