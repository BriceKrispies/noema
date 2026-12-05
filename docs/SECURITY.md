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
