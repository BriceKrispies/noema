# Security: native execution

## Threat model

Noema may run a native executable (a tool, a compiled artifact, a model-produced
binary) that is **untrusted and may be hostile**. It must not read the user's
files, reach the network, start other programs, learn the user's environment, or
exhaust the machine. The only trusted components are the Noema launcher
(`NoemaShell/Sandbox.lean`, `ffi/noema_sandbox.c`), the operating system kernel and
the account that runs Noema.

## Policy: fail closed

`NoemaShell.Sandbox.launch` establishes every layer below before the child runs.
The child is created suspended and only resumed once it is inside the job object.
If any step fails (profile, ACL, staging copy, pipes, job, attributes, creation,
job assignment), `launch` returns an error containing "refusing to run" and the
program never executes. A grant whose ACE cannot be revoked afterwards is also
reported as an error. On any platform other than Windows `launch` returns
"sandbox not implemented on this platform; refusing to run". There is no
"unsandboxed" fallback and no configuration that weakens a layer; the network
policy type has the single constructor `none`.

## What each layer guarantees on Windows

- **AppContainer, no capabilities** (`CreateAppContainerProfile`, profile
  `noema.sandbox.v1`, launched with `PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES`).
  The process token is a low-box token whose only identity is the AppContainer SID.
  Without `internetClient`/`privateNetworkClientServer` there is no network,
  including loopback (loopback exemption is not granted). The user profile and
  libraries are not readable, because their ACLs name neither the AppContainer SID
  nor ALL APPLICATION PACKAGES.
- **Per-launch staged executable.** The executable is copied to a fresh directory
  under `%TEMP%` whose DACL gets a read+execute ACE for the AppContainer SID only.
  The directory and copy are deleted after the run. The executable must be
  self-contained (statically linked, or depending only on system DLLs readable by
  ALL APPLICATION PACKAGES); sibling DLLs are not copied.
- **Explicit directory grants.** Only directories listed in the config receive an
  inheritable ACE (read, or read+write+delete) for the AppContainer SID. The ACE is
  revoked after the run, which also removes it from files created inside. Grants
  must be existing directories and never a drive root.
- **Job object.** `KILL_ON_JOB_CLOSE` (nothing survives the launcher),
  `ACTIVE_PROCESS = 1` (no child processes; spawning fails with error 1816),
  per-process memory limit, per-process user CPU time limit, a wall-clock timeout
  enforced by the launcher (`TerminateJobObject`), `DIE_ON_UNHANDLED_EXCEPTION`,
  and UI restrictions (desktop, display settings, exit windows, global atoms,
  USER handles, clipboard, system parameters). The process is assigned to the job
  while suspended, so there is no unrestricted window.
- **Exact handle list.** `bInheritHandles = TRUE` but
  `PROC_THREAD_ATTRIBUTE_HANDLE_LIST` restricts inheritance to the three pipe ends
  (stdin, stdout, stderr). No other launcher handle is visible to the child.
- **Minimal environment.** The child receives only `SystemRoot` and
  `LOCALAPPDATA` (set to the staging directory). `CreateProcess` for an AppContainer
  fails with `ERROR_ENVVAR_NOT_FOUND` (203) when `LOCALAPPDATA` is absent, so a fully
  empty block is not possible; neither value reveals user data.
- **Output.** stdout and stderr are each capped at 16 MiB (excess is discarded).

Evidence: `scripts/sandbox-demo.sh` runs `tools/probe/probe.c` directly (every
operation succeeds) and through `launch` (reading profile files and a `.db`, loopback
and external TCP, spawning `cmd.exe`, reading `USERPROFILE`/`PATH`, writing outside
the grant are all denied; a write inside a read-write grant succeeds; limits trip).

## What is NOT guaranteed

- **A binary started outside the launcher is not sandboxed.** The protection is a
  property of `launch`, not of the executable.
- Kernel or driver vulnerabilities, AppContainer/job escapes, and attacks by
  another process running as the same user.
- Side channels (timing, cache, resource contention) and denial of service below the
  configured limits. The memory limit is per process; there is no limit on disk
  space written into a granted directory.
- Anything readable by ALL APPLICATION PACKAGES or by Everyone/Users with AppContainer
  access (for example `C:\Windows`, `C:\Program Files`, `C:\Users\Public` in some
  setups): the child can read it. Do not place secrets there. Named kernel objects
  and registry keys readable by AppContainers are likewise reachable.
- Files created in a granted directory by a hostile program are the program's
  output and must be treated as untrusted data.
- Linux/macOS: not implemented; `launch` refuses.
- Network other than `none`: not supported; there is no way to request it.
- Dependency DLLs of the executable (not copied) and executables that need a user
  environment.

## Native programs built by Noema (WG-6225)

`NoemaShell.NativeBuild` compiles a generated Lean module (`Noema.Backend.genLean`) into
`prog.exe`; `NoemaShell.NativeRun` runs it only through `launch`. Two layers then apply:

- **In-process authority.** Every `perform` goes through the pure
  `Noema.Backend.hostPlan`, which calls `Noema.Authority.authorize` on the effective
  authority (requested ∩ permitted ∩ granted) embedded in the program. A denial ends the
  run with the outcome `denied` ("authority denied: ...", exit code 12) before any host
  call. Network operations are refused even when authorized.
- **OS enforcement.** The runner grants the sandbox exactly the directories named by the
  effective filesystem capabilities (read kinds: read; write kinds: read+write) under the
  run's filesystem root, and no network. A program that bypassed its runtime would still
  be confined by the sandbox.

Trusted for native programs, in addition to the launcher: the Lean compiler and runtime,
the toolchain's C compiler and linker, and the runtime's host actions (`NoemaShell.Rt`).
Agreement of native results with the verified IR machine is tested
(`lake exe noemanativetest`), not proven.

## Render server events pipe

`render.poses` in mode `serve` (`scripts/render-serve.ps1`) runs the renderer inside the sandbox
in its `--serve` mode, which reads step events from a named pipe. The default DACL of a named pipe
excludes AppContainer tokens, so the supervisor creates the pipe `\.\pipe\noema-rserve-<pid>` with a
DACL naming only the owner, SYSTEM and the AppContainer SID of the `noema.sandbox.v1` profile, the
last with read access only (no write, no other pipe). The sandboxed process receives no inherited
handle for it; it opens the pipe by name. Its other grants are unchanged apart from write access to
the per-run server instance directory and output directory. Checked without the renderer by a
stand-in server running through `Sandbox.launch`, which opened the pipe, read it and wrote its
instance and output directories.


## Checking Lean proof evidence (WG-6238)

`Evidence.leanTerm` is checked by `evidence.check` (`NoemaShell/ProofCheck.lean`, pure half
`Noema/Evidence/Obligation.lean`). The proof text is untrusted input to the pinned Lean elaborator
and kernel; the result is `proven` only if all of the following hold.

**Isolation.** `lean.exe` of the toolchain pinned by `lean-toolchain` (path, SHA-256 and `--version`
recorded in the result) runs through `Sandbox.launch`: AppContainer without capabilities, no
network, Job Object with memory/CPU/wall limits, an environment of `LOCALAPPDATA`, `SystemRoot` and
`LEAN_PATH` only. Read grants: the toolchain's `lib/lean` and Noema's `.lake/build/lib/lean`.
Write grant: only the fresh directory `out/evidence/<nonce>` holding the input file. The four
runtime DLLs are staged, never granted. (This added an `env` list to `SandboxConfig`; the names
`LOCALAPPDATA` and `SystemRoot` stay reserved.)

**The statement cannot be altered by the proof text.** The file is generated:
`import Lean; import Noema; theorem noema_obligation : <statement> := by ( <proof> )` followed by a
trailer. The statement is a function of the obligation (`Obligation.statement`), spliced by us.
Four independent layers:
1. *Token restriction.* Before Lean runs, the proof and the obligation text must contain no `#`,
   no comment opener (`--`, `/-`), no `«»`, and no token (also as a dotted component) among
   `forbiddenTokens`: `theorem axiom def instance abbrev example opaque structure inductive class
   mutual variable universe namespace section end open import export attribute set_option macro
   macro_rules syntax elab notation run_cmd initialize deriving noncomputable unsafe partial private
   local scoped extern implemented_by sorry admit native_decide` and more. So the proof cannot start a
   command that declares, redefines, opens, imports, runs code or changes options.
2. *Positional containment.* The proof sits inside `( ... )` on lines of its own, below a fixed
   theorem header; the closing parenthesis is on its own line, so a comment cannot hide it.
3. *The trailer re-checks, independently of what the proof did.* A `run_cmd` (no persistent
   declaration) prints, tagged with a 128-bit random nonce chosen after the proof was received:
   `statement-ok` iff `noema_obligation` is a theorem whose type is structurally equal to a fresh
   elaboration of the statement text in the final environment (`statement-mismatch` otherwise, for
   example if a macro changed how it elaborates); every declaration of the file whose root is not
   `noema_obligation` (`extra`, for example a smuggled axiom or definition); and the axioms of
   `noema_obligation` via `collectAxioms` (what `#print axioms` reports). The proof never sees the
   nonce and has no way to print.
4. *Acceptance reads only trusted evidence.* `Noema.Evidence.judge` accepts only with exit code 0,
   no `sorry` report (`declaration uses sorry`, or `sorryAx` among the axioms), no `error:`, exactly
   one nonce-tagged `statement-ok`, exactly one nonce-tagged axioms line, no `extra` line, and axioms
   within `propext`, `Classical.choice`, `Quot.sound`. Text the proof manages to print can only add
   refusal triggers; it cannot supply the nonce-tagged lines. If the proof swallows the trailer
   (an unterminated string, for example) the markers are missing and the result is `checker-failure`.

Layers 3 and 4 are exercised, on texts layer 1 would stop first, by the `filter: false` fixtures in
`examples/evidence/` (run `lake exe noema-evidence-test`).

**Trusted:** the Lean elaborator and kernel (`lean.exe` and `libleanshared*.dll` of the pinned
toolchain), Noema's built oleans (the statement means what the library says; the result records the
SHA-256 of `Noema.olean`, not of every module), the sandbox, and `Noema.Evidence.judge`.

**Not guaranteed:** `proven` here means "Lean's kernel accepted a proof of that statement text", not
that the statement is what the caller meant; the result carries the statement and its hash so the
caller can compare. Resource limits can only produce refusals. Building the oleans is not part of the
check (they must exist: `lake build Noema`).


## External tools (WG-6239)

`tool` objects (`docs/SPEC.md` section 4) let a compile pipeline name external programs (a C
compiler, a linker, `spirv-val`) as data and request runs through the `host.tool.run` effect.

**Trust argument.** The tool *binary is trusted by hash*: the object pins its SHA-256, and the
runner reads each declared candidate location, hashes the bytes it read (pure
`Noema.Hash.sha256`) and runs only bytes whose hash equals the object's. The bytes that were
hashed are the bytes written to a private directory and launched (no check-then-use gap on the
original path); companion files (DLLs) are checked the same way. A file with another hash is the
structured refusal `binaryMismatch`; nothing is started. What the hash does *not* give: that the
tool is correct, or free of behaviour the sandbox does not contain; whoever writes the `tool`
object decides which binary to trust, and that object is part of the trusted base of any result
that depends on it.

**Authority.** Running is the host effect `host.tool.run`, decided by the same pure `authorize`
as every host effect: effective = requested inter permitted inter granted, default deny (no
grant, no run), a grant scoped to a tool id admits that tool only. The operator's `--permit` must
also name `host.tool.run`; a caller's grant alone does nothing.

**Isolation.** The tool runs through `Sandbox.launch` (AppContainer without capabilities, no
network, Job Object with the object's memory/CPU/wall limits, exact handle list). Grants are exactly
the fresh work directory (read/write; inputs are written there from blobs first) and the object's
declared read-only roots; its environment is the object's `env`. Outputs are read back only from
paths named by output holes, confined to the work directory (resolved path checked), size-capped,
hashed and stored content-addressed under `out/tools/blobs/<sha256>`; an input may also reference
such a blob by its hash, which is re-verified on use.

**No argument injection.** The command line is built only by `Noema.Tool.instantiate` from the
declared templates (see SPEC): the argument count and every literal come from the object, a
caller value passes only through a typed hole, and the process gets an argument vector (no shell).
A string hole with charset `any` is the one way a tool author can allow free text.

**Limitations (recorded, not hidden).**
* The Job Object allows one process: a driver that spawns children (a compiler driver running a
  separate linker, `gcc.exe` spawning `cc1`/`as`) fails. Single-process tools work: GCC's `cc1.exe`
  and GNU `as.exe` run (the demo compiles C to assembly to a COFF object).
* **LLVM tools (clang, lld, llvm-*) cannot start in this AppContainer on this machine.** They call
  `GetFinalPathNameByHandle` with a DOS volume name on their own executable at startup; in the
  AppContainer this returns access denied (`NT`/path-only names work) because the root of `C:` carries no
  ACL entry for application packages, and widening it needs administrator rights. They exit 1 with
  `<exe>: permission denied`. The tool object, its hash check and the sandbox launch all work for
  clang (`examples/rpc/tool-clang.jsonl`, last step); only the tool's own startup fails. Running
  clang needs either that ACL change on the machine or a different sandbox tier, which is a
  security decision, not taken here.
* `host.tool.run` from a program is brokered by the shell driving the verified IR machine
  (`brokerRun`); the sandboxed native executable cannot start processes. Other host effects of
  such a run go to the pure model host (console buffer, in-memory files), not the real system.
* The tool id must be a valid single path component (it is the scope subject).
* Read roots and binary locations are machine paths inside the object; the read roots must be
  directories the sandbox can be granted (ones the user owns).

## Primitives as data (WG-6240)

A `primitive` object adds an operation to a program without touching the kernel. What is
trusted, and what is not:

* **The reference definition is the semantics, and it is checked like any definition.** The
  reference machine never runs a fast path; the kernel's view of a primitive object is its
  reference body (`Snapshot.toProgram_lowerPrims`). So registering a primitive cannot break type
  safety or any kernel theorem; a wrong fast path can only make a *backend* disagree with the
  reference machine.
* **A fast path is trusted exactly as far as its agreement evidence is.** The compiled program is
  always a plain definition program accepted by the checker (`specializeChecked_typed`); what
  the substitution preserves *semantically* is what the evidence says.
  * `proven`: a Lean proof of `∀ args, fast args = reference args` checked by `evidence.check`
    (the pinned Lean in the OS sandbox, `Noema.Evidence.Obligation.primAgree`). The statement is
    text written by the author in terms of `Noema.Prim.eval`; the checker does **not** derive it
    from the reference body or the fast path. The gate therefore also runs a kernel differential
    probe over boundary values (zeros, ones, extremes, ±0, ±inf, NaN, subnormals) between the
    kernel primitive and the reference definition run on the reference machine, which refuses a
    proof about a different function; it is not a proof that the statement describes the body.
    The Lean checker, its toolchain and `Noema.olean` are trusted as in "Checking Lean proof
    evidence".
  * `bounded-verified` (tested / differential): agreement on the listed inputs only, checked by
    the reference machine; says nothing about other inputs.
  * `assumed`: a recorded claim, never checked; refused for fast paths by the default commit
    policy.
* **Who can attest.** `CommitPolicy.primAttested` is set only by the shell, per request, from the
  sandboxed checker's verdict on the proofs that very request carries, and cleared afterwards. A
  caller cannot supply it; the pure core alone never admits a `proven` fast path
  (`admission_proven_attested`).
* **Two policies, two decisions.** The commit policy decides what evidence a *commit* accepts for
  a fast path; the operator's `--prim-accept` (default `proven` only) decides what evidence lets a
  *backend* use it. `bounded-verified` evidence is therefore committed but compiled as the
  reference definition unless the operator opts in. Wasm always compiles reference definitions.
* **Foreign and intrinsic fast paths** add their own trust (the foreign symbol is trusted code, an
  intrinsic is backend code) and cannot carry differential evidence, as the reference machine
  cannot run them; no backend substitutes them today.
