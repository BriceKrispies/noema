import PythonPlugin.Blob
/-!
# The standard-library census of a Python codebase (WG-6551)

`docs/VISION.md` ("How an ingestor is built"): translation starts only when the census is complete, and nothing is
skipped silently.  This is the census of the calls and attribute uses of the standard library (and the builtins) in the
layer-2 trees of a set of Python files.  Every item gets a **status**: either a model (`modelled`, naming the kernel
definition) or a named refusal (`refused:<reason>`).  An item no rule classifies is `UNCLASSIFIED`, and the census command
fails: the table is the specification of what the translation may do with the item.

Items, by what the call's function expression is:
* a name bound by `import m` / `import m as x` / `from m import n [as x]` (anywhere in the file): the dotted path
  (`json.loads`, `datetime.datetime.strptime`);
* a name of a module of the codebase itself (`import support`, `from support import check`): not the standard library, listed
  as `corpus` with the file it is in, so the census shows the codebase's own inter-file calls;
* a builtin (`len`, `sorted`; the names are the pinned interpreter's `dir(builtins)`, `Provides`);
* a function or class defined in the same file: `corpus`;
* any other name (a parameter or a local, called dynamically): `local:<name>`;
* an attribute of anything else (`x.get(..)`, `"s".join(..)`): `method:.<attr>`, whose receiver the translation does not
  infer, so its status is always the named refusal `refused:receiver-type-unknown`.

What the pinned interpreter provides (`plugins/python/agree/provides.py`) is part of the census: each imported module has a
kind (`built-in`, `python`, `extension`, `unavailable`) and the C modules it needs.
-/
namespace PythonPlugin

/-- One use found in a file. -/
structure Use where
  file : String
  /-- `call` or `ref` (an attribute of an imported module used without being called). -/
  kind : String
  /-- The item: `json.loads`, `builtins.len`, `method:.get`, `local:fire`, `corpus:support.check`. -/
  item : String
  line : Nat

/-- The facts of the pinned interpreter: builtin names and, per imported module, its kind and what it needs. -/
structure Provides where
  builtins : List String := []
  modules : List (String × String × String) := []

def Provides.parse (text : String) : Provides :=
  text.splitOn "\n" |>.foldl (fun acc line =>
    match line.splitOn "\t" with
    | ["builtins", n] => { acc with builtins := acc.builtins ++ [n] }
    | ["module", n, k, needs] => { acc with modules := acc.modules ++ [(n, k, needs)] }
    | _ => acc) {}

/-- A node's class, fields and attributes, when the value is one. -/
def nodeParts : PVal → Option (String × List (ByteArray × PVal) × List (ByteArray × PVal))
  | .node cls fs as => (String.fromUTF8? cls).map fun c => (c, fs, as)
  | _ => none

def fieldV (fs : List (ByteArray × PVal)) (name : String) : PVal :=
  match fs.find? (fun p => p.1.data == name.toUTF8.data) with
  | some (_, v) => v
  | none => .none

def strV : PVal → String
  | .str t => (String.fromUTF8? t).getD "?"
  | _ => ""

def listV : PVal → List PVal
  | .list xs => xs
  | _ => []

def natV : PVal → Nat
  | .int false mag => mag.foldl (fun acc b => acc * 256 + b.toNat) 0
  | _ => 0

/-- The dotted chain of an expression made of names and attributes: root and attributes, or `none`. -/
def chainOf : Nat → PVal → Option (String × List String)
  | 0, _ => none
  | f + 1, v =>
    match nodeParts v with
    | some ("Name", fs, _) => some (strV (fieldV fs "id"), [])
    | some ("Attribute", fs, _) =>
      match chainOf f (fieldV fs "value") with
      | some (r, as) => some (r, as ++ [strV (fieldV fs "attr")])
      | none => none
    | _ => none

/-- The names a file binds: `(local name, qualified path)` for imports, and the names it defines. -/
structure Binds where
  imports : List (String × String) := []
  /-- The modules imported, by their full dotted names (`import a.b.c` is `a.b.c`, `from m import n` is `m`). -/
  modules : List String := []
  defined : List String := []

/-- Collect the bindings of a file: every `Import`, `ImportFrom`, `FunctionDef` and `ClassDef`, at any depth. -/
def binds : Nat → PVal → Binds → Binds
  | 0, _, b => b
  | f + 1, v, b =>
    let sub (xs : List PVal) (b : Binds) : Binds := xs.foldl (fun acc x => binds f x acc) b
    match v with
    | .list xs | .tuple xs => sub xs b
    | .node cls fs _ =>
      match String.fromUTF8? cls with
      | some "Import" =>
        (listV (fieldV fs "names")).foldl (fun acc a =>
          match nodeParts a with
          | some (_, afs, _) =>
            let n := strV (fieldV afs "name")
            match fieldV afs "asname" with
            | .none => { acc with imports := acc.imports ++ [((n.splitOn ".").headD n, (n.splitOn ".").headD n)],
                                  modules := acc.modules ++ [n] }
            | as => { acc with imports := acc.imports ++ [(strV as, n)], modules := acc.modules ++ [n] }
          | none => acc) b
      | some "ImportFrom" =>
        let m := strV (fieldV fs "module")
        let rel := natV (fieldV fs "level")
        (listV (fieldV fs "names")).foldl (fun acc a =>
          match nodeParts a with
          | some (_, afs, _) =>
            let n := strV (fieldV afs "name")
            let local_ := match fieldV afs "asname" with | .none => n | as => strV as
            { acc with imports := acc.imports ++ [(local_, (if rel > 0 then "." else "") ++ m ++ "." ++ n)],
                       modules := if rel > 0 then acc.modules else acc.modules ++ [m] }
          | none => acc) b
      | some c =>
        let b := if c == "FunctionDef" || c == "AsyncFunctionDef" || c == "ClassDef"
          then { b with defined := b.defined ++ [strV (fieldV fs "name")] } else b
        sub (fs.map (·.2)) b
      | none => b
    | _ => b

/-- The uses of a file: every call and every attribute of an imported module. -/
def uses (file : String) (stems : List String) (builtinNames : List String) (bs : Binds) : Nat → PVal → List Use
  | 0, _ => []
  | f + 1, v =>
    let sub (xs : List PVal) : List Use := xs.flatMap (uses file stems builtinNames bs f)
    let resolveRoot (r : String) (attrs : List String) : String :=
      match bs.imports.find? (·.1 == r) with
      | some (_, q) =>
        let top := (q.splitOn ".").headD q
        if stems.contains top then "corpus:" ++ ".".intercalate (q :: attrs)
        else ".".intercalate (q :: attrs)
      | none =>
        if bs.defined.contains r then "corpus:" ++ ".".intercalate (r :: attrs)
        else if builtinNames.contains r then ".".intercalate ("builtins" :: r :: attrs)
        else if attrs.isEmpty then "local:" ++ r
        else "local:" ++ ".".intercalate (r :: attrs)
    let isImported (r : String) : Bool := (bs.imports.find? (·.1 == r)).isSome
    let fromStd (r : String) : Bool :=
      match bs.imports.find? (·.1 == r) with
      | some (_, q) => !stems.contains ((q.splitOn ".").headD q)
      | none => false
    match v with
    | .list xs | .tuple xs => sub xs
    | .node cls fs attrs =>
      let line := natV (fieldV attrs "lineno")
      let own : List Use :=
        match String.fromUTF8? cls with
        | some "Call" =>
          let fn := fieldV fs "func"
          (match chainOf f fn with
          | some (r, as) =>
            if as.isEmpty || isImported r || bs.defined.contains r || builtinNames.contains r then
              [⟨file, "call", resolveRoot r as, line⟩]
            else [⟨file, "call", "method:." ++ (as.getLast?.getD ""), line⟩]
          | none =>
            (match nodeParts fn with
            | some ("Attribute", afs, _) => [⟨file, "call", "method:." ++ strV (fieldV afs "attr"), line⟩]
            | _ => [⟨file, "call", "dynamic-callee", line⟩]))
        | some "Attribute" =>
          -- an attribute of an imported module that is not the function of a call (the call's own function is
          -- counted above); its inner attributes are not counted again (`kids` below)
          (match chainOf f v with
          | some (r, as) => (if (fromStd r) == true then ([⟨file, "ref", resolveRoot r as, line⟩] : List Use) else [] : List Use)
          | none => [])
        | _ => []
      -- the function expression of a call is counted once, as the call: skip an attribute chain there
      let kids : List PVal :=
        match String.fromUTF8? cls with
        | some "Call" =>
          let fn := fieldV fs "func"
          let fnKids := (match chainOf f fn with
            | some _ => []
            | none => [fn])
          fnKids ++ listV (fieldV fs "args") ++ (listV (fieldV fs "keywords"))
        | some "Attribute" => (match chainOf f v with | some _ => [] | none => fs.map (·.2))
        | _ => fs.map (·.2)
      own ++ sub kids
    | _ => []

/-- A census row: the item, how many uses, in which files. -/
structure Row where
  item : String
  kind : String
  count : Nat
  files : List String
  status : String

/-- The module an item belongs to: its first dotted part, without the `corpus:`, `builtins.` prefixes. -/
def moduleOfItem (item : String) : String :=
  match (item.splitOn ".") with
  | "builtins" :: _ => "builtins"
  | x :: _ => x
  | [] => item

/-- Why a module's items are not modelled: the effect class, or the pure library no model covers yet.  Every module of the
codebase must be here; an unlisted one is `UNCLASSIFIED`. -/
def moduleReasons : List (String × String) :=
  [("os", "refused:effect:host-query"), ("sys", "refused:effect:process-streams-argv"),
   ("pathlib", "refused:effect:filesystem"), ("subprocess", "refused:effect:process"),
   ("sqlite3", "refused:effect:database"), ("urllib", "refused:effect:network"), ("http", "refused:effect:network"),
   ("threading", "refused:effect:thread"), ("concurrent", "refused:effect:thread"),
   ("time", "refused:effect:clock"), ("datetime", "refused:unmodelled:calendar"),
   ("random", "refused:unmodelled:seeded-prng"), ("platform", "refused:effect:host-query"),
   ("ctypes", "refused:effect:foreign-call"), ("traceback", "refused:unmodelled:traceback"),
   ("argparse", "refused:effect:process-streams-argv"), ("configparser", "refused:unmodelled:ini-parser"),
   ("csv", "refused:unmodelled:csv"), ("io", "refused:unmodelled:text-io"), ("json", "refused:unmodelled:json"),
   ("re", "refused:unmodelled:regex"), ("hashlib", "refused:unmodelled:hash"), ("math", "refused:unmodelled:float-math"),
   ("collections", "refused:unmodelled:containers"), ("functools", "refused:unmodelled:higher-order")]

/-- Items whose reason differs from their module's: the longest dotted prefix wins. -/
def itemReasons : List (String × String) :=
  [("urllib.parse", "refused:unmodelled:url-parsing"), ("sys.stderr", "refused:effect:process-streams-argv")]

/-- The status of an item: a model, or a named refusal; builtins are refused as unmodelled (no model is claimed), and
the receiver of a method is not inferred. -/
def statusOf (item : String) : String :=
  if item.startsWith "corpus:" then "corpus"
  else if item.startsWith "method:" then "refused:receiver-type-unknown"
  else if item.startsWith "local:" then "refused:dynamic-callee"
  else if item == "dynamic-callee" then "refused:dynamic-callee"
  else if item.startsWith "builtins." then "refused:unmodelled:builtin"
  else match itemReasons.find? (fun (p, _) => item == p || item.startsWith (p ++ ".")) with
    | some (_, r) => r
    | none =>
      match moduleReasons.find? (·.1 == moduleOfItem item) with
      | some (_, r) => r
      | none => "UNCLASSIFIED"

/-- Group uses into rows, sorted by item. -/
def rows (us : List Use) : List Row :=
  let items := (us.map fun u => (u.kind, u.item)).eraseDups
  let sorted := (items.toArray.qsort fun a b => a.2 < b.2 || (a.2 == b.2 && a.1 < b.1)).toList
  sorted.map fun (k, i) =>
    let mine := us.filter fun u => u.kind == k && u.item == i
    { item := i, kind := k, count := mine.length, files := (mine.map (·.file)).eraseDups, status := statusOf i }

end PythonPlugin
