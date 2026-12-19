import NoemaShell.Telemetry

/-!
# Request-local computations

For sequential consumers of one immutable input snapshot. A source owns its
revision counter. Each derived node closes over its actual upstream nodes,
so equal counters belonging to different sources can never alias. A refresh
publishes only after successful evaluation. No persistent or cross-authority
entries, and no hashes standing in for equality. Derivations may emit telemetry
but must depend only on their arguments. Keep checks and output effects outside.
Store snapshots continue to use Noema.Incr.Cache and its locality certificates.
-/
namespace NoemaShell.Computation

structure Node (α : Type) where
  sample : IO (Nat × α)

def Node.get (n : Node α) : IO α := do return (← n.sample).2

structure Source (α : Type) where
  current : IO.Ref (Nat × α)

def source (initial : α) : IO (Source α) := do
  return ⟨← IO.mkRef (0, initial)⟩

def Source.node (src : Source α) : Node α := ⟨src.current.get⟩

def Source.replace (src : Source α) (value : α) : IO Unit :=
  src.current.modify fun old => (old.1 + 1, value)

private def cached [BEq κ] (name : String) (inputs : IO (κ × α)) (f : α → IO β) : IO (Node β) := do
  let last ← IO.mkRef (none : Option (κ × Nat × β))
  let sample := do
    let (key, data) ← inputs
    let previous ← last.get
    if let some (old, version, result) := previous then
      if old == key then
        Telemetry.count ("compute.hit." ++ name) 1
        return (version, result)
      Telemetry.count ("compute.invalidate." ++ name) 1
    Telemetry.count ("compute.miss." ++ name) 1
    let result ← f data
    let version := (previous.map (·.2.1)).getD 0 + 1
    last.set (some (key, version, result))
    return (version, result)
  return ⟨sample⟩

def Node.derive (upstream : Node α) (name : String) (f : α → IO β) : IO (Node β) :=
  cached name upstream.sample f

def Node.zipWith (left : Node α) (right : Node β) (name : String)
    (f : α → β → IO γ) : IO (Node γ) :=
  cached name (do
    let (i, a) ← left.sample
    let (j, b) ← right.sample
    return ((i, j), (a, b))) (fun (a, b) => f a b)

end NoemaShell.Computation
