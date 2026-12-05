import Noema
import NoemaShell.Sandbox
/-!
# Container tier: the shell's half (WG-6277)

A `tool` object with the tier `container image digest` runs its binary inside a pinned image.
The argument vector is `Noema.Tool.ContainerRun.args` (pure); this module starts the container
engine with it and reports the result in the sandbox's shape, so `NoemaShell.ToolRun` handles
both tiers the same way afterwards.

The engine is `podman` (on the PATH, or the path in the environment variable `NOEMA_PODMAN`).
It is started by the shell, a Windows process outside the AppContainer: the engine needs the
WSL2 virtual machine that hosts it, which the AppContainer cannot reach.  The engine's
processes then run in the container: no network, read-only root, only the work directory
mounted, the image's digest checked before the run (`--pull=never`).

One engine call per run (`run --rm`).  When the engine itself fails (exit 125) the image is
looked up, and an image that is not present under its digest is refused `imageMissing`.

Not guaranteed (see `docs/SECURITY.md`): the engine does not say which limit killed a container.
An exit code 137 that is not the wall timeout is reported as a memory and a CPU limit hit, both.
stdout and stderr are not size-capped while they are read.
-/
namespace NoemaShell.Container

open Noema Noema.Tool

/-- The container engine executable. -/
def engine : IO String := do
  return (← IO.getEnv "NOEMA_PODMAN").getD "podman"

/-- Is the image present locally under the pinned digest?  Its RepoDigests must name
`image@sha256:digest`. -/
def imagePresent (c : ContainerRun) : IO Bool := do
  let o ← IO.Process.output { cmd := ← engine, args := #["image", "inspect", "--format", "{{json .RepoDigests}}", c.ref] }
  return o.exitCode == 0 && (o.stdout.splitOn c.ref).length > 1

/-- Run the container.  The result has the sandbox's shape; an engine failure is reported as
`imageMissing` when the image is not present under its digest, else as `environment`. -/
def run (c : ContainerRun) : IO (Except Refusal Sandbox.SandboxResult) := do
  let t0 ← IO.monoMsNow
  let o ← IO.Process.output { cmd := ← engine, args := c.args.toArray }
  let t1 ← IO.monoMsNow
  if o.exitCode == 125 then
    -- the engine itself failed: nothing ran, so classify the failure
    if !(← imagePresent c) then return .error (.imageMissing c.ref)
    return .error (.environment s!"container engine failed: {o.stderr}")
  let killed := o.exitCode == 137
  let timedOut := killed && decide (t1 - t0 ≥ c.wallSec * 1000)
  return .ok { exitCode := o.exitCode, timedOut,
               memoryLimitHit := killed && !timedOut, cpuLimitHit := killed && !timedOut,
               stdout := o.stdout, stderr := o.stderr }

end NoemaShell.Container
