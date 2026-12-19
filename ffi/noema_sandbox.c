/*
 * Noema native-executable sandbox (Windows).  Part of the trusted computing
 * base; contains no semantic logic.  Every isolation layer is mandatory: any
 * failure before the child is resumed returns an error and the program is
 * never run (fail closed).  See docs/SECURITY.md.
 *
 * Layers: AppContainer (no capabilities) + per-launch staged copy of the
 * executable + explicit directory ACL grants (removed afterwards; a read-only tree grant is kept and reused
 * through its own capability, WG-6713) + Job Object
 * (kill-on-close, bounded process count, memory/CPU limits for the whole process
 * tree, UI restrictions, no breakaway) + exact handle list + minimal environment.
 */
#include <lean/lean.h>
#include <string.h>
#include <stdlib.h>

/* telemetry of the launch phases (WG-6711, ffi/noema_telemetry.c): no-ops when telemetry is off */
uint64_t noema_tel_cbegin(const char *name);
void noema_tel_cend(uint64_t id);
void noema_tel_cattr_num(const char *key, uint64_t n);

static lean_obj_res io_err(const char *msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

#ifndef _WIN32
LEAN_EXPORT lean_obj_res noema_sandbox_launch(b_lean_obj_arg exe, b_lean_obj_arg args, b_lean_obj_arg in,
    uint64_t mem, uint64_t cpu, uint64_t wall, b_lean_obj_arg gp, b_lean_obj_arg gm, b_lean_obj_arg st, b_lean_obj_arg ev,
    uint64_t maxprocs, b_lean_obj_arg trel, b_lean_obj_arg tsrc, b_lean_obj_arg exerel, b_lean_obj_arg stagecap,
    b_lean_obj_arg pname, uint8_t want_temp, b_lean_obj_arg treeroot, b_lean_obj_arg image, uint8_t child_pipes, lean_obj_arg w) {
  (void)image; (void)child_pipes; (void)treeroot; (void)exe; (void)args; (void)in; (void)mem; (void)cpu; (void)wall; (void)gp; (void)gm; (void)st; (void)ev;
  (void)maxprocs; (void)trel; (void)tsrc; (void)exerel; (void)stagecap; (void)pname; (void)want_temp; (void)w;
  return io_err("sandbox not implemented on this platform; refusing to run");
}
LEAN_EXPORT lean_obj_res noema_sandbox_profile_sid(b_lean_obj_arg name, lean_obj_arg w) {
  (void)name; (void)w;
  return io_err("sandbox not implemented on this platform; refusing to run");
}
LEAN_EXPORT lean_obj_res noema_sandbox_prepare_stage(b_lean_obj_arg dir, b_lean_obj_arg capname, lean_obj_arg w) {
  (void)dir; (void)capname; (void)w;
  return io_err("sandbox not implemented on this platform; refusing to run");
}
LEAN_EXPORT lean_obj_res noema_sandbox_cleanup(lean_obj_arg w) {
  (void)w;
  return io_err("sandbox not implemented on this platform; refusing to run");
}
LEAN_EXPORT lean_obj_res noema_sandbox_tree_revoke(b_lean_obj_arg dir, lean_obj_arg w) {
  (void)dir; (void)w;
  return io_err("sandbox not implemented on this platform; refusing to run");
}
LEAN_EXPORT lean_obj_res noema_sandbox_tree_list(lean_obj_arg w) {
  (void)w;
  return io_err("sandbox not implemented on this platform; refusing to run");
}
#else
#define WIN32_LEAN_AND_MEAN
#include <wctype.h>
/* the AppContainer helpers shared with the broker of every Noema-built executable (WG-6429) */
#define NAPPC_FN static
#define NAPPC_PREFIX "sandbox"
#define NAPPC_CONCURRENT
#include "../codegen/runtime/noema_appc.c"
#define to_wide nappc_wide
#define WBuf nappc_WBuf
#define wb_arg nappc_wb_arg
#define g_err nappc_err
#define fail nappc_fail
#define failc nappc_failc
#define rm_contents nappc_rm_contents
#define acl_edit nappc_acl_edit
#define journal_dir nappc_journal_dir
#define journal_add nappc_journal_add

#ifndef JOB_OBJECT_MSG_END_OF_JOB_TIME
#define JOB_OBJECT_MSG_END_OF_JOB_TIME 1
#endif
#ifndef JOB_OBJECT_MSG_END_OF_PROCESS_TIME
#define JOB_OBJECT_MSG_END_OF_PROCESS_TIME 2
#endif

/* The most bytes kept of a child's stdout, and of its stderr (WG-6742).  A child that writes more is refused by
   name (`sandbox.output-limit`), never handed back cut short: the reader keeps draining the pipe, so the child is not
   blocked, and records that it overflowed. */
#define OUT_CAP (256u * 1024u * 1024u)
#define MAX_GRANTS 32
#define MAX_TREE 256
#define MAX_TREECAPS 4

typedef struct { HANDLE h; char *buf; size_t len; size_t cap; int overflow; int failed; } Reader;
typedef struct { HANDLE h; const char *buf; size_t len; } Writer;

static DWORD WINAPI reader_main(LPVOID p) {
  Reader *r = (Reader *)p; char tmp[65536]; DWORD n;
  r->cap = 65536; r->buf = (char *)malloc(r->cap + 1); r->len = 0;
  if (!r->buf) { r->failed = 1; r->cap = 0; }
  while (ReadFile(r->h, tmp, sizeof tmp, &n, NULL) && n > 0) {
    if (r->overflow || r->failed) continue;
    if (r->len + n > OUT_CAP) { r->overflow = 1; continue; }
    if (r->len + n > r->cap) { /* grow geometrically: appending is linear in the output, not quadratic */
      size_t nc = r->cap * 2; while (nc < r->len + n) nc *= 2; if (nc > OUT_CAP) nc = OUT_CAP;
      char *nb = (char *)realloc(r->buf, nc + 1);
      if (!nb) { r->failed = 1; continue; }
      r->buf = nb; r->cap = nc; }
    memcpy(r->buf + r->len, tmp, n); r->len += n;
  }
  return 0;
}
static DWORD WINAPI writer_main(LPVOID p) {
  Writer *w = (Writer *)p; size_t off = 0; DWORD n;
  while (off < w->len && WriteFile(w->h, w->buf + off, (DWORD)(w->len - off), &n, NULL) && n > 0) off += n;
  CloseHandle(w->h); w->h = NULL;
  return 0;
}

/* A relative path of plain components separated by '/': no empty, '.' or '..' component, no drive,
   no characters Windows treats specially.  Anything else is refused (the staging tree cannot be escaped). */
static int rel_ok(const char *r) {
  if (!*r) return 0;
  const char *c = r;
  for (;;) {
    const char *e = strchr(c, '/'); size_t n = e ? (size_t)(e - c) : strlen(c);
    if (n == 0 || (n == 1 && c[0] == '.') || (n == 2 && c[0] == '.' && c[1] == '.')) return 0;
    for (size_t i = 0; i < n; i++) if (strchr("\\:*?\"<>|", c[i]) || (unsigned char)c[i] < 32) return 0;
    if (c[n - 1] == ' ' || c[n - 1] == '.') return 0;
    if (!e) return 1;
    c = e + 1;
  }
}

/* Copy `src` to `stage`\rel, creating directories (recorded for cleanup, in creation order).  The staging
   directory's inheritable ACE gives every new directory and file the AppContainer's read+execute. */
static int stage_put(const WCHAR *stage, const char *rel, const WCHAR *src, WCHAR **files, size_t *nf, WCHAR **dirs, size_t *nd, WCHAR **dst_out) {
  if (!rel_ok(rel)) return failc("staged path is not a plain relative path", 0);
  WCHAR *wr = to_wide(rel); if (!wr) return fail("staged path is not valid UTF-8");
  for (WCHAR *p = wr; *p; p++) if (*p == L'/') *p = L'\\';
  size_t M = wcslen(stage) + wcslen(wr) + 2;
  WCHAR *dst = (WCHAR *)malloc(M * sizeof(WCHAR));
  swprintf(dst, M, L"%ls\\%ls", stage, wr); free(wr);
  for (WCHAR *p = dst + wcslen(stage) + 1; *p; p++) {
    if (*p != L'\\') continue;
    *p = 0;
    if (CreateDirectoryW(dst, NULL)) {
      if (*nd >= MAX_TREE) { *p = L'\\'; free(dst); return failc("too many staged directories", 0); }
      dirs[(*nd)++] = _wcsdup(dst);
    } else if (GetLastError() != ERROR_ALREADY_EXISTS) { *p = L'\\'; free(dst); return fail("create staged directory"); }
    *p = L'\\';
  }
  if (*nf >= MAX_TREE) { free(dst); return failc("too many staged files", 0); }
  if (!CopyFileW(src, dst, TRUE)) { free(dst); return fail("copy staged file (duplicate path?)"); }
  files[(*nf)++] = dst;
  if (dst_out) *dst_out = dst;
  return 1;
}

/* A replay image is a byte value, never a candidate pathname. Reopen without
   sharing write/delete and check the bytes on that handle before launching.
   Keep it pinned through job teardown. The directory is private and fresh. */
static HANDLE stage_image(const WCHAR *root, b_lean_obj_arg image, WCHAR **dest) {
  size_t cap = wcslen(root) + 20, size = lean_sarray_size(image);
  const uint8_t *bytes = lean_sarray_cptr(image);
  WCHAR *path = calloc(cap, sizeof(WCHAR));
  if (!path) { failc("replay image path", ERROR_OUTOFMEMORY); return NULL; }
  swprintf(path, cap, L"%ls\\replay.exe", root);
  HANDLE h = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
  if (h == INVALID_HANDLE_VALUE) { fail("create replay image"); free(path); return NULL; }
  *dest = path;
  DWORD used;
  for (size_t i = 0; i < size; i += used) {
    DWORD n = size - i > 65536 ? 65536 : (DWORD)(size - i);
    if (!WriteFile(h, bytes + i, n, &used, NULL) || used != n) {
      fail("write replay image"); CloseHandle(h); return NULL;
    }
  }
  if (!CloseHandle(h)) { fail("close replay image"); return NULL; }
  h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
  if (h == INVALID_HANDLE_VALUE) { fail("pin replay image"); return NULL; }
  BY_HANDLE_FILE_INFORMATION info;
  if (!GetFileInformationByHandle(h, &info) || info.nNumberOfLinks != 1 ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) ||
      (((uint64_t)info.nFileSizeHigh << 32) | info.nFileSizeLow) != size) {
    failc("replay image identity mismatch", 0); CloseHandle(h); return NULL;
  }
  uint8_t buf[16384];
  for (size_t i = 0; i < size; i += used) {
    DWORD n = size - i > sizeof buf ? sizeof buf : (DWORD)(size - i);
    if (!ReadFile(h, buf, n, &used, NULL) || used != n || memcmp(buf, bytes + i, n)) {
      failc("replay image bytes changed", 0); CloseHandle(h); return NULL;
    }
  }
  return h;
}

/* Revocation needs to detect any allow or deny ACE. For a tree grant require
   exactly one explicit inheritable allow with the requested mask, or no ACE
   yet. Never merge more rights into an unexpected ACE or reuse it. */
static int acl_check_sid(const WCHAR *path, PSID sid, DWORD expected, int *has) {
  PACL dacl = NULL; PSECURITY_DESCRIPTOR sd = NULL;
  DWORD rc = GetNamedSecurityInfoW(path, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION, NULL, NULL, &dacl, NULL, &sd);
  if (rc != ERROR_SUCCESS) { SetLastError(rc); return fail("GetNamedSecurityInfo"); }
  if (expected && !dacl) {
    if (sd) LocalFree(sd);
    return failc("tree directory has no restrictive DACL", 0);
  }
  int ok = 1;
  *has = 0;
  for (DWORD i = 0; dacl && i < dacl->AceCount; i++) {
    void *ace = NULL;
    if (!GetAce(dacl, i, &ace)) { ok = fail("read directory ACE"); break; }
    ACE_HEADER *h = (ACE_HEADER *)ace;
    if (h->AceType != ACCESS_ALLOWED_ACE_TYPE && h->AceType != ACCESS_DENIED_ACE_TYPE) {
      if (expected) { ok = failc("unsupported tree directory ACE", h->AceType); break; }
      continue;
    }
    ACCESS_ALLOWED_ACE *entry = (ACCESS_ALLOWED_ACE *)ace;
    if (!EqualSid((PSID)&entry->SidStart, sid)) continue;
    if (expected && (*has || h->AceType != ACCESS_ALLOWED_ACE_TYPE ||
        h->AceFlags != (OBJECT_INHERIT_ACE | CONTAINER_INHERIT_ACE) || entry->Mask != expected)) {
      ok = failc("unexpected tree grant ACE; revoke the grant first", 0); break;
    }
    *has = 1;
    if (!expected) break;
  }
  if (sd) LocalFree(sd);
  return ok;
}

static int acl_has_sid(const WCHAR *path, PSID sid, int *has) {
  return acl_check_sid(path, sid, 0, has);
}

static lean_obj_res str_of(const char *b, size_t n) { return lean_mk_string_from_bytes(b ? b : "", n); }

/*
 * Tree grants (WG-6713).  A per-launch grant writes an inheritable ACE for the launch's own AppContainer SID on the
 * directory, and Windows propagates it to every file below; the revoke propagates again.  On a large tree (a
 * codebase with its node_modules) that costs seconds to minutes on every launch, for the same access each time.
 *
 * A tree grant gives the access to a capability instead: `noema.tree.<mode>.<hash of the directory's full path>`.
 * The ACE is written once and recorded in %LOCALAPPDATA%\Noema\sandbox\trees\<capability>.txt; a launch that asks
 * for the tree (grant mode "R" read+execute, "D" read only) carries that capability in its token and changes no
 * ACL.  A move can retain the old ACE. Revoke before moving or repurposing a tree, and never use a tree grant to
 * pin a build generation. The ACE stays until `noema-sandbox-demo --tree-revoke DIR` (or
 * `Sandbox.treeRevoke`), which removes it from the tree and deletes the record.  The record is written before the
 * ACE and marked done after it, so a grant interrupted while Windows propagates it is redone in full by the next
 * launch, and a revoke finds every tree that may carry an ACE.
 */
static PSID derive_capability_sid(const char *name);
static int trees_dir(WCHAR *out, size_t cap) {
  WCHAR la[MAX_PATH];
  DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", la, MAX_PATH);
  if (n == 0 || n >= MAX_PATH - 64) return 0;
  const WCHAR *parts[3] = { L"Noema", L"sandbox", L"trees" };
  swprintf(out, cap, L"%ls", la);
  for (int i = 0; i < 3; i++) {
    size_t l = wcslen(out); swprintf(out + l, cap - l, L"\\%ls", parts[i]);
    if (!CreateDirectoryW(out, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) return 0;
  }
  return 1;
}

/* The capability name of a tree grant: the mode and a 64-bit FNV-1a hash of the lower-cased full path. */
static void tree_cap_name(const WCHAR *full, char mode, char *out, size_t cap) {
  unsigned long long h = 1469598103934665603ULL;
  size_t n = wcslen(full);
  while (n > 3 && (full[n - 1] == L'\\' || full[n - 1] == L'/')) n--;
  for (size_t i = 0; i < n; i++) {
    WCHAR c = full[i] == L'/' ? L'\\' : towlower(full[i]);
    h ^= (unsigned long long)(c & 0xff); h *= 1099511628211ULL;
    h ^= (unsigned long long)(c >> 8); h *= 1099511628211ULL;
  }
  snprintf(out, cap, "noema.tree.%c.%016llx", mode, h);
}

static int tree_record_path(const char *capname, WCHAR *out, size_t cap) {
  WCHAR d[MAX_PATH + 64]; if (!trees_dir(d, MAX_PATH + 64)) return 0;
  WCHAR wc[64]; MultiByteToWideChar(CP_UTF8, 0, capname, -1, wc, 64);
  swprintf(out, cap, L"%ls\\%ls.txt", d, wc);
  return 1;
}

/* Read a tree record: its mode, its directory and whether the grant finished.  0 when absent or malformed. */
static int tree_record_read(const WCHAR *rp, char *mode, WCHAR *dir, size_t dcap, int *finished) {
  HANDLE f = CreateFileW(rp, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (f == INVALID_HANDLE_VALUE) return 0;
  WCHAR buf[MAX_PATH * 4 + 64]; DWORD got = 0;
  int rd = ReadFile(f, buf, sizeof buf - sizeof(WCHAR), &got, NULL); CloseHandle(f);
  if (!rd) return 0;
  buf[got / sizeof(WCHAR)] = 0;
  WCHAR *nl = wcschr(buf, L'\n'); if (!nl) return 0; *nl = 0;
  if (buf[0] != L'T' || buf[1] != L' ' || (buf[2] != L'R' && buf[2] != L'D') || buf[3] != L' ') return 0;
  *mode = (char)buf[2];
  swprintf(dir, dcap, L"%ls", buf + 4);
  *finished = wcsncmp(nl + 1, L"done", 4) == 0;
  return 1;
}

static int tree_record_write(const WCHAR *rp, char mode, const WCHAR *dir, int finished) {
  /* Listing grants is observational and may overlap the write. Writers and
     revokers are serialized by tree_lock. */
  HANDLE f = CreateFileW(rp, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  if (f == INVALID_HANDLE_VALUE) return fail("write tree record");
  WCHAR buf[MAX_PATH * 4 + 64];
  int n = swprintf(buf, MAX_PATH * 4 + 64, L"T %c %ls\n%ls", (WCHAR)mode, dir, finished ? L"done\n" : L"");
  DWORD put = 0; int ok = n > 0 && WriteFile(f, buf, (DWORD)n * sizeof(WCHAR), &put, NULL) && put == (DWORD)n * sizeof(WCHAR);
  ok = FlushFileBuffers(f) && ok; CloseHandle(f);
  return ok ? 1 : fail("write tree record");
}

/* The record and ACL are one transaction. Use the same key for both modes
   and for revoke, across processes and sessions. Always take this lock before
   the shared ACL edit lock. After abandonment re-read the on-disk state. */
static HANDLE tree_lock(const WCHAR *full) {
  char key[64], name[128];
  tree_cap_name(full, 'R', key, sizeof key);
  snprintf(name, sizeof name, "Global\\Noema.Sandbox.TreeGrant.v1.%s", key);
  HANDLE m = CreateMutexA(NULL, FALSE, name);
  if (!m) { fail("tree grant lock"); return NULL; }
  DWORD r = WaitForSingleObject(m, 300000);
  if (r != WAIT_OBJECT_0 && r != WAIT_ABANDONED) {
    CloseHandle(m); failc("tree grant lock unavailable", r); return NULL;
  }
  return m;
}

static PSID tree_grant_locked(const WCHAR *full, char mode) {
  char cn[64]; tree_cap_name(full, mode, cn, sizeof cn);
  PSID sid = derive_capability_sid(cn); if (!sid) return NULL;
  WCHAR rp[MAX_PATH + 160]; if (!tree_record_path(cn, rp, MAX_PATH + 160)) { fail("tree record directory"); free(sid); return NULL; }
  char m = 0; WCHAR d[MAX_PATH * 4]; int finished = 0, has = 0;
  int rec = tree_record_read(rp, &m, d, MAX_PATH * 4, &finished);
  DWORD mask = mode == 'R' ? (FILE_GENERIC_READ | FILE_GENERIC_EXECUTE) : (FILE_GENERIC_READ & ~(DWORD)FILE_EXECUTE);
  if (!acl_check_sid(full, sid, mask, &has)) { free(sid); return NULL; }
  if (rec && finished && m == mode && _wcsicmp(d, full) == 0 && has) {
    noema_tel_cattr_num("tree_reused", 1);
    return sid;
  }
  uint64_t tg = noema_tel_cbegin("sandbox.tree.grant");
  /* An interrupted propagation can leave the correct root ACE. Remove it
     before a full regrant so GRANT_ACCESS cannot create duplicate entries. */
  int ok = tree_record_write(rp, mode, full, 0) && (!has || acl_edit(full, sid, 0, 0)) &&
           acl_edit(full, sid, mask, 1) &&
           acl_check_sid(full, sid, mask, &has);
  if (ok && !has) ok = failc("missing tree grant ACE after grant", 0);
  if (ok) ok = tree_record_write(rp, mode, full, 1);
  noema_tel_cend(tg);
  if (!ok) { free(sid); return NULL; }
  return sid;
}

static PSID tree_grant_ensure(const WCHAR *full, char mode) {
  HANDLE m = tree_lock(full); if (!m) return NULL;
  PSID sid = tree_grant_locked(full, mode);
  ReleaseMutex(m); CloseHandle(m);
  return sid;
}

/* Revoke the tree grants of `full` (both modes): the capability's ACEs leave the directory and everything below,
   the result is read back, and the record goes.  Returns how many grants were revoked, -1 on failure. */
static int tree_revoke_locked(const WCHAR *full) {
  int n = 0;
  for (int k = 0; k < 2; k++) {
    char mode = k ? 'D' : 'R';
    char cn[64]; tree_cap_name(full, mode, cn, sizeof cn);
    WCHAR rp[MAX_PATH + 160]; if (!tree_record_path(cn, rp, MAX_PATH + 160)) return -1;
    PSID sid = derive_capability_sid(cn); if (!sid) return -1;
    int has = 0;
    if (!acl_has_sid(full, sid, &has)) { free(sid); return -1; }
    char m = 0; WCHAR d[MAX_PATH * 4]; int finished = 0;
    int rec = tree_record_read(rp, &m, d, MAX_PATH * 4, &finished);
    /* a record without the root's ACE may still have a half-propagated grant below: revoke anyway */
    if (has || rec) {
      if (!acl_edit(full, sid, 0, 0)) { free(sid); return -1; }
      if (!acl_has_sid(full, sid, &has) || has) { free(sid); if (!g_err[0]) fail("the revoke left an ACE for the tree capability"); return -1; }
      n++;
    }
    free(sid);
    if (rec && !DeleteFileW(rp)) { fail("delete tree grant record"); return -1; }
  }
  return n;
}

/* noema_sandbox_tree_revoke dir -> IO Nat: revoke the tree grants of `dir`. */
LEAN_EXPORT lean_obj_res noema_sandbox_tree_revoke(b_lean_obj_arg dir, lean_obj_arg w) {
  (void)w; g_err[0] = 0;
  WCHAR *p = to_wide(lean_string_cstr(dir)); if (!p) return io_err("sandbox: tree path is not valid UTF-8");
  WCHAR full[MAX_PATH * 4]; DWORD n = GetFullPathNameW(p, MAX_PATH * 4, full, NULL); free(p);
  if (n == 0 || n >= MAX_PATH * 4) return io_err("sandbox: tree path cannot be resolved");
  while (n > 3 && (full[n - 1] == L'\\' || full[n - 1] == L'/')) full[--n] = 0;
  HANDLE m = tree_lock(full); if (!m) return io_err(g_err);
  int r = tree_revoke_locked(full);
  ReleaseMutex(m); CloseHandle(m);
  if (r < 0) return io_err(g_err[0] ? g_err : "sandbox: tree revoke failed");
  return lean_io_result_mk_ok(lean_uint64_to_nat((uint64_t)r));
}

/* noema_sandbox_tree_list -> IO (Array String): one "MODE STATE DIR" line per recorded tree grant. */
LEAN_EXPORT lean_obj_res noema_sandbox_tree_list(lean_obj_arg w) {
  (void)w;
  lean_object *out = lean_mk_empty_array();
  WCHAR d[MAX_PATH + 64]; if (!trees_dir(d, MAX_PATH + 64)) return lean_io_result_mk_ok(out);
  WCHAR pat[MAX_PATH + 80]; swprintf(pat, MAX_PATH + 80, L"%ls\\noema.tree.*.txt", d);
  WIN32_FIND_DATAW fd; HANDLE h = FindFirstFileW(pat, &fd);
  if (h == INVALID_HANDLE_VALUE) return lean_io_result_mk_ok(out);
  do {
    WCHAR rp[MAX_PATH + 160]; swprintf(rp, MAX_PATH + 160, L"%ls\\%ls", d, fd.cFileName);
    char m = 0; WCHAR dir[MAX_PATH * 4]; int finished = 0;
    if (!tree_record_read(rp, &m, dir, MAX_PATH * 4, &finished)) continue;
    char u[MAX_PATH * 4 * 3], line[MAX_PATH * 4 * 3 + 32];
    WideCharToMultiByte(CP_UTF8, 0, dir, -1, u, sizeof u, NULL, NULL);
    snprintf(line, sizeof line, "%c %s %s", m, finished ? "granted" : "interrupted", u);
    out = lean_array_push(out, lean_mk_string(line));
  } while (FindNextFileW(h, &fd));
  FindClose(h);
  return lean_io_result_mk_ok(out);
}

/*
 * Per-launch AppContainer and the crash journal (WG-6268).
 *
 * Every launch creates its own AppContainer profile (a name from the process id, creation time and an
 * atomic sequence), so the AppContainer SID is unique to that launch.  Its ACEs on grant directories are therefore
 * never shared with another launch: revoking them (REVOKE_ACCESS removes every ACE of a SID) cannot take
 * access away from a concurrent run.  The profile is deleted after the run.
 *
 * Before a launch changes anything it records, in a journal file under %LOCALAPPDATA%\Noema\sandbox\pending,
 * its owner (process id and creation time), its profile name, each granted directory and its staging
 * directory.  The file is removed once the ACEs are revoked and the staging directory deleted.  A launch
 * (and `noema sandbox cleanup`) first finishes the work of every journal whose owner process is gone: it
 * revokes the dead profile's ACEs (only where the object carries one; see acl_has_sid), deletes the staging
 * directory and the profile.  A revoke that fails is recorded in the journal as an "F" line (path and reason);
 * launches leave such a journal alone, and `noema sandbox cleanup` retries it and prints what still fails.
 */
static int owner_alive(DWORD pid, ULONGLONG ctime) {
  HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!p) return GetLastError() == ERROR_ACCESS_DENIED; /* unknown: assume alive */
  FILETIME c, e, k, u; DWORD code = 0; int alive = 0;
  if (GetProcessTimes(p, &c, &e, &k, &u) && GetExitCodeProcess(p, &code) && code == STILL_ACTIVE) {
    ULONGLONG t = ((ULONGLONG)c.dwHighDateTime << 32) | c.dwLowDateTime;
    alive = (t == ctime);
  }
  CloseHandle(p); return alive;
}

/* Remove a dead launch's ACE from one granted directory.  An object without an ACE for `sid` is left untouched
   (no write, so no propagation to its children).  Otherwise the ACE is revoked and the result is read back: the
   revoke counts as done only when the object carries no ACE for `sid`.  Returns 1 then; on failure g_err says why. */
static int revoke_dead_ace(const WCHAR *path, PSID sid) {
  int has = 0;
  if (!acl_has_sid(path, sid, &has)) return 0;
  if (!has) return 1;
  if (!acl_edit(path, sid, 0, 0)) return 0;
  if (!acl_has_sid(path, sid, &has)) return 0;
  if (has) { snprintf(g_err, sizeof g_err, "sandbox: the revoke left an ACE for the profile"); return 0; }
  return 1;
}

/* Record a revoke that failed: an "F <path> <reason>" line in the journal (so ordinary launches stop retrying
   it), and, when `fails` is given, a "<journal>: <path>: <reason>" entry for `noema sandbox cleanup` to print. */
static void note_fail(const WCHAR *jp, const WCHAR *jname, const WCHAR *path, lean_object **fails) {
  char reason[512], msg[1200], upath[MAX_PATH * 4], ujn[256];
  snprintf(reason, sizeof reason, "%s", g_err[0] ? g_err : "sandbox: revoke failed");
  WCHAR *wr = to_wide(reason);
  size_t L = wcslen(path) + (wr ? wcslen(wr) : 0) + 8;
  WCHAR *t = (WCHAR *)malloc(L * sizeof(WCHAR));
  if (t) { swprintf(t, L, L"%ls %ls", path, wr ? wr : L"?"); journal_add(jp, L'F', t); free(t); }
  free(wr);
  if (fails) {
    WideCharToMultiByte(CP_UTF8, 0, path, -1, upath, sizeof upath, NULL, NULL);
    WideCharToMultiByte(CP_UTF8, 0, jname, -1, ujn, sizeof ujn, NULL, NULL);
    snprintf(msg, sizeof msg, "%s: %s: %s", ujn, upath, reason);
    *fails = lean_array_push(*fails, lean_mk_string(msg));
  }
}

/* Finish the cleanup of every journal whose owner is gone.  A journal holding a recorded failed revoke ("F"
   line) is left alone unless `retry` is set: launches never retry it, `noema sandbox cleanup` does, once.
   Returns the number of journals finished. */
static unsigned sweep_stale(int retry, lean_object **fails) {
  WCHAR dir[MAX_PATH + 64]; unsigned done = 0;
  if (!journal_dir(dir, MAX_PATH + 64)) return 0;
  WCHAR pat[MAX_PATH + 80]; swprintf(pat, MAX_PATH + 80, L"%ls\\*.txt", dir);
  WIN32_FIND_DATAW fd; HANDLE h = FindFirstFileW(pat, &fd);
  if (h == INVALID_HANDLE_VALUE) return 0;
  do {
    WCHAR jp[MAX_PATH + 160]; swprintf(jp, MAX_PATH + 160, L"%ls\\%ls", dir, fd.cFileName);
    HANDLE f = CreateFileW(jp, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f == INVALID_HANDLE_VALUE) continue; /* being written by a live launch */
    DWORD sz = GetFileSize(f, NULL), got = 0;
    if (sz == INVALID_FILE_SIZE || sz > (1u << 20)) { CloseHandle(f); continue; }
    WCHAR *buf = (WCHAR *)calloc(sz / sizeof(WCHAR) + 2, sizeof(WCHAR));
    int rd = buf && ReadFile(f, buf, sz, &got, NULL); CloseHandle(f);
    if (!rd) { free(buf); continue; }
    WCHAR profile[128]; swprintf(profile, 128, L"%ls", fd.cFileName);
    { WCHAR *dot = wcsrchr(profile, L'.'); if (dot) *dot = 0; }
    /* first line: P <pid> <creation time> */
    DWORD pid = 0; unsigned long long ct = 0;
    if (swscanf(buf, L"P %lu %llu", &pid, &ct) != 2) { free(buf); continue; }
    if (owner_alive(pid, ct)) { free(buf); continue; }
    int has_fail = 0;
    for (WCHAR *l = buf; l && *l;) {
      WCHAR *nl = wcschr(l, L'\n');
      if (l[0] == L'F' && l[1] == L' ') has_fail = 1;
      l = nl ? nl + 1 : NULL;
    }
    if (has_fail && !retry) { free(buf); continue; }
    PSID sid = NULL; int clean = 1;
    if (FAILED(DeriveAppContainerSidFromAppContainerName(profile, &sid)) || !sid) { free(buf); continue; }
    for (WCHAR *line = buf; line && *line;) {
      WCHAR *nl = wcschr(line, L'\n'); if (nl) *nl = 0;
      if ((line[0] == L'G' || line[0] == L'S') && line[1] == L' ' && line[2]) {
        const WCHAR *path = line + 2;
        DWORD at = GetFileAttributesW(path);
        if (at != INVALID_FILE_ATTRIBUTES) {
          if (line[0] == L'G') {
            if (!revoke_dead_ace(path, sid)) { note_fail(jp, fd.cFileName, path, fails); clean = 0; }
          } else {
            const WCHAR *b = wcsrchr(path, L'\\'); b = b ? b + 1 : path;
            if (!wcsncmp(b, L"noema-sbx-", 10)) { rm_contents(path, 0); RemoveDirectoryW(path); }
          }
        }
      }
      line = nl ? nl + 1 : NULL;
    }
    FreeSid(sid); free(buf);
    if (clean) { DeleteAppContainerProfile(profile); DeleteFileW(jp); done++; }
  } while (FindNextFileW(h, &fd));
  FindClose(h);
  return done;
}

/* The SID of the capability `name` (a name private to Noema; no system resource refers to it).  Free with free(). */
static PSID derive_capability_sid(const char *name) {
  typedef BOOL (WINAPI *Fn)(LPCWSTR, PSID **, DWORD *, PSID **, DWORD *);
  HMODULE k = LoadLibraryW(L"kernelbase.dll");
  Fn fn = k ? (Fn)GetProcAddress(k, "DeriveCapabilitySidsFromName") : NULL;
  if (!fn) { fail("DeriveCapabilitySidsFromName is not available"); return NULL; }
  WCHAR *wn = to_wide(name); if (!wn) { fail("capability name"); return NULL; }
  PSID *gs = NULL, *cs = NULL; DWORD ng = 0, nc = 0; PSID out = NULL;
  if (fn(wn, &gs, &ng, &cs, &nc) && nc >= 1) {
    DWORD l = GetLengthSid(cs[0]); out = malloc(l);
    if (out && !CopySid(l, out, cs[0])) { free(out); out = NULL; }
  } else fail("derive capability SID");
  for (DWORD i = 0; i < ng; i++) LocalFree(gs[i]);
  for (DWORD i = 0; i < nc; i++) LocalFree(cs[i]);
  if (gs) LocalFree(gs);
  if (cs) LocalFree(cs);
  free(wn); return out;
}

/* noema_sandbox_prepare_stage dir capName: a persistent staged tree.  Gives the capability `capName` a
   read+execute ACE on `dir`, inherited by everything below; the ACE is never revoked (the tree is a private
   copy that only launches asking for this capability can read; see docs/SECURITY.md). */
LEAN_EXPORT lean_obj_res noema_sandbox_prepare_stage(b_lean_obj_arg dir, b_lean_obj_arg capname, lean_obj_arg w) {
  (void)w; g_err[0] = 0;
  WCHAR *wd = to_wide(lean_string_cstr(dir)); if (!wd) return io_err("sandbox: stage path is not valid UTF-8");
  PSID sid = derive_capability_sid(lean_string_cstr(capname));
  int ok = sid && acl_edit(wd, sid, FILE_GENERIC_READ | FILE_GENERIC_EXECUTE, 1);
  free(sid); free(wd);
  if (!ok) return io_err(g_err[0] ? g_err : "sandbox: stage grant failed");
  return lean_io_result_mk_ok(lean_box(0));
}

/* A caller-chosen AppContainer profile name: "noema.run." followed by at most 47 characters of
   [A-Za-z0-9._-] (the name is also the journal's file name).  No fixed shared name is accepted for a
   launch: the caller must pick a name unique to the run, and the profile exists only for that run. */
static int valid_profile_name(const char *n) {
  static const char pfx[] = "noema.run.";
  size_t pl = sizeof pfx - 1, len = strlen(n);
  if (len <= pl || len > pl + 47 || strncmp(n, pfx, pl) != 0) return 0;
  for (size_t i = pl; i < len; i++) {
    char c = n[i];
    if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-')) return 0;
  }
  return 1;
}

/* noema_sandbox_profile_sid name: the AppContainer SID that a launch with profile `name` will run under.
   Derived from the name only (no profile is created), so a supervisor can grant its pipe to exactly that
   launch before the child runs.  -> IO String (the SID in string form, S-1-15-2-...). */
LEAN_EXPORT lean_obj_res noema_sandbox_profile_sid(b_lean_obj_arg name, lean_obj_arg w) {
  (void)w; g_err[0] = 0;
  const char *n = lean_string_cstr(name);
  if (!valid_profile_name(n)) return io_err("sandbox: profile name must be noema.run.<unique> ([A-Za-z0-9._-]); refusing");
  WCHAR *wn = to_wide(n); if (!wn) return io_err("sandbox: profile name is not valid UTF-8");
  PSID sid = NULL; HRESULT hr = DeriveAppContainerSidFromAppContainerName(wn, &sid); free(wn);
  if (FAILED(hr) || !sid) return io_err("sandbox: cannot derive the AppContainer SID of the profile");
  LPWSTR str = NULL; lean_obj_res res = NULL;
  if (ConvertSidToStringSidW(sid, &str) && str) {
    int bn = WideCharToMultiByte(CP_UTF8, 0, str, -1, NULL, 0, NULL, NULL);
    char *buf = (char *)malloc(bn > 0 ? (size_t)bn : 1);
    if (buf && bn > 0 && WideCharToMultiByte(CP_UTF8, 0, str, -1, buf, bn, NULL, NULL))
      res = lean_io_result_mk_ok(lean_mk_string(buf));
    free(buf); LocalFree(str);
  }
  FreeSid(sid);
  if (!res) return io_err("sandbox: cannot convert the AppContainer SID to a string");
  return res;
}

/* noema_sandbox_cleanup: finish the cleanup of launches that died, retrying journals with recorded failures.
   -> IO (Nat × Array String): how many journals were finished, and one entry per revoke that still fails. */
LEAN_EXPORT lean_obj_res noema_sandbox_cleanup(lean_obj_arg w) {
  (void)w;
  lean_object *fails = lean_mk_empty_array();
  unsigned n = sweep_stale(1, &fails);
  lean_object *pair = lean_alloc_ctor(0, 2, 0);
  lean_ctor_set(pair, 0, lean_uint64_to_nat((uint64_t)n));
  lean_ctor_set(pair, 1, fails);
  return lean_io_result_mk_ok(pair);
}

/* Add FILE_TRAVERSE for `sid` on `path` and the directories below it, but not on the files (container-inherit
   only): a process can make a data-only directory its current directory (SetCurrentDirectory needs the traverse
   right on the directory, which is the execute bit), while no file in it can be started or loaded.  Revoked with
   the rest of the SID's ACEs by acl_edit(..., add = 0). */
static int acl_traverse_dirs(const WCHAR *path, PSID sid) {
  HANDLE m = CreateMutexW(NULL, FALSE, L"Local\\Noema.Sandbox.AclEdit.v1");
  if (!m) return fail("ACL edit lock");
  uint64_t wait = noema_tel_cbegin("wait.sync");
  DWORD r = WaitForSingleObject(m, 300000);
  noema_tel_cend(wait);
  if (r != WAIT_OBJECT_0 && r != WAIT_ABANDONED) { CloseHandle(m); return failc("ACL edit lock timed out", r); }
  PACL old = NULL, nw = NULL; PSECURITY_DESCRIPTOR sd = NULL; int ok = 0;
  DWORD rc = GetNamedSecurityInfoW(path, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION, NULL, NULL, &old, NULL, &sd);
  if (rc != ERROR_SUCCESS) { SetLastError(rc); fail("GetNamedSecurityInfo"); goto out; }
  { EXPLICIT_ACCESSW ea; memset(&ea, 0, sizeof ea);
    ea.grfAccessPermissions = FILE_TRAVERSE;
    ea.grfAccessMode = GRANT_ACCESS;
    ea.grfInheritance = SUB_CONTAINERS_ONLY_INHERIT;
    ea.Trustee.TrusteeForm = TRUSTEE_IS_SID; ea.Trustee.TrusteeType = TRUSTEE_IS_WELL_KNOWN_GROUP; ea.Trustee.ptstrName = (LPWSTR)sid;
    rc = SetEntriesInAclW(1, &ea, old, &nw);
    if (rc != ERROR_SUCCESS) { SetLastError(rc); fail("SetEntriesInAcl"); goto out; }
    rc = SetNamedSecurityInfoW((LPWSTR)path, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION | UNPROTECTED_DACL_SECURITY_INFORMATION, NULL, NULL, nw, NULL);
    if (rc != ERROR_SUCCESS) { SetLastError(rc); fail("SetNamedSecurityInfo"); goto out; } }
  ok = 1;
out:
  if (nw) LocalFree(nw);
  if (sd) LocalFree(sd);
  ReleaseMutex(m); CloseHandle(m);
  return ok;
}

/*
 * noema_sandbox_launch exe args stdin mem cpuMs wallMs grantPaths grantModes staged env maxProcs treeRel treeSrc exeRel
 *   env: extra NAME=VALUE entries (LOCALAPPDATA and SystemRoot are reserved)
 *   maxProcs: Job Object ActiveProcessLimit (1 = the executable alone); memory and CPU limits cover the whole job
 *   treeRel/treeSrc: files copied into the staging directory at the given relative paths (pinned children)
 *   exeRel: relative path of the staged executable ("" = its own file name, beside `staged`)
 *   child_pipes: optional compiler transport, forbidden for replay.
 *   image: nonempty only for a grant-free replay step. Use these exact bytes for replay.exe.
 *   profile: "" = a fresh profile named noema.sbx.<pid>.<birth>.<sequence>; else a name "noema.run.<unique>" whose SID
 *             is reported by noema_sandbox_profile_sid before the launch (the profile must not exist yet)
 *   want_temp: create the AppContainer's temp directory (GetTempPath ignores TMP/TEMP there) inside the staging
 *             directory: read/write/delete, never execute, emptied and removed afterwards
 *   profile != "": the job object is named "Local\\noema-job.<profile>", so the supervisor can open it with
 *             JOB_OBJECT_QUERY and read its accounting while it runs (same user; the AppContainer cannot open it)
 *   -> IO (Array String) = [exitCode, timedOut, memoryHit, cpuHit, stdout, stderr,
 *                           userMs, kernelMs, peakMemBytes, wallMs, outputProblem, replayPid, replayBirth]
 *      The replay fields identify the suspended child by PID and creation FILETIME (zero outside replay).
 *      The four accounting figures are total user and kernel CPU time (ms), peak job
 *      memory (bytes), and wall time from before the launch to the end of the wait (ms); "?" if the job could
 *      not be queried.  They are read after the wait, so a run ended by a cap reports them too.
 *   treeroot: "" = the executable is copied into the per-launch staging directory (the default).  Else the
 *             directory of a persistent staged tree (see noema_sandbox_prepare_stage; docs/SECURITY.md, toolchain
 *             trees): `exe` must lie inside it and `stagecap` must be set, and the executable runs IN PLACE from
 *             the tree, so a toolchain that finds its own files relative to its executable works.
 * grantModes[i] is "r" (read+execute), "d" (read only, no execute), "w" (read/write/execute/delete),
 * "v" (read/write/delete, no execute) or "u" (as "v", plus the traverse right on the directories themselves,
 * so a process can use one as its current directory; still no file in it can be started or loaded).
 */
LEAN_EXPORT lean_obj_res noema_sandbox_launch(b_lean_obj_arg exe, b_lean_obj_arg args, b_lean_obj_arg in,
    uint64_t mem, uint64_t cpu, uint64_t wall, b_lean_obj_arg gp, b_lean_obj_arg gm, b_lean_obj_arg st, b_lean_obj_arg ev,
    uint64_t maxprocs, b_lean_obj_arg trel, b_lean_obj_arg tsrc, b_lean_obj_arg exerel, b_lean_obj_arg stagecap,
    b_lean_obj_arg pname, uint8_t want_temp, b_lean_obj_arg treeroot, b_lean_obj_arg image, uint8_t child_pipes, lean_obj_arg w) {
  (void)w;
  lean_obj_res result = NULL;
  PSID acsid = NULL, capsid = NULL; WCHAR profile[96]; int profile_made = 0; WCHAR jpath[MAX_PATH + 160]; int journaled = 0;
  SID_AND_ATTRIBUTES capattr; HANDLE job = NULL, port = NULL, proc = NULL, thr = NULL;
  HANDLE inR = NULL, inW = NULL, outR = NULL, outW = NULL, errR = NULL, errW = NULL;
  HANDLE rpc[4] = {NULL, NULL, NULL, NULL};
  HANDLE th_out = NULL, th_err = NULL, th_in = NULL;
  LPPROC_THREAD_ATTRIBUTE_LIST attrs = NULL;
  WCHAR *wexe = NULL, *wstage = NULL, *wstaged = NULL, *envblock = NULL; WBuf cmd = {0};
  WCHAR *gpaths[MAX_GRANTS]; DWORD gmask[MAX_GRANTS]; int gdone[MAX_GRANTS], gtrav[MAX_GRANTS]; char gtree[MAX_GRANTS]; size_t ng = 0;
  PSID tcaps[MAX_TREECAPS]; size_t ntc = 0, ntcs = 0; SID_AND_ATTRIBUTES capattrs[1 + MAX_TREECAPS];
  int stage_made = 0, staged_made = 0, resumed = 0, in_place = 0;
  HANDLE pinned_image = NULL;
  DWORD replay_pid = 0;
  unsigned long long replay_birth = 0;
  int replay = lean_sarray_size(image) != 0;
  WCHAR *sfiles[MAX_TREE + MAX_GRANTS + 1]; size_t nsf = 0;
  WCHAR *sdirs[MAX_TREE]; size_t nsd = 0;
  Reader ro = {0}, re = {0}; Writer wr = {0};
  DWORD exitcode = 0; int timed_out = 0, mem_hit = 0, cpu_hit = 0;
  int acct_ok = 0; unsigned long long user_ms = 0, kernel_ms = 0, peak_bytes = 0, wall_ms = 0;
  SECURITY_CAPABILITIES sc; memset(&sc, 0, sizeof sc);
  LARGE_INTEGER qfreq, qt0, qt1; int have_times = QueryPerformanceFrequency(&qfreq) && QueryPerformanceCounter(&qt0);
  g_err[0] = 0;

  size_t nargs = lean_array_size(args);
  if (replay && (nargs || lean_array_size(gp) || lean_array_size(st) || lean_array_size(trel) ||
      lean_string_size(stagecap) > 1 || lean_string_size(treeroot) > 1 || lean_string_size(exerel) > 1 ||
      maxprocs != 1 || want_temp || child_pipes || lean_string_size(pname) <= 1 || lean_array_size(ev) != 1 ||
      strcmp(lean_string_cstr(lean_array_get_core(ev, 0)), "NOEMA_JOURNAL=off")))
    return io_err("sandbox: replay requires a single isolated process; refusing to run");
  if (lean_array_size(gp) != lean_array_size(gm)) return io_err("sandbox: grant arrays differ in length; refusing to run");
  if (lean_array_size(gp) > MAX_GRANTS) return io_err("sandbox: too many directory grants; refusing to run");
  if (lean_array_size(st) > MAX_GRANTS) return io_err("sandbox: too many staged files; refusing to run");
  if (lean_array_size(ev) > MAX_GRANTS) return io_err("sandbox: too many environment variables; refusing to run");
  for (size_t i = 0; i < lean_array_size(ev); i++) {
    const char *e = lean_string_cstr(lean_array_get_core(ev, i)); const char *eq = strchr(e, '=');
    if (!eq || eq == e) return io_err("sandbox: environment entries must be NAME=VALUE; refusing to run");
    if ((size_t)(eq - e) == 12 && !_strnicmp(e, "LOCALAPPDATA", 12)) return io_err("sandbox: LOCALAPPDATA is reserved; refusing to run");
    if ((size_t)(eq - e) == 10 && !_strnicmp(e, "SystemRoot", 10)) return io_err("sandbox: SystemRoot is reserved; refusing to run");
  }
  if (lean_array_size(trel) != lean_array_size(tsrc) || lean_array_size(trel) > MAX_TREE) return io_err("sandbox: bad staged tree; refusing to run");
  if (maxprocs == 0 || maxprocs > 64) return io_err("sandbox: process limit must be between 1 and 64; refusing to run");
  if (mem == 0 || cpu == 0 || wall == 0) return io_err("sandbox: memory, cpu and wall limits must be positive; refusing to run");
  if (lean_string_size(pname) > 1 && !valid_profile_name(lean_string_cstr(pname)))
    return io_err("sandbox: profile name must be noema.run.<unique> ([A-Za-z0-9._-]); refusing to run");

  /* --- executable --- */
  wexe = to_wide(lean_string_cstr(exe));
  if (!wexe) { fail("executable path is not valid UTF-8"); goto done; }
  if (!replay) { DWORD at = GetFileAttributesW(wexe);
    if (at == INVALID_FILE_ATTRIBUTES || (at & FILE_ATTRIBUTE_DIRECTORY)) { fail("executable not found"); goto done; } }
  in_place = lean_string_size(treeroot) > 1;
  if (in_place) { /* the executable lies inside the persistent staged tree, which the capability can read */
    if (lean_string_size(stagecap) <= 1) { fail("an in-place executable needs the staged tree's capability"); goto done; }
    WCHAR *wr = to_wide(lean_string_cstr(treeroot));
    WCHAR fx[MAX_PATH * 4], fr[MAX_PATH * 4];
    DWORD nx = GetFullPathNameW(wexe, MAX_PATH * 4, fx, NULL), nr = wr ? GetFullPathNameW(wr, MAX_PATH * 4, fr, NULL) : 0;
    free(wr);
    if (nx == 0 || nx >= MAX_PATH * 4 || nr <= 3 || nr >= MAX_PATH * 4) { fail("tree root or executable cannot be resolved"); goto done; }
    if (fr[nr - 1] != L'\\' && fr[nr - 1] != L'/') { fr[nr++] = L'\\'; fr[nr] = 0; }
    int inside = nx > nr && _wcsnicmp(fx, fr, nr) == 0; /* GetFullPathName has already resolved any `..` */
    if (!inside) { fail("the executable is not inside the staged tree"); goto done; }
  }

  /* --- grants: validate before touching anything --- */
  for (size_t i = 0; i < lean_array_size(gp); i++) {
    WCHAR *p = to_wide(lean_string_cstr(lean_array_get_core(gp, i)));
    const char *m = lean_string_cstr(lean_array_get_core(gm, i));
    WCHAR full[MAX_PATH * 4];
    if (!p) { fail("grant path is not valid UTF-8"); goto done; }
    DWORD n = GetFullPathNameW(p, MAX_PATH * 4, full, NULL); free(p);
    if (n == 0 || n >= MAX_PATH * 4) { fail("grant path cannot be resolved"); goto done; }
    DWORD at = GetFileAttributesW(full);
    if (at == INVALID_FILE_ATTRIBUTES || !(at & FILE_ATTRIBUTE_DIRECTORY)) { fail("grant path is not an existing directory"); goto done; }
    if (n <= 3) { fail("refusing to grant a drive root"); goto done; }
    if (!strcmp(m, "r")) gmask[ng] = FILE_GENERIC_READ | FILE_GENERIC_EXECUTE;
    else if (!strcmp(m, "d")) gmask[ng] = FILE_GENERIC_READ & ~(DWORD)FILE_EXECUTE; /* data only: nothing under it can be executed or loaded */
    else if (!strcmp(m, "v") || !strcmp(m, "u")) gmask[ng] = FILE_GENERIC_READ | FILE_GENERIC_WRITE | DELETE; /* read/write, no execute */
    else if (!strcmp(m, "w")) gmask[ng] = FILE_GENERIC_READ | FILE_GENERIC_WRITE | FILE_GENERIC_EXECUTE | DELETE;
    else if (!strcmp(m, "R") || !strcmp(m, "D")) gmask[ng] = 0; /* a tree grant: through its capability (WG-6713) */
    else { fail("grant mode must be r, d, v, u, w, R or D"); goto done; }
    gtrav[ng] = !strcmp(m, "u");
    gtree[ng] = (m[0] == 'R' || m[0] == 'D') ? m[0] : 0;
    if (gtree[ng] && ntc >= MAX_TREECAPS) { fail("too many tree grants"); goto done; }
    if (gtree[ng]) {
      while (n > 3 && (full[n - 1] == L'\\' || full[n - 1] == L'/')) full[--n] = 0;
      ntc++;
    }
    gpaths[ng] = _wcsdup(full); gdone[ng] = 0; ng++;
  }

  /* --- AppContainer profile, no capabilities --- */
  { uint64_t ts = noema_tel_cbegin("sandbox.sweep");
    sweep_stale(0, NULL); /* finish the cleanup of launches that died (their ACEs, staging directories, profiles) */
    noema_tel_cend(ts); }
  /* Simultaneous callers can sample precisely the same performance counter.
     Allocate one identity for the profile, journal and staging directory.
     Include the owner's creation time so a reused PID does not reuse its keys. */
  static volatile LONG64 launch_seq = 0;
  unsigned long long seq = (unsigned long long)InterlockedIncrement64(&launch_seq);
  FILETIME ct, et, kt, ut;
  if (!GetProcessTimes(GetCurrentProcess(), &ct, &et, &kt, &ut)) { fail("process creation time"); goto done; }
  unsigned long long birth = ((unsigned long long)ct.dwHighDateTime << 32) | ct.dwLowDateTime;
  DWORD pid = GetCurrentProcessId();
  if (lean_string_size(pname) > 1) { /* the caller's name: its SID is the one noema_sandbox_profile_sid reported */
    WCHAR *wp = to_wide(lean_string_cstr(pname));
    if (!wp) { fail("profile name is not valid UTF-8"); goto done; }
    wcsncpy(profile, wp, 95); profile[95] = 0; free(wp); }
  else swprintf(profile, 96, L"noema.sbx.%lu.%llx.%llx", pid, birth, seq);
  { uint64_t ts = noema_tel_cbegin("sandbox.profile");
    noema_tel_cattr_num("launch_seq", seq);
    HRESULT hr = CreateAppContainerProfile(profile, L"Noema sandbox", L"Noema native executable sandbox", NULL, 0, &acsid);
    if (FAILED(hr) || !acsid) noema_tel_cattr_num("profile_error", (DWORD)hr);
    noema_tel_cend(ts);
    if (FAILED(hr) || !acsid) { failc("AppContainer profile (a caller's profile name must not be in use)", (DWORD)hr); goto done; }
    profile_made = 1; }
  sc.AppContainerSid = acsid; sc.Capabilities = NULL; sc.CapabilityCount = 0;
  if (lean_string_size(stagecap) > 1) { /* the one private capability of a persistent staged tree */
    capsid = derive_capability_sid(lean_string_cstr(stagecap)); if (!capsid) goto done;
    capattr.Sid = capsid; capattr.Attributes = SE_GROUP_ENABLED;
    sc.Capabilities = &capattr; sc.CapabilityCount = 1; }
  (void)ntcs;

  /* --- staging directory with a private copy of the executable --- */
  uint64_t tstage = noema_tel_cbegin("sandbox.stage");
  { WCHAR tmp[MAX_PATH + 1]; DWORD n = GetTempPathW(MAX_PATH, tmp);
    if (n == 0 || n > MAX_PATH - 64) { fail("temp path"); goto done; }
    WCHAR d[MAX_PATH + 64];
    swprintf(d, MAX_PATH + 64, L"%lsnoema-sbx-%lu-%llx-%llx", tmp, pid, birth, seq);
    wstage = _wcsdup(d);
    if (!CreateDirectoryW(wstage, NULL)) { fail("create staging directory"); goto done; }
    stage_made = 1;
    /* journal first: owner, profile, staging directory; each grant is added before its ACE is written */
    { WCHAR jd[MAX_PATH + 64]; WCHAR line[96];
      if (!journal_dir(jd, MAX_PATH + 64)) { fail("journal directory"); goto done; }
      swprintf(jpath, MAX_PATH + 160, L"%ls\\%ls.txt", jd, profile);
      swprintf(line, 96, L"%lu %llu", pid, birth);
      if (!journal_add(jpath, L'P', line) || !journal_add(jpath, L'S', wstage)) { fail("write journal"); goto done; }
      journaled = 1; }
    if (!acl_edit(wstage, acsid, FILE_GENERIC_READ | FILE_GENERIC_EXECUTE, 1)) goto done;
    const WCHAR *base = wcsrchr(wexe, L'\\'); const WCHAR *base2 = wcsrchr(wexe, L'/');
    if (base2 > base) base = base2;
    base = base ? base + 1 : wexe;
    const char *erel = lean_string_cstr(exerel);
    char *exe_rel = NULL; /* relative path of the executable inside the staging directory */
    if (*erel) exe_rel = _strdup(erel);
    else { /* its own file name */
      int bn = WideCharToMultiByte(CP_UTF8, 0, base, -1, NULL, 0, NULL, NULL);
      exe_rel = (char *)malloc(bn > 0 ? bn : 1);
      if (bn <= 0 || !WideCharToMultiByte(CP_UTF8, 0, base, -1, exe_rel, bn, NULL, NULL)) { free(exe_rel); fail("executable name"); goto done; }
    }
    int okx = 1;
    if (replay) {
      pinned_image = stage_image(wstage, image, &wstaged);
      if (wstaged) sfiles[nsf++] = wstaged;
      okx = pinned_image != NULL;
    } else if (in_place) wstaged = _wcsdup(wexe); /* run where it is: nothing copied, nothing to delete */
    else okx = stage_put(wstage, exe_rel, wexe, sfiles, &nsf, sdirs, &nsd, &wstaged);
    if (!okx) { free(exe_rel); goto done; }
    staged_made = 1;
    /* directory of the executable inside the staging tree: where `staged` companions go */
    char *exe_dir = _strdup(exe_rel); free(exe_rel);
    { char *sl = strrchr(exe_dir, '/'); if (sl) sl[1] = 0; else exe_dir[0] = 0; }
    /* companion files (e.g. a pinned runtime DLL) copied next to the executable, read-only like it */
    for (size_t i = 0; i < lean_array_size(st); i++) {
      WCHAR *src = to_wide(lean_string_cstr(lean_array_get_core(st, i)));
      if (!src) { free(exe_dir); fail("staged file path is not valid UTF-8"); goto done; }
      DWORD at = GetFileAttributesW(src);
      if (at == INVALID_FILE_ATTRIBUTES || (at & FILE_ATTRIBUTE_DIRECTORY)) { free(src); free(exe_dir); fail("staged file not found"); goto done; }
      const WCHAR *b = wcsrchr(src, L'\\'); const WCHAR *b2 = wcsrchr(src, L'/');
      if (b2 > b) b = b2;
      b = b ? b + 1 : src;
      int bn = WideCharToMultiByte(CP_UTF8, 0, b, -1, NULL, 0, NULL, NULL);
      size_t dl = strlen(exe_dir);
      char *rel = (char *)malloc(dl + (bn > 0 ? bn : 1));
      memcpy(rel, exe_dir, dl);
      if (bn <= 0 || !WideCharToMultiByte(CP_UTF8, 0, b, -1, rel + dl, bn, NULL, NULL)) { free(rel); free(src); free(exe_dir); fail("staged file name"); goto done; }
      int okc = stage_put(wstage, rel, src, sfiles, &nsf, sdirs, &nsd, NULL); free(rel); free(src);
      if (!okc) { free(exe_dir); goto done; }
    }
    free(exe_dir);
    /* pinned children: files copied at their relative places in the staging tree */
    for (size_t i = 0; i < lean_array_size(trel); i++) {
      WCHAR *src = to_wide(lean_string_cstr(lean_array_get_core(tsrc, i)));
      if (!src) { fail("tree file path is not valid UTF-8"); goto done; }
      DWORD at = GetFileAttributesW(src);
      if (at == INVALID_FILE_ATTRIBUTES || (at & FILE_ATTRIBUTE_DIRECTORY)) { free(src); fail("tree file not found"); goto done; }
      int okc = stage_put(wstage, lean_string_cstr(lean_array_get_core(trel, i)), src, sfiles, &nsf, sdirs, &nsd, NULL); free(src);
      if (!okc) goto done;
    } }

  noema_tel_cend(tstage);
  /* --- private temp directory (GetTempPath in an AppContainer is LOCALAPPDATA\Packages\<profile>\AC\Temp) --- */
  if (want_temp) {
    const WCHAR *parts[4] = { L"Packages", profile, L"AC", L"Temp" };
    size_t L = wcslen(wstage) + 256;
    WCHAR *d = (WCHAR *)calloc(L, sizeof(WCHAR));
    swprintf(d, L, L"%ls", wstage);
    for (int i = 0; i < 4; i++) {
      size_t n = wcslen(d); swprintf(d + n, L - n, L"\\%ls", parts[i]);
      if (!CreateDirectoryW(d, NULL)) { free(d); fail("create temp directory"); goto done; }
      if (nsd >= MAX_TREE) { free(d); failc("too many staged directories", 0); goto done; }
      sdirs[nsd++] = _wcsdup(d);
    }
    /* protected DACL: this user (to clean up) full control, the AppContainer read/write/delete, nothing executable */
    HANDLE tok = NULL; DWORD tl = 0; PTOKEN_USER tu = NULL; int okt = 0;
    if (OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) {
      GetTokenInformation(tok, TokenUser, NULL, 0, &tl);
      tu = (PTOKEN_USER)malloc(tl ? tl : 1);
      if (tu && GetTokenInformation(tok, TokenUser, tu, tl, &tl)) {
        EXPLICIT_ACCESSW ea[2]; memset(ea, 0, sizeof ea);
        ea[0].grfAccessPermissions = GENERIC_ALL; ea[0].grfAccessMode = GRANT_ACCESS; ea[0].grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
        ea[0].Trustee.TrusteeForm = TRUSTEE_IS_SID; ea[0].Trustee.TrusteeType = TRUSTEE_IS_USER; ea[0].Trustee.ptstrName = (LPWSTR)tu->User.Sid;
        ea[1].grfAccessPermissions = FILE_GENERIC_READ | FILE_GENERIC_WRITE | DELETE; ea[1].grfAccessMode = GRANT_ACCESS;
        ea[1].grfInheritance = SUB_CONTAINERS_AND_OBJECTS_INHERIT;
        ea[1].Trustee.TrusteeForm = TRUSTEE_IS_SID; ea[1].Trustee.TrusteeType = TRUSTEE_IS_WELL_KNOWN_GROUP; ea[1].Trustee.ptstrName = (LPWSTR)acsid;
        PACL nw = NULL;
        if (SetEntriesInAclW(2, ea, NULL, &nw) == ERROR_SUCCESS) {
          okt = SetNamedSecurityInfoW(d, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION, NULL, NULL, nw, NULL) == ERROR_SUCCESS;
          LocalFree(nw);
        }
      }
    }
    free(tu); if (tok) CloseHandle(tok); free(d);
    if (!okt) { fail("temp directory ACL"); goto done; }
  }

  /* --- directory grants --- */
  uint64_t tgrant = noema_tel_cbegin("sandbox.grant");
  noema_tel_cattr_num("dirs", ng);
  for (size_t i = 0; i < ng; i++) {
    if (gtree[i]) { /* a tree grant: its capability goes into the token, no per-launch ACL change (WG-6713) */
      uint64_t tg = noema_tel_cbegin("sandbox.grant.tree");
      PSID ts = tree_grant_ensure(gpaths[i], gtree[i]);
      noema_tel_cend(tg);
      if (!ts) goto done;
      tcaps[ntcs++] = ts;
      continue;
    }
    if (!journal_add(jpath, L'G', gpaths[i])) { fail("write journal"); goto done; }
    gdone[i] = 1; /* mark first so a partial failure still revokes */
    uint64_t tg = noema_tel_cbegin("sandbox.grant.dir");
    int okg = acl_edit(gpaths[i], acsid, gmask[i], 1);
    noema_tel_cend(tg);
    if (!okg) goto done;
    if (gtrav[i] && !acl_traverse_dirs(gpaths[i], acsid)) goto done;
  }
  noema_tel_cend(tgrant);
  if (ntcs) { /* the token's capabilities: the staged tree's (if any), then each tree grant's */
    size_t k = 0;
    if (capsid) capattrs[k++] = capattr;
    for (size_t i = 0; i < ntcs; i++) { capattrs[k].Sid = tcaps[i]; capattrs[k].Attributes = SE_GROUP_ENABLED; k++; }
    sc.Capabilities = capattrs; sc.CapabilityCount = (DWORD)k; }

  /* --- pipes (parent ends non-inheritable) --- */
  { SECURITY_ATTRIBUTES sa = { sizeof sa, NULL, TRUE };
    if (!CreatePipe(&inR, &inW, &sa, 0) || !CreatePipe(&outR, &outW, &sa, 1u << 20) || !CreatePipe(&errR, &errW, &sa, 1u << 20)) { fail("CreatePipe"); goto done; }
    if (!SetHandleInformation(inW, HANDLE_FLAG_INHERIT, 0) || !SetHandleInformation(outR, HANDLE_FLAG_INHERIT, 0) ||
        !SetHandleInformation(errR, HANDLE_FLAG_INHERIT, 0)) { fail("SetHandleInformation"); goto done; } }

  /* --- job object --- */
  { WCHAR jname[160]; /* a caller's profile name names the job, so its accounting can be read while it runs */
    int named = lean_string_size(pname) > 1;
    if (named && swprintf(jname, 160, L"Local\\noema-job.%ls", profile) < 0) { fail("job name too long"); goto done; }
    job = CreateJobObjectW(NULL, named ? jname : NULL);
    /* a job of that name made by anyone else first would carry their handle and limits: refuse, never adopt it */
    if (job && named && GetLastError() == ERROR_ALREADY_EXISTS) {
      CloseHandle(job); job = NULL; fail("job name already exists"); goto done; } }
  if (!job) { fail("CreateJobObject"); goto done; }
  { JOBOBJECT_EXTENDED_LIMIT_INFORMATION li; memset(&li, 0, sizeof li);
    /* Deliberately absent: JOB_OBJECT_LIMIT_BREAKAWAY_OK and JOB_OBJECT_LIMIT_SILENT_BREAKAWAY_OK (a child
       can never leave the job).  Memory and CPU are limited per process AND for the whole job, so a process
       tree cannot exceed them in aggregate. */
    li.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS |
        JOB_OBJECT_LIMIT_PROCESS_MEMORY | JOB_OBJECT_LIMIT_PROCESS_TIME | JOB_OBJECT_LIMIT_JOB_MEMORY | JOB_OBJECT_LIMIT_JOB_TIME |
        JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
    li.BasicLimitInformation.ActiveProcessLimit = (DWORD)maxprocs;
    li.BasicLimitInformation.PerProcessUserTimeLimit.QuadPart = (LONGLONG)cpu * 10000; /* ms -> 100ns */
    li.BasicLimitInformation.PerJobUserTimeLimit.QuadPart = (LONGLONG)cpu * 10000;
    li.ProcessMemoryLimit = (SIZE_T)mem;
    li.JobMemoryLimit = (SIZE_T)mem;
    if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof li)) { fail("job limits"); goto done; }
    JOBOBJECT_BASIC_UI_RESTRICTIONS ui; ui.UIRestrictionsClass = JOB_OBJECT_UILIMIT_DESKTOP | JOB_OBJECT_UILIMIT_DISPLAYSETTINGS |
        JOB_OBJECT_UILIMIT_EXITWINDOWS | JOB_OBJECT_UILIMIT_GLOBALATOMS | JOB_OBJECT_UILIMIT_HANDLES |
        JOB_OBJECT_UILIMIT_READCLIPBOARD | JOB_OBJECT_UILIMIT_SYSTEMPARAMETERS | JOB_OBJECT_UILIMIT_WRITECLIPBOARD;
    if (!SetInformationJobObject(job, JobObjectBasicUIRestrictions, &ui, sizeof ui)) { fail("job UI restrictions"); goto done; }
    port = CreateIoCompletionPort(INVALID_HANDLE_VALUE, NULL, 0, 1);
    if (!port) { fail("completion port"); goto done; }
    JOBOBJECT_ASSOCIATE_COMPLETION_PORT ap; ap.CompletionKey = job; ap.CompletionPort = port;
    if (!SetInformationJobObject(job, JobObjectAssociateCompletionPortInformation, &ap, sizeof ap)) { fail("job completion port"); goto done; } }

  /* --- command line, attributes, suspended creation --- */
  if (!wb_arg(&cmd, wstaged)) { fail("command line"); goto done; }
  for (size_t i = 0; i < nargs; i++) {
    WCHAR *a = to_wide(lean_string_cstr(lean_array_get_core(args, i)));
    if (!a) { fail("argument is not valid UTF-8"); goto done; }
    int ok = wb_arg(&cmd, a); free(a);
    if (!ok) { fail("command line"); goto done; }
  }
  { SIZE_T sz = 0; InitializeProcThreadAttributeList(NULL, 2, 0, &sz);
    attrs = (LPPROC_THREAD_ATTRIBUTE_LIST)malloc(sz);
    if (!attrs) { fail("attribute list"); goto done; }
    if (!InitializeProcThreadAttributeList(attrs, 2, 0, &sz)) { fail("attribute list"); free(attrs); attrs = NULL; goto done; }
    if (!UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES, &sc, sizeof sc, NULL, NULL)) { fail("security capabilities attribute"); goto done; }
    /* Optional process-local IPC. The parent never reads or writes these pipes.
       Only the sandboxed process inherits both ends, still under the same job. */
    HANDLE hl[7] = { inR, outW, errW };
    if (child_pipes) {
      SECURITY_ATTRIBUTES sa = {sizeof sa, NULL, TRUE};
      if (maxprocs < 2) { fail("child pipes require a child process"); goto done; }
      if (!CreatePipe(&rpc[0], &rpc[1], &sa, 65536) || !CreatePipe(&rpc[2], &rpc[3], &sa, 65536)) {
        fail("child pipes"); goto done;
      }
      memcpy(hl + 3, rpc, sizeof rpc);
    }
    if (!UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, hl, (child_pipes ? 7 : 3) * sizeof(HANDLE), NULL, NULL)) { fail("handle list attribute"); goto done; }
    STARTUPINFOEXW si; memset(&si, 0, sizeof si);
    si.StartupInfo.cb = sizeof si; si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    si.StartupInfo.hStdInput = inR; si.StartupInfo.hStdOutput = outW; si.StartupInfo.hStdError = errW;
    si.lpAttributeList = attrs;
    /* Windows CRT descriptor inheritance: count, one flag byte per fd, then
       the packed OS handles. 0x09 = FOPEN | FPIPE, binary mode. */
    BYTE descriptors[sizeof(int) + 7 + sizeof hl];
    if (child_pipes) {
      int count = 7;
      memcpy(descriptors, &count, sizeof count);
      memset(descriptors + sizeof count, 0x09, count);
      memcpy(descriptors + sizeof count + count, hl, sizeof hl);
      si.StartupInfo.cbReserved2 = (WORD)sizeof descriptors;
      si.StartupInfo.lpReserved2 = descriptors;
    }
    /* Environment: exactly LOCALAPPDATA (= the staging dir; CreateProcess for an AppContainer fails with
       ERROR_ENVVAR_NOT_FOUND when it is absent) and SystemRoot (system DLL loading).  See docs/SECURITY.md. */
    WCHAR root[MAX_PATH]; UINT rl = GetSystemWindowsDirectoryW(root, MAX_PATH);
    if (rl == 0 || rl >= MAX_PATH) { fail("system root"); goto done; }
    size_t envcap = wcslen(wstage) + rl + 64;
    for (size_t i = 0; i < lean_array_size(ev); i++) envcap += strlen(lean_string_cstr(lean_array_get_core(ev, i))) + 2;
    WCHAR *env = (WCHAR *)calloc(envcap, sizeof(WCHAR));
    if (!env) { fail("environment block"); goto done; }
    envblock = env;
    { size_t k = 0;
      k += swprintf(env + k, envcap - k, L"LOCALAPPDATA=%ls", wstage) + 1;
      k += swprintf(env + k, envcap - k, L"SystemRoot=%ls", root) + 1;
      for (size_t i = 0; i < lean_array_size(ev); i++) {
        WCHAR *we = to_wide(lean_string_cstr(lean_array_get_core(ev, i)));
        if (!we) { fail("environment entry is not valid UTF-8"); goto done; }
        k += swprintf(env + k, envcap - k, L"%ls", we) + 1; free(we);
      }
      env[k] = 0; }
    PROCESS_INFORMATION pi; memset(&pi, 0, sizeof pi);
    if (!CreateProcessW(wstaged, cmd.s, NULL, NULL, TRUE,
                        EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW,
                        env, wstage, &si.StartupInfo, &pi)) {
      DWORD why = GetLastError();
      noema_tel_cattr_num("create_process_error", why);
      SetLastError(why); fail("CreateProcess (AppContainer)"); goto done;
    }
    proc = pi.hProcess; thr = pi.hThread;
    if (replay) {
      FILETIME created, exited, kernel, user;
      if (!GetProcessTimes(proc, &created, &exited, &kernel, &user)) { fail("replay child creation time"); goto done; }
      replay_pid = pi.dwProcessId;
      replay_birth = ((unsigned long long)created.dwHighDateTime << 32) | created.dwLowDateTime;
      if (!replay_pid || !replay_birth) { failc("missing replay process identity", 0); goto done; }
    }
  }
  for (int i = 0; i < 4; ++i) if (rpc[i]) { CloseHandle(rpc[i]); rpc[i] = NULL; }
  if (!AssignProcessToJobObject(job, proc)) { fail("assign to job"); goto done; }

  /* child holds its ends now; close ours so EOF is observed */
  CloseHandle(inR); inR = NULL; CloseHandle(outW); outW = NULL; CloseHandle(errW); errW = NULL;
  ro.h = outR; re.h = errR;
  th_out = CreateThread(NULL, 0, reader_main, &ro, 0, NULL);
  th_err = CreateThread(NULL, 0, reader_main, &re, 0, NULL);
  wr.h = inW; wr.buf = lean_string_cstr(in); wr.len = lean_string_size(in) - 1;
  th_in = CreateThread(NULL, 0, writer_main, &wr, 0, NULL);
  if (!th_out || !th_err || !th_in) { fail("threads"); goto done; }
  inW = NULL; /* owned by the writer thread */
  if (ResumeThread(thr) == (DWORD)-1) { fail("resume"); goto done; }
  resumed = 1;

  { uint64_t tc = noema_tel_cbegin("sandbox.child");
    uint64_t wp = noema_tel_cbegin("wait.child");
    DWORD wr_ = WaitForSingleObject(proc, wall > 0xFFFFFFF0ull ? 0xFFFFFFF0u : (DWORD)wall);
    noema_tel_cend(wp);
    if (wr_ == WAIT_TIMEOUT) { timed_out = 1; TerminateJobObject(job, 1); WaitForSingleObject(proc, 5000); }
    GetExitCodeProcess(proc, &exitcode);
    TerminateJobObject(job, 1); /* kill anything left; pipes then reach EOF */
    /* every process of the job is gone, so the pipes reach end of file once drained; output not drained in time is
       refused as incomplete, never read while a reader may still be writing it */
    uint64_t pipes = noema_tel_cbegin("wait.pipe");
    if (WaitForSingleObject(th_out, 60000) != WAIT_OBJECT_0) ro.failed = 2;
    if (WaitForSingleObject(th_err, 60000) != WAIT_OBJECT_0) re.failed = 2;
    noema_tel_cend(pipes);
    /* OS accounting includes descendants even when no child runtime adapter
       exists. Keep it on the parent span, separate from per-process gauges. */
    if (tc) {
      JOBOBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION stats;
      if (QueryInformationJobObject(job, JobObjectBasicAndIoAccountingInformation,
                                    &stats, sizeof stats, NULL)) {
        noema_tel_cattr_num("job.user_ns", (uint64_t)stats.BasicInfo.TotalUserTime.QuadPart * 100);
        noema_tel_cattr_num("job.kernel_ns", (uint64_t)stats.BasicInfo.TotalKernelTime.QuadPart * 100);
        noema_tel_cattr_num("job.processes", stats.BasicInfo.TotalProcesses);
        noema_tel_cattr_num("job.read_bytes", stats.IoInfo.ReadTransferCount);
        noema_tel_cattr_num("job.write_bytes", stats.IoInfo.WriteTransferCount);
      }
    }
    noema_tel_cend(tc); }
  { DWORD code; ULONG_PTR key; LPOVERLAPPED ov;
    while (GetQueuedCompletionStatus(port, &code, &key, &ov, 0)) {
      if (code == JOB_OBJECT_MSG_PROCESS_MEMORY_LIMIT || code == JOB_OBJECT_MSG_JOB_MEMORY_LIMIT) mem_hit = 1;
      if (code == JOB_OBJECT_MSG_END_OF_PROCESS_TIME || code == JOB_OBJECT_MSG_END_OF_JOB_TIME) cpu_hit = 1;
    } }

  /* accounting of the whole job, read while its handle is open (it survives the end of its processes) */
  { if (have_times) QueryPerformanceCounter(&qt1);
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION acct; JOBOBJECT_EXTENDED_LIMIT_INFORMATION lim;
    memset(&acct, 0, sizeof acct); memset(&lim, 0, sizeof lim);
    acct_ok = job && QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &acct, sizeof acct, NULL) &&
              QueryInformationJobObject(job, JobObjectExtendedLimitInformation, &lim, sizeof lim, NULL);
    if (acct_ok) {
      user_ms = (unsigned long long)acct.TotalUserTime.QuadPart / 10000ull;
      kernel_ms = (unsigned long long)acct.TotalKernelTime.QuadPart / 10000ull;
      peak_bytes = (unsigned long long)lim.PeakJobMemoryUsed; }
    wall_ms = have_times ? (unsigned long long)((qt1.QuadPart - qt0.QuadPart) * 1000 / qfreq.QuadPart) : 0; }

  { lean_object *arr = lean_mk_empty_array(); char nb[32];
    snprintf(nb, sizeof nb, "%lu", (unsigned long)exitcode); arr = lean_array_push(arr, lean_mk_string(nb));
    arr = lean_array_push(arr, lean_mk_string(timed_out ? "1" : "0"));
    arr = lean_array_push(arr, lean_mk_string(mem_hit ? "1" : "0"));
    arr = lean_array_push(arr, lean_mk_string(cpu_hit ? "1" : "0"));
    int out_bad = ro.overflow || ro.failed || re.overflow || re.failed;
    arr = lean_array_push(arr, str_of(out_bad ? "" : ro.buf, out_bad ? 0 : ro.len));
    arr = lean_array_push(arr, str_of(out_bad ? "" : re.buf, out_bad ? 0 : re.len));
    if (acct_ok && have_times) {
      snprintf(nb, sizeof nb, "%llu", user_ms); arr = lean_array_push(arr, lean_mk_string(nb));
      snprintf(nb, sizeof nb, "%llu", kernel_ms); arr = lean_array_push(arr, lean_mk_string(nb));
      snprintf(nb, sizeof nb, "%llu", peak_bytes); arr = lean_array_push(arr, lean_mk_string(nb));
      snprintf(nb, sizeof nb, "%llu", wall_ms); arr = lean_array_push(arr, lean_mk_string(nb));
    } else for (int i = 0; i < 4; i++) arr = lean_array_push(arr, lean_mk_string("?"));
    /* the output state: "" whole, else what went wrong (overflow beyond OUT_CAP, out of memory, not drained) */
    { char st[96]; st[0] = 0;
      if (ro.overflow || re.overflow) snprintf(st, sizeof st, "over %u bytes on %s", OUT_CAP, ro.overflow ? (re.overflow ? "stdout and stderr" : "stdout") : "stderr");
      else if (ro.failed == 1 || re.failed == 1) snprintf(st, sizeof st, "out of memory keeping the output");
      else if (ro.failed || re.failed) snprintf(st, sizeof st, "output not drained within 60 s of the end of the job");
      arr = lean_array_push(arr, lean_mk_string(st)); }
    snprintf(nb, sizeof nb, "%lu", (unsigned long)replay_pid); arr = lean_array_push(arr, lean_mk_string(nb));
    snprintf(nb, sizeof nb, "%llu", replay_birth); arr = lean_array_push(arr, lean_mk_string(nb));
    result = lean_io_result_mk_ok(arr); }

done:
  /* Never leave a suspended or running child behind. */
  if (job) TerminateJobObject(job, 1);
  if (proc && !resumed) TerminateProcess(proc, 1);
  if (th_in) { WaitForSingleObject(th_in, 2000); CloseHandle(th_in); }
  if (th_out) { WaitForSingleObject(th_out, 2000); CloseHandle(th_out); }
  if (th_err) { WaitForSingleObject(th_err, 2000); CloseHandle(th_err); }
  if (proc) CloseHandle(proc);
  if (thr) CloseHandle(thr);
  if (job) CloseHandle(job); /* KILL_ON_JOB_CLOSE */
  if (pinned_image) CloseHandle(pinned_image);
  if (port) CloseHandle(port);
  if (inR) CloseHandle(inR);
  for (int i = 0; i < 4; ++i) if (rpc[i]) CloseHandle(rpc[i]);
  if (inW) CloseHandle(inW);
  if (outR) CloseHandle(outR);
  if (outW) CloseHandle(outW);
  if (errR) CloseHandle(errR);
  if (errW) CloseHandle(errW);
  free(ro.buf); free(re.buf);
  if (attrs) { DeleteProcThreadAttributeList(attrs); free(attrs); }
  /* revoke ACEs, remove staging */
  { const char *cleanup_err = NULL;
    uint64_t tr = noema_tel_cbegin("sandbox.cleanup");
    for (size_t i = 0; i < ng; i++) {
      if (gdone[i] && !acl_edit(gpaths[i], acsid, gmask[i], 0)) cleanup_err = "failed to revoke a directory grant";
      free(gpaths[i]);
    }
    for (size_t i = 0; i < nsf; i++) {
      if (!DeleteFileW(sfiles[i]) && replay) cleanup_err = "failed to remove replay image";
      free(sfiles[i]);
    }
    for (size_t i = nsd; i > 0; i--) { if (want_temp) rm_contents(sdirs[i - 1], 0); RemoveDirectoryW(sdirs[i - 1]); free(sdirs[i - 1]); }
    if (stage_made && !RemoveDirectoryW(wstage) && replay) cleanup_err = "failed to remove replay directory";
    if (cleanup_err && result) { lean_dec(result); result = NULL; snprintf(g_err, sizeof g_err, "sandbox: %s", cleanup_err); }
    if (!cleanup_err) { /* nothing left to finish: the profile and the journal go */
      if (profile_made) DeleteAppContainerProfile(profile);
      if (journaled) DeleteFileW(jpath); }
    noema_tel_cend(tr); }
  if (acsid) FreeSid(acsid);
  free(capsid);
  for (size_t i = 0; i < ntcs; i++) free(tcaps[i]);
  if (in_place) free(wstaged); /* otherwise it is one of sfiles, freed above */
  free(envblock); free(wexe); free(wstage); free(cmd.s);
  if (!result) return io_err(g_err[0] ? g_err : "sandbox: unknown failure; refusing to run");
  return result;
}
#endif
