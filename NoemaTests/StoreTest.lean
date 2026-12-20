import NoemaShell.Telemetry
import Noema
import NoemaShell.Store
import Noema.KernelMirror.Type
import Noema.Api.Candidate
import NoemaShell.Shell
import NoemaShell.FactStore
/-!
# Store persistence test (WG-6223)

Builds a store with several commits, a branch and a proposal; persists it to a
temporary SQLite file; reloads and compares; exercises export/import,
backup/restore, GC, a simulated concurrent writer, a v1 to v2 migration and
nine corruption cases.  One line per case; exit code 1 on any failure.
-/
open Noema Noema.Persist NoemaShell.Store NoemaShell.Sqlite

structure Counter where
  pass : IO.Ref Nat
  fail : IO.Ref Nat

def Counter.report (c : Counter) (name : String) (ok : Bool) (detail : String := "") : IO Unit := do
  if ok then
    c.pass.modify (· + 1)
    IO.println s!"PASS {name}"
  else
    c.fail.modify (· + 1)
    IO.println s!"FAIL {name}: {detail}"

/-- The object table has no order in SQL: compare it sorted by content id. -/
def norm (r : Rows) : Rows :=
  { r with objects := r.objects.mergeSort fun a b => decide (a.contentId ≤ b.contentId) }

/-- Structural equality of stores: rows, snapshots, branches, clock. -/
def storeEq (a b : Store) : Bool :=
  norm (encodeStore a) == norm (encodeStore b) && a.revs.map (·.snapshot) == b.revs.map (·.snapshot) &&
    a.branches == b.branches && a.clock == b.clock && a.revs.length == b.revs.length

def snapOf (xs : List (ObjId × SemObject)) : Snapshot :=
  xs.foldl (fun s p => s.insert p.1 p.2) Snapshot.empty

def okOr {α : Type} (r : Except Rejection α) : IO α :=
  match r with
  | .ok a => pure a
  | .error e => throw (IO.userError s!"unexpected rejection: {repr e}")

def run {α : Type} (x : M α) : IO (Except StoreError α) := x.run

def expectOk {α : Type} (c : Counter) (name : String) (x : M α) : IO (Option α) := do
  match ← run x with
  | .ok a => c.report name true; pure (some a)
  | .error e => c.report name false e.describe; pure none

/-- Expect a failure satisfying `p`; prints the diagnostic. -/
def expectErr {α : Type} (c : Counter) (name : String) (p : StoreError → Bool) (x : M α) : IO Unit := do
  match ← run x with
  | .ok _ => c.report name false "unexpectedly succeeded"
  | .error e =>
    if p e then c.report s!"{name} -> {e.describe}" true
    else c.report name false s!"wrong diagnostic: {e.describe}"

def isPersist (p : PersistError → Bool) : StoreError → Bool
  | .persist e => p e
  | _ => false

def exec' (path : String) (stmts : List (String × Array (Option String))) : IO Unit := do
  let db ← openDb path
  exec db "PRAGMA foreign_keys = OFF"
  for (q, ps) in stmts do exec db q ps
  close db

/-- A fresh copy of the database at `src` (via `VACUUM INTO`) at `dst`. -/
def copyDb (src dst : String) : IO Unit := do
  let db ← openDb src
  exec db "VACUUM INTO ?" #[some dst]
  close db

/-- Two host files that embed the same region (WG-6712): the region is one object, named by its content, whose value
is the same from either host, so the second file's commit puts an unchanged object and is accepted. -/
def regionsShared (c : Counter) : IO Unit := do
  let child : Layer1.Tree :=
    { grammar := "javascript", pin := "p", abi := 14, kindCount := 1, base := 0, length := 3,
      items := #[{ kind := 0, form := .branch, count := 1, text := .empty },
                 { kind := 0, form := .token, count := 0, text := "x=1".toUTF8 }] }
  let host (g : String) : Layer1.Tree :=
    { grammar := g, pin := "p", abi := 14, kindCount := 1, base := 0, length := 3,
      items := #[{ kind := 0, form := .branch, count := 1, text := .empty }, { kind := 0, form := .region, count := 0, text := Layer1.regionBodyBytes "javascript" 0 3 [.plain 3] (Layer1.encode child) }] }
  match Layer1.regionObjects 4 (host "markdown"), Layer1.regionObjects 4 (host "html") with
  | .ok ra, .ok rb =>
    c.report "regions: an identical region in two hosts is one id with one value" (ra.length == 1 && ra == rb)
    let objs (rs : List (ObjId × DataVal)) : List (ObjId × SemObject) := rs.map fun (i, v) => (i, .value ⟨.adt Layer1.tFile [], v⟩)
    let (s1, _) := Store.initial.commitRev "main" [0] (snapOf (Layer1.typeObjects ++ objs ra)) "ingest" "file a" 10 []
    let V : Verifier := ⟨fun _ _ _ => (.unresolved, "")⟩
    let P : CommitPolicy := { roles := [{ name := "ingest", prefixes := ["syn."] }], requireProofs := false }
    let t : Txn :=
      { branch := "main", base := 1, ops := (objs rb).map fun (i, o) => .put i o,
        author := "ingest", role := "ingest", message := "file b", time := 20 }
    match Txn.commit V P s1 t with
    | .ok _ => c.report "regions: the second host's commit is accepted" true
    | .error e => c.report "regions: the second host's commit is accepted" false ((reprStr e).take 300).toString
  | a, b =>
    let err (r : Except String (List (ObjId × DataVal))) : String := match r with | .error e => e | .ok _ => "ok"
    c.report "regions: an identical region in two hosts is one id with one value" false s!"{err a}; {err b}"

/-- WG-7135. All operations below have ordinary write and change permission.
The seal is an additional condition, including on proposals and merges. -/
private def coherentInventories (c : Counter) : IO Unit := do
  let v := Api.verifier
  let p := Api.defaultPolicy
  let unit := "demo"
  let key := Coherent.sealId unit
  let data (n : Int) : SemObject := .value ⟨.int, .lit (.int n)⟩
  let value (n : Int) := ("demo.value", data n)
  let dep := ("demo.dependency", data 3)
  let members (n : Int) := [value n, dep]
  let manifest (n : Int) := Coherent.seal unit (members n)
  let put (x : ObjId × SemObject) := Op.put x.1 x.2
  let tx (base : RevId) (ops : List Op) : Txn :=
    { branch := "main", base, ops, author := "test", role := "agent",
      authorizedChanges := ops.map Op.target }
  let restore := tx 0 ((Coherent.typeObjects ++ members 1 ++ [manifest 1]).map put)
  let (s, rev) ← okOr (Txn.commit v p Store.initial restore)
  let some r := s.getRev rev | throw (IO.userError "missing restored inventory")
  c.report "inventory: ordinary restore, deterministic member order"
    (manifest 1 == Coherent.seal unit (members 1).reverse &&
      (Coherent.memberIds r.snapshot unit).toOption == some ["demo.dependency", "demo.value"])
  let stale (t : Txn) := match Txn.commit v p s t with
    | .error (.invalid (.danglingRef "coherent.inventory" _ :: _)) => true
    | _ => false
  let denied (result : Except Rejection (Store × RevId)) (id : ObjId) := match result with
    | .error (.unauthorizedWrite [bad]) => bad == id
    | _ => false
  c.report "inventory: stale member and missing dependency"
    (stale (tx rev [put (value 2)]) && stale (tx rev [.remove dep.1]))
  -- Even entries without executable declarations must be inspected when
  -- their key claims to be a coherent seal.
  let src : SemObject := .source ⟨"repo", "f", "100644", "blob", "sha", [0, 255]⟩
  c.report "inventory: arbitrary data under a seal key cannot bypass validation"
    ([src, data 4, .census ⟨"repo", "tree", []⟩].all fun o =>
      stale (tx rev [.put (Coherent.sealId "bogus") o]))
  let id := "demo.projection"
  let illTyped : SemObject := .defn ⟨0, .int, .lit (.bool true)⟩
  let decl : SemObject := .defn ⟨0, .int, .lit (.int 7)⟩
  let roundTrip (n : RevId) (a b : SemObject) := tx n [.put id a, .remove id, .put id b]
  let (s1, r1) ← okOr (Txn.commit v p s (roundTrip rev src decl))
  let (s2, r2) ← okOr (Txn.commit v p s1 (roundTrip r1 illTyped (data 7)))
  let some a := s1.getRev r1 | throw (IO.userError "missing declaration revision")
  let some b := s2.getRev r2 | throw (IO.userError "missing data revision")
  let bad := roundTrip r2 src illTyped
  c.report "validation: replacements, deletions and final writes refresh the projected revision"
    (a.validation.get.val.get? id == some decl && (b.validation.get.val.get? id).isNone &&
      b.snapshot.get? id == some (data 7) &&
      match Txn.commit v p s2 bad with
      | .error (.invalid [.typeErrors [("demo.projection", _)]]) => true
      | _ => false)
  let dangling : SemObject := .value ⟨.arrow (.adt "missing" []) [] (.adt "missing" []), .lit (.int 1)⟩
  c.report "validation: failing data dependencies retain source order and duplicate references"
    (match Txn.commit v p s2 (tx r2 [.put "b" dangling, .put "a" (.note "missing" "earlier")]) with
     | .error (.invalid [.danglingRef "a" "missing", .danglingRef "b" "missing", .danglingRef "b" "missing"]) => true
     | _ => false)
  c.report "inventory: duplicate members refused"
    (stale (tx rev [put (Coherent.seal unit [value 1, dep, dep])]))
  let erase := tx rev [.remove key, .remove dep.1, .remove "demo.value"]
  c.report "inventory: removal cannot evade validation by dropping the entire unit"
    (denied (Txn.commit v p s erase) key && storeEq s (Txn.commitOrKeep v p s erase))
  let replacement := tx rev [put (value 2), put (manifest 2)]
  c.report "inventory: generic resealing refused even with approvals and matching hashes"
    (denied (Txn.commitWith v p ["reviewer"] s replacement) key)
  c.report "inventory: producer cannot change another unit or remove its own seal"
    (denied (Txn.commitCoherent "other" v p s replacement) key &&
      denied (Txn.commitCoherent unit v p s erase) key)
  let shrink := tx rev [put (Coherent.seal unit [value 1])]
  c.report "inventory: producer cannot silently unseal a retained dependency"
    (denied (Txn.commitCoherent unit v p s shrink) dep.1)
  let _ ← okOr (Txn.commit v p s (tx rev [.put "unrelated" (data 4)]))
  let _ ← okOr (Txn.commitCoherent unit v p s (tx rev (shrink.ops ++ [.remove dep.1])))
  c.report "inventory: unrelated writes and producer removal of retired members" true
  let fork ← okOr (s.createBranch "producer" rev)
  let (updated, head) ← okOr (Txn.commitCoherent unit v p fork { replacement with branch := "producer" })
  let some changed := updated.getRev head | throw (IO.userError "missing producer revision")
  let merge := Merge.mergeTxnOf rev head r.snapshot r.snapshot changed.snapshot "main" "test" "agent" 3
  c.report "inventory: checked producer update accepted, generic merge cannot reseal"
    (changed.snapshot.get? "demo.value" == some (data 2) && denied (Txn.commit v p updated merge) key)

/-- Compare the independently fixed layout with an ordinary transaction
against genesis, then change a transitive dependency in a second revision. -/
private def typePackageControls (c : Counter) : IO Unit := do
  let sample := Ty.arrow (.array (.tvar 2)) ["kernel.Ty", "meta.List"]
    (.adt "kernel.List" [.i128, .char, .adt "meta.Ty" []])
  let encoded := KernelMirror.TypeSyntax.encode sample
  let ty := KernelMirror.TypeSyntax.ty
  let expected := KernelMirror.TypeSyntax.expected
  let check := KernelMirror.TypeSyntax.check
  let decode := KernelMirror.TypeSyntax.decode
  let generic := Ingest.TypePackage.check
  let tx (base : RevId) (ops : List Op) : Txn :=
    { branch := Store.mainBranch, base, ops, author := "test", role := "agent",
      authorizedChanges := ops.map Op.target }
  let s := Api.genesisStore
  let some base := s.head Store.mainBranch | throw (IO.userError "missing genesis")
  let ops := expected.entries.map fun (key, o) => Op.put key o
  let add := tx base (ops ++ [.put "example.syntax" (.value ⟨ty, encoded⟩)])
  let (installed, rev) ← okOr (Txn.commit Api.verifier Api.defaultPolicy s add)
  let some r := installed.getRev rev | throw (IO.userError "missing package revision")
  let live := r.snapshot
  let some (.value value) := live.get? "example.syntax" | throw (IO.userError "missing type syntax")
  c.report "type package: committed data, canonical value and preserved genesis"
    (installed.head Store.mainBranch == some rev && check live && value.ty == ty &&
      DataVal.check live.toProgram ty value.val &&
      KernelMirror.TypeSyntax.read? live "example.syntax" == some sample &&
      Api.genesisSnapshot.entries.all fun (key, o) => live.get? key == some o)
  c.report "type package: reject empty, duplicate, wrong-kind and missing roots"
    (!generic expected live [] && !generic expected live ["kernel.Ty", "kernel.Ty"] &&
      !generic live live ["example.syntax"] && !generic live live ["missing"])
  let original := KernelMirror.TypeSyntax.listDecl
  let renamed := { original with ctors := original.ctors.map fun ctor =>
    if ctor.name == "nil" then { ctor with name := "empty" } else ctor }
  let renamedLive := live.insert "kernel.List" (.type renamed)
  c.report "type package: reject a name-only change even when the stored value still typechecks"
    (DataVal.check renamedLive.toProgram ty value.val && !check renamedLive &&
      (KernelMirror.TypeSyntax.read? renamedLive "example.syntax").isNone)
  let changed := { original with ctors := original.ctors.reverse }
  let edit := tx rev [.put "kernel.List" (.type changed)]
  let (modified, next) ← okOr (Txn.commit Api.verifier Api.defaultPolicy installed edit)
  let some r' := modified.getRev next | throw (IO.userError "missing modified revision")
  c.report "type package: reject changed list constructor order with unchanged root"
    (r'.snapshot.get? "kernel.Ty" == live.get? "kernel.Ty" && !check r'.snapshot && check live &&
      (KernelMirror.TypeSyntax.read? r'.snapshot "example.syntax").isNone)
  let malformed (t : Ty) := Snapshot.empty.insert "T" (.type ⟨0, [⟨"wrap", [t]⟩]⟩)
  let rejects (t : Ty) := !generic (malformed t) (malformed t) ["T"]
  c.report "type package: reject invalid fields even in a self-comparison"
    (rejects (.tvar 0) && rejects (.array (.adt "missing" [])) && rejects (.adt "T" [.bool]) &&
      rejects (.arrow .int ["T"] .unit))
  c.report "type package: reject aliased, negative, malformed and mistagged syntax"
    ((decode (.con "kernel.Ty" 16 [.con "meta.Ty" 0 []])).isNone &&
      (decode (.con "kernel.Ty" 5 [.lit (.int (-1))])).isNone &&
      (decode (.con "kernel.Ty" 7 [])).isNone && (decode (.con "kernel.Ty" 22 [])).isNone)

private def sessionUnavailable (reply detail : String) : Bool := Id.run do
  let .ok j := Json.parse reply | return false
  let some e := j.get? "error" | return false
  let some (.str reason) := e.get? "data" | return false
  return ((j.get? "id").bind (·.getNat?)) == some 1 && (j.get? "result").isNone &&
    ((e.get? "code").bind (·.getNat?)) == some 5 &&
    ((e.get? "message").bind (·.getStr?)) == some "store session unavailable" && reason.contains detail

open NoemaShell.Rpc in
/-- Interleave an external change after dispatch, just before the real
persist hook. The parent is still decodable and passes every counter check.
Neither a pure commit nor a shell effect may acknowledge the stale append. -/
private def persistRace (c : Counter) (h : Hooks) (initial : Api.Server) (writer : Db) (base : Store) :
    IO Unit := do
  let some id := base.head "main" | throw (IO.userError "missing branch")
  let some parent := base.getRev id | throw (IO.userError "missing parent")
  let mut sv := initial
  let mut expected := base
  let tx := Json.J.obj [("ops", .arr [])]
  let write := request "txn.commit" tx.render
  let effects ← IO.mkRef 0
  let err := (Api.err (.num 1) 4 "not persisted: the change was not committed"
    (.str "conflict: database changed during this session")).render
  for method in ["txn.commit", "test.effectCommit"] do
    let info := { parent.info with message := "external change during " ++ method }
    let revised := { parent with info }
    expected := { expected with revs := expected.revs.set id revised }
    let racing : Hooks := { h with
      shell := [("test.effectCommit", "", fun _ _ => do
        effects.modify (· + 1)
        pure (.ok (.obj [("_commit", tx)])))]
      persist := fun a b => do
        exec writer "UPDATE revisions SET meta = ? WHERE id = ?" #[some (hexStr (encRevInfo info)), some (toString id)]
        orFail (checkAppendBase writer a.api.store)
        h.persist a b }
    let (loaded, rejected) ← step racing sv (request method tx.render)
    let actual ← orFail (loadStore writer)
    let (next, reloaded) ← step h loaded (request "rev.get" "{}")
    c.report s!"RPC: reject {method} on a changed parent and reload the new metadata"
      (rejected == err && storeEq actual expected && reloaded == (Api.ok (.num 1) (Api.encRevision revised)).render)
    sv := next
  let (next, committed) ← step h sv write
  let (_, fresh) ← step h next (request "rev.get" "{}")
  let actual ← orFail (loadStore writer)
  let some rev := actual.getRev expected.revs.length | throw (IO.userError "fresh commit missing")
  let response ← IO.ofExcept (Json.parse committed)
  c.report "RPC: run the effect once and keep the session after its own subsequent commit"
    ((← effects.get) == 1 && actual.revs.length == expected.revs.length + 1 &&
      (((response.get? "result").bind (·.get? "committed")).bind (·.getBool?)) == some true &&
      fresh == (Api.ok (.num 1) (Api.encRevision rev)).render)

open NoemaShell.Rpc in
/-- Put a commit inside a request, without scheduling or timing assumptions.
The same live session must answer correctly on the very next attempt. -/
private def sessionRaces (c : Counter) (path : String) (base next : Store) : IO Unit := do
  let writer ← orFail (openStore path)
  try
    orFail (appendCommit writer Store.initial base)
    let read : StoreRead := ("test.head", "", fun sv _ => .ok (Api.branchListJ sv.api.store.branches))
    let plugin : NoemaShell.Plugin := { name := "race", storeReads := [read] }
    let retry := fun (reply : String) => match Json.parse reply with
      | .ok j => ((j.get? "id").bind (·.getNat?)) == some 1 &&
        (((j.get? "error").bind (·.get? "message")).bind (·.getStr?)) ==
          some "store session invalidated, retry the request" &&
        (((j.get? "error").bind (·.get? "code")).bind (·.getNat?)) == some 4 && (j.get? "result").isNone
      | .error _ => false
    let current := fun (s : Store) => (Api.ok (.num 1) (Api.branchListJ s.branches)).render
    discard <| runWith [plugin] (some path) (lazy := true) fun h sv => do
      let query := request "test.head" "{}"
      let broken : Hooks := { h with ready := fun _ => throw (IO.userError "unreadable object") }
      let (sv, failed) ← step broken sv query
      c.report "RPC: a failed load on an unchanged store retains the diagnostic without suggesting retry"
        (sessionUnavailable failed "unreadable object")
      let prepared ← IO.mkRef false
      let ran ← IO.mkRef false
      let inaccessible : Hooks := { h with
        prepare := fun st _ => do prepared.set true; pure st
        checkSession := do
          if ← prepared.get then throw (IO.userError "permission denied")
          h.checkSession
        shell := [("test.denied", "", fun _ _ => do ran.set true; pure (.ok .null))] }
      let (sv, failed) ← step inaccessible sv (request "test.denied" "{}")
      c.report "RPC: a failed final version check stops the effect and reports the access error"
        (sessionUnavailable failed "permission denied" && !(← ran.get))
      let racing : Hooks := { h with ready := fun st => do
        orFail (appendCommit writer base next)
        h.ready st }
      let (sv, interrupted) ← step racing sv query
      let (sv, fresh) ← step h sv query
      c.report "RPC: concurrent revision during first full load invalidates the partial cache"
        (retry interrupted && fresh == current next)
      let moved ← okOr (next.createBranch "during-query" 1)
      let racing : Hooks := { h with prepare := fun st _ => do
        orFail (appendCommit writer next moved)
        pure st }
      let (sv, interrupted) ← step racing sv query
      let (sv, fresh) ← step h sv (request "branch.list" "{}")
      c.report "RPC: stale pure reply is discarded and demand retry sees the new branch"
        (retry interrupted && fresh == current moved)
      let changed ← okOr (moved.createBranch "during-demand" 1)
      let demanded ← IO.mkRef false
      let racing : Hooks := { h with answer := fun st req => do
        let result ← h.answer st req
        demanded.set (result == some (current moved))
        orFail (appendCommit writer moved changed)
        pure result }
      let requestLine := request "branch.list" "{}"
      let (sv, interrupted) ← step racing sv requestLine
      let (sv, fresh) ← step h sv requestLine
      c.report "RPC: commit after demand lookup discards the stale result"
        ((← demanded.get) && retry interrupted && fresh == current changed)
      let after ← okOr (changed.createBranch "during-effect" 1)
      let effect : Hooks := { h with shell := [("test.effect", "", fun _ _ => do
        orFail (appendCommit writer changed after)
        pure (.ok (.str "done")))] }
      let (sv, done) ← step effect sv (request "test.effect" "{}")
      let (sv, interrupted) ← step h sv requestLine
      let (sv, fresh) ← step h sv requestLine
      c.report "RPC: an effect already executed is acknowledged, the following read retries"
        (done == (Api.ok (.num 1) (.str "done")).render && retry interrupted && fresh == current after)
      persistRace c h sv writer after
      pure 0
  finally
    close writer

/-- Retain a second owner across close, as a cached RPC hook does. -/
private def sharedClose (c : Counter) : IO Unit := do
  let db ← openDb ":memory:"
  let alias ← IO.mkRef db
  exec (← alias.get) "SELECT 1"
  close db
  let refuses (h : Db) : IO Bool := do
    try
      exec h "SELECT 1"
      pure false
    catch e => pure (e.toString == "database is closed")
  let closed ← refuses (← alias.get)
  close (← alias.get)
  let stillClosed ← refuses db
  c.report "SQLite: close reaches retained aliases and repeated close is harmless" (closed && stillClosed)

/-- Always compare against the original digest and canonical snapshot spec.
The first block, final block, count varint and padding can change independently. -/
private def revisionIdentities (c : Counter) : IO Unit := do
  let bytes (n : Nat) (fill : UInt8) : ByteArray := ⟨Array.replicate n fill⟩
  let lengths := [0, 1, 55, 56, 63, 64, 65, 127, 128, 16383, 16384, 32768, 32769]
  c.report "identity: padding, unrelated prefixes, suffix changes and bounded checkpoints"
    (lengths.all fun n =>
      let start := bytes n 11
      let prior := (Hash.resume (start.push 1) none).2
      let inputs := [start, start.push 2, bytes n 12, (bytes 1 9) ++ start]
      prior.bytes.size ≤ 16384 && inputs.all fun b =>
        let got := Hash.resume b (some prior)
        got.1 == Hash.sha256 b && got.2.bytes == (Hash.checkpoint b).bytes)
  let V : Verifier := ⟨fun _ _ _ => (.unresolved, "")⟩
  let P : CommitPolicy := { roles := [{ name := "dev", prefixes := ["app."] }], requireProofs := false }
  let put (k text : String) := Op.put k (.note k text)
  let seed := (List.range 127).map fun i => put s!"app.k{i}" "base"
  let edit (s : Store) (ops : List Op) : IO Store := do
    let t : Txn := { branch := "main", base := s.revs.length - 1, ops, author := "tester", role := "dev",
                     authorizedChanges := ops.map Op.target }
    let (next, n) ← okOr (Txn.commit V P s t)
    let some r := next.getRev n | throw (IO.userError "new revision missing")
    c.report s!"identity: checked revision {n} matches a full snapshot hash"
      (r.snapId == Hash.snapshotId r.snapshot)
    pure next
  let first ← edit Store.initial seed
  let added ← edit first [put "app.z" "added"]
  let changed ← edit added [put "app.z" "overwritten"]
  let front ← edit changed [put "app.a" "front", .remove "app.k3"]
  let renamed ← edit front [.remove "app.a", put "app.very-long-✓" "replacement"]
  let restored ← edit renamed [.remove "app.very-long-✓", put "app.k3" "base",
    .remove "app.z", put "app.z" "temporary", .remove "app.z"]
  let some original := first.getRev 1 | throw (IO.userError "first revision missing")
  let some last := restored.getRev 6 | throw (IO.userError "restored revision missing")
  c.report "identity: deletion and repeated writes restore the 127-entry listing"
    (original.snapshot == last.snapshot && original.snapId == last.snapId)
  let replay := Listing.advance last.listing.get last.cmap.get
    ["app.z", "app.k3", "app.k3", "app.z"] (fun _ _ => rfl) true
  c.report "identity: duplicate touched keys and absent rows preserve exact bytes"
    (Listing.identity replay == Hash.snapshotId last.snapshot)
  let invalid := { last with sid := Thunk.pure ⟨"untrusted"⟩ }
  let forged := { restored with revs := restored.revs.take 6 ++ [invalid] }
  discard <| edit forged [put "app.k3" "base"]
  let key := "app.a" ++ String.ofList (List.replicate 32769 'x')
  let big ← edit restored [put key "long key"]
  let suffix ← edit big [put "app.k3" "suffix changed"]
  let some a := big.getRev 7 | throw (IO.userError "large revision missing")
  let some b := suffix.getRev 8 | throw (IO.userError "large edit missing")
  c.report "identity: a single key crossing the sample limit preserves a full shared prefix"
    (a.listing.get.hint.val.bytes.size == 16384 &&
      a.listing.get.hint.val.bytes == b.listing.get.hint.val.bytes)

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun _ => do
  let c : Counter := ⟨← IO.mkRef 0, ← IO.mkRef 0⟩
  sharedClose c
  revisionIdentities c
  let dir ← IO.FS.createTempDir
  let p (n : String) : String := (dir / n).toString
  IO.println s!"temp dir: {dir}"
  c.report "canonical string preserves arbitrary suffix"
    (Canon.decStr (Canon.encStr "✓" ++ [255, 0]) == some ("✓", [255, 0]))
  c.report "canonical string refuses truncated, invalid and oversized fields"
    ((Canon.decStr (Canon.encNat 2 ++ [65])).isNone &&
     (Canon.decStr (Canon.encNat 1 ++ [255])).isNone &&
     (Canon.decStr (Canon.encNat (2^100) ++ [65])).isNone)
  let batchDb := p "derive.db"
  let published ← IO.mkRef false
  let rejectStep := fun (label reason : String) (act : IO Unit) (key : String) => do
    try
      NoemaShell.FactStore.deriveBatch batchDb "test" (·.startsWith "input.") pure [label] id fun _ _ => do
        act
        pure { objects := [(key, .note key "derived")], publish := published.set true }
      c.report label false "unexpected success"
    catch e =>
      c.report label (e.toString.contains reason && !(← published.get)) e.toString
  rejectStep "protect absent projection keys" "overlaps" (pure ()) "input.absent"
  rejectStep "reject external change even with the same revision count" "another connection" (do
    let db ← orFail (openStore batchDb)
    try
      discard <| orFail (sql db "CREATE TABLE external_change (id INTEGER)")
    finally close db) "output.a"
  -- ---- build the store -------------------------------------------------
  let s0 := Store.initial
  let snap1 := snapOf [("app.a", .note "app.a" "first note"), ("app.k", .defn ⟨0, .int, .lit (.int 42)⟩)]
  let (s1, _) := s0.commitRev "main" [0] snap1 "alice" "add a and k" 10 [("p0", .proven)]
  -- a real transaction through the commit pipeline
  let V : Verifier := ⟨fun _ _ _ => (.unresolved, "")⟩
  let P : CommitPolicy := { roles := [{ name := "dev", prefixes := ["app."] }], requireProofs := false }
  let t : Txn := { branch := "main", base := 1, ops := [.put "app.b" (.note "app.b" "second \"quoted\" note ✓")],
                   author := "bob", role := "dev", message := "add b through the pipeline", time := 20 }
  let (s2, _) ← okOr (Txn.commit V P s1 t)
  let s3 ← okOr (s2.createBranch "feature" 1)
  let snap3 := (snapOf [("app.a", .note "app.a" "first note"), ("app.t", .type ⟨0, [⟨"A", []⟩]⟩),
      ("app.p", .prop ⟨.contract, .holds (.lit (.bool true))⟩)])
  let (s4, _) := s3.commitRev "feature" [1] snap3 "carol" "feature work" 30 []
  let prop : Proposal :=
    { id := 0
      txn := { branch := "main", base := 2, ops := [.put "app.z" (.note "app.z" "z"), .remove "app.a"],
               author := "dave", role := "dev", message := "proposal" }
      preview :=
        { result := snap1, diff := { added := ["app.z"], removed := ["app.a"], changed := [] },
          problems := [.notWF, .typeErrors [("app.k", .mismatch .int .bool "body")]],
          analysis := { classes := [("app.z", .added)], changed := ["app.z"], affectedOld := [],
                        affectedNew := ["app.z"], newHostOps := [] },
          obligations := [{ key := "p1", kind := .equivalence "app.k", stmt := some (.holds (.lit (.bool true))) }],
          verified := [] }
      approvals := ["erin"], state := .pending }
  let s5 : Store := { s4 with proposals := [prop], nextProposal := 1 }
  let some parent := s2.getRev prop.txn.base | return 1
  let preview := Txn.preview Api.verifier parent.snapshot prop.txn
  let same := Api.Candidate.checkReport parent.snapshot prop.txn
  c.report "preview recovery replays the parent transaction" (same preview)
  let ob : TxnObligation := ⟨"extra", .equivalence "app.a", none⟩
  let forged := { preview.analysis with changed := "unrelated" :: preview.analysis.changed }
  c.report "preview recovery rejects changed analysis even when the public JSON agrees"
    ((Api.encPreview {preview with analysis := forged}).render == (Api.encPreview preview).render &&
      !same {preview with analysis := forged})
  c.report "preview recovery rejects extra obligations and verdicts independently"
    (!same {preview with obligations := ob :: preview.obligations} &&
      !same {preview with verified := ⟨ob, .unresolved, "extra"⟩ :: preview.verified})
  let draft := {prop with preview, txn := {prop.txn with draft := true}, approvals := []}
  let matchesSummary := fun summary =>
    Api.Candidate.checkStagedReport parent.snapshot draft {parent.info with summary}
  let key := Txn.equivKey "app.a"
  c.report "staged summary binds each verdict to its replayed obligation"
    (matchesSummary [(key, .unresolved)] && !matchesSummary [] &&
      !matchesSummary [(key, .proven)] && !matchesSummary [("unrelated", .unresolved)])
  let (s6, _) := s5.commitRev "main" [2, 3] (snapOf [("app.a", .note "app.a" "merged")]) "alice" "merge feature" 40 []
  c.report "built a store with 5 revisions (4 commits), 2 branches and a proposal" (s6.revs.length == 5 && s6.branches.length == 2 && s6.proposals.length == 1)
  -- ---- persist step by step, reload, compare -------------------------------
  let dbPath := p "store.db"
  let some db ← expectOk c "openStore creates the schema and the initial store" (openStore dbPath) | return 1
  if let some l0 ← expectOk c "loadStore of the fresh database" (loadStore db) then
    c.report "fresh database equals Store.initial" (storeEq l0 s0)
  let steps := [(s0, s1), (s1, s2), (s2, s3), (s3, s4), (s4, s5), (s5, s6)]
  let mut ok := true
  for (a, b) in steps do
    match ← run (appendCommit db a b) with
    | .ok _ => pure ()
    | .error e => ok := false; IO.println s!"  append failed: {e.describe}"
  c.report "appendCommit for 6 incremental steps" ok
  let some l6 ← expectOk c "loadStore after the commits" (loadStore db) | return 1
  c.report "reloaded store equals the in-memory store (snapshots, branches, clock)" (storeEq l6 s6)
  c.report "proposal (txn, preview, approvals) survives persistence"
    (l6.proposals.length == 1 && (l6.proposals.map encProposal) == [encProposal prop])
  if let some rows ← expectOk c "readRows" (withTx db "BEGIN" (readRows db)) then
    c.report "incremental writes produce exactly the rows of encodeStore (merge = rewrite, objects as a set)"
      (norm rows == norm (encodeStore s6))
  if let some _ ← expectOk c "integrityCheck of a healthy database" (integrityCheck db) then pure ()
  -- reopening an existing database
  close db
  let some db ← expectOk c "reopen existing database" (openStore dbPath) | return 1
  -- ---- append refuses a non-extension -------------------------------------
  expectErr c "appendCommit of a store that does not extend the base" (fun e => match e with | .notAppend _ => true | _ => false)
    (appendCommit db s6 s2)
  -- ---- export / import ----------------------------------------------------
  let exportPath := p "store.noema"
  discard <| expectOk c "exportFile" (exportFile db exportPath)
  let importedPath := p "imported.db"
  if let some db2 ← expectOk c "importFile into a new database" (importFile exportPath importedPath) then
    if let some l ← expectOk c "loadStore of the imported database" (loadStore db2) then
      c.report "imported store equals the original" (storeEq l s6)
    close db2
  -- the file is canonical: exporting the imported database gives the same bytes
  let db2 ← openDb importedPath
  let exp2 := p "store2.noema"
  discard <| expectOk c "re-export of the imported database" (exportFile db2 exp2)
  close db2
  let b1 ← IO.FS.readBinFile exportPath
  let b2 ← IO.FS.readBinFile exp2
  c.report "export(import(export db)) is byte-identical" (b1 == b2)
  -- corrupted export files are refused
  let truncated := p "truncated.noema"
  IO.FS.writeBinFile truncated (b1.extract 0 (b1.size / 2))
  expectErr c "importFile of a truncated file" (fun e => match e with | .file _ => true | _ => false)
    (importFile truncated (p "never1.db"))
  let flipped := p "flipped.noema"
  let mid := b1.size * 3 / 4
  IO.FS.writeBinFile flipped (b1.set! mid (b1.get! mid ^^^ 0x01))
  expectErr c "importFile of a file with one flipped bit" (fun _ => true) (importFile flipped (p "never2.db"))
  -- ---- backup / restore -----------------------------------------------------
  let backupPath := p "backup.db"
  discard <| expectOk c "backup (VACUUM INTO) and verify copy" (backup db backupPath)
  let restoredPath := p "restored.db"
  if let some rs ← expectOk c "restore from backup" (restore backupPath restoredPath) then
    c.report "restored store equals the original" (storeEq rs s6)
  let dbr ← openDb restoredPath
  if let some l ← expectOk c "loadStore of the restored database" (loadStore dbr) then
    c.report "restored database loads to the original store" (storeEq l s6)
  close dbr
  expectErr c "backup refuses to overwrite an existing file" (fun e => match e with | .file _ => true | _ => false)
    (backup db backupPath)
  -- ---- garbage collection ---------------------------------------------------
  let garbage := objRow (.note "gc.junk" "unreferenced")
  exec db "INSERT INTO objects(content_id, kind, bytes) VALUES(?, ?, ?)"
    #[some garbage.contentId, some garbage.kind, some garbage.bytes]
  if let some l ← expectOk c "an unreferenced valid object does not stop loading" (loadStore db) then
    c.report "store with garbage still equals the original" (storeEq l s6)
  if let some n ← expectOk c "gc" (gc db) then
    c.report s!"gc removed exactly the unreferenced object (removed {n})" (n == 1)
  if let some n ← expectOk c "gc again" (gc db) then
    c.report "gc is idempotent" (n == 0)
  if let some l ← expectOk c "loadStore after gc" (loadStore db) then
    c.report "gc preserves the store" (storeEq l s6)
  -- ---- simulated concurrent writer ------------------------------------------
  let concPath := p "conc.db"
  let dbA ← match ← run (openStore concPath) with
    | .ok d => pure d
    | .error e => throw (IO.userError e.describe)
  discard <| expectOk c "concurrent: writer A appends the base commit" (appendCommit dbA s0 s1)
  let dbB ← match ← run (openStore concPath) with
    | .ok d => pure d
    | .error e => throw (IO.userError e.describe)
  let baseB ← match ← run (loadStore dbB) with
    | .ok s => pure s
    | .error e => throw (IO.userError e.describe)
  let (fromA, _) := baseB.commitRev "main" [1] (snapOf [("app.a", .note "app.a" "from A")]) "a" "A's commit" 50 []
  let (fromB, _) := baseB.commitRev "main" [1] (snapOf [("app.a", .note "app.a" "from B")]) "b" "B's commit" 51 []
  sessionRaces c (p "session-races.db") baseB fromA
  discard <| expectOk c "concurrent: writer A commits on the shared base" (appendCommit dbA baseB fromA)
  expectErr c "concurrent: writer B with a stale head is refused" (fun e => match e with | .conflict _ => true | _ => false)
    (appendCommit dbB baseB fromB)
  -- B reloads, rebases (here: recommits on the new head) and succeeds
  if let some cur ← expectOk c "concurrent: writer B reloads" (loadStore dbB) then
    c.report "B sees A's commit" (storeEq cur fromA)
    let (b2, _) := cur.commitRev "main" [2] (snapOf [("app.a", .note "app.a" "from B")]) "b" "B's commit" 51 []
    discard <| expectOk c "concurrent: writer B appends on the fresh head" (appendCommit dbB cur b2)
    if let some fin ← expectOk c "concurrent: final load" (loadStore dbA) then
      c.report "both commits are in the database, in order" (storeEq fin b2 && fin.revs.length == 4)
  close dbA
  close dbB
  -- the refusal rolled back: nothing of B's stale commit remains
  -- (checked by the equality above: 4 revisions and no duplicate rows)
  -- hash collision on write: a different object already stored under the same content id
  let collPath := p "coll.db"
  discard <| expectOk c "collision: create database" (do let d ← openStore collPath; liftIO (close d))
  let newObj : SemObject := .note "app.c" "collide"
  let fake := objRow newObj
  exec' collPath [("INSERT INTO objects(content_id, kind, bytes) VALUES(?, ?, ?)",
    #[some fake.contentId, some fake.kind, some "00"])]
  let dbC ← openDb collPath
  let (sc, _) := s0.commitRev "main" [0] (snapOf [("app.c", newObj)]) "x" "collider" 1 []
  expectErr c "appendCommit refuses an object whose content id is taken by different bytes"
    (isPersist fun e => match e with | .hashCollision _ => true | _ => false) (appendCommit dbC s0 sc)
  close dbC
  -- ---- corruption cases ---------------------------------------------------------
  -- each runs on its own copy of the healthy database, tampered with foreign keys off
  let corrupt (name : String) (stmts : List (String × Array (Option String)))
      (pred : StoreError → Bool) (viaOpen : Bool := false) : IO Unit := do
    let f := p s!"corrupt-{name}.db"
    copyDb dbPath f
    exec' f stmts
    if viaOpen then
      expectErr c s!"corruption: {name}" pred (do let d ← openStore f; liftIO (close d))
      discard <| runWith [] (some f) (lazy := true) fun h sv => do
        let line := NoemaShell.Rpc.request "branch.list" "{}"
        let (_, failed) ← NoemaShell.Rpc.step h sv line
        c.report "RPC: an unsupported schema is a store failure without a retry instruction"
          (sessionUnavailable failed "schemaVersion")
        pure 0
    else
      let d ← openDb f
      expectErr c s!"corruption: {name}" pred (loadStore d)
      close d
  corrupt "object bytes replaced by another object's encoding"
    [("UPDATE objects SET bytes = (SELECT bytes FROM objects ORDER BY content_id DESC LIMIT 1) WHERE content_id = (SELECT content_id FROM objects ORDER BY content_id LIMIT 1)", #[])]
    (isPersist fun e => match e with | .hashMismatch _ _ => true | _ => false)
  corrupt "object bytes not hexadecimal"
    [("UPDATE objects SET bytes = 'zz' WHERE content_id = (SELECT content_id FROM objects ORDER BY content_id LIMIT 1)", #[])]
    (isPersist fun e => match e with | .badHex _ => true | _ => false)
  corrupt "object content id altered"
    [("UPDATE objects SET content_id = 'ff' || substr(content_id, 3) WHERE content_id = (SELECT content_id FROM objects ORDER BY content_id LIMIT 1)", #[])]
    (isPersist fun e => match e with | .hashMismatch _ _ => true | _ => false)
  corrupt "middle revision row deleted"
    [("DELETE FROM revisions WHERE id = 1", #[])]
    (isPersist fun e => match e with | .badRevisionId _ _ => true | _ => false)
  corrupt "last revision row deleted"
    [("DELETE FROM revisions WHERE id = (SELECT MAX(id) FROM revisions)", #[])]
    (isPersist fun e => match e with | .danglingEntries => true | _ => false)
  corrupt "parent self-cycle"
    [("UPDATE revisions SET parents = ? WHERE id = 1", #[some (hexStr (encParents [1]))])]
    (isPersist fun e => match e with | .badParent 1 1 => true | _ => false)
  corrupt "parent points forward"
    [("UPDATE revisions SET parents = ? WHERE id = 1", #[some (hexStr (encParents [3]))])]
    (isPersist fun e => match e with | .badParent 1 3 => true | _ => false)
  corrupt "snapshot id altered"
    [("UPDATE revisions SET snapshot_id = 'deadbeef' WHERE id = 2", #[])]
    (isPersist fun e => match e with | .snapshotIdMismatch 2 => true | _ => false)
  corrupt "first edit of a snapshot deleted"
    [("DELETE FROM revision_edits WHERE rev = 2 AND seq = 0", #[])]
    (isPersist fun e => match e with | .badEntryOrder 2 => true | .snapshotIdMismatch 2 => true | _ => false)
  corrupt "branch points to a missing revision"
    [("UPDATE branches SET rev = 99 WHERE name = 'main'", #[])]
    (isPersist fun e => match e with | .danglingBranch _ 99 => true | _ => false)
  corrupt "wrong schema version"
    [("UPDATE meta SET value = '99' WHERE key = 'schema_version'", #[])]
    (isPersist fun e => match e with | .schemaVersion 99 => true | _ => false) (viaOpen := true)
  corrupt "wrong schema version (loadStore)"
    [("UPDATE meta SET value = '99' WHERE key = 'schema_version'", #[])]
    (isPersist fun e => match e with | .schemaVersion 99 => true | _ => false)
  corrupt "integer column holds text"
    [("UPDATE branches SET pos = 'x' WHERE name = 'main'", #[])]
    (fun e => match e with | .badCell _ => true | _ => false)
  -- ---- migration v1 -> v2 -------------------------------------------------------
  let v1 := p "v1.db"
  copyDb dbPath v1
  exec' v1 [("DROP TABLE deployments", #[]), ("UPDATE meta SET value = '1' WHERE key = 'schema_version'", #[])]
  let dv1 ← openDb v1
  expectErr c "version 1 image is refused by loadStore until migrated"
    (isPersist fun e => match e with | .schemaVersion 1 => true | _ => false) (loadStore dv1)
  close dv1
  if let some dm ← expectOk c "openStore migrates version 1 to 2" (openStore v1) then
    if let some l ← expectOk c "loadStore after migration" (loadStore dm) then
      c.report "migrated store equals the original" (storeEq l s6)
    if let some rows ← expectOk c "readRows after migration" (withTx dm "BEGIN" (readRows dm)) then
      c.report "migrated database has version 2 and an empty deployments table"
        (rows.version == 2 && rows.deployments.isEmpty)
    close dm
  regionsShared c
  coherentInventories c
  typePackageControls c
  -- ---- summary --------------------------------------------------------------------
  close db
  let np ← c.pass.get
  let nf ← c.fail.get
  -- remove the test's own temporary directory (created above, never shared)
  try IO.FS.removeDirAll dir catch _ => pure ()
  IO.println s!"{np} passed, {nf} failed"
  return (if nf == 0 then 0 else 1)
