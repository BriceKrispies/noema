import Noema.Pe.Check
/-!
# The policies the build holds an executable to (WG-6428)

A policy names the roles of an executable's objects, the rules that put an object in a role, the imports
each role's code may reference (its allow-list: explicit, by name) and the startup symbols the entry point
may be.

* `cBackend`: executables of the C backend (`codegen/runtime`): one translation unit holds the program and
  the runtime, so both are the `program` role (no OS function at all); the executor's functions are
  placed in the input section `.nxexec` (`NX_EXEC` in `codegen/runtime/noema_rt.c`) and are the only code
  that may call the OS.  The `toolchain` role is the C library's startup code and import thunks.
* `nynValley`: the nyn valley, linked from the program's object and nyn's runtime and effects objects.
  `nyn_effects` is the executor.  `nyn_runtime` is nyn's own runtime and is NOT clean: its code calls file,
  pipe, process-memory, dynamic-resolution and executable-memory functions (named in `nynRuntimeAllow`).
  It is a role of its own so that the verdict records exactly that list; it is part of nyn's trusted
  runtime and executors (owner decision D3), and moving those calls into the executor object is the fix
  at its source (a task for nyn's runtime, not something this repository can change).

* the `broker` role (WG-6429): the code every Noema-built executable starts with, placed in the input
  section `.nxbroker` in both policies (a section rule comes first, so it holds wherever the broker's object
  sits: inside the C backend's one translation unit, or in the entry object of the valley link).

Every list below is explicit and was read name by name.  An allow-list names the functions the *code of
that role* may reference; the import table of the executable may hold nothing outside their union.
-/
namespace Noema.Pe

/-- Memory, string and character functions of the C library: no file, network or process effect. -/
def libcPlain : List String :=
  ["calloc", "free", "malloc", "realloc", "memchr", "memcmp", "memcpy", "memmove", "memset", "strcmp", "strlen",
   "strncmp", "strcpy", "strncpy", "strncat", "strrchr", "strchr", "strstr", "strtoll", "strtoull", "strerror", "qsort", "frexp",
   "_errno", "getenv", "__intrinsic_setjmpex", "longjmp"]

/-- Operations on streams that are already open (standard input, output and error, or a stream the executor
returned): none of them opens, creates, renames or removes a file. -/
def streamOps : List String :=
  ["__acrt_iob_func", "_fileno", "_setmode", "fclose", "ferror", "fflush", "fgetc", "fgets", "fputc", "fputs",
   "fread", "fwrite", "getchar", "putchar", "puts", "_fseeki64", "_ftelli64", "rewind", "exit", "abort"]

/-- What program code and the runtime that is built with it may reference. -/
def programAllow : List String := libcPlain ++ streamOps

/-- The C library's start-up code and its import thunks (mingw-w64, UCRT): initialisation, exception
handling, thread-local storage and the pseudo-relocation pass of the start-up code (`VirtualProtect`,
`VirtualQuery`: the C runtime's own relocation of auto-imported data, trusted base). -/
def toolchainAllow : List String :=
  ["DeleteCriticalSection", "__stdio_common_vsscanf", "EnterCriticalSection", "GetLastError", "InitializeCriticalSection",
   "LeaveCriticalSection", "SetUnhandledExceptionFilter", "Sleep", "TlsGetValue", "VirtualProtect", "VirtualQuery",
   "__acrt_iob_func", "__daylight", "__p___argc", "__p___argv", "__p___wargv", "__p__commode", "__p__environ",
   "__p__fmode", "__p__wenviron", "__setusermatherr", "__stdio_common_vfprintf", "__stdio_common_vfwprintf",
   "__stdio_common_vsprintf", "__timezone", "__tzname", "__C_specific_handler", "_exit", "_tzset", "_cexit", "_configure_narrow_argv", "_configure_wide_argv",
   "_crt_at_quick_exit", "_crt_atexit", "_errno", "_initialize_narrow_environment", "_initialize_wide_environment",
   "_initterm", "_set_app_type", "_set_invalid_parameter_handler", "_set_new_mode", "abort", "calloc", "free",
   "fwrite", "malloc", "memcpy", "memset", "realloc", "signal", "strlen", "strncmp", "tan", "pthread_getspecific",
   "pthread_key_create", "pthread_mutex_init", "pthread_mutex_lock", "pthread_mutex_unlock", "pthread_once",
   "pthread_setspecific"]

def toolchainRules : List (Matcher × String) :=
  [(.obj "crt2.o", "toolchain"), (.obj "crtbegin.o", "toolchain"), (.obj "crtend.o", "toolchain"),
   (.obj ".a(", "toolchain"), (.obj "*fill*", "toolchain")]

/-- What the MinGW threading library (`libpthread.a`) calls: thread, event, semaphore, critical-section and
timing functions of the OS, and nothing for files or the network.  It is toolchain, trusted base: the link
puts it in whenever the runtime uses threads. -/
def winpthreadAllow : List String :=
  ["AddVectoredExceptionHandler", "CloseHandle", "CreateEventA", "CreateSemaphoreA", "DuplicateHandle",
   "GetCurrentProcess", "GetCurrentProcessId", "GetCurrentThread", "GetCurrentThreadId", "GetHandleInformation",
   "GetProcessAffinityMask", "GetSystemTimeAsFileTime", "GetThreadContext", "GetThreadPriority", "GetTickCount64",
   "IsDebuggerPresent", "OpenProcess", "OutputDebugStringA", "RaiseException", "ReleaseSemaphore",
   "RemoveVectoredExceptionHandler", "ResetEvent", "ResumeThread", "SetEvent", "SetLastError",
   "SetProcessAffinityMask", "SetThreadContext", "SetThreadPriority", "SuspendThread", "TlsAlloc", "TlsSetValue",
   "TryEnterCriticalSection", "WaitForMultipleObjects", "WaitForSingleObject", "__intrinsic_setjmpex",
   "_beginthreadex", "_endthreadex", "_strdup", "_ultoa", "longjmp", "memmove", "memset"]

/-- The broker (WG-6429): the code every Noema-built executable starts with (`codegen/runtime/noema_broker.c`
and the shared `noema_appc.c`, placed in the input section `.nxbroker`).  It creates an AppContainer for the
run, grants it the switched directories, copies the executable into a private staging directory, starts the
copy inside the container under a Job Object and waits for it.  Its allow-list is explicit and is read name
by name: process and job creation, the token and ACL functions, the directory and staging file functions,
the journal file, and the environment and command line it forwards.  There is no dynamic resolution
(`GetProcAddress`, `LoadLibrary`) and no executable memory in it: the network capability is built from its
well-known SID string. -/
def brokerOs : List String :=
  ["AssignProcessToJobObject", "CloseHandle", "ConvertStringSidToSidW", "CopyFileW",
   "CreateAppContainerProfile", "CreateDirectoryW", "CreateFileW", "CreateIoCompletionPort",
   "CreateJobObjectW", "CreateMutexW", "CreateProcessW", "DeleteAppContainerProfile", "DeleteFileW",
   "DeleteProcThreadAttributeList", "DuplicateHandle", "FindClose", "FindFirstFileW", "FindNextFileW",
   "FreeEnvironmentStringsW", "FreeSid", "GetCommandLineW", "GetCurrentProcess", "GetCurrentProcessId",
   "GetEnvironmentStringsW", "GetEnvironmentVariableW", "GetExitCodeProcess", "GetFileAttributesW",
   "GetFullPathNameW", "GetLastError", "GetModuleFileNameW", "GetNamedSecurityInfoW", "GetProcessTimes",
   "GetQueuedCompletionStatus", "GetStdHandle", "GetTempPathW", "GetTickCount", "GetTokenInformation",
   "InitializeProcThreadAttributeList", "LocalFree", "MultiByteToWideChar", "OpenProcessToken",
   "QueryPerformanceCounter", "ReleaseMutex", "RemoveDirectoryW", "ResumeThread", "SetEntriesInAclW",
   "SetFileAttributesW", "SetInformationJobObject", "SetLastError", "SetNamedSecurityInfoW",
   "TerminateJobObject", "TerminateProcess", "UpdateProcThreadAttribute", "WaitForSingleObject", "WriteFile",
   "_wcsdup", "_wcsnicmp", "wcscmp", "wcslen", "wcsrchr"]

def brokerAllow : List String := programAllow ++ brokerOs

def brokerRole : RoleSpec := { name := "broker", allow := brokerAllow }

def toolchainRole : RoleSpec := { name := "toolchain", allow := toolchainAllow, scanData := false, resync := true }

/-- The executor of the C backend (`codegen/runtime/noema_win.c`, `noema_fx_file.c` and the effect performer
of `noema_rt.c`): window, file and clock calls, the gate-checked file executor, and the dynamic loading of
the window system's optional entry points. -/
def cBackendExecutorAllow : List String :=
  ["AcquireSRWLockExclusive", "AdjustWindowRectExForDpi", "ClientToScreen", "ClipCursor", "CloseHandle",
   "CreateFileW", "CreateThread", "CreateWindowExW", "DefWindowProcW", "DestroyWindow", "DispatchMessageW", "GetClientRect",
   "GetCursorPos", "GetDC", "GetDpiForWindow", "GetFileInformationByHandle", "GetFileInformationByHandleEx",
   "GetForegroundWindow", "GetLastError", "GetModuleHandleW", "GetMonitorInfoW", "GetProcAddress", "GetRawInputData",
   "GetWindowLongPtrW", "GetWindowRect", "LoadCursorW", "LoadLibraryW", "MonitorFromWindow", "MoveFileExW",
   "MultiByteToWideChar", "PeekMessageW", "RegisterClassExW", "RegisterRawInputDevices", "ReleaseDC",
   "ReleaseSRWLockExclusive", "ScreenToClient", "SetEndOfFile", "SetFileInformationByHandle", "SetFilePointerEx",
   "SetProcessDpiAwarenessContext", "SetWindowLongPtrW", "SetWindowPos", "SetWindowTextW", "ShowCursor",
   "CreateFileMappingW", "MapViewOfFile", "GetFileSizeEx", "ReadFile",
   "SleepConditionVariableSRW", "StretchDIBits", "TranslateMessage", "WakeConditionVariable",
   "WideCharToMultiByte", "__acrt_iob_func", "_close", "_commit", "_errno", "_fileno", "_findclose", "_findfirst64",
   "_findnext64", "_fseeki64", "_ftelli64", "_open", "_open_osfhandle", "_setmode", "_stat64", "_strdup",
   "_timespec64_get", "_wcsdup", "_wfdopen", "_wmkdir", "_wremove", "calloc", "fclose", "ferror", "fflush", "fopen",
   "fread", "free", "freopen", "fseek", "ftell", "fwrite", "getchar", "getenv", "malloc", "memcmp", "memcpy", "qsort",
   "rand_s", "realloc", "remove", "strcmp", "strerror", "strlen", "strncat", "strncpy", "wcscmp", "wcslen"]

def cBackend : Policy :=
  { name := "c-backend"
    roles := [{ name := "program", allow := programAllow },
              { name := "executor", allow := cBackendExecutorAllow, syscalls := false, scanData := false },
              brokerRole,
              toolchainRole]
    rules := [(.sec ".nxexec", "executor"), (.sec ".nxbroker", "broker")] ++ toolchainRules
    defaultRole := "program"
    entry := ["mainCRTStartup", "WinMainCRTStartup"]
    tlsRoles := ["toolchain"] }

/-- What Noema's own executor for the valley (the `noemafxdev` bundle linked as `nyn_effects`, WG-6397) calls
beyond nyn's: the Vulkan loader (`LoadLibraryExA` of vulkan-1.dll), the open-time path check of the scoped file
kinds (WG-6426: handle information, final names), per-monitor DPI window placement, the device log and crash
note, and C library helpers. -/
def noemaExecutorExtra : List String :=
  ["AdjustWindowRectExForDpi", "CreateFileW", "GetCommandLineA", "GetDpiForWindow", "GetFileInformationByHandle",
   "GetFileInformationByHandleEx", "GetMonitorInfoW", "GetWindowLongPtrW", "GetWindowRect", "LoadLibraryExA",
   "MonitorFromWindow", "SetEndOfFile", "SetFileInformationByHandle", "SetFilePointerEx",
   "SetProcessDpiAwarenessContext", "SetUnhandledExceptionFilter", "SetWindowLongPtrW", "SetWindowPos",
   "StretchDIBits", "__intrinsic_setjmpex", "__stdio_common_vsscanf", "_close", "_open_osfhandle", "_wcsdup",
   "_wfdopen", "frexp", "getchar", "putchar", "rand_s", "signal", "strchr", "strncat", "strstr",
   "_findfirst64", "_findnext64", "_findclose", "_strdup", "freopen", "qsort", "strncmp", "strncpy", "longjmp",
   "GetCurrentProcess", "QueryPerformanceFrequency", "K32GetProcessMemoryInfo",
   -- WG-6448: world files mapped read-only once (the unchanged authority check first), prefetched by a thread
   "CreateFileMappingW", "MapViewOfFile", "_timespec64_get",
   -- WG-6448: ranged file reads straight into the program's block (after the unchanged authority check)
   "GetFileSizeEx", "ReadFile"]

/-- What the telemetry of an executor unit (`codegen/runtime/noema_tel.c`, WG-6472) calls beyond the above, and only that.
Everything else it uses is already in `noemaExecutorExtra` or `nynExecutorAllow`: `CreateThread`, `CreateEventW`,
`SetEvent`, `WaitForSingleObject`, `CloseHandle`, `QueryPerformanceCounter`, `QueryPerformanceFrequency`,
`GetModuleHandleW`, `GetCurrentProcess`, `MultiByteToWideChar` and the gate-checked file open for the trace.  The
trace file is opened by the executor's own file opener, so it needs no file function of its own.
* `GetCurrentThread`, `GetCurrentThreadId`: the program thread names itself, and the span edge keeps every other
  thread of the process out of the program thread's ring.
* `DuplicateHandle`: turns the pseudo handle of the program thread into a real one the sampler thread can use.
* `SuspendThread`, `ResumeThread`, `GetThreadContext`: the sampler reads the program thread's instruction pointer.
* `CreateWaitableTimerExW`, `SetWaitableTimer`: a high-resolution timer for the sampler's 1 kHz tick (a plain `Sleep`
  or wait rounds up to the system tick, about 15 ms). -/
def telemetryExtra : List String :=
  ["GetCurrentThread", "GetCurrentThreadId", "DuplicateHandle", "SuspendThread", "ResumeThread", "GetThreadContext",
   "CreateWaitableTimerExW", "SetWaitableTimer"]

/-- nyn's effects executor (`nyn_effects`): windows, input, events and the file kinds of the valley. -/
def nynExecutorAllow : List String :=
  ["AcquireSRWLockExclusive", "AdjustWindowRect", "ClientToScreen", "ClipCursor", "CloseHandle", "CreateEventW",
   "CreateThread", "CreateWindowExW", "DefWindowProcW", "DestroyWindow", "DispatchMessageW", "GetClientRect",
   "GetCursorPos", "GetDC", "GetForegroundWindow", "GetLastError", "GetModuleHandleA", "GetModuleHandleW",
   "GetProcAddress", "GetRawInputData", "LoadCursorW", "LoadLibraryA", "LoadLibraryW", "MoveFileExW",
   "MsgWaitForMultipleObjectsEx", "MultiByteToWideChar", "PeekMessageW", "PostMessageW", "QueryPerformanceCounter",
   "RegisterClassExW", "RegisterRawInputDevices", "ReleaseDC", "ReleaseSRWLockExclusive", "ScreenToClient",
   "SetEvent", "SetWindowTextW", "ShowCursor", "ShowWindow", "SleepConditionVariableSRW", "TranslateMessage",
   "WaitForSingleObject", "WakeConditionVariable", "WideCharToMultiByte", "__acrt_iob_func", "_commit", "_errno",
   "_fileno", "_fseeki64", "_ftelli64", "_setmode", "_timespec64_get", "_wfopen", "_wmkdir", "_wremove", "abort",
   "calloc", "fclose", "ferror", "fflush", "fopen", "fputc", "fread", "free", "fseek", "ftell", "fwrite", "getenv",
   "malloc", "memcmp", "memcpy", "memmove", "memset", "realloc", "strcmp", "strcpy", "strlen", "strrchr", "wcscat",
   "wcscmp", "wcscpy", "wcslen"] ++ noemaExecutorExtra ++ telemetryExtra

/-- nyn's runtime object (`nyn_runtime`): what it calls today, recorded as it is.  Named pipes, directory
search, file deletion and rename, another process's memory, dynamic resolution and executable memory are all
in this list; they are the reason the role is separate from the executor. -/
def nynRuntimeAllow : List String :=
  ["AcquireSRWLockExclusive", "CloseHandle", "ConnectNamedPipe", "CreateDirectoryA", "CreateEventA",
   "CreateNamedPipeA", "CreateThread", "DeleteFileA", "DisconnectNamedPipe", "FindClose", "FindFirstFileA",
   "FindNextFileA", "FlushFileBuffers", "FlushInstructionCache", "GetCommandLineA", "GetComputerNameA",
   "GetCurrentDirectoryA", "GetCurrentProcess", "GetCurrentProcessId", "GetCurrentThreadId", "GetLastError",
   "GetModuleFileNameA", "GetProcAddress", "GetSystemTimes", "GlobalMemoryStatusEx", "LoadLibraryA", "LoadLibraryW",
   "MoveFileExA", "QueryPerformanceCounter", "QueryPerformanceFrequency", "ReadFile", "ReadProcessMemory",
   "ReleaseSRWLockExclusive", "RtlLookupFunctionEntry", "SetEvent", "Sleep", "SwitchToThread", "TlsAlloc",
   "TlsGetValue", "TlsSetValue", "VirtualAlloc", "VirtualFree", "VirtualProtect", "WaitForSingleObject", "WriteFile",
   "__acrt_iob_func", "_fseeki64", "_timespec64_get", "abort", "calloc", "fclose", "ferror", "fflush", "fgetc",
   "fgets", "fopen", "fputc", "fputs", "fread", "free", "fwrite", "getenv", "malloc", "memchr", "memcmp", "memcpy",
   "memmove", "memset", "qsort", "realloc", "rewind", "strcmp", "strcpy", "strlen", "strncmp", "strtoll",
   "strtoull"]

def nynValley : Policy :=
  { name := "nyn-valley"
    roles := [{ name := "program", allow := programAllow },
              { name := "runtime", allow := nynRuntimeAllow },
              { name := "executor", allow := nynExecutorAllow, syscalls := false, scanData := false },
              brokerRole,
              { name := "winpthread", allow := toolchainAllow ++ winpthreadAllow, scanData := false, resync := true },
              toolchainRole]
    rules := [(.sec ".nxbroker", "broker"), (.obj "nyn_effects", "executor"), (.obj "nyn_runtime", "runtime"),
              (.obj "libpthread.a(", "winpthread")] ++
      toolchainRules
    defaultRole := "program"
    entry := ["mainCRTStartup", "WinMainCRTStartup"]
    tlsRoles := ["toolchain", "winpthread"] }

/-- nyn's work executor (`nyn_work`, `nyn_work_host`): the worker threads of the programs that fan a loop out
(thread, condition-variable and lock functions, the processor count, one-time initialisation and
allocation for the workers' stacks, and C library helpers).  No file, network or process function. -/
def nynWorkAllow : List String :=
  ["AcquireSRWLockExclusive", "CloseHandle", "CreateThread", "GetActiveProcessorCount", "GetCurrentThreadId",
   "InitOnceExecuteOnce", "InitializeConditionVariable", "InitializeSRWLock", "QueryPerformanceCounter",
   "QueryPerformanceFrequency", "ReleaseSRWLockExclusive", "SleepConditionVariableSRW", "Sleep", "SwitchToThread",
   "VirtualAlloc", "VirtualFree", "WaitForSingleObject", "WakeAllConditionVariable", "WakeConditionVariable",
   "__acrt_iob_func", "abort", "fflush", "fprintf", "fputc", "fputs", "free", "fwrite", "getenv", "malloc",
   "memcpy", "memset", "snprintf"]

/-- The bake tools (`valley_export`, `bake_*`, `world_index_valley`) built from nyn's own executor and work
objects: the valley policy with the work role.  The proof that the route builds them; the executor is nyn's
(windows, input, files). -/
def nynBakeNyn : Policy :=
  { nynValley with
    name := "nyn-bake-nyn"
    roles := nynValley.roles ++ [{ name := "work", allow := nynWorkAllow, scanData := false }]
    rules := [(.obj "nyn_work", "work")] ++ nynValley.rules }


/-- What Noema's own file and write executor for the nyn programs (`plugins/nyn/runtime/noema_fx_nyn.c` over the
Noema runtime and `codegen/runtime/noema_fx_file.c`, built by `plugins/nyn/scripts/build-fx-object.sh`) calls in the
code it places in `.nxexec`: files opened by handle with the open-time path check, rename, directory search, the
reader threads of asynchronous reads, the standard streams, and C library helpers.  No window, input, GPU,
dynamic resolution or process function. -/
def nynBakeFileAllow : List String :=
  ["AcquireSRWLockExclusive", "CloseHandle", "CreateFileW", "CreateThread", "GetFileInformationByHandle",
   "GetFileInformationByHandleEx", "GetLastError", "MoveFileExW", "MultiByteToWideChar", "ReleaseSRWLockExclusive",
   "SetEndOfFile", "SetFileInformationByHandle", "SetFilePointerEx", "SleepConditionVariableSRW",
   "WakeConditionVariable", "WideCharToMultiByte", "__acrt_iob_func", "_close", "_commit", "_errno", "_fileno",
   "_findclose", "_findfirst64", "_findnext64", "_fseeki64", "_ftelli64", "_open_osfhandle", "_setmode", "_strdup",
   "_timespec64_get", "_wcsdup", "_wfdopen", "_wmkdir", "_wremove", "abort", "calloc", "fclose", "ferror", "fflush",
   "fopen", "fprintf", "fputc", "fread", "free", "freopen", "fwrite", "getchar", "getenv", "malloc", "memcmp",
   "memcpy", "memmove", "memset", "putchar", "qsort", "rand_s", "realloc", "snprintf", "sprintf", "strchr", "strcmp",
   "strcpy", "strdup", "strlen", "strncat", "strncmp", "strncpy", "strrchr", "strstr", "wcscmp", "wcslen"]

/-- The executor role of the bake tools: the file functions above and the telemetry of the unit
(`codegen/runtime/noema_tel.c`, WG-6472: its thread, event, timer and sampling functions, off unless `--telemetry`). -/
def nynBakeExecutorAllow : List String :=
  nynBakeFileAllow ++ programAllow ++ telemetryExtra ++
    ["CreateEventW", "SetEvent", "WaitForSingleObject", "GetCurrentProcess", "GetModuleHandleW",
     "QueryPerformanceCounter", "QueryPerformanceFrequency"]

/-- The bake tools built from the one Noema executor object (`noema_fx.o`: the file and write executor, the host
loop, the buffer storage, the work executor and the telemetry, WG-6470).  The unit's default role is the program
role (no OS function); each OS-touching part of the host is in an input section of its own with a role of its own:
`.nxexec` the file executor and telemetry, `.nxcrt` the dynamic resolution of the C math entries of ucrtbase.dll,
`.nxwork` the worker threads of a parallel operation, `.nxclock` the performance counter of the tick event.  The
rest of the object (the telemetry, whose functions are not sectioned, the buffer storage and the host loop) takes the
executor role by its object name, after the section rules; its allow-list is the boundary. -/
def nynBake : Policy :=
  { name := "nyn-bake"
    roles := [{ name := "program", allow := programAllow },
              { name := "executor", allow := nynBakeExecutorAllow, syscalls := false, scanData := false },
              { name := "crt", allow := programAllow ++ ["GetProcAddress", "LoadLibraryW"], syscalls := false,
                scanData := false },
              { name := "work", allow := programAllow ++
                  ["AcquireSRWLockExclusive", "CloseHandle", "CreateThread", "GetActiveProcessorCount",
                   "InitializeConditionVariable", "InitializeSRWLock", "ReleaseSRWLockExclusive", "SleepConditionVariableSRW", "WaitForSingleObject",
                   "WakeAllConditionVariable"], syscalls := false, scanData := false },
              { name := "clock", allow := programAllow ++ ["QueryPerformanceCounter", "QueryPerformanceFrequency"],
                syscalls := false, scanData := false },
              brokerRole,
              { name := "winpthread", allow := toolchainAllow ++ winpthreadAllow, scanData := false, resync := true },
              toolchainRole]
    rules := [(.sec ".nxbroker", "broker"), (.sec ".nxexec", "executor"), (.sec ".nxcrt", "crt"),
              (.sec ".nxwork", "work"), (.sec ".nxclock", "clock"), (.obj "nyn_effects", "executor"),
              (.obj "libpthread.a(", "winpthread")] ++ toolchainRules
    defaultRole := "program"
    entry := ["mainCRTStartup", "WinMainCRTStartup"]
    tlsRoles := ["toolchain", "winpthread"] }

end Noema.Pe
