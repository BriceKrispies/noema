/*
 * noema_fx_file.c: the file and stream executor of the Noema C backend (WG-6308). TRUSTED BASE.
 *
 * Mechanism only. It opens, reads, writes, moves and removes files named by native paths, runs
 * ranged reads on reader threads, and writes bytes to the standard streams. It decides nothing: the
 * limits, the order of the steps of a replace, the status a failure is given and the layout of any
 * request or answer are Noema definitions (plugins/nyn/NynPlugin/Fx*.lean for nyn's protocol).
 *
 * The runtime text is `codegen/runtime/noema_rt.c` followed by this file (and `noema_win.c`), as one
 * translation unit. The runtime decides the authority of every request (kinds 24 to 34 of
 * `Noema.Authority.Kind.all`, default-deny, unit subject) and then calls `nfx_execute`; this file
 * never sees a denied request.
 *
 * Kinds (the signatures are `Noema.Authority.Kind.decl`):
 *   24 host.file.read       FileRead(path, ranged, offset, length, limit)  -> FileOut
 *   25 host.file.write      FileWrite(path, data, from, len, mode, offset, parents) -> FileOut
 *   26 host.file.move       FileMove(from, to)                              -> FileOut
 *   27 host.file.remove     path                                            -> FileOut
 *   28 host.file.readbegin  FileAsync(id, path, offset, length, limit)      -> int (1 queued)
 *   29 host.file.readpoll   unit                                            -> FileDone
 *   30 host.stream.write    StreamWrite(stream, data, from, len)            -> bool
 *   31 host.mem.read        MemRead(address, length)                        -> bytes
 *   32 host.mem.block       bytes                                           -> u64 address
 *   33 host.file.meta       FileMeta(path, follow)                          -> FileOut (WG-6519)
 *   34 host.file.list       path                                            -> FileOut (WG-6519)
 *
 * Memory descriptors (31, 32): a program that holds the (address, length) of a block in this process
 * (nyn's by-reference requests do) has the block copied into a byte buffer, or a byte buffer copied into
 * a new block whose address it is given. Blocks come from `nfx_block_alloc` (malloc unless the embedding
 * host sets another allocator with `nfx_set_block_alloc`). Both are authority kinds like the others:
 * without their grant a program cannot read or create native memory.
 *
 * FileOut(status, os, data): status 0 done, 1 failed in the C library (os = errno), 2 failed in the
 * system (os = GetLastError), 6 more than the limit, 7 the range ends past the file's last byte.
 *
 * Reads: `ranged` 0 asks the file's size first (more than `limit` bytes is status 6) and reads it all;
 * 1 reads exactly `length` bytes at `offset` (`length` above `limit` is status 6 before the file is
 * opened, a range past the end is status 7); 2 reads at most `limit` bytes in one pass without asking
 * the size (a longer file is status 6); 3 is 1 read straight into a new block (`nfx_block_alloc`, as
 * host.mem.block gives) and answers the block's address as the 8 little-endian bytes of `data`: the same
 * checks and statuses as 1, without the two copies and the collected buffer of reading and then blocking.
 *
 * Asynchronous reads: a pool of NFX_READERS reader threads (started by the first read begun) opens the
 * file (each reader keeps its last file open), reads the range into malloc storage and puts the job on
 * the done list; `host.file.readpoll` takes the oldest finished job, or answers status -1 (id 0). The
 * threads touch nothing of the collected heap. When no thread can be started the read is performed by
 * the begin call. The order of answers depends on the disk.
 *
 * The open log: when the environment variable named by NFX_OPEN_LOG_ENV (default NOEMA_OPEN_LOG) names
 * a file, every file opened for a program is appended to it as `<mode> <utf-8 path>`; failed attempts
 * are recorded too. Unset or empty: nothing is written.
 *
 * Win32 use (the whole list): MultiByteToWideChar, WideCharToMultiByte, MoveFileExW, GetLastError,
 * CreateThread, AcquireSRWLockExclusive, ReleaseSRWLockExclusive, SleepConditionVariableSRW,
 * WakeConditionVariable. C library: _wfopen, fread, fwrite, fflush, _commit, fclose, _wremove, _wmkdir,
 * _fseeki64, _ftelli64, _setmode.
 */

/* WG-6428: the executor's functions are the only code that may call the operating system.  They are
 * placed in the section ".nxexec" (and never inlined into the program), which is how the byte-level
 * check of the produced executable (`noema-pecheck`, policy c-backend) tells executor code from program
 * and runtime code: only code in that section may reference the file, window and process functions of
 * the OS.  A function that needs the OS and is not marked is refused by the check. */
#ifndef NX_EXEC
#define NX_EXEC __attribute__((section(".nxexec"), noinline))
#define NFX_SHIM 1 /* the file executor is in this program (the replay harness tests for it) */
#endif
#include <windows.h>
#include <direct.h>
#include <wchar.h>

#ifndef NFX_OPEN_LOG_ENV
#define NFX_OPEN_LOG_ENV "NOEMA_OPEN_LOG"
#endif

#define NFX_READERS 4u

/* ---- argument access ---- */

static int nfx_is_int(V v) { return O(v)->kind == K_LIT && O(v)->n1 == LK_INT; }
static int nfx_is_u64(V v) { return O(v)->kind == K_LIT && O(v)->n1 == LK_U64; }

/* the shape of a request argument: type name, arity and the kind of each field
 * ('s' str, 'i' int, 'u' u64, 'y' bytes) */
NX_EXEC static int nfx_con(V arg, const char *ty, uint64_t arity, const char *kinds) {
  Obj *o = O(arg);
  if (o->kind != K_CON || strcmp((const char *)o->q, ty) != 0 || o->n1 != 0 || o->n2 != arity) return 0;
  for (uint64_t i = 0; i < arity; i++) {
    V f = ((V *)o->p)[i];
    switch (kinds[i]) {
      case 's': if (O(f)->kind != K_STR) return 0; break;
      case 'i': if (!nfx_is_int(f)) return 0; break;
      case 'u': if (!nfx_is_u64(f)) return 0; break;
      case 'y': if (O(f)->kind != K_BYTES) return 0; break;
      default: return 0;
    }
  }
  return 1;
}

/* 1 when the argument has the shape of the operation's request (Noema.Authority.rawSubject) */
NX_EXEC int nfx_shape(int k, V arg) {
  switch (k) {
    case 24: return nfx_con(arg, "host.FileRead", 5, "siuuu");
    case 25: return nfx_con(arg, "host.FileWrite", 7, "syiiiui");
    case 26: return nfx_con(arg, "host.FileMove", 2, "ss");
    case 27: return O(arg)->kind == K_STR;
    case 28: return nfx_con(arg, "host.FileAsync", 5, "usuuu");
    case 29: return O(arg)->kind == K_LIT && O(arg)->n1 == LK_UNIT;
    case 30: return nfx_con(arg, "host.StreamWrite", 4, "iyii");
    case 31: return nfx_con(arg, "host.MemRead", 2, "uu");
    case 32: return O(arg)->kind == K_BYTES;
    case 33: return nfx_con(arg, "host.FileMeta", 2, "si");
    case 34: return O(arg)->kind == K_STR;
    default: return 0;
  }
}

static V nfx_field(V arg, int i) { return ((V *)O(arg)->p)[i]; }
static int64_t nfx_int(V v) { return (int64_t)O(v)->n2; }
static uint64_t nfx_bits(V v) { return O(v)->n2; }

/* ---- the path as UTF-16 ---- */

/* The UTF-8 bytes as NUL-terminated UTF-16 in malloc storage; NULL when they cannot be converted. */
NX_EXEC static wchar_t *nfx_wide(const uint8_t *s, uint64_t n) {
  int units;
  wchar_t *w;
  if (n > 0x7FFFFFFFu) return NULL;
  if (n == 0) {
    w = (wchar_t *)calloc(1, sizeof(wchar_t));
    return w;
  }
  units = MultiByteToWideChar(CP_UTF8, 0, (const char *)s, (int)n, NULL, 0);
  if (units <= 0) return NULL;
  w = (wchar_t *)malloc(((size_t)units + 1) * sizeof(wchar_t));
  if (w == NULL) die("out of memory");
  if (MultiByteToWideChar(CP_UTF8, 0, (const char *)s, (int)n, w, units) != units) { free(w); return NULL; }
  w[units] = L'\0';
  return w;
}

NX_EXEC static void nfx_open_log(const wchar_t *path, const wchar_t *mode) {
  const char *log_path = getenv(NFX_OPEN_LOG_ENV);
  char mode8[8];
  char *utf8;
  int need, saved_errno;
  unsigned index;
  FILE *log;
  if (log_path == NULL || log_path[0] == '\0') return;
  saved_errno = errno; /* the caller tests errno after its own open; logging must not change it */
  for (index = 0; mode[index] != L'\0' && index < 7u; index += 1) mode8[index] = (char)mode[index];
  mode8[index] = '\0';
  need = WideCharToMultiByte(CP_UTF8, 0, path, -1, NULL, 0, NULL, NULL);
  utf8 = need > 0 ? (char *)malloc((size_t)need) : NULL;
  if (utf8 != NULL && WideCharToMultiByte(CP_UTF8, 0, path, -1, utf8, need, NULL, NULL) <= 0) {
    free(utf8);
    utf8 = NULL;
  }
  log = fopen(log_path, "ab");
  if (log != NULL) {
    if (utf8 != NULL) fprintf(log, "%s %s\n", mode8, utf8);
    else fprintf(log, "%s <unconvertible path of %u UTF-16 units>\n", mode8, (unsigned)wcslen(path));
    fclose(log);
  }
  free(utf8);
  errno = saved_errno;
}

/* ---- the open-time check (WG-6426) ----
 *
 * The request's path was checked lexically (parse_native and the granted roots) before this file is
 * called.  A lexical check cannot see a symbolic link, junction or reparse point on the way, so the
 * executor also checks what it actually opened: it opens the final path, asks the system for the
 * handle's final name (GetFinalPathNameByHandleW) and requires that name to lie under a granted root of
 * the request's kind, the root itself resolved the same way.  A file created for the check that turns
 * out to lie outside is deleted again before anything is written to it.  Move and remove check the
 * object they act on (a link is acted on, not followed); a path that does not exist yet is checked
 * through its parent directory.  What is not covered: the interval between the check and a move or a
 * remove (the system call names the path again), and the directories a `parents` write creates through
 * a link above the root (the file itself is then refused). */

/* errno of a Win32 error, as the C library maps the ones that matter here */
NX_EXEC static int nfx_errno_of(DWORD e) {
  switch (e) {
  case ERROR_FILE_NOT_FOUND: case ERROR_PATH_NOT_FOUND: case ERROR_INVALID_DRIVE: case ERROR_BAD_NETPATH:
  case ERROR_BAD_PATHNAME: case ERROR_INVALID_NAME: case ERROR_DIRECTORY: return ENOENT;
  case ERROR_ACCESS_DENIED: case ERROR_SHARING_VIOLATION: case ERROR_LOCK_VIOLATION:
  case ERROR_NETWORK_ACCESS_DENIED: return EACCES;
  case ERROR_TOO_MANY_OPEN_FILES: return EMFILE;
  case ERROR_FILE_EXISTS: case ERROR_ALREADY_EXISTS: return EEXIST;
  case ERROR_DIR_NOT_EMPTY: return ENOTEMPTY;
  case ERROR_NOT_ENOUGH_MEMORY: case ERROR_OUTOFMEMORY: return ENOMEM;
  case ERROR_DISK_FULL: case ERROR_HANDLE_DISK_FULL: return ENOSPC;
  default: return EINVAL;
  }
}

/* UTF-16 to UTF-8 in malloc storage (NULL on failure) */
NX_EXEC static char *nfx_narrow(const wchar_t *w, int units, int *outlen) {
  int need = WideCharToMultiByte(CP_UTF8, 0, w, units, NULL, 0, NULL, NULL);
  char *u;
  if (need <= 0) return NULL;
  u = (char *)malloc((size_t)need + 1);
  if (u == NULL) die("out of memory");
  if (WideCharToMultiByte(CP_UTF8, 0, w, units, u, need, NULL, NULL) <= 0) { free(u); return NULL; }
  u[need] = '\0';
  *outlen = need;
  return u;
}

/* The final name of a handle: the volume's serial number and the components of the name the file
 * system holds for the object, relative to the volume (`\dir\sub\f` is `dir`, `sub`, `f`).  The
 * handle is the object after every link, junction and reparse point has been followed, so this is where
 * the file really is, asked of the handle itself: there is no gap between the name checked and the file
 * used.  A path spelled with a short (8.3) name or another case than the granted root gives another
 * spelling and is refused (the check fails closed).  The DOS form of the name,
 * GetFinalPathNameByHandle, and the normalised name both need the mount-point manager, which a sandboxed
 * process cannot reach.  `*buf` and `*cs` are to be freed. */
NX_EXEC static int nfx_vol_comps(HANDLE h, DWORD *serial, uint8_t **buf, Str **cs, uint64_t *nc) {
  BY_HANDLE_FILE_INFORMATION bi;
  const DWORD cap = 65536;
  FILE_NAME_INFO *ni = (FILE_NAME_INFO *)malloc(cap);
  char *u;
  int ulen;
  uint64_t cap_c = 8, k = 0, start = 0, i;
  Str *out;
  if (ni == NULL) die("out of memory");
  if (!GetFileInformationByHandle(h, &bi) ||
      !GetFileInformationByHandleEx(h, FileNameInfo, ni, cap)) { free(ni); return 0; }
  u = nfx_narrow(ni->FileName, (int)(ni->FileNameLength / sizeof(wchar_t)), &ulen);
  free(ni);
  if (u == NULL) return 0;
  out = (Str *)malloc(cap_c * sizeof(Str));
  if (out == NULL) die("out of memory");
  /* the name starts with a backslash; split on backslashes, dropping empty components */
  for (i = 0; i <= (uint64_t)ulen; i++) {
    if (i == (uint64_t)ulen || u[i] == '\\') {
      if (i > start) {
        if (k == cap_c) { cap_c *= 2; out = (Str *)realloc(out, cap_c * sizeof(Str)); if (out == NULL) die("out of memory"); }
        out[k].p = (const uint8_t *)u + start;
        out[k].n = i - start;
        k++;
      }
      start = i + 1;
    }
  }
  *serial = bi.dwVolumeSerialNumber;
  *buf = (uint8_t *)u;
  *cs = out;
  *nc = k;
  return 1;
}

/* the root as a wide path: C:\a\b or \\server\share\a */
NX_EXEC static wchar_t *nfx_root_wide(const Cap *cap) {
  size_t total = 8;
  char *path;
  wchar_t *wide;
  for (uint64_t i = 0; i < cap->ncomp; i++) total += cap->comp[i].n + 1;
  path = (char *)malloc(total);
  if (path == NULL) die("out of memory");
  path[0] = '\0';
  if (cap->ncomp > 0 && cap->comp[0].n == 2 && cap->comp[0].p[0] == '/') strcat(path, "\\\\");
  else if (cap->ncomp > 0) { strncat(path, (const char *)cap->comp[0].p, cap->comp[0].n); strcat(path, "\\"); }
  for (uint64_t i = 1; i < cap->ncomp; i++) {
    strncat(path, (const char *)cap->comp[i].p, cap->comp[i].n);
    if (i + 1 < cap->ncomp) strcat(path, "\\");
  }
  wide = nfx_wide((const uint8_t *)path, strlen(path));
  free(path);
  return wide;
}

/* The object (volume serial, components) lies under a root granted for `kind`.  Each root is resolved
 * the same way, from its own handle; a root that cannot be opened admits nothing (nothing exists under
 * it). */
NX_EXEC static int nfx_comps_ok(int kind, DWORD serial, const Str *fc, uint64_t fn) {
  for (uint64_t c = 0; c < ncaps; c++) {
    Cap *cap = &caps[c];
    wchar_t *wide;
    HANDLE rh;
    int ok = 0;
    if (cap->kind != (uint64_t)kind) continue;
    if (cap->tag == 0) return 1;
    if (cap->tag != 2) continue;
    wide = nfx_root_wide(cap);
    if (wide == NULL) continue;
    rh = CreateFileW(wide, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                     OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    free(wide);
    if (rh == INVALID_HANDLE_VALUE) continue;
    {
      DWORD rserial = 0;
      uint8_t *rb = NULL;
      Str *rc = NULL;
      uint64_t rn = 0;
      if (nfx_vol_comps(rh, &rserial, &rb, &rc, &rn)) {
        ok = rserial == serial && rn > 0 && within(rc, rn, fc, fn);
        free(rc);
        free(rb);
      }
    }
    CloseHandle(rh);
    if (ok) return 1;
  }
  return 0;
}

/* The opened object's final name lies under a granted root of `kind`. */
NX_EXEC static int nfx_final_ok(int kind, HANDLE h) {
  DWORD serial = 0;
  uint8_t *fb = NULL;
  Str *fc = NULL;
  uint64_t fn = 0;
  int ok;
  if (!nfx_vol_comps(h, &serial, &fb, &fc, &fn)) return 0;
  ok = nfx_comps_ok(kind, serial, fc, fn);
  free(fc);
  free(fb);
  return ok;
}

/* The path as a lexical request: native, accepted, under a granted root of `kind`. */
NX_EXEC static int nfx_lexical_ok(int kind, const wchar_t *w) {
  int ulen;
  char *u = nfx_narrow(w, -1, &ulen);
  Str *cs = NULL;
  uint64_t nc = 0;
  Str bad;
  const char *err;
  int ok = 0;
  if (u == NULL) return 0;
  if (ulen > 0 && u[ulen - 1] == '\0') ulen -= 1;
  if (parse_native((const uint8_t *)u, (uint64_t)ulen, &cs, &nc, &bad, &err)) {
    for (uint64_t c = 0; c < ncaps && !ok; c++) {
      Cap *cap = &caps[c];
      if (cap->kind != (uint64_t)kind) continue;
      if (cap->tag == 0) ok = 1;
      else if (cap->tag == 2 && within(cap->comp, cap->ncomp, cs, nc)) ok = 1;
    }
    free(cs);
  }
  free(u);
  return ok;
}

/* Check the object a move or remove acts on, without following a link at its end.  1: it lies under a
 * granted root, or it does not exist (the system call will say so); 0: refused.  `may_be_new` checks a
 * path that does not exist yet through its parent directory. */
NX_EXEC static int nfx_path_ok(int kind, const wchar_t *w, int may_be_new) {
  HANDLE h = CreateFileW(w, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                         OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
  if (h != INVALID_HANDLE_VALUE) {
    int ok = nfx_final_ok(kind, h);
    CloseHandle(h);
    return ok;
  }
  if (!may_be_new) return 1;
  {
    size_t len = wcslen(w), at = len;
    wchar_t *parent;
    HANDLE ph;
    int ok = 1;
    while (at > 0 && w[at - 1] != L'\\' && w[at - 1] != L'/') at -= 1;
    if (at == 0) return 1;
    parent = (wchar_t *)malloc((at + 1) * sizeof(wchar_t));
    if (parent == NULL) die("out of memory");
    memcpy(parent, w, at * sizeof(wchar_t));
    parent[at - 1] = L'\0'; /* drop the separator */
    ph = CreateFileW(parent, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                     OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    free(parent);
    if (ph != INVALID_HANDLE_VALUE) {
      DWORD serial = 0;
      uint8_t *fb = NULL;
      Str *fc = NULL;
      uint64_t fn = 0;
      ok = 0;
      if (nfx_vol_comps(ph, &serial, &fb, &fc, &fn)) {
        int nl;
        char *name = nfx_narrow(w + at, -1, &nl);
        if (name != NULL) {
          Str *all = (Str *)malloc((fn + 1) * sizeof(Str));
          if (all == NULL) die("out of memory");
          memcpy(all, fc, fn * sizeof(Str));
          if (nl > 0 && name[nl - 1] == '\0') nl -= 1;
          all[fn].p = (const uint8_t *)name;
          all[fn].n = (uint64_t)nl;
          ok = nfx_comps_ok(kind, serial, all, fn + 1);
          free(all);
          free(name);
        }
        free(fc);
        free(fb);
      }
      CloseHandle(ph);
    }
    return ok;
  }
}

/* fopen, with the open-time check: `rb`, `wb`, `w+b` and `r+b` as the C library gives them.  A new
 * file is created for the check and deleted again if it lies outside every granted root. */
NX_EXEC static FILE *nfx_fopen(int kind, const wchar_t *path, const wchar_t *mode) {
  const DWORD share = FILE_SHARE_READ | FILE_SHARE_WRITE;
  DWORD access;
  int create = 0, trunc = 0, oflag, created = 0, fd;
  HANDLE h;
  FILE *f;
  nfx_open_log(path, mode);
  if (wcscmp(mode, L"rb") == 0) { access = GENERIC_READ; oflag = _O_RDONLY | _O_BINARY; }
  else if (wcscmp(mode, L"wb") == 0) { access = GENERIC_WRITE; create = 1; trunc = 1; oflag = _O_WRONLY | _O_BINARY; }
  else if (wcscmp(mode, L"w+b") == 0) { access = GENERIC_READ | GENERIC_WRITE; create = 1; trunc = 1; oflag = _O_RDWR | _O_BINARY; }
  else if (wcscmp(mode, L"r+b") == 0) { access = GENERIC_READ | GENERIC_WRITE; oflag = _O_RDWR | _O_BINARY; }
  else { errno = EINVAL; return NULL; }
  h = CreateFileW(path, access, share, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE && create && GetLastError() == ERROR_FILE_NOT_FOUND) {
    h = CreateFileW(path, access | DELETE, share, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    created = 1;
  }
  if (h == INVALID_HANDLE_VALUE) { errno = nfx_errno_of(GetLastError()); return NULL; }
  if (!nfx_final_ok(kind, h)) {
    if (created) {
      FILE_DISPOSITION_INFO di;
      di.DeleteFile = TRUE;
      (void)SetFileInformationByHandle(h, FileDispositionInfo, &di, (DWORD)sizeof di);
    }
    CloseHandle(h);
    errno = EACCES;
    return NULL;
  }
  if (trunc && !created) {
    LARGE_INTEGER zero;
    zero.QuadPart = 0;
    if (!SetFilePointerEx(h, zero, NULL, FILE_BEGIN) || !SetEndOfFile(h)) {
      errno = nfx_errno_of(GetLastError());
      CloseHandle(h);
      return NULL;
    }
  }
  fd = _open_osfhandle((intptr_t)h, oflag);
  if (fd < 0) { CloseHandle(h); errno = EMFILE; return NULL; }
  f = _wfdopen(fd, mode);
  if (f == NULL) { int saved = errno; _close(fd); errno = saved; return NULL; }
  return f;
}

/* ---- outcomes ---- */

enum { NFX_OK = 0, NFX_ERRNO = 1, NFX_SYSTEM = 2, NFX_TOO_LARGE = 6, NFX_OUT_OF_RANGE = 7 };

typedef struct { int status; uint32_t os; } nfx_result;

static nfx_result nfx_res(int status, uint32_t os) { nfx_result r; r.status = status; r.os = os; return r; }
static nfx_result nfx_err(void) { return nfx_res(NFX_ERRNO, (uint32_t)errno); }

NX_EXEC static V nfx_out(int status, uint32_t os, uint8_t *data, uint64_t n) {
  V f[3];
  f[0] = nrt_mk_int(status);
  f[1] = nrt_mk_int((int64_t)os);
  f[2] = nrt_mk_bytes(data != NULL ? data : (uint8_t *)gc_alloc(1), n);
  return nrt_con(0, (const uint8_t *)"host.FileOut", 3, f);
}

static V nfx_out_res(nfx_result r) { return nfx_out(r.status, r.os, NULL, 0); }

/* ---- reading ---- */

/* the whole file: the size is asked first (a file of more than `limit` bytes is not read) */
NX_EXEC static nfx_result nfx_read_whole(int kind, const wchar_t *path, uint64_t limit, uint8_t **data, uint64_t *count) {
  FILE *stream;
  int64_t size;
  uint8_t *block;
  size_t got;
  *data = NULL;
  *count = 0;
  errno = 0;
  stream = nfx_fopen(kind, path, L"rb");
  if (stream == NULL) return nfx_err();
  if (_fseeki64(stream, 0, SEEK_END) != 0 || (size = _ftelli64(stream)) < 0 || _fseeki64(stream, 0, SEEK_SET) != 0) {
    nfx_result r = nfx_err();
    fclose(stream);
    return r;
  }
  if ((uint64_t)size > limit) {
    fclose(stream);
    return nfx_res(NFX_TOO_LARGE, 0);
  }
  block = (uint8_t *)gc_alloc((size_t)size + 1);
  got = fread(block, 1, (size_t)size, stream);
  if (got != (size_t)size) {
    nfx_result r = nfx_err();
    fclose(stream);
    return r;
  }
  fclose(stream);
  *data = block;
  *count = (uint64_t)size;
  return nfx_res(NFX_OK, 0);
}

/* one pass of at most `limit` bytes, the size never asked */
NX_EXEC static nfx_result nfx_read_stream(int kind, const wchar_t *path, uint64_t limit, uint8_t **data, uint64_t *count) {
  FILE *stream;
  uint8_t *block;
  size_t got;
  *data = NULL;
  *count = 0;
  errno = 0;
  stream = nfx_fopen(kind, path, L"rb");
  if (stream == NULL) return nfx_err();
  block = (uint8_t *)gc_alloc((size_t)limit + 2);
  errno = 0;
  got = fread(block, 1, (size_t)limit + 1u, stream);
  if (ferror(stream)) {
    nfx_result r = nfx_err();
    fclose(stream);
    return r;
  }
  fclose(stream);
  if (got > (size_t)limit) return nfx_res(NFX_TOO_LARGE, 0);
  *data = block;
  *count = (uint64_t)got;
  return nfx_res(NFX_OK, 0);
}

/* `length` bytes at `offset`, into `into` (NULL: allocated in the collected heap) */
static nfx_result nfx_read_range_into(int kind, FILE **held, const wchar_t *path, uint64_t offset, uint64_t length,
                                      uint64_t limit, uint8_t *into, uint8_t **data) {
  FILE *stream = NULL;
  int64_t size;
  uint8_t *block;
  size_t got;
  *data = NULL;
  if (length > limit) return nfx_res(NFX_TOO_LARGE, 0);
  if (held != NULL) {
    stream = *held;
  } else {
    errno = 0;
    stream = nfx_fopen(kind, path, L"rb");
    if (stream == NULL) return nfx_err();
  }
  /* the size is asked for every read, so a file rewritten under a run is noticed */
  if (_fseeki64(stream, 0, SEEK_END) != 0 || (size = _ftelli64(stream)) < 0) {
    nfx_result r = nfx_err();
    if (held == NULL) fclose(stream);
    return r;
  }
  if (offset > (uint64_t)size || length > (uint64_t)size - offset) {
    if (held == NULL) fclose(stream);
    return nfx_res(NFX_OUT_OF_RANGE, 0);
  }
  if (_fseeki64(stream, (int64_t)offset, SEEK_SET) != 0) {
    nfx_result r = nfx_err();
    if (held == NULL) fclose(stream);
    return r;
  }
  block = into != NULL ? into : (uint8_t *)gc_alloc((size_t)length + 1);
  errno = 0;
  got = length > 0 ? fread(block, 1, (size_t)length, stream) : 0;
  if (got != (size_t)length) {
    nfx_result r = nfx_err();
    if (held == NULL) fclose(stream);
    return r;
  }
  if (held == NULL) fclose(stream);
  *data = block;
  return nfx_res(NFX_OK, 0);
}

static void *(*nfx_block_alloc_hook)(size_t);

/* ---- mapped world files (WG-6448) ----
 *
 * A file a ranged read (`ranged` 3) names is opened once, with share-read only, checked once as nfx_fopen
 * checks it (the final name under a granted root of the kind), and mapped read-only; every later read of it
 * is a bounds-checked copy from the view: no open, no authority walk, no system call.  Share-read only is
 * the guard against a changing file: while it is mapped, no process can open it for writing, rename it or
 * delete it, so the bytes of the view are the bytes of the file (a writer that holds the file open when the
 * first read comes makes the open fail, and the read takes the open-per-read path).  The program's own write
 * to such a file is refused for the same reason: only files of at least NFX_MAP_MIN (1 MiB) bytes are mapped, the
 * world's data files, which a program reads and does not write.  The first mapped file brings the files of
 * its directory that are as large with it (the world is one directory), in directory order, and a prefetch
 * thread touches their pages in that order, never the calling thread, so the pages become resident without
 * delaying the run; a read of pages not yet touched faults them in; under memory pressure the system drops
 * the clean pages and reads them again.  An I/O failure of the disk while a page is read in is not an error
 * the read can report.  NOEMA_FX_MAP=0 turns mapping off, NOEMA_FX_PREFETCH=0 the prefetch thread.  The
 * counters in nfx_map_stat (files, bytes, hits, fallbacks, first map ms, prefetch finished ms, the
 * prefetch's bytes touched) are read by the host's log. */
#define NFX_MAP_MIN ((uint64_t)1 << 20)
#define NFX_MAP_MAX 128
typedef struct { wchar_t *key; const uint8_t *view; uint64_t size; } nfx_map;
static nfx_map nfx_maps[NFX_MAP_MAX];
static int nfx_nmaps;
static wchar_t *nfx_nomap[256]; /* paths that were looked at and are not mapped (small, unreadable, refused) */
static int nfx_nnomap;
static int nfx_map_mode = -1, nfx_prefetch_mode = -1;
uint64_t nfx_map_stat[8];
static uint64_t nfx_map_t0;

NX_EXEC static uint64_t nfx_now_ms(void) {
  struct timespec ts;
  timespec_get(&ts, TIME_UTC);
  return (uint64_t)ts.tv_sec * 1000u + (uint64_t)ts.tv_nsec / 1000000u;
}

typedef struct { int from, to; } nfx_prefetch_job;
NX_EXEC static DWORD WINAPI nfx_prefetch_main(LPVOID arg) {
  nfx_prefetch_job *job = (nfx_prefetch_job *)arg;
  volatile uint8_t sink = 0;
  int i;
  for (i = job->from; i < job->to; i++) {
    uint64_t at;
    for (at = 0; at < nfx_maps[i].size; at += 4096) { sink ^= nfx_maps[i].view[at]; nfx_map_stat[6] += 4096; }
  }
  nfx_map_stat[5] = nfx_now_ms() - nfx_map_t0;
  free(job);
  (void)sink;
  return 0;
}

/* opens, checks and maps one file; 1 when it joined nfx_maps */
NX_EXEC static int nfx_map_one(int kind, const wchar_t *path) {
  HANDLE h, m;
  LARGE_INTEGER size;
  const uint8_t *view;
  wchar_t *key;
  if (nfx_nmaps >= NFX_MAP_MAX) return 0;
  h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE) return 0;
  if (!nfx_final_ok(kind, h) || !GetFileSizeEx(h, &size) || (uint64_t)size.QuadPart < NFX_MAP_MIN) { CloseHandle(h); return 0; }
  m = CreateFileMappingW(h, NULL, PAGE_READONLY, 0, 0, NULL);
  if (m == NULL) { CloseHandle(h); return 0; }
  view = (const uint8_t *)MapViewOfFile(m, FILE_MAP_READ, 0, 0, 0);
  CloseHandle(m); /* the view keeps the section; the file handle stays open for the process's life: it holds the share mode */
  if (view == NULL) { CloseHandle(h); return 0; }
  key = _wcsdup(path);
  if (key == NULL) die("out of memory");
  nfx_maps[nfx_nmaps].key = key;
  nfx_maps[nfx_nmaps].view = view;
  nfx_maps[nfx_nmaps].size = (uint64_t)size.QuadPart;
  nfx_nmaps++;
  nfx_map_stat[0]++;
  nfx_map_stat[1] += (uint64_t)size.QuadPart;
  return 1;
}

/* the files of `path`'s directory that are large enough, spelled as the request spells its directory */
NX_EXEC static void nfx_map_siblings(int kind, const wchar_t *path) {
  size_t at = wcslen(path), k;
  wchar_t *dir;
  char pattern[1100];
  struct __finddata64_t fd;
  intptr_t find;
  while (at > 0 && path[at - 1] != L'\\' && path[at - 1] != L'/') at--;
  if (at == 0 || at > 1000) return;
  for (k = 0; k < at; k++) if (path[k] > 126) return; /* a directory that is not plain ASCII is not listed */
  dir = (wchar_t *)malloc((at + 1) * sizeof(wchar_t));
  if (dir == NULL) die("out of memory");
  memcpy(dir, path, at * sizeof(wchar_t));
  dir[at] = 0;
  for (k = 0; k < at; k++) pattern[k] = (char)dir[k];
  pattern[at] = '*';
  pattern[at + 1] = 0;
  find = _findfirst64(pattern, &fd);
  if (find != -1) {
    do {
      size_t n = strlen(fd.name);
      wchar_t *full;
      if ((fd.attrib & _A_SUBDIR) != 0 || fd.size < (__int64)NFX_MAP_MIN) continue;
      full = (wchar_t *)malloc((at + n + 1) * sizeof(wchar_t));
      if (full == NULL) die("out of memory");
      memcpy(full, dir, at * sizeof(wchar_t));
      for (k = 0; k < n; k++) full[at + k] = (wchar_t)(unsigned char)fd.name[k];
      full[at + n] = 0;
      if (wcscmp(full, path) != 0) (void)nfx_map_one(kind, full);
      free(full);
    } while (_findnext64(find, &fd) == 0);
    _findclose(find);
  }
  free(dir);
}

NX_EXEC static nfx_map *nfx_map_lookup(int kind, const wchar_t *path) {
  int i, before;
  if (nfx_map_mode < 0) {
    const char *e = getenv("NOEMA_FX_MAP");
    const char *p = getenv("NOEMA_FX_PREFETCH");
    nfx_map_mode = !(e != NULL && e[0] == '0');
    nfx_prefetch_mode = !(p != NULL && p[0] == '0');
  }
  if (!nfx_map_mode) return NULL;
  for (i = 0; i < nfx_nmaps; i++) if (wcscmp(nfx_maps[i].key, path) == 0) return &nfx_maps[i];
  for (i = 0; i < nfx_nnomap; i++) if (wcscmp(nfx_nomap[i], path) == 0) return NULL;
  before = nfx_nmaps;
  NTEL_BEGIN(NT_FILEMAP);
  if (nfx_map_one(kind, path)) {
    if (nfx_map_t0 == 0) nfx_map_t0 = nfx_now_ms();
    nfx_map_stat[4] = nfx_now_ms() - nfx_map_t0;
    nfx_map_siblings(kind, path);
    if (nfx_prefetch_mode) {
      nfx_prefetch_job *job = (nfx_prefetch_job *)malloc(sizeof *job);
      if (job != NULL) {
        HANDLE t;
        job->from = before;
        job->to = nfx_nmaps;
        t = CreateThread(NULL, 0, nfx_prefetch_main, job, 0, NULL);
        if (t != NULL) CloseHandle(t); else free(job);
      }
    }
    NTEL_END_ARG(NT_FILEMAP, (uint32_t)(nfx_map_stat[1] >> 20));
    NTEL_COUNT(NT_C_MAPKIB, nfx_map_stat[1] / 1024);
    return &nfx_maps[before];
  }
  NTEL_END_ARG(NT_FILEMAP, 0);
  if (nfx_nnomap < 256) { nfx_nomap[nfx_nnomap] = _wcsdup(path); if (nfx_nomap[nfx_nnomap] != NULL) nfx_nnomap++; }
  return NULL;
}

/* `length` bytes at `offset` straight into a block from the block allocator; the checks, statuses and order
 * of nfx_read_range_into, over a handle opened and checked as nfx_fopen does and read without the C stream. */
NX_EXEC static nfx_result nfx_read_range_block(int kind, const wchar_t *path, uint64_t offset, uint64_t length,
                                       uint64_t limit, uint64_t *address) {
  HANDLE h;
  LARGE_INTEGER size, at;
  uint8_t *block;
  uint64_t done = 0;
  *address = 0;
  if (length > limit) return nfx_res(NFX_TOO_LARGE, 0);
  {
    nfx_map *mp = nfx_map_lookup(kind, path);
    if (mp != NULL) {
      uint8_t *out;
      if (offset > mp->size || length > mp->size - offset) return nfx_res(NFX_OUT_OF_RANGE, 0);
      out = (uint8_t *)(nfx_block_alloc_hook != NULL ? nfx_block_alloc_hook((size_t)length) : malloc(length > 0 ? (size_t)length : 1u));
      if (out == NULL) die("out of memory");
      NTEL_BEGIN(NT_FILEMREAD);
      if (length > 0) memcpy(out, mp->view + offset, (size_t)length);
      NTEL_END_ARG(NT_FILEMREAD, (uint32_t)length);
      if ((nfx_map_stat[2] & 255u) == 0) NTEL_COUNT(NT_C_PFKIB, nfx_map_stat[6] / 1024);
      nfx_map_stat[2]++;
      *address = (uint64_t)(uintptr_t)out;
      return nfx_res(NFX_OK, 0);
    }
    nfx_map_stat[3]++;
  }
  errno = 0;
  nfx_open_log(path, L"rb");
  h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE) { errno = nfx_errno_of(GetLastError()); return nfx_err(); }
  if (!nfx_final_ok(kind, h)) { CloseHandle(h); errno = EACCES; return nfx_err(); }
  if (!GetFileSizeEx(h, &size)) { errno = nfx_errno_of(GetLastError()); CloseHandle(h); return nfx_err(); }
  if (offset > (uint64_t)size.QuadPart || length > (uint64_t)size.QuadPart - offset) {
    CloseHandle(h);
    return nfx_res(NFX_OUT_OF_RANGE, 0);
  }
  at.QuadPart = (LONGLONG)offset;
  if (!SetFilePointerEx(h, at, NULL, FILE_BEGIN)) { errno = nfx_errno_of(GetLastError()); CloseHandle(h); return nfx_err(); }
  block = (uint8_t *)(nfx_block_alloc_hook != NULL ? nfx_block_alloc_hook((size_t)length) : malloc(length > 0 ? (size_t)length : 1u));
  if (block == NULL) die("out of memory");
  errno = 0;
  while (done < length) {
    DWORD want = (DWORD)(length - done > 0x40000000u ? 0x40000000u : length - done), got = 0;
    if (!ReadFile(h, block + done, want, &got, NULL)) { errno = nfx_errno_of(GetLastError()); break; }
    if (got == 0) break;
    done += got;
  }
  CloseHandle(h);
  if (done != length) return nfx_err();
  *address = (uint64_t)(uintptr_t)block;
  return nfx_res(NFX_OK, 0);
}

NX_EXEC static V nfx_file_read(V arg) {
  wchar_t *wide = nfx_wide(O(nfx_field(arg, 0))->p, O(nfx_field(arg, 0))->n1);
  int64_t ranged = nfx_int(nfx_field(arg, 1));
  uint64_t offset = nfx_bits(nfx_field(arg, 2)), length = nfx_bits(nfx_field(arg, 3)), limit = nfx_bits(nfx_field(arg, 4));
  uint8_t *data = NULL;
  uint64_t count = 0;
  nfx_result r;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  if (ranged == 1 || ranged == 3) NTEL_READ_W(wide, offset, length);
  if (ranged == 0) r = nfx_read_whole(24, wide, limit, &data, &count);
  else if (ranged == 1) { r = nfx_read_range_into(24, NULL, wide, offset, length, limit, NULL, &data); count = length; }
  else if (ranged == 3) {
    uint64_t address = 0;
    r = nfx_read_range_block(24, wide, offset, length, limit, &address);
    if (r.status == NFX_OK) {
      data = (uint8_t *)gc_alloc(8);
      memcpy(data, &address, 8);
      count = 8;
    }
  }
  else r = nfx_read_stream(24, wide, limit, &data, &count);
  free(wide);
  if (r.status != NFX_OK) return nfx_out_res(r);
  return nfx_out(NFX_OK, 0, data, count);
}

/* ---- writing ---- */

/* every missing directory above `path`, shortest first; a prefix that exists or is refused is left alone */
NX_EXEC static void nfx_make_parents(wchar_t *path) {
  size_t length = wcslen(path), at;
  wchar_t kept;
  for (at = 1; at < length; at += 1) {
    if (path[at] == L'\\' || path[at] == L'/') {
      kept = path[at];
      path[at] = L'\0';
      if (nfx_lexical_ok(25, path)) (void)_wmkdir(path);
      path[at] = kept;
    }
  }
}

NX_EXEC static nfx_result nfx_write_file(wchar_t *path, int mode, uint64_t offset, const uint8_t *data, uint64_t length) {
  FILE *stream;
  size_t written;
  errno = 0;
  stream = nfx_fopen(25, path, mode == 0 ? L"wb" : mode == 2 ? L"w+b" : L"r+b");
  if (stream == NULL && mode == 3 && errno == ENOENT) {
    /* update in place; a file that is not there is created empty under its parents */
    nfx_make_parents(path);
    errno = 0;
    stream = nfx_fopen(25, path, L"w+b");
  }
  if (stream == NULL) return nfx_err();
  if (mode != 0) {
    errno = 0;
    if (_fseeki64(stream, (int64_t)offset, SEEK_SET) != 0) {
      nfx_result r = nfx_err();
      fclose(stream);
      return r;
    }
  }
  if (length > 0) {
    written = fwrite(data, 1, (size_t)length, stream);
    if (written != (size_t)length) {
      nfx_result r = nfx_err();
      fclose(stream);
      return r;
    }
  }
  errno = 0;
  if (mode == 0) {
    int flushed = fflush(stream);
    int committed = _commit(_fileno(stream));
    if (flushed != 0 || committed != 0) {
      nfx_result r = nfx_err();
      fclose(stream);
      return r;
    }
  } else if (fflush(stream) != 0) {
    nfx_result r = nfx_err();
    fclose(stream);
    return r;
  }
  errno = 0;
  if (fclose(stream) != 0) return nfx_err();
  return nfx_res(NFX_OK, 0);
}

NX_EXEC static V nfx_file_write(V arg) {
  wchar_t *wide = nfx_wide(O(nfx_field(arg, 0))->p, O(nfx_field(arg, 0))->n1);
  V dv = nfx_field(arg, 1);
  int64_t from = nfx_int(nfx_field(arg, 2)), len = nfx_int(nfx_field(arg, 3));
  int mode = (int)nfx_int(nfx_field(arg, 4));
  uint64_t offset = nfx_bits(nfx_field(arg, 5));
  int parents = nfx_int(nfx_field(arg, 6)) != 0;
  uint64_t dn;
  const uint8_t *dp = bytesof(dv, &dn);
  nfx_result r;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  if (from < 0 || len < 0 || (uint64_t)from + (uint64_t)len > dn || mode < 0 || mode > 3) {
    free(wide);
    return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  }
  if (parents) nfx_make_parents(wide);
  r = nfx_write_file(wide, mode, offset, dp + from, (uint64_t)len);
  free(wide);
  return nfx_out_res(r);
}

NX_EXEC static V nfx_file_move(V arg) {
  wchar_t *from = nfx_wide(O(nfx_field(arg, 0))->p, O(nfx_field(arg, 0))->n1);
  wchar_t *to = nfx_wide(O(nfx_field(arg, 1))->p, O(nfx_field(arg, 1))->n1);
  V out;
  if (from == NULL || to == NULL) {
    free(from);
    free(to);
    return nfx_out(NFX_SYSTEM, 123u, NULL, 0); /* ERROR_INVALID_NAME */
  }
  if (!nfx_path_ok(26, from, 0) || !nfx_path_ok(26, to, 1))
    out = nfx_out(NFX_SYSTEM, (uint32_t)ERROR_ACCESS_DENIED, NULL, 0);
  else if (MoveFileExW(from, to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) == 0)
    out = nfx_out(NFX_SYSTEM, (uint32_t)GetLastError(), NULL, 0);
  else
    out = nfx_out(NFX_OK, 0, NULL, 0);
  free(from);
  free(to);
  return out;
}

NX_EXEC static V nfx_file_remove(V arg) {
  wchar_t *wide = nfx_wide(O(arg)->p, O(arg)->n1);
  V out;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  errno = 0;
  if (!nfx_path_ok(27, wide, 0)) out = nfx_out(NFX_ERRNO, (uint32_t)EACCES, NULL, 0);
  else if (_wremove(wide) != 0) out = nfx_out(NFX_ERRNO, (uint32_t)errno, NULL, 0);
  else out = nfx_out(NFX_OK, 0, NULL, 0);
  free(wide);
  return out;
}

/* ---- metadata and listing (WG-6519, owner decision 2026-12-07) ----
 *
 * Both open the object the path names (meta with `follow` 0 opens a link at the end of the path itself, not
 * what it leads to), check the opened object with the open-time check (its final name under a granted root of
 * the kind), and then ask the handle, never the path again: there is no gap between the object checked and the
 * object described or listed.  A link followed out of every root is refused (EACCES), as a read is.  A failure
 * of the system is status 2 with its last-error code, so a program sees the error the system gave (a missing
 * file, a directory listed that is not one: ERROR_DIRECTORY). */

/* meta's answer: the kind (0 file, 1 directory, 2 link) and the length, as 9 bytes */
NX_EXEC static V nfx_meta_out(int kind, uint64_t length) {
  uint8_t *d = (uint8_t *)gc_alloc(9);
  d[0] = (uint8_t)kind;
  for (int i = 0; i < 8; i++) d[1 + i] = (uint8_t)(length >> (8 * i));
  return nfx_out(NFX_OK, 0, d, 9);
}

NX_EXEC static V nfx_file_meta(V arg) {
  V pv = nfx_field(arg, 0);
  int follow = nfx_int(nfx_field(arg, 1)) != 0;
  wchar_t *wide = nfx_wide(O(pv)->p, O(pv)->n1);
  HANDLE h;
  BY_HANDLE_FILE_INFORMATION bi;
  int kind;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  h = CreateFileW(wide, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                  OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | (follow ? 0 : FILE_FLAG_OPEN_REPARSE_POINT), NULL);
  free(wide);
  if (h == INVALID_HANDLE_VALUE) return nfx_out(NFX_SYSTEM, (uint32_t)GetLastError(), NULL, 0);
  if (!nfx_final_ok(33, h)) { CloseHandle(h); return nfx_out(NFX_ERRNO, (uint32_t)EACCES, NULL, 0); }
  if (!GetFileInformationByHandle(h, &bi)) {
    DWORD e = GetLastError();
    CloseHandle(h);
    return nfx_out(NFX_SYSTEM, (uint32_t)e, NULL, 0);
  }
  kind = (bi.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? 1 : 0;
  if (!follow && (bi.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
    FILE_ATTRIBUTE_TAG_INFO ti;
    /* a link is a reparse point whose tag is a name surrogate (a symbolic link, a junction), as Rust says */
    if (GetFileInformationByHandleEx(h, FileAttributeTagInfo, &ti, (DWORD)sizeof ti) && (ti.ReparseTag & 0x20000000u))
      kind = 2;
  }
  CloseHandle(h);
  return nfx_meta_out(kind, ((uint64_t)bi.nFileSizeHigh << 32) | bi.nFileSizeLow);
}

static int nfx_cmp_bytes(const void *a, const void *b) {
  const Str *x = (const Str *)a, *y = (const Str *)b;
  uint64_t n = x->n < y->n ? x->n : y->n;
  int c = n ? memcmp(x->p, y->p, (size_t)n) : 0;
  return c != 0 ? c : (x->n < y->n ? -1 : x->n > y->n ? 1 : 0);
}

NX_EXEC static V nfx_file_list(V arg) {
  wchar_t *wide = nfx_wide(O(arg)->p, O(arg)->n1);
  HANDLE h;
  BY_HANDLE_FILE_INFORMATION bi;
  const DWORD cap = 65536;
  uint8_t *buf;
  Str *names = NULL;
  uint64_t nn = 0, ncap = 0, total = 0, at = 0;
  int first = 1;
  uint8_t *data;
  V out;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  h = CreateFileW(wide, FILE_LIST_DIRECTORY | FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                  NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
  free(wide);
  if (h == INVALID_HANDLE_VALUE) return nfx_out(NFX_SYSTEM, (uint32_t)GetLastError(), NULL, 0);
  if (!nfx_final_ok(34, h)) { CloseHandle(h); return nfx_out(NFX_ERRNO, (uint32_t)EACCES, NULL, 0); }
  if (!GetFileInformationByHandle(h, &bi)) {
    DWORD e = GetLastError();
    CloseHandle(h);
    return nfx_out(NFX_SYSTEM, (uint32_t)e, NULL, 0);
  }
  if (!(bi.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) { CloseHandle(h); return nfx_out(NFX_SYSTEM, ERROR_DIRECTORY, NULL, 0); }
  buf = (uint8_t *)malloc(cap);
  if (buf == NULL) die("out of memory");
  for (;;) {
    FILE_FULL_DIR_INFO *e;
    if (!GetFileInformationByHandleEx(h, first ? FileFullDirectoryRestartInfo : FileFullDirectoryInfo, buf, cap)) {
      DWORD le = GetLastError();
      if (le == ERROR_NO_MORE_FILES) break;
      for (uint64_t i = 0; i < nn; i++) free((void *)names[i].p);
      free(names);
      free(buf);
      CloseHandle(h);
      return nfx_out(NFX_SYSTEM, (uint32_t)le, NULL, 0);
    }
    first = 0;
    e = (FILE_FULL_DIR_INFO *)buf;
    for (;;) {
      int units = (int)(e->FileNameLength / sizeof(wchar_t)), ulen = 0;
      int dot = (units == 1 && e->FileName[0] == L'.') || (units == 2 && e->FileName[0] == L'.' && e->FileName[1] == L'.');
      if (!dot && units > 0) {
        char *u = nfx_narrow(e->FileName, units, &ulen);
        if (u == NULL) {
          /* a name that is not valid UTF-16 (an unpaired surrogate) has no UTF-8 spelling: the listing fails */
          for (uint64_t i = 0; i < nn; i++) free((void *)names[i].p);
          free(names);
          free(buf);
          CloseHandle(h);
          return nfx_out(NFX_SYSTEM, ERROR_NO_UNICODE_TRANSLATION, NULL, 0);
        }
        if (nn == ncap) {
          ncap = ncap ? 2 * ncap : 64;
          names = (Str *)realloc(names, ncap * sizeof(Str));
          if (names == NULL) die("out of memory");
        }
        names[nn].p = (const uint8_t *)u;
        names[nn].n = (uint64_t)ulen;
        nn++;
        total += (uint64_t)ulen + 1;
      }
      if (e->NextEntryOffset == 0) break;
      e = (FILE_FULL_DIR_INFO *)((uint8_t *)e + e->NextEntryOffset);
    }
  }
  free(buf);
  CloseHandle(h);
  if (nn > 1) qsort(names, (size_t)nn, sizeof(Str), nfx_cmp_bytes);
  data = (uint8_t *)gc_alloc(total > 0 ? total : 1);
  for (uint64_t i = 0; i < nn; i++) {
    memcpy(data + at, names[i].p, (size_t)names[i].n);
    at += names[i].n;
    data[at++] = '\n';
    free((void *)names[i].p);
  }
  free(names);
  out = nfx_out(NFX_OK, 0, data, total);
  return out;
}

/* ---- the reader pool ---- */

typedef struct { void *word; } nfx_srw;
typedef struct { void *word; } nfx_cv;

typedef struct nfx_job {
  struct nfx_job *next;
  uint64_t id, offset, length, limit;
  int status;
  uint32_t os;
  uint8_t *data;   /* malloc storage of `length` bytes once read */
  wchar_t *path;
} nfx_job;

static SRWLOCK nfx_lock = SRWLOCK_INIT;
static CONDITION_VARIABLE nfx_wake = CONDITION_VARIABLE_INIT;
static nfx_job *nfx_todo_head, *nfx_todo_tail, *nfx_done_head, *nfx_done_tail;
static uint32_t nfx_started;

NX_EXEC static void nfx_perform(nfx_job *job, FILE **held, wchar_t **held_path) {
  nfx_result r;
  job->status = NFX_OK;
  job->os = 0;
  job->data = NULL;
  if (job->length > job->limit) { job->status = NFX_TOO_LARGE; return; }
  if (*held == NULL || wcscmp(*held_path, job->path) != 0) {
    if (*held != NULL) { fclose(*held); *held = NULL; }
    free(*held_path);
    *held_path = NULL;
    errno = 0;
    *held = nfx_fopen(28, job->path, L"rb");
    if (*held == NULL) { r = nfx_err(); job->status = r.status; job->os = r.os; return; }
    *held_path = _wcsdup(job->path);
  }
  job->data = (uint8_t *)malloc(job->length > 0 ? (size_t)job->length : 1u);
  if (job->data == NULL) { job->status = NFX_TOO_LARGE; return; }
  {
    uint8_t *got = NULL;
    r = nfx_read_range_into(28, held, job->path, job->offset, job->length, job->limit, job->data, &got);
    job->status = r.status;
    job->os = r.os;
    if (r.status != NFX_OK) { free(job->data); job->data = NULL; }
  }
}

NX_EXEC static DWORD WINAPI nfx_reader_main(LPVOID argument) {
  FILE *held = NULL;
  wchar_t *held_path = NULL;
  (void)argument;
  for (;;) {
    nfx_job *job;
    AcquireSRWLockExclusive(&nfx_lock);
    while (nfx_todo_head == NULL) (void)SleepConditionVariableSRW(&nfx_wake, &nfx_lock, INFINITE, 0);
    job = nfx_todo_head;
    nfx_todo_head = job->next;
    if (nfx_todo_head == NULL) nfx_todo_tail = NULL;
    ReleaseSRWLockExclusive(&nfx_lock);
    nfx_perform(job, &held, &held_path);
    job->next = NULL;
    AcquireSRWLockExclusive(&nfx_lock);
    if (nfx_done_tail == NULL) nfx_done_head = job; else nfx_done_tail->next = job;
    nfx_done_tail = job;
    ReleaseSRWLockExclusive(&nfx_lock);
  }
  return 0;
}

NX_EXEC static int nfx_start_readers(void) {
  uint32_t k;
  if (nfx_started != 0) return 1;
  for (k = 0; k < NFX_READERS; k += 1) {
    if (CreateThread(NULL, 0, nfx_reader_main, NULL, 0, NULL) == NULL) break;
    nfx_started += 1;
  }
  return nfx_started != 0;
}

NX_EXEC static V nfx_read_begin(V arg) {
  nfx_job *job;
  V p = nfx_field(arg, 1);
  job = (nfx_job *)calloc(1, sizeof *job);
  if (job == NULL) return nrt_mk_int(0);
  job->id = nfx_bits(nfx_field(arg, 0));
  job->path = nfx_wide(O(p)->p, O(p)->n1);
  job->offset = nfx_bits(nfx_field(arg, 2));
  job->length = nfx_bits(nfx_field(arg, 3));
  job->limit = nfx_bits(nfx_field(arg, 4));
  if (job->path == NULL) { free(job); return nrt_mk_int(0); }
  NTEL_READ_W(job->path, job->offset, job->length);
  nfx_open_log(job->path, L"rb");
  if (nfx_start_readers() == 0) {
    /* no reader thread: read here, answered by the next poll all the same */
    FILE *held = NULL;
    wchar_t *held_path = NULL;
    nfx_perform(job, &held, &held_path);
    if (held != NULL) fclose(held);
    free(held_path);
    AcquireSRWLockExclusive(&nfx_lock);
    if (nfx_done_tail == NULL) nfx_done_head = job; else nfx_done_tail->next = job;
    nfx_done_tail = job;
    ReleaseSRWLockExclusive(&nfx_lock);
    return nrt_mk_int(1);
  }
  AcquireSRWLockExclusive(&nfx_lock);
  if (nfx_todo_tail == NULL) nfx_todo_head = job; else nfx_todo_tail->next = job;
  nfx_todo_tail = job;
  ReleaseSRWLockExclusive(&nfx_lock);
  WakeConditionVariable(&nfx_wake);
  return nrt_mk_int(1);
}

NX_EXEC static V nfx_read_poll(void) {
  nfx_job *job = NULL;
  V f[4];
  if (nfx_done_head != NULL) { /* a racy peek: a read finishing now is taken by the next poll */
    AcquireSRWLockExclusive(&nfx_lock);
    job = nfx_done_head;
    if (job != NULL) {
      nfx_done_head = job->next;
      if (nfx_done_head == NULL) nfx_done_tail = NULL;
    }
    ReleaseSRWLockExclusive(&nfx_lock);
  }
  if (job == NULL) {
    f[0] = nrt_mk_bits(LK_U64, 0);
    f[1] = nrt_mk_int(-1);
    f[2] = nrt_mk_int(0);
    f[3] = nrt_mk_bytes((uint8_t *)gc_alloc(1), 0);
    return nrt_con(0, (const uint8_t *)"host.FileDone", 4, f);
  }
  f[0] = nrt_mk_bits(LK_U64, job->id);
  f[1] = nrt_mk_int(job->status);
  f[2] = nrt_mk_int((int64_t)job->os);
  if (job->status == NFX_OK) {
    uint8_t *copy = (uint8_t *)gc_alloc((size_t)job->length + 1);
    if (job->length > 0) memcpy(copy, job->data, (size_t)job->length);
    f[3] = nrt_mk_bytes(copy, job->length);
  } else {
    f[3] = nrt_mk_bytes((uint8_t *)gc_alloc(1), 0);
  }
  free(job->data);
  free(job->path);
  free(job);
  return nrt_con(0, (const uint8_t *)"host.FileDone", 4, f);
}

/* ---- the standard streams ---- */

NX_EXEC static V nfx_stream_write(V arg) {
  int64_t stream = nfx_int(nfx_field(arg, 0));
  int64_t from = nfx_int(nfx_field(arg, 2)), len = nfx_int(nfx_field(arg, 3));
  uint64_t dn;
  const uint8_t *dp = bytesof(nfx_field(arg, 1), &dn);
  FILE *target = stream == 1 ? stdout : stream == 2 ? stderr : NULL;
  int ok = 0, descriptor, previous;
  if (target == NULL || from < 0 || len < 0 || (uint64_t)from + (uint64_t)len > dn) return nrt_mk_bool(0);
  /* the payload is bytes, so the stream is binary for this write; its mode is restored after the
   * flush, so the bytes left buffered are written as bytes too */
  descriptor = _fileno(target);
  previous = _setmode(descriptor, _O_BINARY);
  {
    size_t written = len == 0 ? 0 : fwrite(dp + from, 1, (size_t)len, target);
    int flushed = fflush(target) == 0;
    ok = written == (size_t)len && flushed;
  }
  if (previous != -1) _setmode(descriptor, previous);
  return nrt_mk_bool(ok);
}

/* ---- native memory descriptors ---- */


/* the embedding host's allocator for blocks handed to a program (nyn: the state-heap allocator) */
void nfx_set_block_alloc(void *(*alloc)(size_t)) { nfx_block_alloc_hook = alloc; }

NX_EXEC static V nfx_mem_read(V arg) {
  uint64_t address = nfx_bits(nfx_field(arg, 0)), length = nfx_bits(nfx_field(arg, 1));
  uint8_t *copy;
  if (length > ((uint64_t)1 << 40)) outcome_stuck("host.mem.read: length out of range");
  if (length > 0 && address == 0) outcome_stuck("host.mem.read: null address");
  copy = (uint8_t *)gc_alloc((size_t)length + 1);
  if (length > 0) memcpy(copy, (const void *)(uintptr_t)address, (size_t)length);
  return nrt_mk_bytes(copy, length);
}

NX_EXEC static V nfx_mem_block(V arg) {
  uint64_t n;
  const uint8_t *p = bytesof(arg, &n);
  void *block = nfx_block_alloc_hook != NULL ? nfx_block_alloc_hook((size_t)n) : malloc(n > 0 ? (size_t)n : 1u);
  if (block == NULL) die("out of memory");
  if (n > 0) memcpy(block, p, (size_t)n);
  return nrt_mk_bits(LK_U64, (uint64_t)(uintptr_t)block);
}

/* an allowed file or stream request (the kinds 24 to 34 of Noema.Authority.Kind.all) */
NX_EXEC V nfx_execute(int k, V arg) {
  V r;
  NTEL_BEGIN(NT_FILEOP);
  switch (k) {
    case 24: r = nfx_file_read(arg); break;
    case 25: r = nfx_file_write(arg); break;
    case 26: r = nfx_file_move(arg); break;
    case 27: r = nfx_file_remove(arg); break;
    case 28: r = nfx_read_begin(arg); break;
    case 29: r = nfx_read_poll(); break;
    case 30: r = nfx_stream_write(arg); break;
    case 31: r = nfx_mem_read(arg); break;
    case 32: r = nfx_mem_block(arg); break;
    case 33: r = nfx_file_meta(arg); break;
    case 34: r = nfx_file_list(arg); break;
    default: r = NULL; break;
  }
  NTEL_END_ARG(NT_FILEOP, k);
  return r;
}
