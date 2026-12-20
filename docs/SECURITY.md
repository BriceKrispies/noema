# Security: native execution

## Threat model

Noema may run a native executable (a tool, a compiled artifact, a model-produced
binary) that is **untrusted and may be hostile**. It must not read the user's
files, reach the network, start other programs, learn the user's environment, or
exhaust the machine. The only trusted components are the Noema launcher
(`NoemaShell/Sandbox.lean`, `ffi/noema_sandbox.c`), the operating system kernel and
the account that runs Noema. A tool object that runs in the container tier adds the
components listed in "Isolated toolchain tier (WG-6277)": the container engine, the WSL2
virtual machine that hosts it, and the pinned image.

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

- **AppContainer, one profile per launch** (`CreateAppContainerProfile`, profile
  `noema.sbx.<pid>.<process-creation-time>.<atomic-sequence>` or, when the caller names it, `noema.run.<unique>` whose SID is reported
  by `Sandbox.profileSid` before the launch; deleted after the run; launched with
  `PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES`; WG-6268, WG-6275). Because the SID is unique to the launch, the
  ACEs it receives on grant directories are never shared: revoking them (`REVOKE_ACCESS` removes every
  ACE of a SID) cannot take access from a concurrent launch, so launches may run in parallel.
  The process token is a low-box token whose only identity is the AppContainer SID.
  It has no capabilities, with one optional exception: a launch that asks for a persistent staged tree
  (`SandboxConfig.stageCap`, see "Persistent staged tree") carries that tree's private capability SID.
  A launch with tree grants (`Grant.tree`, see "Tree grants") also carries one capability SID per tree it asked
  for, at most four.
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
  must be existing directories and never a drive root. Editing a DACL is read-modify-write, so every
  edit (grant, revoke) runs under one named mutex (`Local\Noema.Sandbox.AclEdit.v1`); without it two
  launches editing the same directory lost one another's ACE. Cost note: an inherited ACE is propagated
  to every file below the directory, about 0.25 ms per file; do not grant a directory with thousands of
  files per launch (see the persistent staged tree).
- **Crash journal and cleanup** (WG-6268). Before changing anything a launch writes
  `%LOCALAPPDATA%\Noema\sandbox\pending\<profile>.txt` (owner pid and process creation time, the
  staging directory, each granted directory) and removes it once the ACEs are revoked, the staging
  directory is deleted and the profile is dropped. A launch that dies (the host is killed) leaves its
  journal; the next launch, or `noema sandbox cleanup` (prints `{"finished":N}`), finishes it for every
  journal whose owner process is gone: revokes the dead profile's ACEs, deletes the `noema-sbx-*`
  staging directory and the profile. A journal whose owner is still running is left alone. A launch
  whose own cleanup fails reports an error and keeps its journal.
  The revoke of a dead profile's ACE happens only where the granted directory still carries an ACE for that
  SID: the DACL is read first, and an object without one is not written at all (a write would propagate to
  every file below it, even though nothing needs removing). A revoke is read back and counts as done only
  when the ACE is gone. A revoke that fails, or leaves its ACE, is recorded in the journal as an
  `F <path> <reason>` line. Launches leave such a journal alone, so a stuck journal does not cost every launch
  a retry. `noema sandbox cleanup` retries each one once, prints every revoke that still fails to stderr
  (`sandbox cleanup: revoke still failing: <journal>: <path>: <reason>`) and exits 1 if any remain (WG-6284).
- **Tree grants** (WG-6713). A large read-only input that the caller owns and keeps changing (a codebase being
  ingested, with its `node_modules`) cannot be staged, and a per-launch grant on it is slow: Windows propagates
  the inheritable ACE to every file below the directory, and the revoke propagates again (on the Angular checkout
  with its 1.8 GB of dependencies, one launch of the layer-1 exporter took 102.7 s of wall for 12.2 s of CPU, see
  `docs/perf/WG-6711-angular-ingest.md`). A tree grant (`Grant.tree`, modes `R` read+execute and `D` read only;
  `noema-sandbox-demo --grant-tree-r|--grant-tree-d DIR`; `sandboxed.sh --ro-tree DIR`) gives the access to a
  capability SID derived from the mode and a hash of the directory's full path (`noema.tree.<mode>.<hash>`) instead
  of the launch's AppContainer SID. The ACE is written once and recorded in
  `%LOCALAPPDATA%\Noema\sandbox\trees\<capability>.txt`; every later launch that asks for the same tree carries
  the capability in its token and changes no ACL. A named mutex serializes the record and root ACL checks,
  grant and explicit revoke for both modes of that tree across processes and sessions. Reuse requires
  exactly one explicit allow ACE for the capability with the requested rights and inheritance to files
  and directories. A missing ACE is restored. An unexpected ACE for the capability or an unsupported
  ACE type on the root refuses the launch. The record is written before the ACE and marked done only
  after checking the root again. The next launch repeats an interrupted grant in full.
  - Tree grants identify a mutable directory by path. Moving a directory or file can preserve its ACL,
    so revoke before moving or repurposing a granted tree. The root check does not validate descendant
    ACLs or pin a build generation. Only launches requesting a tree receive its capability, and an AppContainer
    process cannot add a capability to its own token (the same property the staged trees rely on). Tree grants
    are read-only: `Sandbox.launch` refuses a tree grant with write access, and writes stay per-launch grants
    with their journal and revoke.
  - What changes is how long the ACE stays: until `noema-sandbox-demo --tree-revoke DIR` (`Sandbox.treeRevoke`),
    which removes the capability's ACEs from the directory and everything below, reads the result back and
    deletes the record; `--tree-list` (`Sandbox.treeList`) prints every recorded tree grant. A tree grant is
    never revoked by the launches themselves, so concurrent launches of the same tree never take access from one
    another.
- **Persistent staged tree** (WG-6266). A large read-only input that every launch needs (the Lean
  toolchain's `.olean` files, about 230 MB in 10,000 files) is copied once into
  `%LOCALAPPDATA%\Noema\sandbox\stage\<key>` (`key` = hash of the pinned `lean.exe` hash and version)
  by `ProofCheck.ensureStage`. The directory has one permanent read+execute ACE for a private capability
  SID (`DeriveCapabilitySidsFromName`, name `noema.stage.toolchain.v1`, which no system object refers
  to), set once with `Sandbox.prepareStage` before the files are copied so that they inherit it. A launch
  that sets `stageCap` has that capability in its token, so it reads the tree with no per-launch ACL
  change (granting the toolchain `lib/lean` directly cost 4 s per launch). No caller grants the installed
  toolchain or the MinGW installation directly any more: the evidence runner's timing (`noema-evidence-test`)
  uses the staged tree too, and the gcc tool objects grant their own user-owned copy of the headers and
  libraries (`readRoots`), never the installation (WG-6284). The ACE is never revoked, so
  it cannot race; the tree is a private copy that the AppContainer can only read. The copy is built in a
  sibling directory and renamed into place. Before first use in a process the tree is compared with its
  manifest (every file's relative path, size and modification time; no extra file); a mismatch moves it
  aside and rebuilds it. The manifest is not a content hash: hashing 230 MB per process in Lean costs
  more than it saves, and the original toolchain files it replaces were never hashed either (only
  `lean.exe` is).
- **Job object.** `KILL_ON_JOB_CLOSE` (nothing survives the launcher),
  `ACTIVE_PROCESS = maxProcs` (default 1: no child processes; spawning fails with error 1816;
  more only for pinned process trees, see "Process trees" below), no breakaway
  (`BREAKAWAY_OK` and `SILENT_BREAKAWAY_OK` are never set), memory and user CPU time limits
  both per process and for the whole job, a wall-clock timeout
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
- **Output.** stdout and stderr are each kept up to 256 MiB. A run that writes more, or whose output is not drained
  after its job ends, is refused by name (`sandbox.output-limit`, an error from `launch`; `noema-sandbox-demo` prints
  `LAUNCH-ERROR` and exits 3): output is never handed back cut short (WG-6742). The child is not blocked meanwhile;
  the launcher keeps draining and discarding.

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

## Isolated replay of self-contained tools (WG-7197)

`Sandbox.Stages.run` takes a supervisor's frozen pins and an independent host
observer. It gives each process its own fresh profile and staging directory,
no directory grants, persistent capabilities, child processes, command-line
arguments or private writable temp. The environment consists of the two
launcher variables and `NOEMA_JOURNAL=off`. The shell passes the pinned image
bytes directly to the launcher. The launcher creates `replay.exe`, reopens it
without sharing write or delete, checks link count, attributes and every byte,
and holds the handle through job teardown.

| Process | Standard input, in order | Standard output |
|---|---|---|
| Renderer with linked reader and writers | Pinned generation projection | Rendered source bundle |
| Builder with linked toolchain | Renderer output | Executable bytes |
| Freshly built executable, checked against the product pin | Pinned verification input | Observed result |
| Comparator | Source bundle, executable, observed result, pinned reference bundle | UTF-8 bytes of `equal` on agreement |

The transport encodes each input as one lower-case hex line and the single
output as lower-case hex without a newline. The trusted supervisor supplies
an authority fingerprint and independent verifiers for the policy and the
observer's authenticated receipts. The policy must bind the four distinct
images, three distinct input roles and the approved runtime inventory. The
seven role hashes must be mutually distinct and absent from the inventory.
Each image pins its ordered reads, including repetitions, within that inventory.
Every inventory entry identifies a file by final local drive path, volume,
128-bit file ID and content hash. The observer must check those values on the
opened file and report aliases, reparse points and multiply linked files.

The observer arms before launch with a challenge that binds the full policy,
fresh run ID, stage, fresh AppContainer SID and exact input stream digest.
It must attribute every event to the observed process, read its actual token
SID, cover the entire process lifetime, archive refusals and report event loss.
Its authenticator must cover every history field, including the challenge,
PID and creation time, ordered events, completeness and loss count. The
launcher independently obtains the PID and creation time from the suspended
child. Each stage checks that identity, token SID, image, all three stream
digests, exit code and ordered runtime reads. Any attempted child creation,
network use, alias, write, denial or unclassified access invalidates the run,
even when the executable exits successfully.

The ordinary journal and AppContainer do not supply this observation.
No host observer or authentication backend is bundled. Without an observer
the entry point refuses before launch. The supervisor must authenticate the
collector independently and reject stale or incomplete evidence. Synthetic
history checks exercise only the structural checker. This protocol
does not run a directory-based compiler or certify the repository build.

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

**Run-time inputs (WG-6261).** An entry `A -[E]-> τ` gets its argument from the caller of
`exec.native` (`input`: a value object of the revision or inline data), checked against `A`
by the pure `DataVal.check` before launch. The shell writes the compact encoding, as hex, on
the first line of the child's standard input; the runtime decodes it with the pure decoder and
fails the run on malformed input. No capability is involved and no directory is granted: the
caller chose the data exactly as it chose the program, the program cannot name or open
anything to obtain it, and the effective authority (requested ∩ permitted ∩ granted) is the
same with or without an input. The decoder is total and bounded by the input length.

## Render server events pipe

`render.poses` in mode `serve` (`plugins/nyn/scripts/render-serve.ps1`) runs the renderer inside the sandbox
in its `--serve` mode, which reads step events from a named pipe. The default DACL of a named pipe
excludes AppContainer tokens, so the supervisor creates the pipe `\.\pipe\noema-rserve-<pid>` with a
DACL naming only the owner, SYSTEM and the AppContainer SID of this run's profile, the last with read
access only (no write, no other pipe). There is no fixed shared SID: the supervisor picks a profile name
unique to the run, `noema.run.<pid>.<ticks>`, and asks the launcher for its SID before anything runs
(`noema-sandbox-demo.exe --profile-sid <name>`, which is `Sandbox.profileSid`; it derives the SID from the
name and creates nothing). The launch then runs with `--profile <name>` (`SandboxConfig.profile`): the
launcher creates that profile, which must not already exist (a name in use is refused, so two launches
never share a SID), and deletes it after the run like any other profile. A caller's name must match
`noema.run.<unique>` ([A-Za-z0-9._-], at most 47 characters after the prefix); any other name, such as
the retired `noema.sandbox.v1`, is refused before anything is created. The sandboxed process receives no
inherited handle for the pipe; it opens the pipe by name. Its other grants are unchanged apart from write
access to the per-run server instance directory and output directory.
Checked without the renderer: `render-serve.ps1 -PipeProbe` runs `tools/probe/probe.c` (`probe pipe <name>`,
a stand-in that only opens the pipe) through `Sandbox.launch` with the run's profile; the supervisor reports
`SHUTDOWN probe-connected`, so the pipe opened inside the sandbox under that SID (`scripts/sandbox-demo.sh`
has this check).


## Golden gate integrity (WG-6271)

A golden comparison is only evidence if the run it judges is the run that was made, of the exe that was
claimed, in the environment that was pinned. Four rules make that checkable:

- **Run-bound verdict.** `render.compare` takes the run directory of a `render.poses` result (`run`), not a
  directory of PNGs and an environment file. The harness writes `result.json` in the run directory with
  `producedBy` (`harness:render`), `runDir` (the run directory's realPath), the PNG names and SHA-256, the
  environment record, and a `seal` (SHA-256 of the record's rendering without the seal). `readRecord` accepts
  only a record whose seal, producer and run directory all match. The comparison re-hashes the run's PNGs and
  refuses the run if one differs from its record. So copied golden PNGs are refused (no record), a copied record
  is refused (it names another directory), and an edited record breaks the seal. Negative fixtures:
  `noema-nyn-render-test`.
  The seal is tamper evidence, not authentication: whoever can write the run directory can compute a seal. The
  trust boundary is the account that owns the run directory.
- **Pinned harness and nyn-built executables.** `plugins/nyn/pins/render.json` holds the SHA-256 of the sandbox
  launcher (`noema-sandbox-demo.exe`) and of the supervisor (`render-serve.ps1`). `render.poses` refuses to run
  unless both are the pinned files; after a review, `plugins/nyn/scripts/pin-render.ps1` re-pins them. The same
  file lists the executables known to be built by nyn (the golden-1 `nemora_render.exe` and `nemora_kernels.exe`).
- **Noema-built gate.** `render.poses` runs an executable only if it passes `noemaBuiltGate` (unless the call
  sets `requireNoemaBuilt: false`): its hash is not in the nyn-built list, and `<exe>.provenance.json` beside it
  says `builtBy: "noema"`, names an `artifact`, and names the executable's own SHA-256. The provenance record is
  a claim checked against the repository's list, not a signature; the Noema build that writes it is the work of
  WG-6235 (P4) and is not in this change. Negative fixture: the golden-1 hash is refused even with a Noema claim.
- **The golden fixes the environment; the executable is the subject (WG-6330).** The golden's environment
  (`worldFiles`, `worldFileCount`, `sceneSha256`, `ncamSha256`, `size`, `warmup`, `gpus`, `driverFiles`, the shader
  directory, and `stage` when the golden lists staged DLLs) must be pinned (not absent or null) and must agree with
  the run's record, or the comparison is `proved-nothing`. The run's executable is not compared with the golden's
  hash. Instead the run's record names the executable (`exe`), the file on disk must have the hash the run recorded,
  and `<exe>.provenance.json` must be an accepted Noema record for that hash (`noemaBuiltGate`). Without that,
  `proved-nothing` with the reason listed in `reasons`. `identical` also needs every golden pose present and equal.
  `plugins/nyn/examples/render/golden1.env.json` pins what the golden-1 inputs say; its `gpus` and `driverFiles`
  were copied from the first harness run that recorded them (out/render/3), not from the golden-1 capture.

The GPU name and driver version are read with `Win32_VideoController`, the display driver files with
`InstalledDisplayDrivers`. These are what the machine reports; they pin the run to a driver only as far as the
operating system reports it.

## Input-side trace replay (WG-6271)

A recorded host trace is replayed by feeding the executable its recorded responses and comparing the commands it
emits with the recorded stream. The protocol and verdicts are in `NoemaShell/Replay.lean` and in
`docs/plugins.md` ("Trace replay"). What the sandbox adds: the trace file is never granted to the executable
(a trace inside a read grant is refused before launch), its input arrives on stdin only, its stdout is capped at
256 MiB (beyond it the run is refused, never truncated), and a non-zero exit or a limit hit refuses the run. Count and stream hash come from the bytes the
executable wrote. `noema-replay-test` runs three stand-ins: one that computes its commands (replayed), one that
echoes its input (divergent at step 0, command 0), and one that tries to read the trace (refused, the open is
denied). The result is about the recorded stream only; it says nothing about the executable beyond that trace.

## Checking Lean proof evidence (WG-6238)

`Evidence.leanTerm` is checked by `evidence.check` (`NoemaShell/ProofCheck.lean`, pure half
`Noema/Evidence/Obligation.lean`). The proof text is untrusted input to the pinned Lean elaborator
and kernel; the result is `proven` only if all of the following hold.

**Isolation.** `Sandbox.launch` runs the pinned Lean checker in an AppContainer with no network
and a Job Object with memory, CPU and wall limits. The result records the path, SHA-256 and
`--version` of the `lean.exe` selected by `lean-toolchain`. The four runtime DLLs are staged.
The sandbox reserves `LOCALAPPDATA` and `SystemRoot` and sets `NOEMA_JOURNAL=off`. The checker
adds only `LEAN_PATH` to this environment.
Only the fresh `out/evidence/<nonce>` directory receives a per-launch write grant.

**Library access (WG-7197).** Single and batch checks carry the staged toolchain capability.
The resolved `.lake/build/lib/lean` gets a read and execute grant for the launch's own SID.
Cleanup revokes that grant. The checker reads the live build through `LEAN_PATH`, so the
operator must keep the build and toolchain stable during checks. A path-based tree capability
could also cover files moved out of an earlier build. Proof checks never request that capability.
To remove an earlier persistent grant, stop checks and run `noema-sandbox-demo --tree-revoke DIR`
with the resolved directory shown by `--tree-list` before moving the tree.

**Batches (WG-6266).** `ProofCheck.checkMany` checks several obligations in one sandboxed process, the
driver `noema-lean-batch` (`NoemaShell/LeanBatch.lean`): it imports `Lean` and `Noema` once and
elaborates each generated file from that same immutable `Environment`, so one file's declarations,
macros, axioms and instances cannot reach another's. Each file's output is judged by the same `judge`
with its own nonce. The files of a batch share a process, so they must come from one trust domain (a
file that escaped the token filter could read the process and the other files); production
`evidence.check` still uses one process per obligation. A batch that hits a limit or answers in the
wrong shape is redone one obligation at a time. `noema-evidence-test --compare` runs every fixture both
ways and diffs the verdicts. Verdicts are also remembered per process, keyed by statement, proof,
filter, limits, toolchain hash and version, `Noema.olean` hash and checker version; only proven results
and refusals that come from the text are kept.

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
* A tool object with `maxProcs` 1 (the default) allows one process: a driver that spawns children
  fails. A driver that must (MinGW `gcc.exe` runs `cc1`, `as`, `collect2`, `ld`) declares
  `maxProcs` and pinned `children`; see "Process trees (WG-6245)".
* **LLVM tools (clang, lld, llvm-*) cannot start in this AppContainer on this machine** (the
  container tier below runs them instead). They call
  `GetFinalPathNameByHandle` with a DOS volume name on their own executable at startup; in the
  AppContainer this returns access denied (`NT`/path-only names work) because the root of `C:` carries no
  ACL entry for application packages, and widening it needs administrator rights. They exit 1 with
  `<exe>: permission denied`. The tool object, its hash check and the sandbox launch all work for
  clang (`examples/rpc/tool-clang.jsonl`, last step); only the tool's own startup fails. Running
  clang needs that ACL change on the machine, or the container tier (WG-6277, above), which runs
  clang from a pinned image; the AppContainer ACL was left as it is.
* `host.tool.run` from a program is brokered by the shell driving the verified IR machine
  (`brokerRun`); the sandboxed native executable cannot start processes. Other host effects of
  such a run go to the pure model host (console buffer, in-memory files), not the real system.
* The tool id must be a valid single path component (it is the scope subject).
* Read roots and binary locations are machine paths inside the object; the read roots must be
  directories the sandbox can be granted (ones the user owns).

## Isolated toolchain tier (WG-6277)

Some toolchains cannot start in the AppContainer (LLVM, see "External tools"). A `tool` object
with the tier `container <image> <digest>` runs its binary inside a pinned container image
instead. The tier is general: the object names the image, the binary path inside it and the
binary's SHA-256; nothing in the core knows a particular toolchain. The first image is
`mstorsjo/llvm-mingw` (clang 23 for `x86_64-w64-mingw32`, MinGW-w64 headers and libraries),
pinned by the manifest-list digest `069f854f06ad67c965ae0760a3f183787572bf8c4e177d33ca413bbf36779475`
(`scripts/toolchain-image.sh`).

### Comparison and decision

Two ways were compared. Both were judged on the same questions: is each run's filesystem fresh,
is the network off per run, is the host filesystem invisible, is the image pinned, and what does
the run leave behind on the machine.

| | (a) podman container in the existing WSL2 machine (chosen) | (b) dedicated WSL2 distro imported from a pinned rootfs |
|---|---|---|
| Fresh filesystem per run | yes: `run --rm` from an image; the writable layer is discarded | no: a distro's disk persists; a fresh run needs a re-import or a snapshot per run |
| Network per run | `--network=none`: the container gets its own network namespace with only loopback (tested: `/proc/net/dev` lists only `lo`) | the VM has one network shared by every distro; per-run isolation would need `unshare -n` inside the distro (not tested here) |
| Host filesystem | only the bind mount of the run's work directory; `/mnt`, `/Users` absent in the container (tested) | `C:` is visible unless the new distro's `/etc/wsl.conf` disables automount (a setting of that distro, not tested) |
| Read-only root | `--read-only` per run (tested: writes to `/` fail) | a property of the distro's disk, set up once |
| Capabilities | `--cap-drop=all`, `no-new-privileges` (tested: `CapEff` 0) | root inside the distro unless configured |
| Image pin | the engine runs `image@sha256:<digest>` with `--pull=never`; the shell checks the digest in the local store | the rootfs tarball's sha256 at import; the state after import is mutable |
| Footprint on the machine | the podman machine that was already installed; one cached image; no new distro, no global WSL config | a new distro and VHD under `%LOCALAPPDATA%\Noema\wsl`, plus a rootfs download |
| Per-run start cost | about 0.9 s (measured, below) | not measured |

**Decision: (a), podman.** Its isolation is enforced per container by the engine, not by a
configuration that has to be kept right in a long-lived distro, and each run starts from the
immutable image. It reuses the podman machine that was installed, so no distro and no WSL
configuration was created. Option (b) remains possible for a toolchain that needs a persistent
environment; it would be a second engine behind the same tier.

### Design

* **Object.** `ToolDecl.tier : ToolTier` (`appContainer` by default, the old behaviour; a
  `container image digest` tier). The canonical encoding has a trailing tier field
  (`decToolDecl_enc` is still a round trip). The JSON codec always writes a `tier` key and reads
  an absent one as `appContainer`, so objects written before this change still load.
* **Well-formedness** (`Noema.Tool.tierWf`, checked by `Check` with the rest). The digest is 64
  lowercase hex digits. `paths` names exactly one absolute path inside the image, with no `..`.
  A container tool has **no host read roots, staged companions or pinned children**: the image,
  pinned as a whole, is the only code its run can execute (`tierWf_no_host_grants`).
* **Authority.** Unchanged. A run needs `host.tool.run` granted for the tool's identity, and the
  operator's `--permit`; default deny (`tool_default_deny`, `grant_denies_other_tool`).
* **The argument vector** (`Noema.Tool.ContainerRun.args`, pure). It is built from the same
  `instantiate` result as the AppContainer tier: literals and typed holes, no shell string. The
  engine runs `sh -c <containerScript> sh <binary> <sha256> <argv...>`. `containerScript` is a
  fixed text: it computes `sha256sum` of the in-image binary, compares it with `<sha256>`
  (exit 126 and nothing started on a difference), then `exec`s the binary with the tool's
  arguments. The caller's values reach the binary only as argv entries
  (`container_argv_suffix`). The argument vector always contains `--network=none`,
  `--read-only`, `--pull=never` and `--rm` (`container_no_network`, `container_read_only`,
  `container_no_pull`, `container_removed`).
* **Brokering.** The shell (`NoemaShell.Container`) starts `podman` as a Windows process. It
  cannot run inside the AppContainer: the engine has to reach the WSL2 virtual machine. The
  engine name is `podman` on the PATH, or `NOEMA_PODMAN`.
* **Image.** The run names `image@sha256:<digest>` with `--pull=never`. A run never pulls. If the
  engine fails (exit 125) the shell asks whether the image is present under that digest; if not,
  the result is the refusal `imageMissing`, and `scripts/toolchain-image.sh pull` is the step that
  fetches it (the only network use in the tier).
* **Inputs and outputs** move only through the run's work directory, mounted at `/work`
  read-write and nothing else. Input paths are `/work/<path>` in the arguments. Outputs are read
  back from the host side with the same confinement and size cap as the AppContainer tier and
  stored content-addressed.
* **Limits.** Memory (`--memory`, no swap, `memoryMb`); processes and threads (`--pids-limit`,
  `maxProcs`); CPU time per process (`--ulimit cpu`, `cpuMs`); wall clock (`--timeout`, `wallMs`);
  a 256 MiB tmpfs on `/tmp`.
* **Provenance.** The result has `"tier": {"container": {"image": ..., "digest": ...}}`, the
  in-image binary path and its SHA-256, the argv and the limit flags.

### Trusted base of the tier

| Component | Why it is trusted | What the tests show |
|---|---|---|
| Noema shell (`NoemaShell.ToolRun`, `NoemaShell.Container`) | builds the argument vector, starts the engine, reads the results | `noema-container-test` |
| podman client on Windows, its connection to the machine, rootless podman in the VM (crun, conmon) | creates, confines and removes each container | no network (only `lo`), read-only root, no capabilities, no host mounts visible inside the container, wrong binary hash refused |
| The WSL2 virtual machine (`podman-machine-default`) and the Linux kernel of WSL2 (Microsoft) | the boundary between the container and the Windows host | not tested beyond the above |
| The image `mstorsjo/llvm-mingw@sha256:069f854f...` (clang 23, lld, binutils, MinGW-w64, `/usr/bin/sh`) | produces the bytes that run. The binary named by the object is checked by SHA-256 inside the image; the rest of the image is trusted by its digest | the digest is recorded in every result |

**What the VM exposes (read this).** The podman machine mounts the Windows system drive into the
VM as `/mnt/c`, read-write (`mount` in the machine shows `C:\ on /mnt/c type 9p (rw ...)`). The
container does not see it, and the run's bind mount is what podman needs for the work directory.
A kernel escape out of the container would reach the VM, and from there `/mnt/c`. The AppContainer
tier has no path like that. Closing it needs a change to the podman machine's configuration
(automount of `C:` off, with the work directory copied in and out by `podman cp`). That change
touches a system component and was not made here; it is an owner decision.

**Not guaranteed.**
* The engine does not name the limit that killed a container. An exit code 137 that is not the
  wall timeout is reported as both a memory limit hit and a CPU limit hit.
* stdout and stderr of a container run are read in full and are not size-capped (the output
  files are capped as in the AppContainer tier). A hostile tool can make the shell use memory.
* CPU time is limited per process; the sum over the container's processes is bounded only by the
  wall limit.
* The image's contents other than the named binary are trusted by digest, not hashed file by file.
* `maxProcs` is the pids limit. clang needs about 64 (its thread pool); a tool must declare what it
  needs. Under 8 the clang driver aborts with `Resource temporarily unavailable`.
* Network isolation and the read-only root were tested with probes, not proven.

### Overhead (measured on this machine)

Measured with `podman` directly, with the same flags as the run, and with the Lean test:

* `podman machine start` (machine stopped to running): 4.9 s. This happens once per boot, not per run.
* **Cold** (first container run after the machine started, image cached in the machine): 1035 ms
  for `sh -c true`.
* **Warm** (10 further runs of `sh -c true`): 788 to 952 ms, median about 860 ms. This is the
  engine's fixed cost per run: client, VM round trip, container create, start and remove.
* **Warm clang run** (6 runs, cross-compile and link of `examples/gcc/main.c` + `rt.c` for
  `x86_64-w64-mingw32`): 918 to 1304 ms; the first of the six was the slowest. The compile itself is
  a small part of it.
* **Tool run through Noema** (`noema-container-test`, the first clang run in its process, including
  the shell's own work): about 2.0 s in the final version. The shell makes one engine call per run
  on the normal path; an earlier version that also inspected the container afterwards and checked the
  image before each run cost about 1.5 s more, which is why it was removed.
* The AppContainer tier's launch cost was not measured in this task, so no ratio is given.

### Adding another toolchain (for example rustc, or node for tsc)

1. **Choose an image** that contains the binary, its linker and its libraries for the target,
   and pin it. Get the manifest-list digest from `podman image inspect --format '{{json .RepoDigests}}'`
   after pulling by tag, then pull by that digest. Copy `scripts/toolchain-image.sh` with the new
   `IMAGE` and `DIGEST`. Check that the image is trusted for what it is: it runs your code.
2. **Find the binary's SHA-256 inside the image**: `podman run --rm --pull=never --entrypoint sh <ref>
   -c 'sha256sum <absolute path>'`. Symlinks are followed.
3. **Write the tool object**: `tier` = `container <image> <digest>`; `paths` = the one absolute
   in-image path; `sha256` = the hash from step 2; `args` = the template (`lit` for fixed flags,
   `in` and `out` for files in `/work`, `str` only with a narrow charset); `inputs` and `outputs`
   scopes; `readRoots`, `staged` and `children` empty; `maxProcs` = the pids the tool needs
   (rustc with a linker: 64); limits as for any tool. For a script run by an interpreter (`tsc.js`
   under `node`), the interpreter is the binary and the script path is a literal argument; the script
   is part of the image, so the object pins it only through the image digest.
4. **Test it like `noema-container-test`**: the tool compiles a fixed input, the output is hashed
   and, if the target is Windows, run in the AppContainer; check the exit code and output; check
   that a wrong binary hash ends with exit 126 and no output.
5. **Mind the limits of the tier** listed above: stdout is not capped, the engine's VM mounts `C:`,
   and the trust is in the image digest.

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
  the substitution preserves *semantically* is what the admitted evidence says.

### Primitive agreement (WG-6272)

What is checked, and what is not:

* **The statement is rendered from the object, not stored by the author.** `renderStatement`
  (`Noema/Primitive/Agreement.lean`) quotes the reference definition as a `Noema.Expr` term and
  the fast kernel primitive (`FastImpl.prim q`) as a `Noema.Prim` term, and produces
  `∀ x0 … xn, (fast) x0 … xn = (reference) x0 … xn` with the binders typed by the reference's
  parameter types (bool, str, int, fixed-width integers, floats). The quoted fragment is `fn`
  (effect-free), `var`, `lit` and `prim`; a reference outside it, a foreign or intrinsic fast path,
  or a non-base parameter type has no generated statement and its fast path is refused.
* **Stored text must be that rendering.** Admission (`statementCheck`, theorem
  `statementCheck_none`) refuses a `PrimAgreement` whose `binders`, `fast` or `reference` differs
  from the rendering of the object. A proof about another function therefore cannot be attached to
  this object, whatever its evidence says. A change of the reference or of the fast path changes
  the rendering, so the old evidence no longer applies and the fast path is refused until it is
  re-admitted.
* **`proven` by Lean proof** (`Evidence.leanTerm`): the proof is checked by `evidence.check` against
  the rendered statement (the pinned Lean in the OS sandbox). Compile (`primitive.plan`,
  `exec.native`) re-runs the checker on the proven primitives of the revision it reads
  (`ProofCheck.attestSnapshot`, `Policy.attested`); the verdict is cached by statement, proof,
  limits and checker identity (Lean hash and version, `Noema.olean` hash), so a changed statement
  or checker is checked again. A persisted `proven` label without such an attestation is not
  substituted. The Lean checker, its toolchain and `Noema.olean` are trusted as in "Checking Lean
  proof evidence".
* **`proven` by exhaustive decide** (`Evidence.decide`): only for finite domains (bool, u8, u16
  arguments; at most 65536 argument tuples). Admission evaluates the rendered reference on the
  reference machine (`Noema.run`) and the kernel primitive on every tuple, and requires agreement on
  all of them. This needs no Lean checker and is re-run at every compile. It is exhaustive for the
  machine and the kernel primitive, and says nothing about the native code (see the next item).
* **`bounded-verified`**: the listed rows, run on the reference machine, must agree. Agreement on
  those inputs only.
* **Boundary probe.** A `proven` leanTerm claim also passes a probe over boundary values (zeros,
  ones, extremes, ±0, ±inf, NaN, subnormals) on the reference machine, as a second line of
  defence. It is a sample, not a proof.
* **What is not proven.** The Lean denotation `Noema.Primitive.denote` of the quoted reference
  (used by `runFn` in the generated statement) is not linked by a theorem to `Noema.run`. A Lean
  proof therefore establishes agreement with the denotation of the quoted body; agreement with the
  machine is what `decide`, the bounded rows and the probe check. The native backend's code
  (`Prim.native?`) is covered by `Native.sound`, proven against `Prim.eval`, not by the
  attestation. Backend code changes are detected through the checker identity, which includes
  the `Noema.olean` hash (the native term text is compiled into that olean).
* **Who can attest.** `CommitPolicy.primAttested` (for a commit) and `Policy.attested` (for
  compile) are set only by the shell, per request, from the sandboxed checker's verdicts, and
  cleared afterwards. A caller cannot supply them; the pure core alone never admits a `proven`
  leanTerm fast path (`admission_proven_attested`).
* **Two policies, two decisions.** The commit policy decides what evidence a *commit* accepts for
  a fast path; the operator's `--prim-accept` (default `proven` only) decides what evidence lets a
  *backend* use it. `bounded-verified` evidence is therefore committed but compiled as the
  reference definition unless the operator opts in. Wasm always compiles reference definitions.
* **Foreign and intrinsic fast paths** have no generated statement and are refused as fast paths
  (`renderStatement` reports why). Their trust (the foreign symbol is trusted code, an intrinsic is
  backend code) is therefore not admitted by any evidence today.

## Process trees (WG-6245)

Owner decision: the valley port emits C compiled by MinGW `gcc` inside the sandbox. The `gcc`
driver starts `cc1`, `as`, `collect2` and `ld`, so a `tool` object may declare a bounded process
tree: `maxProcs` (default 1, the old behaviour) and `children` (path hint + SHA-256 each; a child
may be written `SRC>DEST` to stage a file read from SRC where DEST would be, e.g. a DLL that a child
loads from its own directory).

**What is enforced**
* **Process count and containment.** The Job Object's `ActiveProcessLimit` is `maxProcs`;
  `KILL_ON_JOB_CLOSE` is set; `BREAKAWAY_OK` and `SILENT_BREAKAWAY_OK` are not, so no process can leave
  the job. Children inherit the AppContainer token (there is no way for them to drop it): tested, a
  child cannot open a file the parent cannot, and can open what the grants allow. The wall limit,
  and the launcher's end of run, terminate the whole job; tested with a sleeping child and a
  sleeping parent, after which no process of the run remains.
* **Pinned children.** Before launch every child is read and hashed with the pure
  `Noema.Hash.sha256`; any difference (or a missing file) is the refusal `childMismatch` and nothing
  starts. The verified bytes are written to the run's private directory and copied into the
  per-launch staging tree at the child's place relative to the binary (the deepest common directory
  of the binary and all children is the tree root; a driver such as `gcc` finds `cc1` and `as` by its
  own location, so the layout must match the installation).
* **Only pinned files are executable.** The AppContainer can only start or load a file it has
  execute access to. The staging tree is the only place granted read+execute (to the AppContainer SID
  only). The work directory (read/write), the object's `readRoots` and the private temp directory are
  granted **without execute**, so nothing the tool writes (a linker's output exe) and nothing in a data
  root can be started or loaded (tested: `CreateProcess` on an executable in a data-only grant fails with
  access denied, while a pinned executable in the staging tree starts).
* **Limits for the whole tree.** Memory (`JOB_MEMORY` and per process), user CPU time (`JOB_TIME`
  and per process) are set on the Job Object, so the sum over all processes, not each process alone,
  is bounded; the wall limit covers the run. Exceeding them kills the job; the result reports the
  flags as before.
* **Private temp directory** (for tools with `maxProcs` above 1): `GetTempPath` in an AppContainer
  ignores `TMP`/`TEMP`, so gcc could not create intermediate files. The sandbox creates the
  container's temp path inside the staging directory with a protected DACL (the launching user and the
  AppContainer: read/write/delete, no execute), and empties and removes it after the run.

**What is not enforced (honest limits)**
* A process that is not pinned *can* start if the AppContainer can already execute it: the system
  files readable and executable by every AppContainer (`C:\Windows\System32\*.exe`, for example
  `cmd.exe`) are not blocked by the sandbox; they run under the same AppContainer token and Job Object
  (counted in `maxProcs`, limited as the rest), with the same absence of network and of user data. A
  pinned process list is therefore the set of files *we put* into the executable tree, not a closed
  allow-list of everything the tool might start. (`noema-gcc-test` prints this as an INFO line.)
* Everything in the staging tree is executable, including data files placed there as children; only
  pinned bytes are ever placed there.
* `maxProcs` counts live processes; it does not bound how many are started one after another over
  the run (the wall and CPU limits do).
* Data roots (headers, libraries) are granted read-only by the user's choice of path and are not
  hash-pinned; they must be directories the launching user may change the ACL of. The MinGW
  installation under `C:\ProgramData` is Administrators-owned, so the demo copies what gcc reads into a
  user-owned directory (`out/gcctest/mingw-data`) and grants that. The files gcc reads for a C program:
  the headers (`lib/gcc/<triple>/<ver>/include`, `include-fixed`, `<triple>/include`), the start files
  `crtbegin.o`, `crtend.o`, `crt2.o` and the libraries named on the link line (`libgcc`, `libgcc_eh`,
  `libmingw32`, `libmoldname`, `libmingwex`, `libmsvcrt`, `libkernel32`, `libpthread`, `libadvapi32`,
  `libshell32`, `libuser32`, `libiconv`), passed with `-nostdinc -isystem .. -B .. -L ..`; with
  `-fno-use-linker-plugin` the LTO plugin is not loaded.
* The temp directory's disk use is not limited.
* One tool run uses at most 256 staged files and directories.

## Toolchain trees (WG-6575)

A toolchain that finds its own files relative to its executable (an SDK: `dotnet.exe` finds `host/fxr`, the
`sdk/<version>` directory and the runtime beside it) cannot run from the single pinned file the launcher
stages, and cannot be granted where it is installed: the installation is under `C:\Program Files`, whose ACL
a user may not change (`SetNamedSecurityInfo` fails with error 5; no administrator rights are used here). A
`tool` object may therefore carry a **tree**: the manifest of the directory the binary needs. Nothing in the
core knows what the toolchain is; the object names the files.

**The object** (`ToolDecl.tree : Option ToolTree`).
* `files`: every file of the tree, strictly sorted by path: relative path (`/`-separated, no `..`, no
  backslash, drive colon or wildcard, no two paths equal ignoring case), size in bytes, SHA-256.
* `exe`: the binary's path in the tree. Its entry must hash to the tool's own `sha256` (checked by
  `ToolDecl.wf`), so the tool is still pinned by hash. `paths` may be empty.
* `sources`: hints (tree path prefix, host directory, or one file) saying where to read the files from when
  staging. Like `paths` they are never trusted: only the hashes decide.
* `execWork`: whether the tool may start and load what it writes into its work directory (below).
* A tool with a tree has no `staged` companions or pinned `children` (the tree is all it executes), and a
  container tool has no tree.

**Staging** (`NoemaShell.Toolchain`, `noema toolchain stage TREE.json`; the first `tool.run` of such a tool
also stages it).
* The key is the SHA-256 of the manifest's canonical text. The copy lives in
  `%LOCALAPPDATA%\Noema\toolchains\<first 32 hex digits of the key>\` (32, not 64: a Windows path is limited
  to 260 characters and an SDK's deepest file is over 100 below its root). `NOEMA_TOOLCHAINS` overrides the
  folder.
* Every file is read from its source, its size and SHA-256 (the pure `Noema.Hash.sha256`) are compared with
  the manifest, and the verified bytes are what is written: no check-then-use gap on the source. A file that
  differs refuses the whole staging by name (`treeSource`); the copy is built in a sibling directory
  (`<dir>.t<nonce>`) and renamed into place, and a failed staging removes its own partial directory.
* The directory gets one permanent read+execute ACE for a private capability SID derived from the key
  (`noema.toolchain.v1.<key>`, `Sandbox.prepareStage`), set before the files are copied so they inherit it.
  A launch that carries the capability reads the tree; no launch changes any ACL on it. **No write right is
  granted to anything in the sandbox**: the staged folder is read-only to it (tested: a write into the tree
  fails, a write into the work directory succeeds).
* Reuse: a later run compares the staged tree with the record written at staging (every file's path, size
  and modification time; nothing missing, nothing extra). Any difference is the refusal `treeMismatch`
  naming the file, and nothing is started. A run never repairs a tree. `noema toolchain stage TREE.json
  --restage` is the explicit command: it moves the old copy aside as `<dir>.stale-<nonce>` (never deletes
  it) and builds a new one. `noema toolchain verify` rehashes every staged file (reports the file whose
  bytes changed even when its size and time did not); `noema toolchain status` is the cheap check.
* Not guaranteed: the cheap check compares sizes and times, not content, so a file replaced by the same
  number of bytes with its old modification time restored is found only by `verify`. Anything that can write
  the folder as the launching user can do that; the sandbox cannot.

**The run.** The binary runs *in place* inside the staged tree (`SandboxConfig.treeRoot`; the launcher
refuses a binary that is not inside the tree it was given, and an in-place launch without the tree's capability), not from a
per-launch copy, so it finds its neighbours. Grants: the run's work directory (read/write) and the object's
`readRoots` (read-only, data); nothing else. The environment is the object's `env`, where `{work}` and
`{tree}` in a value stand for the work directory and the staged tree (a toolchain needs its home, package and
temp folders somewhere writable). The Job Object, the memory, CPU and wall limits, the process cap and the
absence of a network are as for every tool.

**The work directory and `execWork`.** The default (false) is the rule of "Process trees": the work directory
is data only, with the traverse right added on its directories (a directory's traverse right is its execute
bit; a process cannot make a directory its current directory without it, and .NET's MSBuild resolves
`bin\` and `obj\` against it), and nothing in it can be started or loaded. A toolchain that compiles code
and runs or loads it needs more: .NET loads a managed assembly as an image, which needs the execute right
(an analyzer and the built program were refused with "Access is denied" until it was granted). A tree with
`execWork` true grants the work directory with execute. This adds no authority: code the tool writes runs
under the same AppContainer token (no capabilities, no network, no user files) and the same Job Object (the
process cap, limits, kill on close) as the tool; nothing written can run outside the sandbox. It does mean a
tool's own output may be started inside the run, which is why it is a field of the object, off by default.

**Footprint.** The staged folder is user-owned and persistent: for the .NET SDK 10.0.204 as trimmed for
`dotnet build` (`scripts/toolchain-dotnet.sh`: dotnet.exe, host, the SDK without F#, containers, the test
host, the web SDKs and translated resources, the runtime 10.0.8, the reference pack, and the offline package
feed) it is 2,436 files and 319,958,741 bytes (312 MiB on disk). Staging it (read, hash, write, record) takes
about 18 s; the cheap check of a later run about 0.4 s; `verify` about 8 s. A `dotnet build` of a small project
runs in about 4 s of wall time and 110 to 130 MB of job memory. The installation under `C:\Program Files` is only read. A
restage leaves the replaced copy beside it until someone removes it.

**Offline packages.** NuGet must not reach the network. The packages a build restores are staged in the same
tree as `.nupkg` files under `feed/` (a flat folder feed); the environment sets `RestoreSources` to
`{tree}\feed` (MSBuild reads it as a property), `NUGET_PACKAGES` to a folder in the work directory (restore
extracts there), and the build passes `NuGetAudit=false` and `DisableTransitiveFrameworkReferenceDownloads`.
A package that is not in the feed is a restore error, not a download.

**Limits, recorded.**
* `dotnet --info` prints everything and then exits 1: it asks COM for Visual Studio's installed workloads and
  the AppContainer is denied the class (`E_ACCESSDENIED`). `dotnet --version`, `--list-sdks` and every build
  or run exit normally.
* The AppContainer cannot create a COM object, run `cmd.exe /c` (it fails with a message-table error) or ask
  for a volume's free space (`tar.exe` fails on it); a toolchain that needs them does not run here.
* The launcher's `cwd` is its per-launch directory, not the work directory: a toolchain that resolves
  relative paths against its working directory needs absolute paths (MSBuild sets its own).
* The tree's trust is the manifest: whoever writes the `tool` object decides which bytes are the toolchain,
  and that object is part of the trusted base of any result that depends on it. The toolchain's behaviour is
  not verified, only its bytes.

## Command gate (WG-6256)

A program hosted as a pure step function (events in, host commands out) is only as contained as the
filter between its commands and the host. Noema provides that filter as a general capability, generic
over a *command schema*; nothing in it knows any particular program.

**Objects.** A `cmdschema` object (`CmdSchemaDecl`) lists the commands a program may emit, each with
ordered, named, typed fields: `int` (signed 64-bit), `str` (any bytes) or `path` (a resource path).
A *policy* (`Noema.Gate.Policy`) is a schema plus *grants*: a command name and constraints on its
fields (`intRange lo hi`, `strIn set`, `strMaxLen n`, `pathUnder roots`, `nativeUnder roots` for a native absolute path in a `str` field, WG-6426). Fields without a
constraint are unconstrained but still typed.

**The decision.** `Noema.Gate.filter : Policy -> Command -> Decision` is pure and total. It allows a
command only if (1) its name is in the schema, (2) it has exactly the schema's fields and each value
has the field's type, and (3) some grant for that name has every constraint satisfied. Otherwise it
denies, with a reason (`unknownCommand`, `illTyped`, `notGranted`). A constraint that names a missing
field, or constrains a field of another type, never holds (fail closed).

**Resource paths.** A `path` value must be a relative `/`-separated path of at most 4096 bytes using
only `A-Z a-z 0-9 _ . - /`, with no empty, `.` or `..` component, no component ending in `.`, and no
Windows reserved device name (`CON`, `PRN`, `AUX`, `NUL`, `COM1-9`, `LPT1-9`, with any extension). This is
checked as part of typing, so an absolute path, a drive letter, a backslash, a NUL or a traversal is
`illTyped` before any grant is consulted. `pathUnder` is a component-wise prefix test, so `assets`
admits `assets/a.png` but not `assets2/a.png`; because no component can be `..`, the lexical prefix
is a real containment (`allow_paths_safe`).

**Proofs** (axioms: `propext`, `Classical.choice`, `Quot.sound` only):
`filter_eq_allow_iff` (allow is exactly typed-and-granted, both directions), `allow_granted`,
`allow_typed`, `default_deny` (no grants, nothing allowed), `deny_unknown`, `deny_ungranted`,
`filter_mono` (more grants never turn an allow into a deny), `admits_tighten` (more constraints only
narrow a grant) and `allow_paths_safe` (every path argument of an allowed command is a safe resource
path).

**The C mirror.** `ffi/gate/gate.c` is a fixed interpreter of policy tables; `Noema.Gate.policyHeader`
generates the tables (`GATE_POLICY`) from the Lean policy, so a host in C gets exactly the policy
Lean states. That the engine decides like `filter` is *tested*, not proven:
`lake exe noemagatetest` compiles the generated tables of 41 policies (the demo policy and 40
random ones, including grants for unknown commands and constraints on missing or wrongly typed fields)
with `ffi/gate`, decides a randomized corpus of over 200000 commands (biased to constraint
boundaries, path edge cases, non-ASCII, NUL, integers around 2^63) in both and demands identical
decisions, reason included. The test compiles with plain MinGW `gcc`, not the sandboxed pinned-gcc
tool object; it skips when no gcc is installed. This is the one remaining host gcc use: the C
drivers (`noema-cbackend-test` and `noema-cstage build`, WG-6285) compile only through the pinned
tool object (`NoemaTests/PinnedGcc.lean`), in the sandbox.

**Use on the valley's command stream (WG-6234).** `NynPlugin.CommandGate.valleyPolicy` (grant set: FILE kinds
6, 7, 8; WRITE 0; STOP 0; OWNED 0; DEVICE 4, 5, 7, 27, 28, 36, 37, 38; each with payload length 0..65536 and
at most 16 blocks; everything else denied) is applied by `noema-nyn-replay` with the Lean `filter` to every command
the executable emitted in the trace replay. The gate runs in the harness, not inside the executable; the C mirror
is not part of that executable. Evidence: the filter is proven; the policy and the conversion are tested; payload
contents (file paths, device streams) are not visible to it. See `docs/design/c-emitter.md` section 13.

**Not guaranteed.** The gate is lexical and schema-driven: it does not resolve symbolic links or
junctions (the host does), has no cross-field constraints, and a policy is currently Lean data, not
yet a semantic object or an API method. The C engine's agreement with Lean is empirical.

## Windows and input (WG-6286)

**What a program may ask.** Ten host operations, reserved under `host.` like the others:
`host.window.open`, `host.window.close`, `host.window.title`, `host.window.place`, `host.window.info`,
`host.window.restore`, `host.window.present`, `host.input.capture`, `host.input.show` and `host.input.poll`
(`Noema/Authority/Host.lean`, kinds `windowOpen` to `windowPresent`, codes 14 to 23, after the existing kinds). They carry no path and no destination:
their scope subject is the unit, so a grant is `unscoped` or `any`. A window is named by a handle the
executor issues. A stale or foreign handle ends the run with a host error, not an authority decision.

**Authority.** Default-deny, as for every host kind. `Noema.Authority.authorize` allows one of these
operations only when the run's effective authority (requested, permitted and granted) covers it, and
no program constructs a policy. The pure plan `Noema.Backend.hostPlan` decides them the same way and
never returns an action for a denied request. The reference machine (`RefHost`) has no windows and
refuses them. The C backend decides them by argument shape and performs them through the window
executor (`codegen/runtime/noema_rt.c`, kinds 14 to 23, and `codegen/runtime/noema_win.c`).

**What the executor may do.** It creates and destroys windows, moves them to a rectangle the policy
gives it, reads facts (monitor work area, DPI, placement, client size), registers raw keyboard and
mouse input, clips and hides the cursor when told, turns window messages into text events
(`host.input.poll`), seeds a restored rectangle (`host.window.restore`) and stretches a frame into
the client (`host.window.present`). It makes no placement, DPI or capture decision: those are Noema definitions
(`docs/design/p8-runtime-port.md` sections 3.1 and 3.2), so a reviewer reads them in Noema, not in C.
Capture is never re-asserted per frame or per move message; it is released on Escape, on focus loss,
and for the whole of a move or size loop. The look key (`window.look`, bound by the program, none by default) holds the pointer
only while it is held; Escape releases a requested capture. A window the adapter could not place is destroyed, never shown: a missing placement hook
fails OPEN closed (the adapter contract in `docs/design/p8-runtime-port.md` section 9).
The restored rectangle is per process; a program persists it through the filesystem families.

**Trusted base.** `codegen/runtime/noema_win.c` is the one OS-facing file of this slice (the window and
input calls of the Win32 API, DPI awareness, the raw input registration and the clip). The nyn-protocol
adapter `plugins/nyn/executor/nyn_window_input.c` is a translator with no OS calls of its own. The shim is
trusted. It is compiled with the pinned MinGW gcc without warnings, and its placement results are
checked through the C output of the policy definitions (`Noema/Host/WindowPolicy.lean`). No window
has been opened by it: a windowed check needs the owner's display and runs as a coordinator session,
so its evidence class is `tested` only after that session. Until then nothing more is claimed for it.

**Not guaranteed.** A window is a desktop object, and the sandbox profile of a run that creates one
must allow desktop handles (the job's UI restrictions relaxed for that run). That profile change is
not part of this slice: a run that needs a window is refused until it lands. The sandbox's network
and file guarantees say nothing about windows or input.

## GPU (WG-6309)

**What a program may ask.** Eight host operations, reserved under `host.` like the others:
`host.gpu.open`, `host.gpu.close`, `host.gpu.create`, `host.gpu.destroy`, `host.gpu.write`,
`host.gpu.submit`, `host.gpu.present` and `host.gpu.read` (`Noema/Authority/Host.lean`, kinds `gpuOpen`
to `gpuRead`, codes 40 to 47). Codes 24 to 32 belong to the file, stream and memory kinds (WG-6308);
33 to 39 are unallocated. The interface is general: a device is a handle the executor issues
(`host.gpu.open`), a resource (buffer, image, shader module, pipeline, and so on) is a handle the
executor issues for a description in bytes (`host.gpu.create`), and the program writes bytes into
resources, submits a batch of commands in the executor's command encoding, presents an image to a
window of `host.window.*`, and reads bytes back. Nothing in it names a program: the nyn executor's
operation codes are one encoding of the command bytes, not part of the interface.

**Authority.** Default-deny, as for every host kind. The requests carry no path and no destination:
their scope subject is the unit, so a grant is `unscoped` or `any`. `Noema.Authority.authorize` allows
one of them only when the run's effective authority (requested, permitted and granted) covers it, and
no program constructs a policy. The pure plan `Noema.Backend.hostPlan` decides them the same way and
never returns an action for a denied request. The reference machine (`RefHost`) has no GPU and refuses
them. The C backend decides them by argument shape inside the runtime (`codegen/runtime/noema_rt.c`,
`gpu_shape`) and hands an authorized request to `ngpu_execute`, which is a weak symbol: a runtime text
that links no GPU executor answers an authorized request with a failed outcome, never with a device.

**Trusted base.** `codegen/runtime/noema_fx_vk.c` is the one file of this slice that touches the OS
and the driver. It names 89 Vulkan commands (the entry points nyn's GPU executor uses), finds them in the
loader module (`vulkan-1.dll`, a constant: the shim takes the module already in the process, else loads
that name from the system directory, so no program chooses a library) and forwards a call. It validates no
argument, keeps no handle table, orders no call and has no state beyond a per-batch lookup cache. The
Vulkan loader and the driver behind it run in the process and are trusted. The shim is compiled with the
pinned MinGW gcc with `-Wall -Wextra -Werror` and no warning. Evidence class: *tested* for compilation
only; no Vulkan instance or device has been created by it (a GPU round is a coordinator session through the
GPU lock), so nothing more is claimed.

**Not guaranteed.** The interface is a decision point, not a validator of command bytes: the validators
of nyn's command encoding are Noema definitions (`plugins/nyn/NynPlugin/FxGpu*.lean`) that an adapter
applies before it calls the executor. A stale device or resource handle is a failed answer from the
executor, not an authority decision. A GPU is shared with every other process and driver code runs in
the program's process, outside the sandbox's guarantees; the sandbox profile of a run that opens a
device is not part of this slice.

## Trusted base and audit coverage (WG-6273)

**Evidence classes.** *Proven*: a Lean theorem whose axioms are among `propext`, `Classical.choice`
and `Quot.sound`, checked by `noema-audit`. *Tested*: executed checks (`#guard`, a differential
test, a golden comparison or an executable test). *Trusted*: assumed outside this repository and
not checked here. A component is listed with the class its claims actually reach.

### What `noema-audit` covers

- **Audited roots:** `Noema` (core), `NynPlugin` (the nyn plugin's sources) and `Codegen` (the
  target-neutral code generator). Every `.lean` file under `Noema/`, `codegen/Codegen/` and
  `plugins/nyn/NynPlugin/` must be in the loaded environment (rule `unaudited-module`); the loaded
  set is `NoemaShell/AuditRoots.lean` plus `Noema`.
- **Rules applied to all audited constants:** no `sorry`, no axiom beyond the three approved,
  not `unsafe`, `partial`, `@[extern]`, `@[implemented_by]` or `opaque`, no reference to a
  panicking accessor, `dbg`/`panic` primitives or unsafe primitives.
- **Purity:** `IO` and mutable references are denied in every audited module except the plugin's
  shell (`NynPlugin.Bench`, `NynPlugin.Plugin`, `NynPlugin.Render`, listed in
  `NoemaShell/Audit.lean` as `shellModules`). Only those modules may import `NoemaShell`.
- **Not audited** (deliberate): the executable roots `NynPlugin.Main`, `NynPlugin.NmirTestMain`,
  `NynPlugin.RenderTest` (each defines `main`), the drivers `plugins/nyn/CEmitProbe.lean`,
  `NoemaShell/*` and `NoemaTests/*`. The shell's own semantics are in the trusted rows below.
- **Manifest:** statements are the elaborated types, pretty-printed by Lean (`--regenerate`); every
  exported theorem (public, not generated by Lean) has an entry, and the ones without a curated
  entry are in `manifest/theorems.d/catalog.json` with an intent that says so; the registry
  `manifest/theorems.json` equals the assembly of the fragments. A status outside
  `proven`/`tested`/`trusted` is refused.

### Shift semantics: nyn's guard, the kernel and the lowering

Nyn's MIR shift (`crates/nyn-mir`, spec §36 and §96) traps when the count is at or above the
value's bit width. The guard that does this (`modules/nyn-lowering/src/guards.rs`, `shift_count`)
judges the count **as written**: at its own width, as an unsigned word (a 64-bit or narrower count
is widened by its own signedness first; a negative one is huge). The LLVM emitter
(`modules/nyn-llvm/src/ops.rs`, `shift`) masks the count to `width - 1` after the guard, so the mask
is the identity on every count that reaches the shift.

The kernel (`Noema.IntWidth.binop`, `.shl` and `.shr` in `Noema/Core/Num.lean`) traps when the
amount is outside `[0, bits)`.

`NynPlugin.Lower` emits the same guard (`runtimeCheck`, kind 2: an unsigned comparison of the count
against the width, with every integer register held as `uint`, `clsTy`) followed by a masked shift.
Argument: for a count `n` at its own width, the lowered guard traps exactly when `n` is at or above
the width, which is when the kernel traps (an amount that does not fit the value's width is out of
range for the kernel by definition). When neither traps, the masked amount equals `n`, so the
lowered value equals the kernel's. Nyn's lowering emits the guard for every shift whose count is not
a literal below the width (`modules/nyn-lowering/src/guards.rs`, `proved.rs`); `nyn-mir::verify` refuses a
guard without its bound.

The argument is checked by `NynPlugin.ShiftCheck` at build time (`#guard`): it evaluates the
statements `Lower` produces, for value widths 8, 32 and 64 with logical and left shifts and widths
32 and 64 with arithmetic right shifts, and count widths 8, 16, 32 and 64 (all 8-bit counts, and
boundary samples for wider ones), and compares the outcome with `Noema.IntWidth.binop`. A
mutation that drops the guard's bound makes the build fail. **Assumption (trusted, not proven):** the
guard precedes every non-literal shift in nyn's MIR; the Lean side does not check that ordering.

### Trusted base

Evidence class per row; the rows follow the components the tier and the native path rely on.

| Component | Role | Class | Evidence and what is not covered |
|---|---|---|---|
| Lean 4.36.0 toolchain: kernel, elaborator, `lake`, the `lean -c` C emitter | checks every proof; compiles the audit, the shell and generated C-emitting Lean | trusted | Proofs and `#print axioms` via `noema-audit`. The kernel itself is not re-verified. |
| Lean `partial`, `implemented_by` and `_unsafe_rec` in generated code | generated native programs are compiled without kernel checking of their bodies | trusted | Rejected in `Noema.*` and `NynPlugin`/`Codegen` by the audit. Generated Lean (`Noema.Backend.LeanGen`) is elaborated, not kernel-checked (`partial def`); see `NoemaShell/Ingest.lean`. |
| nyn C runtime and executors (`runtime/nyn_runtime.h`, nyn-llvm output) | `nyn_trap`, the valley's executables | tested | `noema-nmir-test` (canon digests), `noema-cemit-probe` (byte-identical reference, native and compiled output on 30 valley functions), golden render gate. Not proven. |
| MinGW gcc (pinned tool object, run in the sandbox) | compiles the emitted C | tested | `noema-gcc-test`; the C backend corpus (`noema-cbackend-test`) and the bootstrap fixpoint compile through it too (WG-6285); 30 valley functions compiled to objects, 3 executed against reference values (WG-6252). Compiler correctness is trusted. |
| ucrtbase (Windows C runtime) | libc functions of the emitted C and of the executables | trusted | Only exercised by the tests above. |
| Vulkan driver and GPU (nyn render executable) | produces the golden PNGs | trusted | The gate compares output hashes; it does not test the driver. Not proven. |
| SQLite (`third_party/sqlite/sqlite3.c`, `ffi/noema_sqlite.c`) | persistent store | trusted | Vendored release, not re-audited. `noema-store-test` (round trips, corruption, concurrency). |
| FFI C mirrors: `ffi/gate` (command gate), `ffi/noema_sandbox.c`, `ffi/noema_bench.c`, `ffi/noema_telemetry.c` | C code the Lean side calls, or a mirror of a Lean decision | tested | `noema-gate-test` is a randomized differential of the gate and its C mirror. Other mirrors are exercised by their executables. Not proven. |
| SHA-256 (`Noema.Graph.Hash`, pure Lean, FIPS 180-4) | content ids, golden hashes, tool binary pins | tested + trusted | Test vectors and `#guard`. Collision resistance is assumed (stated in the module). |
| Sandbox: AppContainer, job object, `NoemaShell.Sandbox` | confines launched executables | trusted | The OS mechanism; the checks are `noema-sandbox-demo`, `noema-replay-test`, `noema-tool-test`. Section "What each layer guarantees" lists what is not guaranteed. |
| Container tier: podman client, WSL2 VM, rootless podman | isolated toolchain tier | trusted | `noema-container-test` (skips when the engine is absent). The VM boundary is trusted; see "Trusted base of the tier". |
| Judge and verdict: `NynPlugin.Verdict.verdictOf` (pure, audited), `NynPlugin.Render` | decides `identical`/`different`/`proved-nothing` for a golden comparison | tested | Pure and in the audited set, with no theorem; `noema-nyn-render-test`. The external Python sheet and judge tools of the nyn repository are not in this worktree and are not part of this base. |
| Shift lowering: `NynPlugin.Lower` shift and guard, against nyn's guard and the kernel | the golden programs' shift behaviour | tested + trusted | `NynPlugin.ShiftCheck` (build-time differential). Assumption: the guard precedes every non-literal shift in nyn's MIR. |
| The Noema shell: `NoemaShell.*` (process launch, file I/O, hashing of run files) | I/O and the file checks of every gate | tested | Not in the audited set. Its file and process behaviour is checked by its executables. |
| `noema-audit` itself | enforces the rules above | tested | `NoemaAuditFixture` (deliberate violations) and the clean run on the repository. |
| C# runtime model oracle (`plugins/csharp/oracle`, NM-32) and the ORM it runs | `orm_*` rows: an ORM's mapping as the program's own built model gives it | trusted (oracle run) | Opt-in per ingest; runs the program's code in the export tool's AppContainer (`execWork`), connections never opened. Each context's rows carry `evidence(Ctx, oracle-run, SOURCE)` naming the adapter, the ORM version and the runtime. Two runs must give the same bytes. The ORM's model building is not checked. |
| .NET Framework runtime of the host OS (for `NoemaModelOracle.Fx.exe`) | builds the model of a .NET Framework program on its own runtime | trusted | Not staged in the toolchain tree: the system's installed runtime. Exercised only by the Depot's EF6 context. |

## File and stream executor (WG-6308)

**Authority (WG-6426: path-scoped).** Nine host kinds, default-denied like every other:
`host.file.read`, `host.file.write`, `host.file.move`, `host.file.remove`, `host.file.readbegin`,
`host.file.readpoll` and `host.stream.write` (runtime kinds 24 to 30), and `host.file.meta` and
`host.file.list` (runtime kinds 33 and 34, WG-6519). The seven kinds that name a path
(read, write, move, remove, readbegin, meta, list) have a **native path subject**, not the unit: a grant is
`⟨kind, path root⟩`, and a request is covered only when `Noema.Authority.parseNative` accepts its path and
the root is a prefix of its components. A move names two paths and both must lie in one root. The poll and
the standard-stream kinds name no path and keep the unit subject (`host.stream.write` writes only the
process's own stdout and stderr). Read access (`host.file.read`, `readbegin`, `meta`, `list`) and write
access (`write`, `move`, `remove`) are separate kinds, so `--allow-read DIR` never lets a program write.

*Metadata and listing (WG-6519, owner decision 2026-12-07).* `host.file.meta(FileMeta(path, follow))`
answers the kind (file, directory, link: a reparse point whose tag is a name surrogate, as a symbolic link
or a junction) and the length of what the path names; `host.file.list(path)` answers the names of a
directory's entries, sorted bytewise and LF-joined. Both answer a `FileOut`, so a missing path or a listing
of a file is a value (the system's last-error code), not the end of the run. `--allow-read DIR` grants them
under `DIR` with read and readbegin (`readGrants`; `readGrants_kinds` is the proof that a read switch
grants nothing else), and a manifest that does not request them drops them, as it drops readbegin. What
this adds to a read grant: a program can learn which names exist under the root and their sizes and kinds
without reading their contents; it learns nothing outside the root. Both open what the path names (meta
with `follow` 0 opens a link at the end of the path itself, so a link inside the root is described even
when it leads out) and pass the open-time check below on that handle; the description and the listing are
then asked of the handle, never of the path again (`GetFileInformationByHandle`,
`GetFileInformationByHandleEx(FileFullDirectoryInfo)`), so there is no window between the check and the
answer. A link followed out of every root is refused with EACCES, as a read through it is.
`noema-filemeta-test` checks both against the operating system on a fixture and checks the refusals: a path
outside the grant is denied before anything is opened, and a junction leading out of the grant is refused
when followed, by meta and by list.

*Normalisation (`parseNative`, `Noema/Authority/NativePath.lean`).* Accepted: an absolute drive-lettered
path (`D:` and a separator, `D` an ASCII letter, case folded) or a UNC path (two separators, then server,
share and more), with `/` or `\`, followed by components that are all valid. Refused, never repaired:
`..` and `.` components (and any component ending in `.` or a space), alternate data streams and any
other `:` (`f:s`, `f::$DATA`, `C:name` drive-relative), the device namespaces `\\.\` and `\\?\` (their
`.` and `?` are not valid server names), reserved device names with or without an extension (`CON`, `NUL`,
`COM1` to `COM9`, `LPT1` to `LPT9`, the superscript digits), wildcard and control characters, relative and
rooted-without-drive paths, the bare drive root, empty, doubled and trailing separators, UNC without a
share. A UNC request is admitted only by a granted UNC root, and a drive root never covers it. A root is
itself a `parseNative` path with at least one component below the drive, so a whole drive cannot be
granted. The comparison is lexical and case-sensitive below the drive letter: a request spelled in another
case than the granted root is refused (fail closed).

*Links and junctions, checked at open time.* A lexical check cannot see a symbolic link, junction or
reparse point. The executor therefore opens first, asks the open handle for its own name
(`GetFileInformationByHandle` and `GetFileInformationByHandleEx(FileNameInfo)`: the volume serial number
and the name the file system holds for the object after every link has been followed), resolves each
granted root the same way from its own handle, and requires the file's name to lie under a root of the
request's kind on the same volume. A file created in order to be checked and found outside every root is
deleted again before anything is written to it. The check is on the handle that is then used, so there is
no gap for a file. Move and remove check the object they act on (a link is acted on, not followed) and a
destination that does not exist yet through its parent directory; the system call then names the path
again, so a swap between the check and the call is **not** covered (residual window, recorded in the
capability manifest). The directories a `parents` write creates are created only where the lexical path is
under a granted write root.

*Operator flag for unit-subject file kinds.* Before WG-6426 a grant of a file kind was whole-filesystem
authority (the unit subject). That grant, or `.any`, on a file kind is now **refused unless the operator
explicitly enables it**: `OperatorFlags.allowUnscopedFiles` (default off) decides, in the capability plan
the backend emits (`xCapsOf`, `Policy.forOperator`); with the default no file capability survives unless it
is a path root, and a file kind granted `.unscoped` covers nothing, since no file request has the unit as
its subject. The same flag exists for network kinds (`allowUnscopedNet`). Both are proved
(`forOperator_default_scoped`, `forOperator_allows`, `forOperator_authorize_sound`).

*Network kinds (no executor yet).* `host.net.connect`, `host.net.listen` and `host.net.resolve` have the
destination `host:port` as subject (`Noema.Authority.Net`: canonical IPv4, lower-case host names, IPv6
only by exact literal, wildcard rules never reach loopback or private destinations) and are covered only by
destination rules `.net pat lo hi`. `--allow-net HOST:PORT` grants (`netGrants`) connect to that exact
port and resolution of that host, never listening; `*.domain:PORT` is the suffix rule. There is no network
executor: the C runtime knows no network kind and answers every one with a denial, and the reference
machine answers an authorized one with `networkRefused`. A network request without a matching grant is
denied by `authorize` before that. Runtime switches: `--allow-read DIR`, `--allow-write DIR` are applied by
`nrt_take_switches` (a Noema-built executable's `main`, and the executor part's
`noema_fx_take_switches`); `--allow-net` is refused with a message, because there is nothing to run.

*Startup (WG-6427).* The grants of a Noema-built executable come from its command line and nowhere
else: `--allow-read DIR`, `--allow-write DIR`, `--allow-net HOST:PORT`; any other `--allow-` argument is
refused, and no switch means no grant. The build embeds an **authority manifest** (`manifestOf`: the file
and network capabilities that the program's effect types request and its policy permits), installed by
the prologue with kind codes or-ed with 0x100, printed by `--print-authority`, and recorded with its
SHA-256 in the build record (`authorityRecord`). `nrt_auth_done`, the prologue's last call, admits each
switch against it: a switch whose capabilities do not lie within the manifest (or that grants nothing the
program can use) ends the run with exit 15 and `authority-manifest-exceeded`. A file or network grant
compiled into a program is refused at start. Executables whose `main` is not Noema's (nyn's runtime) get
the switches through `codegen/runtime/noema_entry.c`, linked with `-Wl,--wrap=main` by `noemanynbuild`.
Proved: `startup_grants_from_switches`, `startup_allows_bounded`, `startup_effective_bounded`,
`startup_no_switch_empty`, `startup_no_switch_denies`, `startup_refuses_exceeding`, `manifestOf_sound`,
`effective_in_manifest` (axioms `propext`, `Classical.choice`, `Quot.sound` only). The C startup is
tested against the Lean model by `noema-startup-test`.

*The broker (WG-6429).* Every Noema-built executable starts as a broker (`codegen/runtime/noema_broker.c`;
the C backend's `main` and `noemanynbuild`'s `__wrap_main` call `nbk_enter` first). Outside an AppContainer
it: (1) reads the access switches with the WG-6427 parser and has the program's prologue run up to
`nrt_auth_done`, which admits each switch against the embedded manifest (no program code has run: the
prologue only registers the manifest), so a switch beyond the manifest ends the run, exit 15, before any
grant is made; (2) creates an AppContainer profile for this run and grants its SID exactly the admitted
directories (`--allow-read`: read, no execute; `--allow-write`: read, write and delete, no execute), each ACE
journalled first (the launcher's journal, so a killed broker is cleaned up by the next launcher run or
`noema sandbox cleanup`) and removed after the run, and the internetClient capability only for an admitted
`--allow-net`; (3) copies the executable into a private staging directory (the only file of its own the
worker can read) and re-launches the copy with the same command line inside the container, under a Job
Object (kill on close, one process, 8 GiB of memory for the process and the job, no breakaway, UI limits);
(4) forwards standard input, output and error by inheritance, returns the worker's exit code, and reports a
worker that died of an exception with its code (`0xC0000005 (access violation)`) and a memory-limit hit
with the limit; (5) revokes the ACEs, deletes the staging directory and the profile. Exit 16: the sandbox
could not be made, nothing ran (fail closed).

*The worker and nesting.* The worker is the same program. It knows it is the worker, and a process that
already starts inside an AppContainer (the render harness, `noema-sandbox-demo`, the C-backend corpus) is
treated the same way, by one test: `TokenIsAppContainer` of its own token. Such a process runs the program
directly: an AppContainer cannot create another, and the outer sandbox already applies. No marker is passed
(an environment variable or argument would be something a caller could set; the token cannot be set by the
command line or the environment), so nothing the broker passes is a source of a grant. The worker applies
the command gate and the scoped file checks exactly as before: the gate and the OS are two layers.

*Windowed runs.* Decision option (a) of WG-6310 (open) is the profile used: when the manifest holds a window
or input kind (14 to 21) the Job Object leaves out the desktop and USER-handle limits; clipboard, global
atoms, exit-windows, display settings and system parameters stay restricted. No other run gets the
relaxation.

*Probe (`scripts/broker-probe.sh`).* A hand-written program calls the OS directly (CreateFileW, Winsock) and
never the gate. Unsandboxed, every attempt succeeds. Under the broker with no switch: it reads its own staged
executable, and is refused (access denied, 5) reading or writing a file outside, creating a file outside,
reading or creating a file in a directory that is not granted; an outgoing connection is refused (10013)
and a loopback connection to another process times out (loopback isolation). With `--allow-read DIR` only
reading under DIR succeeds; with `--allow-write DIR` creating under DIR succeeds too; nothing else changes.
The byte-level check refuses this very executable (hidden OS imports); it is the check working.

*The nyn executor.* `plugins/nyn/FxEmit.lean`, `FxDevEmit.lean` and `FxGpuEmit.lean` compile the part with
the file kinds requested and permitted for any root and **no file root granted** (`executorGranted`,
`executor_no_file_authority`). Started without switches it can read and write nothing. The valley's
executor is given its three roots by its embedding host: the world and the shader directory to read
(`noema_fx_allow_read`), the output or serve directory to write (`noema_fx_allow_write`). A request outside
them ends the run with the authority denial (exit 12), as every other denied request does.

*Theorems* (Lean, axioms `propext`, `Classical.choice`, `Quot.sound` only): `parseNative_idem` (normalisation
is idempotent), `parseNative_within` (an accepted request within a root is the root followed by strict
components), `parseNative_refusals`, `unc_needs_unc_root`, `nativeNegatives_refused` (40 negative requests),
`authorize_file_outside_refused`, `authorize_file_unparsed`, `authorize_move_outside_refused`,
`authorize_net_outside_refused`, `authorize_net_no_grant` (`default_deny` extended: a request outside every
granted root or host is denied), `authorize_file_contained`, `attenuate_file_in_both_roots` and
`attenuate_net_in_both_rules` (attenuation is monotone), `netGrants_never_listen`. What is not proved: the
C parser and the open-time check are tested against the Lean definition (below), not proved, and the
open-time check relies on the file system's own account of a handle's name.

*Mirror in the command gate.* `Cons.nativeUnder roots` constrains a `str` field of a gate command to a
native path under the roots (`Noema.Gate.nativeUnder_sound`, `nativeUnder_refuses`, `nativeUnder_contained`);
`ffi/gate/gate.c` mirrors it (`GATE_NATIVE_UNDER`). The gate test checks the native cases (accepted and
refused) in the demo and through the differential against C.

The C runtime decides by argument shape (the same parser, `parse_native` in `noema_rt.c`) and performs the
requests through `codegen/runtime/noema_fx_file.c`.

**Trusted base.** `codegen/runtime/noema_fx_file.c` is the OS-facing file of this slice (C library file
calls, `CreateFileW` and the handle-name queries of the open-time check, `MoveFileExW`, reader threads, the standard streams). It decides no limit, status layout or step
order: those are Noema definitions. Reader threads touch no collected heap. Failures are returned as
values (`host.FileOut`), not run-ending host errors.

**Native memory descriptors (`host.mem.read`, `host.mem.block`).** nyn's by-reference requests carry
the address and length of a block of the process. `host.mem.read` copies such a block into a byte
buffer; `host.mem.block` copies a byte buffer into a new block (from the allocator the embedding host
sets with `nfx_set_block_alloc`, malloc by default) and returns its address. They are kinds like the
others, default-denied, with the unit subject; a grant of `host.mem.read` is read authority over the
whole address space of the process. The nyn executor part (`plugins/nyn/runtime/noema_fx_nyn.c`) is
compiled with exactly the unit-subject stream, poll and memory kinds granted, the file kinds only for the
roots the operator names at run time, and holds no other authority: no network, console, clock, window or
tool kind.

**Agreement.** `noema-fxagree` builds nyn's own executor (`nyn_effects.c`, headers inlined, the pinned
gcc) and the Noema part, runs the same scripts of nyn-format commands through both in the sandbox
(1 GiB, a write grant on a scratch directory only) and compares standard output, standard error, exit
code and the files left behind.

**Batch executor core (F2).** No new authority. The inspection of a batch, the preparation and admission
of its answers and the test operations are Noema definitions (`plugins/nyn/NynPlugin/FxBatch.lean`), pure
over the bytes they are given. The glue calls a registered handler only for a request that is active in
EXECUTE mode, from one call site; a code with no handler refuses the whole batch. Other parts register
handlers per operation code with `noema_fx_register_operation`; whatever authority such a handler needs
is that part's own (window kinds, GPU kinds), not this part's. The agreement run is `scripts/fxagree.sh`
(a coordinator command, minutes of gcc time, not a suite test).

## Trusted runtimes for third-party crates (WG-6581, WG-6583)

Emitted Rust calls effectful third-party crates (egui, eframe, wgpu and what they build on) without Noema
modelling their internals. The pattern is the one the actor runtime and foreign objects use: a hand-written,
hash-pinned **trusted runtime** executes effects; pure code never calls it.

**Declaration as data** (`codegen/Codegen/Runtime.lean`, `TrustedRuntime`). The crate name and version, the SHA-256
of its source listing and of its `Cargo.lock`, the direct third-party crates with their registry checksums
(`CratePin`), the targets it builds for (`native`, `wasm32-unknown-unknown`) and its host operations (`HostOp`: a
dotted name, typed parameters, the authority required). `wellFormed` names every problem (missing or malformed
hash, duplicate or unnamed operation, an operation without authority, a parameter that is not a value type, an
unknown target); `canonical` (the identity text) and `toJson` encode it. `TargetSpec.withRuntimes` appends the
runtime's `trustedBase` lines to a target's `trusted` list, so they are in the target's identity and every build
key: a changed pin changes the build key. `noema-host-test` recomputes the source and lock hashes from the files
and refuses a declaration that disagrees. The instance is `Codegen.HostEgui.runtime` (`runtime/noema-host-egui`).

**The boundary.** Pure Noema code returns **commands**: values of the closed sum `Command`, derived from the
declared operations (`commandDecl`, one constructor per operation). The runtime executes a command only if its
authority is in the host's granted set, which is empty by default; an ungranted command is refused by name
(`refused:runtime.host-egui:<op> authority <a> not granted`) and has no effect. The decision is
`TrustedRuntime.authorize` in Lean and `command::execute` in the crate; both print the same text, and the test of
the crate keeps its operation table equal to the declaration. The runtime also refuses a view model it cannot
draw faithfully (a duplicate widget id, a canvas whose pixel count is not width x height, an empty accessibility
label).

**Operations with a scope (WG-6750).** `open_url`, `pick_file` and `write_file` (authorities `app.open_url`,
`app.pick_file`, `app.write_file`) are default-deny like every other operation: the default authority of the host
grants none of them, and a run grants them explicitly (`noema-app --grant app.open_url`, `--grant app.pick_file`,
`--grant-write DIR`). They are answered as host events on the next step, never synchronously: `FilePicked`,
`FilePickCancelled`, `FileWritten` and `HostRefused(id, "<op>.<reason>")`. A grant can carry a scope
(`Authority::grant_in`): the directories `write_file` is confined to (a path outside them, with a `..` component,
or that escapes through a symbolic link, is refused as `write_file.path-outside-grant`), and the URL schemes
`open_url` allows besides `https` (nothing else by default). The results a replay could not reproduce (a pick, a
write) are recorded in the input trace; a replay feeds the recorded result back, opens no dialog, and checks a
write against the recording instead of performing it. The native window's `pick_file` (under the `app.pick_file`
grant) opens the operating system's file dialog through the vendored `rfd` crate (WG-6757; Windows and macOS, modal on
the UI thread, answered as `FilePicked` or `FilePickCancelled` on the next step); on a target with no dialog backend
compiled in (Linux) it is the named refusal `pick_file.no-dialog-backend`; headless runs and tests use a scripted
dialog. The one random input of a run is the entropy of its `Started` event, drawn from the operating system once
and recorded as the trace's first input, so a replay is identical. A trace records the grants it ran under (its first line); replay uses them and refuses by name
(`refused:grants-differ`) if the command line names different grants, so a trace is never replayed under other
authority.

**What is trusted.** The runtime crate (about 900 lines of Rust: view-model mapping, input to typed events,
command executor), egui, eframe and wgpu with their transitive crates (the vendored tree: what `Cargo.lock` pins;
the registry's checksum of each crate is checked by cargo against the vendored copy), the GPU driver and the
browser for the wasm build, and `rustc`/`cargo`. Not covered: third-party code is not read or modelled; the
vendored tree is pinned by checksum, not audited. The emitted application code is not trusted: it is printed from
checked definitions by the Rust target (`#![forbid(unsafe_code)]`), and the runtime crate has `deny(unsafe_code)`
except for the two exported wasm entry points.

**Build.** No network at build time: crates come from `runtime/noema-host-egui/vendor/` (made once by
`cargo vendor --locked` from the committed `Cargo.lock`; the directory is not committed, `vendor.manifest` lists
every crate with its checksum). Known gap: the pinned `rustc` tree of the Rust target (WG-6575) has no `cargo`, so
the runtime crate is built with the development host's `cargo`/`rustc` 1.96.0, outside the sandbox and the
toolchain tree pin. Closing it needs a `cargo` and a wasm32 standard library in the pinned tree, and `wasm-bindgen`
at the version the lock pins, as tool objects.

## TypeScript arithmetic target (WG-7276)

The source printer relies on ECMAScript number and bitwise semantics, including
an unmodified `Math.imul`. Callers supply integer arguments in the declared domains.
The coordinator check in `scripts/check-typescript-target.py` compiles and runs
only a fixed, trusted fixture from the target tests. It checks the Node executable
and TypeScript compiler against `plugins/typescript/pins.json` and trusts their
standard libraries. This check grants no execution authority to ingested programs.

The snapshot emitter verifies the caller-supplied SHA-256, canonical encoding,
dependency closure and kernel typing before lowering. The digest must come from
a trusted inventory. It identifies bytes and does not authenticate the creator
or prove that Rust translation preserves behavior. The emitter prints source
without invoking a compiler. The separate coordinator check
`scripts/check-rust-typescript.py` builds and runs only its fixed in-tree
fixture, with the MIR toolchain and overflow checks disabled for wrapping integer
semantics. It compares compiled Rust, reference evaluation and strict TypeScript
on Node, then exercises an intentionally changed program.
