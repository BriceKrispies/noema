/-!
# `NynPlugin.Verdict`: the golden-render verdict rule (pure, audited)

The decision `render.compare` reports, moved out of the shell-importing `NynPlugin.Render` so that
the audit checks it like core code (WG-6273).  It is a function of counts and two flags; it does no
I/O and reads no environment.

* `identical` (exit 0) only when every golden field is pinned, the run's environment agrees with the
  golden, at least one pose was compared, and every golden pose is present and equal.
* `different` (exit 1) when a compared pose differs and the environment agrees.
* `proved-nothing` (exit 2) otherwise.
-/
namespace NynPlugin.Verdict

/-- The verdict name and the process exit code for one comparison. -/
def verdictOf (compared different missing : Nat) (envMismatch unpinned : Bool) : String × Nat :=
  if envMismatch || unpinned || compared == 0 then ("proved-nothing", 2)
  else if different > 0 then ("different", 1)
  else if missing > 0 then ("proved-nothing", 2)
  else ("identical", 0)

end NynPlugin.Verdict
