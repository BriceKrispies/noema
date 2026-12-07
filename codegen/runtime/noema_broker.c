/*
 * noema_broker.c: every Noema-built executable starts as a broker (WG-6429).  TRUSTED BASE.
 *
 * The first thing an executable does is `nbk_enter`.  Outside an AppContainer it is the broker:
 *
 *   1. it reads the access switches (`nrt_take_switches`, the parser of WG-6427) and has the program's
 *      prologue run up to `nrt_auth_done`, which admits each switch against the embedded authority
 *      manifest (a switch beyond it ends the run, exit 15, before anything was granted);
 *   2. it creates an AppContainer profile of its own for this run and grants its SID exactly the
 *      admitted directories (`--allow-read DIR`: read, no execute; `--allow-write DIR`: read, write and
 *      delete, no execute), plus the network capability only for an admitted `--allow-net`;
 *   3. it copies the executable into a private staging directory (the executable and nothing else is
 *      what the AppContainer can read of the program's own files), and re-launches that copy with the
 *      same command line inside the AppContainer, under a Job Object (kill on close, one process, a
 *      memory limit of 8 GiB, UI limits as below);
 *   4. it forwards standard input, output and error (the worker inherits the broker's handles), waits,
 *      returns the worker's exit code, and reports a worker that died of an exception with its code;
 *   5. it revokes every ACE it added, deletes the staging directory and the profile.
 *
 * The worker is the same program, started by the broker: it detects that it is inside an AppContainer
 * (its own token says so; nothing in the command line or the environment can claim it) and runs the
 * program.  It applies the command gate and the scoped file checks exactly as before: the OS layer and
 * the gate are two layers.  A process that is already inside an AppContainer when it starts (the render
 * harness, `noema-sandbox-demo`) runs directly: the outer sandbox already applies, and an AppContainer
 * cannot create another.  No marker is passed: the token is the marker, and it cannot be a source of a grant.
 *
 * Windowed runs (decision option (a) of WG-6310, which is open in Workgraph; the profile the task text
 * asks for when no decision is recorded): when the manifest holds a window or input kind, the Job
 * Object leaves out the desktop and USER-handle limits so the worker can create its window; clipboard,
 * global atoms, exit-windows, display settings and system parameters stay restricted.  Every other run
 * has all of the limits.
 *
 * Crash journal: the profile, the staging directory and each granted directory are recorded in
 * %LOCALAPPDATA%\Noema\sandbox\pending before they are touched, in the launcher's format, so a broker
 * that is killed is cleaned up by the next launcher run or `noema sandbox cleanup`.
 *
 * All broker code is placed in the section `.nxbroker`: the byte-level check (`Noema.Pe.Policies`, role
 * `broker`) lets only that section call the OS functions of its explicit allow-list.
 *
 * Exit codes of the broker itself: 15 a refused switch (as the runtime), 16 the sandbox could not be
 * made (nothing was run: fail closed).  Otherwise the worker's exit code.
 *
 * This file follows `noema_appc.c` in a build (one translation unit, or the entry object).
 */
#ifndef NOEMA_BROKER_C
#define NOEMA_BROKER_C

#ifndef _WIN32
int nbk_enter(int argc, char **argv, void (*prologue)(void), int *code) {
  (void)argc; (void)argv; (void)prologue; (void)code;
  return 0;
}
#else
#ifndef NOEMA_APPC_C
#error "noema_broker.c needs noema_appc.c before it"
#endif

#define NBK_FN static __attribute__((section(".nxbroker"), noinline))
#define NBK_MEMORY_LIMIT ((SIZE_T)8 << 30)

/* The runtime's side of the broker (`noema_rt.c`).  Built into the runtime's translation unit they are the
 * runtime's own functions.  Built as the entry object of a link, this file holds weak definitions of them
 * that the runtime of the effects part (strong definitions) replaces: an executable that links a runtime
 * without them, or none, gets the defaults below, which say there is no broker interface (`nrt_broker_prologue`
 * answers -1) and admit nothing.  (A weak undefined reference does not link with the PE linker; a weak
 * definition does.) */
#ifdef NOEMA_RT_C
extern const char *nrt_take_switches(int *argc, char **argv);
extern int nrt_broker_prologue(void (*prologue)(void));
extern int nrt_adm_count(void);
extern int nrt_adm_get(int i, int *sw, const char **value);
extern int nrt_manifest_has_window(void);
#else
#define NBK_WEAK_FN __attribute__((weak, section(".nxbroker"), noinline))
NBK_WEAK_FN const char *nrt_take_switches(int *argc, char **argv) { (void)argc; (void)argv; return NULL; }
NBK_WEAK_FN int nrt_broker_prologue(void (*prologue)(void)) { (void)prologue; return -1; }
NBK_WEAK_FN int nrt_adm_count(void) { return 0; }
NBK_WEAK_FN int nrt_adm_get(int i, int *sw, const char **value) { (void)i; (void)sw; (void)value; return 0; }
NBK_WEAK_FN int nrt_manifest_has_window(void) { return 0; }
#endif

/* is this process inside an AppContainer?  (TokenIsAppContainer = 29) */
NBK_FN int nbk_in_container(void) {
  HANDLE tok = NULL;
  DWORD is = 0, len = 0;
  int yes = 0;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) return 0;
  if (GetTokenInformation(tok, (TOKEN_INFORMATION_CLASS)29, &is, sizeof is, &len)) yes = is != 0;
  CloseHandle(tok);
  return yes;
}

/* one directory grant: the full path, the access mask and whether it was written to the DACL */
typedef struct { WCHAR *path; DWORD mask; int done; } nbk_grant;

#define NBK_MAX_GRANTS 64

/* the command line after the program name, as the OS gave it to this process (no re-quoting) */
NBK_FN const WCHAR *nbk_rest_of_command_line(void) {
  const WCHAR *p = GetCommandLineW();
  if (*p == L'"') {
    p++;
    while (*p && *p != L'"') p++;
    if (*p) p++;
  } else {
    while (*p && *p != L' ' && *p != L'\t') p++;
  }
  while (*p == L' ' || *p == L'\t') p++;
  return p;
}

/* the exit code of a worker that died of an exception, in words */
NBK_FN const char *nbk_exception_name(DWORD c) {
  switch (c) {
  case 0xC0000005u: return "access violation";
  case 0xC000001Du: return "illegal instruction";
  case 0xC0000025u: return "non-continuable exception";
  case 0xC0000094u: return "integer divide by zero";
  case 0xC00000FDu: return "stack overflow";
  case 0xC0000135u: return "a DLL was not found";
  case 0xC0000142u: return "a DLL failed to initialise";
  case 0xC0000374u: return "heap corruption";
  case 0xC0000409u: return "stack buffer overrun or fast fail";
  case 0xC0000017u: return "no memory";
  case 0xC000012Du: return "commit limit reached";
  default: return "exception";
  }
}

/* the environment block of the worker: this process's, without the three temp variables, plus
 * LOCALAPPDATA = the staging directory (CreateProcess for an AppContainer needs one) */
NBK_FN WCHAR *nbk_environment(const WCHAR *stage) {
  WCHAR *env = GetEnvironmentStringsW();
  size_t total = 0, cap, k = 0;
  WCHAR *out;
  if (env == NULL) return NULL;
  while (env[total]) total += wcslen(env + total) + 1;
  cap = total + wcslen(stage) + 128;
  out = (WCHAR *)calloc(cap, sizeof(WCHAR));
  if (out == NULL) { FreeEnvironmentStringsW(env); return NULL; }
  for (const WCHAR *e = env; *e; e += wcslen(e) + 1) {
    if (*e == L'=') { /* the per-drive current directories */
      size_t n = wcslen(e) + 1;
      memcpy(out + k, e, n * sizeof(WCHAR));
      k += n;
      continue;
    }
    if (!_wcsnicmp(e, L"LOCALAPPDATA=", 13) || !_wcsnicmp(e, L"TEMP=", 5) || !_wcsnicmp(e, L"TMP=", 4)) continue;
    {
      size_t n = wcslen(e) + 1;
      memcpy(out + k, e, n * sizeof(WCHAR));
      k += n;
    }
  }
  k += nappc_cat(out + k, cap - k, L"LOCALAPPDATA=", stage, NULL) + 1;
  out[k] = 0;
  FreeEnvironmentStringsW(env);
  return out;
}

/* the private temporary directory of the AppContainer: LOCALAPPDATA\Packages\<profile>\AC\Temp under the
 * staging directory (GetTempPath in an AppContainer ignores TMP and TEMP).  The user keeps full control,
 * the AppContainer may read, write and delete, nothing there can be executed. */
NBK_FN int nbk_make_temp(const WCHAR *stage, const WCHAR *profile, PSID acsid) {
  const WCHAR *parts[4] = { L"Packages", profile, L"AC", L"Temp" };
  size_t L = wcslen(stage) + 256;
  WCHAR *d = (WCHAR *)calloc(L, sizeof(WCHAR));
  HANDLE tok = NULL;
  DWORD tl = 0;
  PTOKEN_USER tu = NULL;
  int ok = 0;
  if (d == NULL) return nappc_fail("memory");
  nappc_cat(d, L, stage, NULL);
  for (int i = 0; i < 4; i++) {
    size_t n = wcslen(d);
    nappc_cat(d + n, L - n, L"\\", parts[i], NULL);
    if (!CreateDirectoryW(d, NULL)) { free(d); return nappc_fail("create temp directory"); }
  }
  if (OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) {
    GetTokenInformation(tok, TokenUser, NULL, 0, &tl);
    tu = (PTOKEN_USER)malloc(tl ? tl : 1);
    if (tu != NULL && GetTokenInformation(tok, TokenUser, tu, tl, &tl)) {
      EXPLICIT_ACCESSW ea[2];
      PACL nw = NULL;
      memset(ea, 0, sizeof ea);
      ea[0].grfAccessPermissions = GENERIC_ALL;
      ea[0].grfAccessMode = GRANT_ACCESS;
      ea[0].grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
      ea[0].Trustee.TrusteeForm = TRUSTEE_IS_SID;
      ea[0].Trustee.TrusteeType = TRUSTEE_IS_USER;
      ea[0].Trustee.ptstrName = (LPWSTR)tu->User.Sid;
      ea[1].grfAccessPermissions = FILE_GENERIC_READ | FILE_GENERIC_WRITE | DELETE;
      ea[1].grfAccessMode = GRANT_ACCESS;
      ea[1].grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
      ea[1].Trustee.TrusteeForm = TRUSTEE_IS_SID;
      ea[1].Trustee.TrusteeType = TRUSTEE_IS_WELL_KNOWN_GROUP;
      ea[1].Trustee.ptstrName = (LPWSTR)acsid;
      if (SetEntriesInAclW(2, ea, NULL, &nw) == ERROR_SUCCESS) {
        ok = SetNamedSecurityInfoW(d, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
                                   NULL, NULL, nw, NULL) == ERROR_SUCCESS;
        LocalFree(nw);
      }
    }
  }
  free(tu);
  if (tok != NULL) CloseHandle(tok);
  free(d);
  return ok ? 1 : nappc_fail("temp directory ACL");
}

/* The UI limits of the Job Object.  All of them, except for a windowed run (see the head of the file). */
NBK_FN DWORD nbk_ui_limits(int windowed) {
  DWORD l = JOB_OBJECT_UILIMIT_DISPLAYSETTINGS | JOB_OBJECT_UILIMIT_EXITWINDOWS | JOB_OBJECT_UILIMIT_GLOBALATOMS |
            JOB_OBJECT_UILIMIT_READCLIPBOARD | JOB_OBJECT_UILIMIT_SYSTEMPARAMETERS | JOB_OBJECT_UILIMIT_WRITECLIPBOARD;
  if (!windowed) l |= JOB_OBJECT_UILIMIT_DESKTOP | JOB_OBJECT_UILIMIT_HANDLES;
  return l;
}

/* An inheritable duplicate of one of this process's standard handles; NULL when there is none. */
NBK_FN HANDLE nbk_std_dup(DWORD which) {
  HANDLE h = GetStdHandle(which), d = NULL;
  if (h == NULL || h == INVALID_HANDLE_VALUE) return NULL;
  if (!DuplicateHandle(GetCurrentProcess(), h, GetCurrentProcess(), &d, 0, TRUE, DUPLICATE_SAME_ACCESS)) return NULL;
  return d;
}

/* Runs the worker.  Returns the exit code of the run, or 16 when the sandbox could not be made. */
NBK_FN int nbk_launch(int ngr, const int *sws, char **vals, int windowed, int net) {
  int result = 16;
  WCHAR profile[96], jpath[MAX_PATH + 160], exe[MAX_PATH * 4], full[MAX_PATH * 4];
  PSID acsid = NULL, netsid = NULL;
  int profile_made = 0, journaled = 0, stage_made = 0, copy_made = 0, resumed = 0;
  SECURITY_CAPABILITIES sc;
  SID_AND_ATTRIBUTES capattr;
  HANDLE job = NULL, port = NULL, proc = NULL, thr = NULL;
  HANDLE hin = NULL, hout = NULL, herr = NULL;
  LPPROC_THREAD_ATTRIBUTE_LIST attrs = NULL;
  WCHAR *wstage = NULL, *wstaged = NULL, *envblock = NULL;
  nappc_WBuf cmd = { NULL, 0, 0 };
  nbk_grant gr[NBK_MAX_GRANTS];
  int ng = 0;
  DWORD exitcode = 0;
  int mem_hit = 0;
  memset(&sc, 0, sizeof sc);
  memset(gr, 0, sizeof gr);
  nappc_err[0] = 0;

  /* --- what is granted: validate everything before anything is touched --- */
  for (int i = 0; i < ngr; i++) {
    WCHAR *p;
    DWORD n, at;
    if (sws[i] == 2) continue; /* --allow-net: a capability, not a directory */
    if (ng >= NBK_MAX_GRANTS) { nappc_fail("too many directory grants"); goto done; }
    p = nappc_wide(vals[i]);
    if (p == NULL) { nappc_fail("grant path is not valid UTF-8"); goto done; }
    n = GetFullPathNameW(p, MAX_PATH * 4, full, NULL);
    free(p);
    if (n == 0 || n >= MAX_PATH * 4) { nappc_fail("grant path cannot be resolved"); goto done; }
    at = GetFileAttributesW(full);
    if (at == INVALID_FILE_ATTRIBUTES || !(at & FILE_ATTRIBUTE_DIRECTORY)) { nappc_fail("grant path is not an existing directory"); goto done; }
    if (n <= 3) { nappc_fail("refusing to grant a drive root"); goto done; }
    gr[ng].path = _wcsdup(full);
    gr[ng].mask = sws[i] == 0 ? (DWORD)(FILE_GENERIC_READ & ~(DWORD)FILE_EXECUTE)
                              : (DWORD)(FILE_GENERIC_READ | FILE_GENERIC_WRITE | DELETE);
    gr[ng].done = 0;
    ng++;
  }

  /* --- this program, and the profile that will run its copy --- */
  { DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH * 4);
    if (n == 0 || n >= MAX_PATH * 4) { nappc_fail("executable path"); goto done; } }
  { LARGE_INTEGER qpc;
    QueryPerformanceCounter(&qpc);
    WCHAR pid[24], q[24];
    nappc_num(pid, GetCurrentProcessId(), 10);
    nappc_num(q, (unsigned long long)qpc.QuadPart, 16);
    nappc_cat(profile, 96, L"noema.run.bk", pid, L".", q, NULL); }
  { HRESULT hr = CreateAppContainerProfile(profile, L"Noema run", L"Noema executable run", NULL, 0, &acsid);
    if (FAILED(hr) || acsid == NULL) { nappc_failc("AppContainer profile", (DWORD)hr); goto done; }
    profile_made = 1; }
  sc.AppContainerSid = acsid;
  if (net) {
    /* internetClient: the only network right an AppContainer can hold for outgoing connections.  It cannot
     * name a host or a port: the gate of the worker does (`--allow-net HOST:PORT`). */
    if (!ConvertStringSidToSidW(L"S-1-15-3-1", &netsid)) { nappc_fail("network capability SID"); goto done; }
    capattr.Sid = netsid;
    capattr.Attributes = SE_GROUP_ENABLED;
    sc.Capabilities = &capattr;
    sc.CapabilityCount = 1;
  }

  /* --- the staging directory, the journal, the private copy of the executable --- */
  { WCHAR tmp[MAX_PATH + 1], d[MAX_PATH + 96], jd[MAX_PATH + 64], line[96];
    static volatile LONG seq = 0;
    DWORD n = GetTempPathW(MAX_PATH, tmp);
    FILETIME ct, et, kt, ut;
    const WCHAR *base, *base2;
    if (n == 0 || n > MAX_PATH - 64) { nappc_fail("temp path"); goto done; }
    { WCHAR pid[24], tick[24], sq[24];
      nappc_num(pid, GetCurrentProcessId(), 10);
      nappc_num(tick, GetTickCount(), 10);
      nappc_num(sq, (unsigned long long)InterlockedIncrement(&seq), 10);
      nappc_cat(d, MAX_PATH + 96, tmp, L"noema-sbx-bk-", pid, L"-", tick, L"-", sq, NULL); }
    wstage = _wcsdup(d);
    if (!CreateDirectoryW(wstage, NULL)) { nappc_fail("create staging directory"); goto done; }
    stage_made = 1;
    if (!nappc_journal_dir(jd, MAX_PATH + 64)) { nappc_fail("journal directory"); goto done; }
    nappc_cat(jpath, MAX_PATH + 160, jd, L"\\", profile, L".txt", NULL);
    GetProcessTimes(GetCurrentProcess(), &ct, &et, &kt, &ut);
    { WCHAR pid[24], t[24];
      nappc_num(pid, GetCurrentProcessId(), 10);
      nappc_num(t, (unsigned long long)((((ULONGLONG)ct.dwHighDateTime) << 32) | ct.dwLowDateTime), 10);
      nappc_cat(line, 96, pid, L" ", t, NULL); }
    if (!nappc_journal_add(jpath, L'P', line) || !nappc_journal_add(jpath, L'S', wstage)) { nappc_fail("write journal"); goto done; }
    journaled = 1;
    if (!nappc_acl_edit(wstage, acsid, FILE_GENERIC_READ | FILE_GENERIC_EXECUTE, 1)) goto done;
    base = wcsrchr(exe, L'\\');
    base2 = wcsrchr(exe, L'/');
    if (base2 > base) base = base2;
    base = base ? base + 1 : exe;
    { size_t M = wcslen(wstage) + wcslen(base) + 2;
      wstaged = (WCHAR *)malloc(M * sizeof(WCHAR));
      if (wstaged == NULL) { nappc_fail("memory"); goto done; }
      nappc_cat(wstaged, M, wstage, L"\\", base, NULL); }
    if (!CopyFileW(exe, wstaged, TRUE)) { nappc_fail("copy the executable"); goto done; }
    copy_made = 1;
    if (!nbk_make_temp(wstage, profile, acsid)) goto done;
  }

  /* --- the directory grants, each journalled first --- */
  for (int i = 0; i < ng; i++) {
    if (!nappc_journal_add(jpath, L'G', gr[i].path)) { nappc_fail("write journal"); goto done; }
    gr[i].done = 1; /* marked first, so a partial failure still revokes */
    if (!nappc_acl_edit(gr[i].path, acsid, gr[i].mask, 1)) goto done;
  }

  /* --- the Job Object --- */
  job = CreateJobObjectW(NULL, NULL);
  if (job == NULL) { nappc_fail("CreateJobObject"); goto done; }
  { JOBOBJECT_EXTENDED_LIMIT_INFORMATION li;
    JOBOBJECT_BASIC_UI_RESTRICTIONS ui;
    JOBOBJECT_ASSOCIATE_COMPLETION_PORT ap;
    memset(&li, 0, sizeof li);
    /* no breakaway; one process; memory limited per process and for the whole job */
    li.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS |
        JOB_OBJECT_LIMIT_PROCESS_MEMORY | JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
    li.BasicLimitInformation.ActiveProcessLimit = 1;
    li.ProcessMemoryLimit = NBK_MEMORY_LIMIT;
    li.JobMemoryLimit = NBK_MEMORY_LIMIT;
    if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof li)) { nappc_fail("job limits"); goto done; }
    ui.UIRestrictionsClass = nbk_ui_limits(windowed);
    if (!SetInformationJobObject(job, JobObjectBasicUIRestrictions, &ui, sizeof ui)) { nappc_fail("job UI restrictions"); goto done; }
    port = CreateIoCompletionPort(INVALID_HANDLE_VALUE, NULL, 0, 1);
    if (port == NULL) { nappc_fail("completion port"); goto done; }
    ap.CompletionKey = job;
    ap.CompletionPort = port;
    if (!SetInformationJobObject(job, JobObjectAssociateCompletionPortInformation, &ap, sizeof ap)) { nappc_fail("job completion port"); goto done; } }

  /* --- the worker: the staged copy, this command line, this process's standard handles --- */
  if (!nappc_wb_arg(&cmd, wstaged)) { nappc_fail("command line"); goto done; }
  { const WCHAR *rest = nbk_rest_of_command_line();
    size_t rl = wcslen(rest);
    if (rl > 0) {
      if (!nappc_wb_put(&cmd, L' ')) { nappc_fail("command line"); goto done; }
      for (size_t i = 0; i < rl; i++) if (!nappc_wb_put(&cmd, rest[i])) { nappc_fail("command line"); goto done; }
    } }
  hin = nbk_std_dup(STD_INPUT_HANDLE);
  hout = nbk_std_dup(STD_OUTPUT_HANDLE);
  herr = nbk_std_dup(STD_ERROR_HANDLE);
  { SIZE_T sz = 0;
    HANDLE hl[3];
    DWORD nh = 0;
    STARTUPINFOEXW si;
    PROCESS_INFORMATION pi;
    DWORD flags = EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW;
    if (hin != NULL) hl[nh++] = hin;
    if (hout != NULL) hl[nh++] = hout;
    if (herr != NULL) hl[nh++] = herr;
    InitializeProcThreadAttributeList(NULL, 2, 0, &sz);
    attrs = (LPPROC_THREAD_ATTRIBUTE_LIST)malloc(sz);
    if (attrs == NULL || !InitializeProcThreadAttributeList(attrs, 2, 0, &sz)) { free(attrs); attrs = NULL; nappc_fail("attribute list"); goto done; }
    if (!UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES, &sc, sizeof sc, NULL, NULL)) { nappc_fail("security capabilities attribute"); goto done; }
    if (nh > 0 && !UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, hl, nh * sizeof(HANDLE), NULL, NULL)) { nappc_fail("handle list attribute"); goto done; }
    memset(&si, 0, sizeof si);
    si.StartupInfo.cb = sizeof si;
    si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    si.StartupInfo.hStdInput = hin;
    si.StartupInfo.hStdOutput = hout;
    si.StartupInfo.hStdError = herr;
    si.lpAttributeList = attrs;
    envblock = nbk_environment(wstage);
    if (envblock == NULL) { nappc_fail("environment block"); goto done; }
    memset(&pi, 0, sizeof pi);
    if (!CreateProcessW(wstaged, cmd.s, NULL, NULL, nh > 0, flags, envblock, wstage, &si.StartupInfo, &pi)) { nappc_fail("CreateProcess (AppContainer)"); goto done; }
    proc = pi.hProcess;
    thr = pi.hThread; }
  if (!AssignProcessToJobObject(job, proc)) { nappc_fail("assign to job"); goto done; }
  if (ResumeThread(thr) == (DWORD)-1) { nappc_fail("resume"); goto done; }
  resumed = 1;

  /* --- the run: no time limit of the broker's own --- */
  WaitForSingleObject(proc, INFINITE);
  GetExitCodeProcess(proc, &exitcode);
  TerminateJobObject(job, 1); /* anything left */
  { DWORD code;
    ULONG_PTR key;
    LPOVERLAPPED ov;
    while (GetQueuedCompletionStatus(port, &code, &key, &ov, 0))
      if (code == JOB_OBJECT_MSG_PROCESS_MEMORY_LIMIT || code == JOB_OBJECT_MSG_JOB_MEMORY_LIMIT) mem_hit = 1; }
  if (mem_hit) fprintf(stderr, "noema broker: the worker reached its memory limit of %llu bytes\n", (unsigned long long)NBK_MEMORY_LIMIT);
  if ((exitcode & 0xC0000000u) == 0xC0000000u)
    fprintf(stderr, "noema broker: the worker died with exception code 0x%08lX (%s)\n", (unsigned long)exitcode, nbk_exception_name(exitcode));
  fflush(stderr);
  result = (int)exitcode;

done:
  /* never leave a suspended or running worker behind */
  if (job != NULL) TerminateJobObject(job, 1);
  if (proc != NULL && !resumed) TerminateProcess(proc, 1);
  if (proc != NULL) CloseHandle(proc);
  if (thr != NULL) CloseHandle(thr);
  if (job != NULL) CloseHandle(job);
  if (port != NULL) CloseHandle(port);
  if (hin != NULL) CloseHandle(hin);
  if (hout != NULL) CloseHandle(hout);
  if (herr != NULL) CloseHandle(herr);
  if (attrs != NULL) { DeleteProcThreadAttributeList(attrs); free(attrs); }
  /* revoke every ACE, remove the staging directory and the profile; what cannot be finished stays journalled */
  { int clean = 1;
    for (int i = 0; i < ng; i++) {
      if (gr[i].done && !nappc_acl_edit(gr[i].path, acsid, 0, 0)) clean = 0;
      free(gr[i].path);
    }
    if (stage_made) {
      if (copy_made) { SetFileAttributesW(wstaged, FILE_ATTRIBUTE_NORMAL); DeleteFileW(wstaged); }
      nappc_rm_contents(wstage, 0);
      RemoveDirectoryW(wstage);
    }
    if (!clean) fprintf(stderr, "noema broker: a directory grant could not be revoked; `noema sandbox cleanup` finishes it\n");
    else {
      if (profile_made) DeleteAppContainerProfile(profile);
      if (journaled) DeleteFileW(jpath);
    } }
  if (result == 16 && nappc_err[0]) { fprintf(stderr, "%s\n", nappc_err); fflush(stderr); }
  if (acsid != NULL) FreeSid(acsid);
  if (netsid != NULL) LocalFree(netsid);
  free(wstage);
  free(wstaged);
  free(envblock);
  free(cmd.s);
  return result;
}

/* The entry of a Noema-built executable (see the head of the file).  `argv` is left as it is: the
 * program's own start-up reads the switches again.  Returns 0 when the program is to run in this process
 * (the worker, or a process that is already inside an AppContainer), and 1 when the broker has run it
 * and `*code` is the exit code of the run.  (An exit code is any 32-bit value, an exception code
 * included: it is not told apart from a "run here" answer by its value.) */
int nbk_enter(int argc, char **argv, void (*prologue)(void), int *code) {
  char **copy;
  int n = argc, windowed = 0, net = 0, count, pr, sws[NBK_MAX_GRANTS];
  char *vals[NBK_MAX_GRANTS];
  if (nbk_in_container()) return 0;
  copy = (char **)malloc(((size_t)argc + 1) * sizeof(char *));
  if (copy == NULL) { fprintf(stderr, "noema broker: out of memory\n"); *code = 16; return 1; }
  memcpy(copy, argv, ((size_t)argc + 1) * sizeof(char *));
  {
    const char *refused = nrt_take_switches(&n, copy);
    if (refused != NULL) { fprintf(stderr, "noema runtime: %s\n", refused); *code = 15; return 1; }
  }
  free(copy);
  pr = nrt_broker_prologue(prologue);
  if (pr < 0) {
    /* no runtime with the broker interface is linked: there is no manifest and no switch to admit; the run gets nothing */
    for (int i = 1; i < argc; i++)
      if (strncmp(argv[i], "--allow-", 8) == 0) {
        fprintf(stderr, "noema runtime: no access switch can be admitted: this executable links no Noema runtime with the broker interface\n");
        *code = 15;
        return 1;
      }
    *code = nbk_launch(0, NULL, NULL, 0, 0);
    return 1;
  }
  if (pr == 0) {
    fprintf(stderr, "noema broker: the program's prologue did not reach its authority admission; refusing to run\n");
    *code = 16;
    return 1;
  }
  count = nrt_adm_count();
  if (count > NBK_MAX_GRANTS) { fprintf(stderr, "noema broker: too many access switches\n"); *code = 15; return 1; }
  for (int i = 0; i < count; i++) {
    const char *v = NULL;
    int sw = 0;
    if (!nrt_adm_get(i, &sw, &v)) { fprintf(stderr, "noema broker: admitted switch list\n"); *code = 16; return 1; }
    sws[i] = sw;
    vals[i] = (char *)v;
    if (sw == 2) net = 1;
  }
  windowed = nrt_manifest_has_window();
  *code = nbk_launch(count, sws, vals, windowed, net);
  return 1;
}

#endif /* _WIN32 */
#endif /* NOEMA_BROKER_C */
