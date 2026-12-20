import NoemaShell.Telemetry

/-!
# Request-local computations

For sequential consumers of one immutable input snapshot. A source owns its
revision counter. Each derived node closes over its actual upstream nodes,
so equal counters belonging to different sources can never alias. A refresh
publishes only after successful evaluation. No persistent or cross-authority
entries, and no hashes standing in for equality. Only pure functions can populate a derived cache. An IO observation is
sampled anew and advances its revision on every successful read. Keep checks and output effects outside.
Store snapshots continue to use Noema.Incr.Cache and its locality certificates.
-/
namespace NoemaShell.Computation

structure Node (α : Type) where
  private mk ::
  sample : IO (Nat × α)
  /-- Recursively replay without consulting or populating any derived node. -/
  fresh : IO α
  invalidate : IO Unit

def Node.get (n : Node α) : IO α := do return (← n.sample).2

def validationEnabled : IO Bool := do
  return (← IO.getEnv "NOEMA_VALIDATE_REUSE") == some "1"

def verify (name : String) (same : α → α → Bool) (value : α) (fresh : IO α) : IO α := do
  let expected ← Telemetry.stage ("compute.reference." ++ name) fresh
  unless same value expected do
    Telemetry.count ("compute.mismatch." ++ name) 1
    throw (IO.userError ("reuse mismatch: " ++ name))
  Telemetry.count ("compute.validated." ++ name) 1
  return value

/-- For pure derivations only. A failed reference or comparison invalidates the
whole path. Versions never repeat, including after an interrupted validation. -/
def Node.validate (n : Node α) (name : String) (same : α → α → Bool)
    (reference : Option (IO α) := none) : IO α := do
  try
    let value ← n.get
    verify name same value (reference.getD n.fresh)
  catch e =>
    n.invalidate
    throw e

structure Source (α : Type) where
  private mk ::
  private current : IO.Ref (Nat × α)

def source (initial : α) : IO (Source α) := do
  return ⟨← IO.mkRef (0, initial)⟩

def Source.node (src : Source α) : Node α := ⟨src.current.get, (do return (← src.current.get).2), pure ()⟩

def Source.replace (src : Source α) (value : α) : IO Unit :=
  src.current.modify fun old => (old.1 + 1, value)

private def cached [BEq κ] (name : String) (inputs : IO (κ × α))
    (freshInputs : IO α) (clearInputs : IO Unit) (f : α → β) : IO (Node β) := do
  let last ← IO.mkRef (none : Option (κ × Nat × β))
  let revision ← IO.mkRef 0
  let sample := do
    let (key, data) ← inputs
    let previous ← last.get
    if let some (old, version, result) := previous then
      if old == key then
        Telemetry.count ("compute.hit." ++ name) 1
        return (version, result)
      Telemetry.count ("compute.invalidate." ++ name) 1
    Telemetry.count ("compute.miss." ++ name) 1
    let result := f data
    let version := (← revision.get) + 1
    revision.set version
    last.set (some (key, version, result))
    return (version, result)
  return ⟨sample, f <$> freshInputs, last.set none *> clearInputs⟩

def Node.derive (upstream : Node α) (name : String) (f : α → β) : IO (Node β) :=
  cached name upstream.sample upstream.fresh upstream.invalidate f

def Node.zipWith (left : Node α) (right : Node β) (name : String)
    (f : α → β → γ) : IO (Node γ) :=
  cached name (do
    let (i, a) ← left.sample
    let (j, b) ← right.sample
    return ((i, j), (a, b))) (do return (← left.fresh, ← right.fresh))
      (left.invalidate *> right.invalidate) (fun (a, b) => f a b)

/-- IO actions can observe mutable dependencies which no version tuple can
describe. Every success is a distinct sample, including after a refusal.
Downstream pure consumers therefore cannot hit using an old observation. -/
def Node.observe (upstream : Node α) (f : α → IO β) : IO (Node β) := do
  let serial ← IO.mkRef 0
  let sample := do
    let value ← f (← upstream.get)
    let i ← serial.modifyGet fun n => (n + 1, n + 1)
    return (i, value)
  return ⟨sample, upstream.fresh >>= f, upstream.invalidate⟩

/-- Share one decoded immutable input between independent consumers. Reopen
the original input at the handoff boundary, even when the first consumer
reported a negative finding. Never authorize a hit from file metadata, a
digest, or an on-disk derivative. Each consumer keeps its own checks. -/
def handoff [BEq α] [LawfulBEq α] [BEq β] (name : String) (read : IO α)
    (decode : α → Except String β) (consume : β → IO Unit) (validate := false)
    (stage : String := "compute.decode") (describe : β → IO Unit := fun _ => pure ()) : IO β := do
  let initial ← read
  let value ← Telemetry.stage stage do
    let d ← IO.ofExcept (← Telemetry.spanPure (fun _ => stage ++ ".parse") fun _ => decode initial)
    describe d
    pure d
  consume value
  let current ← Telemetry.stage ("compute.recheck." ++ name) read
  if initial != current then
    Telemetry.count ("compute.invalidate." ++ name) 1
    throw (IO.userError ("input changed between consumers: " ++ name))
  if validate || (← validationEnabled) then
    verify name (· == ·) value (do IO.ofExcept (decode current))
  else pure value

end NoemaShell.Computation
