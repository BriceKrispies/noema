import Codegen.Target
/-!
# Trusted runtime declarations (WG-6581)

Emitted code calls effectful third-party crates without Noema modelling their internals.  A **trusted runtime**
is a Rust crate, hand-written and hash-pinned, that executes the effects of a program.  It is declared as plain
data, like a target spec (`Codegen.Target`): it can be committed to the store, hashed and printed in the
trusted-base report, and nothing in it names an application.

* `TrustedRuntime`: the crate (name, version, SHA-256 of its source listing and of its `Cargo.lock`), the
  third-party crates it builds on with their registry checksums (`CratePin`), the targets it builds for, and the
  **host operations** it implements (`HostOp`): a name, typed parameters (code-model types) and the authority
  that must be granted before the runtime executes it.
* Pure code never calls a runtime.  An effect is a value of the closed sum `Command` that `commandDecl` derives
  from the declared operations (one constructor per operation, one field per parameter); the program's `step`
  returns commands, and the runtime executes each one **only if its authority is granted** (default deny).
  `authorize` is that decision as a function; the Rust crate implements the same rule, and the tests check the
  two agree on the declared operations.
* `wellFormed` names every problem of a declaration; `canonical` and `toJson` are its encodings (the hash of
  `canonical` is the declaration's identity); `trustedBase` lists it in the report, and `withRuntimes` adds the
  report lines to a target's `trusted` list so they enter the build key (`TargetSpec.identity`).
-/
namespace Codegen

/-- A registry crate the runtime builds on: name, exact version and the SHA-256 the registry publishes (the
`checksum` of `Cargo.lock`). -/
structure CratePin where
  name : String
  version : String
  sha256 : String

/-- One typed host operation: a dotted name, its parameters (name, code-model type) and the authority that must
be granted for the runtime to execute it. -/
structure HostOp where
  name : String
  params : List (String × Ty)
  authority : String

structure TrustedRuntime where
  /-- identity in the trusted-base report, e.g. `runtime.host-egui` -/
  id : String
  crate : String
  version : String
  /-- SHA-256 of the crate's source listing (`path:sha256` lines, sorted) -/
  sourceSha256 : String
  /-- SHA-256 of the `Cargo.lock` the crate builds with (it pins every transitive crate) -/
  lockSha256 : String
  /-- direct third-party dependencies with their registry checksums -/
  pins : List CratePin
  /-- `native`, `wasm32-unknown-unknown` -/
  targets : List String
  ops : List HostOp

namespace TrustedRuntime

def knownTargets : List String := ["native", "wasm32-unknown-unknown"]

def isHex64 (h : String) : Bool :=
  h.length == 64 && h.all fun c => (c.isDigit || ('a' ≤ c && c ≤ 'f'))

def nameOk (n : String) : Bool :=
  !n.isEmpty && n.all fun c => (c.isLower || c.isDigit || c == '_' || c == '.')

/-- Parameter types a command can carry: values only (no pointers, function values, void). -/
def valueTy : Ty → Bool
  | .sint _ | .uint _ | .float _ => true
  | .array t => valueTy t
  | .agg _ | .sum _ => true
  | _ => false

def dups : List String → List String
  | [] => []
  | x :: xs => if xs.contains x then x :: dups xs else dups xs

def opProblems (o : HostOp) : List String :=
  (if nameOk o.name then [] else [String.append "op.name:" o.name]) ++
  (if o.authority.isEmpty || !nameOk o.authority then [String.append "op.authority:" o.name] else []) ++
  (dups (o.params.map (·.1))).map (fun p => String.append "op.param.duplicate:" (String.append o.name (String.append "." p))) ++
  (o.params.filter (fun p => !valueTy p.2)).map
    (fun p => String.append "op.param.type:" (String.append o.name (String.append "." p.1)))

/-- Every problem of a declaration, by name; empty when it is well-formed. -/
def wellFormed (r : TrustedRuntime) : List String :=
  (if r.id.isEmpty then ["id.empty"] else []) ++
  (if r.crate.isEmpty then ["crate.empty"] else []) ++
  (if r.version.isEmpty || !(r.version.all fun c => c.isDigit || c == '.') then ["version.format"] else []) ++
  (if isHex64 r.sourceSha256 then [] else ["source.hash"]) ++
  (if isHex64 r.lockSha256 then [] else ["lock.hash"]) ++
  (r.pins.filterMap fun p =>
    if p.name.isEmpty || p.version.isEmpty || !isHex64 p.sha256 then some (String.append "pin:" p.name) else none) ++
  (dups (r.pins.map (·.name))).map (String.append "pin.duplicate:") ++
  (if r.targets.isEmpty then ["targets.empty"] else []) ++
  (r.targets.filter (fun t => !knownTargets.contains t)).map (String.append "target.unknown:") ++
  (if r.ops.isEmpty then ["ops.empty"] else []) ++
  (dups (r.ops.map (·.name))).map (String.append "op.duplicate:") ++
  (r.ops.map opProblems).flatten

/-! ### Encodings -/

def tyText : Ty → String
  | .sint b => String.append "s" (toString b)
  | .uint b => String.append "u" (toString b)
  | .float b => String.append "f" (toString b)
  | .ptr => "ptr"
  | .void => "void"
  | .agg n => String.append "agg " n
  | .fn _ _ => "fn"
  | .sum n => String.append "sum " n
  | .array t => String.append "[" (String.append (tyText t) "]")
  | .str => "str"
  | .big => "int"
  | .clo _ _ => "closure"

def joinWith (sep : String) : List String → String
  | [] => ""
  | [x] => x
  | x :: xs => String.append x (String.append sep (joinWith sep xs))

def opText (o : HostOp) : String :=
  String.join ["op ", o.name, "(", joinWith "," (o.params.map fun p => String.join [p.1, ":", tyText p.2]),
    ") authority ", o.authority]

/-- The canonical text: one field per line, fixed order, operations and pins in declaration order. -/
def canonical (r : TrustedRuntime) : String :=
  joinWith "\n"
    ([ "trusted-runtime v1", String.append "id " r.id, String.append "crate " r.crate,
       String.append "version " r.version, String.append "source sha256:" r.sourceSha256,
       String.append "lock sha256:" r.lockSha256 ] ++
     r.pins.map (fun p => String.join ["pin ", p.name, " ", p.version, " sha256:", p.sha256]) ++
     r.targets.map (String.append "target ") ++ r.ops.map opText) ++ "\n"

def jsonStr (s : String) : String :=
  String.join ["\"", s.foldl (fun acc c =>
    if c == '"' then String.append acc "\\\"" else if c == '\\' then String.append acc "\\\\"
    else if c == '\n' then String.append acc "\n" else acc.push c) "", "\""]

def jsonList (xs : List String) : String := String.join ["[", joinWith "," xs, "]"]

def opJson (o : HostOp) : String :=
  String.join ["{\"name\":", jsonStr o.name, ",\"params\":",
    jsonList (o.params.map fun p => String.join ["{\"name\":", jsonStr p.1, ",\"type\":", jsonStr (tyText p.2), "}"]),
    ",\"authority\":", jsonStr o.authority, "}"]

def pinJson (p : CratePin) : String :=
  String.join ["{\"name\":", jsonStr p.name, ",\"version\":", jsonStr p.version, ",\"sha256\":", jsonStr p.sha256, "}"]

def toJson (r : TrustedRuntime) : String :=
  String.join ["{\"kind\":\"trusted-runtime\",\"v\":1,\"id\":", jsonStr r.id, ",\"crate\":", jsonStr r.crate,
    ",\"version\":", jsonStr r.version, ",\"source_sha256\":", jsonStr r.sourceSha256,
    ",\"lock_sha256\":", jsonStr r.lockSha256, ",\"pins\":", jsonList (r.pins.map pinJson),
    ",\"targets\":", jsonList (r.targets.map jsonStr), ",\"ops\":", jsonList (r.ops.map opJson), "}"]

/-! ### Trusted base and authority -/

/-- The lines this runtime adds to the trusted-base report. -/
def trustedBase (r : TrustedRuntime) : List String :=
  [ String.join ["trusted runtime ", r.id, ": crate ", r.crate, " ", r.version, " (source sha256:", r.sourceSha256,
      ", lock sha256:", r.lockSha256, ")"] ] ++
  r.pins.map (fun p => String.join ["  builds on ", p.name, " ", p.version, " sha256:", p.sha256]) ++
  r.ops.map (fun o => String.append "  " (opText o))

/-- The constructor name of an operation in the derived `Command` sum: `window.set_title` is `WindowSetTitle`. -/
def ctorName (op : String) : String :=
  (op.foldl (fun (acc : String × Bool) c =>
    if c == '.' || c == '_' then (acc.1, true)
    else if acc.2 || acc.1.isEmpty then (acc.1.push c.toUpper, false) else (acc.1.push c, false)) ("", false)).1

/-- The closed command vocabulary of a runtime: one constructor per declared operation. -/
def commandDecl (r : TrustedRuntime) : Decl :=
  .sum "Command" (r.ops.map fun o => (ctorName o.name, o.params.map (·.2)))

/-- The default-deny decision: an operation runs only when its authority is in `granted`.  The refusal names the
runtime, the operation and the authority. -/
def authorize (r : TrustedRuntime) (granted : List String) (op : String) : Except String HostOp :=
  match r.ops.find? (·.name == op) with
  | none => .error (String.join ["refused:", r.id, ":unknown-op ", op])
  | some o =>
    if granted.contains o.authority then .ok o
    else .error (String.join ["refused:", r.id, ":", op, " authority ", o.authority, " not granted"])

end TrustedRuntime

/-- A target spec whose trusted base also lists the given runtimes (and so whose identity, and every build
key, changes when a runtime pin changes). -/
def Target.TargetSpec.withRuntimes (s : Target.TargetSpec) (rs : List TrustedRuntime) : Target.TargetSpec :=
  { s with trusted := s.trusted ++ (rs.map TrustedRuntime.trustedBase).flatten }

end Codegen
