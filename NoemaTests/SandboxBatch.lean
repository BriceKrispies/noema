import NoemaShell.Sandbox

namespace NoemaTests

/-- For independent, read-only fixtures. Each launch gets its own sandbox.
Bound concurrency, wait for the group even on error, and return the results
in source order. Blocking launch calls need dedicated workers. -/
def sandboxBatch {α : Type} (cases : List α)
    (launch : α → IO NoemaShell.Sandbox.SandboxResult) :
    IO (Array (α × NoemaShell.Sandbox.SandboxResult)) := do
  let inputs := cases.toArray
  let mut checked := #[]
  for start in [:inputs.size:4] do
    let group := inputs.extract start (start + 4)
    let mut tasks := #[]
    for c in group do tasks := tasks.push (← IO.asTask (launch c) .dedicated)
    let mut results := #[]
    for t in tasks do results := results.push (← IO.wait t)
    for c in group, result in results do
      checked := checked.push (c, ← IO.ofExcept result)
  return checked

end NoemaTests
