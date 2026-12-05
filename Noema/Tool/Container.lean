import Noema.Tool.Wf
/-!
# Container tier: the argument vector of one run (WG-6277)

A `tool` object whose `tier` is `container image digest` runs its binary inside a pinned image.
This module is the *pure* half: it builds the argument vector of the container engine (podman)
for one run.  The shell (`NoemaShell.Container`) starts the engine, which is not inside the
AppContainer (the engine has to reach the WSL2 VM), and reads the result.

What the argument vector guarantees, whatever the tool and its values:
* the image is named by its digest and is never pulled (`--pull=never`);
* the container has no network (`--network=none`);
* the root filesystem is read-only; `/tmp` is a fresh tmpfs;
* the only host directory mounted is the run's work directory, at `/work`;
* the process count, memory and wall time are limited, and each process's CPU time is limited;
* the tool's arguments follow the image name as an argv list; nothing is shell text except the
  fixed script `containerScript`, whose only positional parameters are the in-image binary path,
  its SHA-256 (from the object) and then the arguments.
-/
namespace Noema.Tool

/-- Run inside the image before the tool: check the in-image binary's SHA-256 against the tool
object's, then replace the process with the binary.  The text is fixed; the variable parts are
positional parameters, so they reach the binary as argv entries and are never parsed by the shell. -/
def containerScript : String :=
  "b=$1; s=$2; shift 2; h=$(sha256sum \"$b\" | cut -c1-64); " ++
  "[ \"$h\" = \"$s\" ] || { echo \"noema: in-image binary hash differs from the tool object\" >&2; exit 126; }; " ++
  "exec \"$b\" \"$@\""

/-- One container run, fully determined by the tool object, the request and the shell's paths. -/
structure ContainerRun where
  /-- registry reference of the image, without digest -/
  image : String
  /-- SHA-256 of the image manifest (64 lowercase hex digits) -/
  digest : String
  /-- the run's work directory on the host (mounted at `/work`) -/
  work : String
  /-- absolute path of the binary inside the image -/
  binary : String
  /-- SHA-256 of that binary, from the tool object -/
  binarySha256 : String
  memoryMb : Nat
  /-- CPU seconds per process (`RLIMIT_CPU`) -/
  cpuSec : Nat
  /-- wall-clock seconds for the whole container -/
  wallSec : Nat
  /-- most processes and threads alive at once -/
  pids : Nat
  /-- size of the tmpfs mounted on `/tmp` -/
  tmpMb : Nat
  /-- container name (unique per run, so the shell can inspect the container after it exits) -/
  name : String
  env : List (String × String)
  /-- the tool's arguments: the argument template instantiated by `instantiate` -/
  argv : List String

/-- The image reference the run names: the image and its pinned digest. -/
def ContainerRun.ref (c : ContainerRun) : String := c.image ++ "@sha256:" ++ c.digest

/-- The engine's argument vector for the run. -/
def ContainerRun.args (c : ContainerRun) : List String :=
  ["run", "--rm", "--name", c.name, "--pull=never", "--network=none", "--read-only",
   "--cap-drop=all", "--security-opt=no-new-privileges",
   "--tmpfs", s!"/tmp:rw,size={c.tmpMb}m",
   "--memory", s!"{c.memoryMb}m", "--memory-swap", s!"{c.memoryMb}m",
   "--pids-limit", s!"{c.pids}", "--ulimit", s!"cpu={c.cpuSec}:{c.cpuSec}", "--timeout", s!"{c.wallSec}",
   "--volume", s!"{c.work}:/work:rw", "--workdir", "/work", "--entrypoint", "sh"]
  ++ c.env.flatMap (fun (k, v) => ["--env", s!"{k}={v}"])
  ++ [c.ref, "-c", containerScript, "sh", c.binary, c.binarySha256] ++ c.argv

/-- The container is removed when it exits: each run has a fresh filesystem and leaves none behind. -/
theorem container_removed (c : ContainerRun) : "--rm" ∈ c.args := by
  unfold ContainerRun.args
  simp only [List.mem_append, List.mem_cons, true_or, or_true]

/-- The run has no network: the engine is told so. -/
theorem container_no_network (c : ContainerRun) : "--network=none" ∈ c.args := by
  unfold ContainerRun.args
  simp only [List.mem_append, List.mem_cons, true_or, or_true]

/-- The root filesystem is read-only. -/
theorem container_read_only (c : ContainerRun) : "--read-only" ∈ c.args := by
  unfold ContainerRun.args
  simp only [List.mem_append, List.mem_cons, true_or, or_true]

/-- The image is never pulled during a run: it must already be present under its digest. -/
theorem container_no_pull (c : ContainerRun) : "--pull=never" ∈ c.args := by
  unfold ContainerRun.args
  simp only [List.mem_append, List.mem_cons, true_or, or_true]

/-- The tool's arguments are the tail of the vector, after the fixed script and its two
positional parameters: nothing of the caller's reaches the shell text. -/
theorem container_argv_suffix (c : ContainerRun) : c.argv <:+ c.args := by
  unfold ContainerRun.args
  exact List.suffix_append _ _

/-- A container tool has no host grants: no read roots, staged companions or pinned children, so
the image is the only code the run can execute. -/
theorem tierWf_no_host_grants {d : ToolDecl} {img dg : String} (hd : d.tier = .container img dg)
    (h : tierWf d = .ok ()) : d.readRoots = [] ∧ d.staged = [] ∧ d.children = [] := by
  unfold tierWf at h
  rw [hd] at h
  dsimp only at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · cases h
        · rename_i hr
          simp_all

end Noema.Tool
