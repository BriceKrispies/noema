/*
 * noema_appc.c: the Windows AppContainer helpers that the native-executable launcher (`ffi/noema_sandbox.c`)
 * and the broker of every Noema-built executable (`codegen/runtime/noema_broker.c`, WG-6429) share: wide-string
 * conversion, command-line quoting, the machine-wide-serialised ACL edit for an AppContainer SID, the crash
 * journal under %LOCALAPPDATA%\Noema\sandbox\pending and recursive removal of a private directory.
 *
 * It has no dependency on the Lean runtime, so it is included as text: by the launcher (`#include`) and,
 * concatenated before the broker, by every executable build.  TRUSTED BASE: part of the broker role of
 * the byte-level check (the section `.nxbroker`; `NAPPC_FN` is how a build places it).
 */
#ifndef NOEMA_APPC_C
#define NOEMA_APPC_C
#ifdef _WIN32
#ifndef NAPPC_FN
#define NAPPC_FN static __attribute__((section(".nxbroker"), noinline))
#endif
#ifndef NAPPC_PREFIX
#define NAPPC_PREFIX "noema broker"
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <userenv.h>
#include <aclapi.h>
#include <sddl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <stdarg.h>

#ifndef PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES
#define PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES 0x00020009
#endif
#ifndef PROC_THREAD_ATTRIBUTE_HANDLE_LIST
#define PROC_THREAD_ATTRIBUTE_HANDLE_LIST 0x00020002
#endif
#ifndef JOB_OBJECT_MSG_JOB_MEMORY_LIMIT
#define JOB_OBJECT_MSG_JOB_MEMORY_LIMIT 10
#endif
#ifndef JOB_OBJECT_MSG_PROCESS_MEMORY_LIMIT
#define JOB_OBJECT_MSG_PROCESS_MEMORY_LIMIT 9
#endif

/* Declared by newer MinGW headers, not by older ones; exported by userenv.dll. */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wattributes"
HRESULT WINAPI CreateAppContainerProfile(PCWSTR, PCWSTR, PCWSTR, PSID_AND_ATTRIBUTES, DWORD, PSID *);
HRESULT WINAPI DeriveAppContainerSidFromAppContainerName(PCWSTR, PSID *);
HRESULT WINAPI DeleteAppContainerProfile(PCWSTR);
#pragma GCC diagnostic pop

/* Text without printf: the C library's wide formatted print is an inline function of the header, so a copy of it
 * would sit outside the section of this code.  `nappc_cat` joins the wide strings that follow `cap`
 * (the last argument is NULL) into `out`, cut at `cap - 1` units; it returns the length.
 * `nappc_num` writes `v` in `base` (10 or 16) to `out` (at least 24 units). */
NAPPC_FN size_t nappc_cat(WCHAR *out, size_t cap, ...) {
  va_list ap;
  size_t n = 0;
  const WCHAR *s;
  va_start(ap, cap);
  while ((s = va_arg(ap, const WCHAR *)) != NULL)
    for (; *s && n + 1 < cap; s++) out[n++] = *s;
  va_end(ap);
  if (cap > 0) out[n] = 0;
  return n;
}

NAPPC_FN void nappc_num(WCHAR *out, unsigned long long v, int base) {
  WCHAR t[24];
  int k = 0, j = 0;
  do { unsigned d = (unsigned)(v % (unsigned)base); t[k++] = (WCHAR)(d < 10 ? L'0' + d : L'a' + d - 10); v /= (unsigned)base; } while (v != 0);
  while (k > 0) out[j++] = t[--k];
  out[j] = 0;
}

NAPPC_FN WCHAR *nappc_wide(const char *s) {
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
  if (n <= 0) return NULL;
  WCHAR *w = (WCHAR *)malloc(n * sizeof(WCHAR));
  if (w) MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, n);
  return w;
}

typedef struct { WCHAR *s; size_t len, cap; } nappc_WBuf;
NAPPC_FN int nappc_wb_put(nappc_WBuf *b, WCHAR c) {
  if (b->len + 2 > b->cap) {
    size_t nc = b->cap ? b->cap * 2 : 256; WCHAR *n = (WCHAR *)realloc(b->s, nc * sizeof(WCHAR));
    if (!n) return 0;
    b->s = n; b->cap = nc;
  }
  b->s[b->len++] = c; b->s[b->len] = 0; return 1;
}
/* Append one argument with MSVCRT quoting rules. */
NAPPC_FN int nappc_wb_arg(nappc_WBuf *b, const WCHAR *a) {
  if (b->len && !nappc_wb_put(b, L' ')) return 0;
  if (!nappc_wb_put(b, L'"')) return 0;
  for (const WCHAR *p = a;; p++) {
    size_t bs = 0;
    while (*p == L'\\') { bs++; p++; }
    if (*p == 0) { for (size_t i = 0; i < bs * 2; i++) if (!nappc_wb_put(b, L'\\')) return 0; break; }
    if (*p == L'"') { for (size_t i = 0; i < bs * 2 + 1; i++) if (!nappc_wb_put(b, L'\\')) return 0; }
    else { for (size_t i = 0; i < bs; i++) if (!nappc_wb_put(b, L'\\')) return 0; }
    if (!nappc_wb_put(b, *p)) return 0;
  }
  return nappc_wb_put(b, L'"');
}


/* The shell can run multiple launches concurrently. The standalone broker
 * has one launch and keeps its original storage outside the TLS runtime. */
#ifdef NAPPC_CONCURRENT
static __thread char nappc_err[512];
#else
static char nappc_err[512];
#endif
NAPPC_FN int nappc_fail(const char *what) {
  snprintf(nappc_err, sizeof nappc_err, NAPPC_PREFIX ": %s (win32 error %lu); refusing to run", what, GetLastError());
  return 0;
}
NAPPC_FN int nappc_failc(const char *what, DWORD code) {
  snprintf(nappc_err, sizeof nappc_err, NAPPC_PREFIX ": %s (code 0x%lx); refusing to run", what, code);
  return 0;
}


/* Delete everything below `dir` (not following links); used for the private temp directory the tool wrote into. */
NAPPC_FN void nappc_rm_contents(const WCHAR *dir, int depth) {
  if (depth > 16) return;
  size_t L = wcslen(dir) + 4;
  WCHAR *pat = (WCHAR *)malloc(L * sizeof(WCHAR));
  nappc_cat(pat, L, dir, L"\\*", NULL);
  WIN32_FIND_DATAW fd; HANDLE h = FindFirstFileW(pat, &fd); free(pat);
  if (h == INVALID_HANDLE_VALUE) return;
  do {
    if (!wcscmp(fd.cFileName, L".") || !wcscmp(fd.cFileName, L"..")) continue;
    size_t M = wcslen(dir) + wcslen(fd.cFileName) + 2;
    WCHAR *p = (WCHAR *)malloc(M * sizeof(WCHAR));
    nappc_cat(p, M, dir, L"\\", fd.cFileName, NULL);
    if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && !(fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
      nappc_rm_contents(p, depth + 1); RemoveDirectoryW(p);
    } else if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) RemoveDirectoryW(p);
    else { SetFileAttributesW(p, FILE_ATTRIBUTE_NORMAL); DeleteFileW(p); }
    free(p);
  } while (FindNextFileW(h, &fd));
  FindClose(h);
}


/* Add (add=1) or revoke (add=0) explicit ACEs for `sid` on `path` (inherited by children). */
NAPPC_FN int nappc_acl_edit_unlocked(const WCHAR *path, PSID sid, DWORD mask, int add) {
  PACL old = NULL, nw = NULL; PSECURITY_DESCRIPTOR sd = NULL; int ok = 0;
  DWORD rc = GetNamedSecurityInfoW(path, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION, NULL, NULL, &old, NULL, &sd);
  if (rc != ERROR_SUCCESS) { SetLastError(rc); return nappc_fail("GetNamedSecurityInfo"); }
  EXPLICIT_ACCESSW ea; memset(&ea, 0, sizeof ea);
  ea.grfAccessPermissions = mask;
  ea.grfAccessMode = add ? GRANT_ACCESS : REVOKE_ACCESS;
  ea.grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
  ea.Trustee.TrusteeForm = TRUSTEE_IS_SID;
  ea.Trustee.TrusteeType = TRUSTEE_IS_WELL_KNOWN_GROUP;
  ea.Trustee.ptstrName = (LPWSTR)sid;
  rc = SetEntriesInAclW(1, &ea, old, &nw);
  if (rc != ERROR_SUCCESS) { SetLastError(rc); nappc_fail("SetEntriesInAcl"); goto out; }
  rc = SetNamedSecurityInfoW((LPWSTR)path, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION | UNPROTECTED_DACL_SECURITY_INFORMATION,
                             NULL, NULL, nw, NULL);
  if (rc != ERROR_SUCCESS) { SetLastError(rc); nappc_fail("SetNamedSecurityInfo"); goto out; }
  ok = 1;
out:
  if (nw) LocalFree(nw);
  if (sd) LocalFree(sd);
  return ok;
}

/* Changing a DACL is read-modify-write (GetNamedSecurityInfo, SetEntriesInAcl, SetNamedSecurityInfo, then
   propagation to the children): two processes editing the same directory at once lose one another's ACE.
   Every edit therefore runs under one machine-wide (per session) named mutex.  Each launch has its own
   AppContainer SID, so what is serialised is only the edit itself, never a running child. */
NAPPC_FN int nappc_acl_edit(const WCHAR *path, PSID sid, DWORD mask, int add) {
  HANDLE m = CreateMutexW(NULL, FALSE, L"Local\\Noema.Sandbox.AclEdit.v1");
  if (!m) return nappc_fail("ACL edit lock");
  DWORD r = WaitForSingleObject(m, 300000); /* WAIT_ABANDONED: the holder died; the DACL it was writing is still consistent */
  if (r != WAIT_OBJECT_0 && r != WAIT_ABANDONED) { CloseHandle(m); return nappc_failc("ACL edit lock timed out", r); }
  int ok = nappc_acl_edit_unlocked(path, sid, mask, add);
  ReleaseMutex(m); CloseHandle(m);
  return ok;
}


NAPPC_FN int nappc_journal_dir(WCHAR *out, size_t cap) {
  WCHAR la[MAX_PATH];
  DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", la, MAX_PATH);
  if (n == 0 || n >= MAX_PATH - 64) return 0;
  const WCHAR *parts[3] = { L"Noema", L"sandbox", L"pending" };
  nappc_cat(out, cap, la, NULL);
  for (int i = 0; i < 3; i++) {
    size_t l = wcslen(out); nappc_cat(out + l, cap - l, L"\\", parts[i], NULL);
    if (!CreateDirectoryW(out, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) return 0;
  }
  return 1;
}


NAPPC_FN int nappc_journal_add(const WCHAR *jpath, WCHAR tag, const WCHAR *text) {
  HANDLE h = CreateFileW(jpath, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE) return 0;
  size_t L = wcslen(text) + 4; WCHAR *line = (WCHAR *)malloc(L * sizeof(WCHAR));
  { WCHAR t[2] = { tag, 0 }; nappc_cat(line, L, t, L" ", text, L"\n", NULL); }
  DWORD w = 0; int ok = WriteFile(h, line, (DWORD)(wcslen(line) * sizeof(WCHAR)), &w, NULL);
  free(line); CloseHandle(h); return ok;
}


#endif /* _WIN32 */
#endif /* NOEMA_APPC_C */
