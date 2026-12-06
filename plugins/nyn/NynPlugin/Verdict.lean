/-!
# `NynPlugin.Verdict`: the golden-render verdict rule (pure, audited)

The decision `render.compare` reports, moved out of the shell-importing `NynPlugin.Render` so that
the audit checks it like core code (WG-6273).  It is a function of counts and three flags; it does no
I/O and reads no environment.

The golden fixes the environment (world, shaders, scene, camera, size, warmup, drivers, GPUs and any staged
files the golden had).  The subject is the executable: the run's executable must carry an accepted Noema
provenance record naming its hash (WG-6330).  The flags say whether those checks failed:

* `envMismatch`: the run's environment differs from the golden's in a pinned field;
* `unpinned`: a golden field the comparison needs is absent or null;
* `subjectRefused`: the run's executable has no accepted provenance record, or the record names another hash.

* `identical` (exit 0) only when none of those holds, at least one pose was compared, and every golden pose is
  present and equal.
* `different` (exit 1) when a compared pose differs and none of the flags holds.
* `proved-nothing` (exit 2) otherwise.
-/
namespace NynPlugin.Verdict

/-- The verdict name and the process exit code for one comparison. -/
def verdictOf (compared different missing : Nat) (envMismatch unpinned subjectRefused : Bool) : String × Nat :=
  if envMismatch || unpinned || subjectRefused || compared == 0 then ("proved-nothing", 2)
  else if different > 0 then ("different", 1)
  else if missing > 0 then ("proved-nothing", 2)
  else ("identical", 0)

end NynPlugin.Verdict
