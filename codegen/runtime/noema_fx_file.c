/*
 * noema_fx_file.c: the file and stream executor of the Noema C backend (WG-6308). TRUSTED BASE.
 *
 * Mechanism only. It opens, reads, writes, moves and removes files named by native paths, runs
 * ranged reads on reader threads, and writes bytes to the standard streams. It decides nothing: the
 * limits, the order of the steps of a replace, the status a failure is given and the layout of any
 * request or answer are Noema definitions (plugins/nyn/NynPlugin/Fx*.lean for nyn's protocol).
 *
 * The runtime text is `codegen/runtime/noema_rt.c` followed by this file (and `noema_win.c`), as one
 * translation unit. The runtime decides the authority of every request (kinds 22 to 28 of
 * `Noema.Authority.Kind.all`, default-deny, unit subject) and then calls `nfx_execute`; this file
 * never sees a denied request.
 *
 * Kinds (the signatures are `Noema.Authority.Kind.decl`):
 *   22 host.file.read       FileRead(path, ranged, offset, length, limit)  -> FileOut
 *   23 host.file.write      FileWrite(path, data, from, len, mode, offset, parents) -> FileOut
 *   24 host.file.move       FileMove(from, to)                              -> FileOut
 *   25 host.file.remove     path                                            -> FileOut
 *   26 host.file.readbegin  FileAsync(id, path, offset, length, limit)      -> int (1 queued)
 *   27 host.file.readpoll   unit                                            -> FileDone
 *   28 host.stream.write    StreamWrite(stream, data, from, len)            -> bool
 *   29 host.mem.read        MemRead(address, length)                        -> bytes
 *   30 host.mem.block       bytes                                           -> u64 address
 *
 * Memory descriptors (29, 30): a program that holds the (address, length) of a block in this process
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
 * the size (a longer file is status 6).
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
static int nfx_con(V arg, const char *ty, uint64_t arity, const char *kinds) {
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
int nfx_shape(int k, V arg) {
  switch (k) {
    case 22: return nfx_con(arg, "host.FileRead", 5, "siuuu");
    case 23: return nfx_con(arg, "host.FileWrite", 7, "syiiiui");
    case 24: return nfx_con(arg, "host.FileMove", 2, "ss");
    case 25: return O(arg)->kind == K_STR;
    case 26: return nfx_con(arg, "host.FileAsync", 5, "usuuu");
    case 27: return O(arg)->kind == K_LIT && O(arg)->n1 == LK_UNIT;
    case 28: return nfx_con(arg, "host.StreamWrite", 4, "iyii");
    case 29: return nfx_con(arg, "host.MemRead", 2, "uu");
    case 30: return O(arg)->kind == K_BYTES;
    default: return 0;
  }
}

static V nfx_field(V arg, int i) { return ((V *)O(arg)->p)[i]; }
static int64_t nfx_int(V v) { return (int64_t)O(v)->n2; }
static uint64_t nfx_bits(V v) { return O(v)->n2; }

/* ---- the path as UTF-16 ---- */

/* The UTF-8 bytes as NUL-terminated UTF-16 in malloc storage; NULL when they cannot be converted. */
static wchar_t *nfx_wide(const uint8_t *s, uint64_t n) {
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

static void nfx_open_log(const wchar_t *path, const wchar_t *mode) {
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

static FILE *nfx_fopen(const wchar_t *path, const wchar_t *mode) {
  nfx_open_log(path, mode);
  return _wfopen(path, mode);
}

/* ---- outcomes ---- */

enum { NFX_OK = 0, NFX_ERRNO = 1, NFX_SYSTEM = 2, NFX_TOO_LARGE = 6, NFX_OUT_OF_RANGE = 7 };

typedef struct { int status; uint32_t os; } nfx_result;

static nfx_result nfx_res(int status, uint32_t os) { nfx_result r; r.status = status; r.os = os; return r; }
static nfx_result nfx_err(void) { return nfx_res(NFX_ERRNO, (uint32_t)errno); }

static V nfx_out(int status, uint32_t os, uint8_t *data, uint64_t n) {
  V f[3];
  f[0] = nrt_mk_int(status);
  f[1] = nrt_mk_int((int64_t)os);
  f[2] = nrt_mk_bytes(data != NULL ? data : (uint8_t *)gc_alloc(1), n);
  return nrt_con(0, (const uint8_t *)"host.FileOut", 3, f);
}

static V nfx_out_res(nfx_result r) { return nfx_out(r.status, r.os, NULL, 0); }

/* ---- reading ---- */

/* the whole file: the size is asked first (a file of more than `limit` bytes is not read) */
static nfx_result nfx_read_whole(const wchar_t *path, uint64_t limit, uint8_t **data, uint64_t *count) {
  FILE *stream;
  int64_t size;
  uint8_t *block;
  size_t got;
  *data = NULL;
  *count = 0;
  errno = 0;
  stream = nfx_fopen(path, L"rb");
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
static nfx_result nfx_read_stream(const wchar_t *path, uint64_t limit, uint8_t **data, uint64_t *count) {
  FILE *stream;
  uint8_t *block;
  size_t got;
  *data = NULL;
  *count = 0;
  errno = 0;
  stream = nfx_fopen(path, L"rb");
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
static nfx_result nfx_read_range_into(FILE **held, const wchar_t *path, uint64_t offset, uint64_t length,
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
    stream = nfx_fopen(path, L"rb");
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

static V nfx_file_read(V arg) {
  wchar_t *wide = nfx_wide(O(nfx_field(arg, 0))->p, O(nfx_field(arg, 0))->n1);
  int64_t ranged = nfx_int(nfx_field(arg, 1));
  uint64_t offset = nfx_bits(nfx_field(arg, 2)), length = nfx_bits(nfx_field(arg, 3)), limit = nfx_bits(nfx_field(arg, 4));
  uint8_t *data = NULL;
  uint64_t count = 0;
  nfx_result r;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  if (ranged == 0) r = nfx_read_whole(wide, limit, &data, &count);
  else if (ranged == 1) { r = nfx_read_range_into(NULL, wide, offset, length, limit, NULL, &data); count = length; }
  else r = nfx_read_stream(wide, limit, &data, &count);
  free(wide);
  if (r.status != NFX_OK) return nfx_out_res(r);
  return nfx_out(NFX_OK, 0, data, count);
}

/* ---- writing ---- */

/* every missing directory above `path`, shortest first; a prefix that exists or is refused is left alone */
static void nfx_make_parents(wchar_t *path) {
  size_t length = wcslen(path), at;
  wchar_t kept;
  for (at = 1; at < length; at += 1) {
    if (path[at] == L'\\' || path[at] == L'/') {
      kept = path[at];
      path[at] = L'\0';
      (void)_wmkdir(path);
      path[at] = kept;
    }
  }
}

static nfx_result nfx_write_file(wchar_t *path, int mode, uint64_t offset, const uint8_t *data, uint64_t length) {
  FILE *stream;
  size_t written;
  errno = 0;
  stream = nfx_fopen(path, mode == 0 ? L"wb" : mode == 2 ? L"w+b" : L"r+b");
  if (stream == NULL && mode == 3 && errno == ENOENT) {
    /* update in place; a file that is not there is created empty under its parents */
    nfx_make_parents(path);
    errno = 0;
    stream = nfx_fopen(path, L"w+b");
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

static V nfx_file_write(V arg) {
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

static V nfx_file_move(V arg) {
  wchar_t *from = nfx_wide(O(nfx_field(arg, 0))->p, O(nfx_field(arg, 0))->n1);
  wchar_t *to = nfx_wide(O(nfx_field(arg, 1))->p, O(nfx_field(arg, 1))->n1);
  V out;
  if (from == NULL || to == NULL) {
    free(from);
    free(to);
    return nfx_out(NFX_SYSTEM, 123u, NULL, 0); /* ERROR_INVALID_NAME */
  }
  if (MoveFileExW(from, to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) == 0)
    out = nfx_out(NFX_SYSTEM, (uint32_t)GetLastError(), NULL, 0);
  else
    out = nfx_out(NFX_OK, 0, NULL, 0);
  free(from);
  free(to);
  return out;
}

static V nfx_file_remove(V arg) {
  wchar_t *wide = nfx_wide(O(arg)->p, O(arg)->n1);
  V out;
  if (wide == NULL) return nfx_out(NFX_ERRNO, (uint32_t)EINVAL, NULL, 0);
  errno = 0;
  if (_wremove(wide) != 0) out = nfx_out(NFX_ERRNO, (uint32_t)errno, NULL, 0);
  else out = nfx_out(NFX_OK, 0, NULL, 0);
  free(wide);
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

static void nfx_perform(nfx_job *job, FILE **held, wchar_t **held_path) {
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
    *held = nfx_fopen(job->path, L"rb");
    if (*held == NULL) { r = nfx_err(); job->status = r.status; job->os = r.os; return; }
    *held_path = _wcsdup(job->path);
  }
  job->data = (uint8_t *)malloc(job->length > 0 ? (size_t)job->length : 1u);
  if (job->data == NULL) { job->status = NFX_TOO_LARGE; return; }
  {
    uint8_t *got = NULL;
    r = nfx_read_range_into(held, job->path, job->offset, job->length, job->limit, job->data, &got);
    job->status = r.status;
    job->os = r.os;
    if (r.status != NFX_OK) { free(job->data); job->data = NULL; }
  }
}

static DWORD WINAPI nfx_reader_main(LPVOID argument) {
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

static int nfx_start_readers(void) {
  uint32_t k;
  if (nfx_started != 0) return 1;
  for (k = 0; k < NFX_READERS; k += 1) {
    if (CreateThread(NULL, 0, nfx_reader_main, NULL, 0, NULL) == NULL) break;
    nfx_started += 1;
  }
  return nfx_started != 0;
}

static V nfx_read_begin(V arg) {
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

static V nfx_read_poll(void) {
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

static V nfx_stream_write(V arg) {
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

static void *(*nfx_block_alloc_hook)(size_t) = NULL;
/* the embedding host's allocator for blocks handed to a program (nyn: the state-heap allocator) */
void nfx_set_block_alloc(void *(*alloc)(size_t)) { nfx_block_alloc_hook = alloc; }

static V nfx_mem_read(V arg) {
  uint64_t address = nfx_bits(nfx_field(arg, 0)), length = nfx_bits(nfx_field(arg, 1));
  uint8_t *copy;
  if (length > ((uint64_t)1 << 40)) outcome_stuck("host.mem.read: length out of range");
  if (length > 0 && address == 0) outcome_stuck("host.mem.read: null address");
  copy = (uint8_t *)gc_alloc((size_t)length + 1);
  if (length > 0) memcpy(copy, (const void *)(uintptr_t)address, (size_t)length);
  return nrt_mk_bytes(copy, length);
}

static V nfx_mem_block(V arg) {
  uint64_t n;
  const uint8_t *p = bytesof(arg, &n);
  void *block = nfx_block_alloc_hook != NULL ? nfx_block_alloc_hook((size_t)n) : malloc(n > 0 ? (size_t)n : 1u);
  if (block == NULL) die("out of memory");
  if (n > 0) memcpy(block, p, (size_t)n);
  return nrt_mk_bits(LK_U64, (uint64_t)(uintptr_t)block);
}

/* an allowed file or stream request (the kinds 22 to 28 of Noema.Authority.Kind.all) */
V nfx_execute(int k, V arg) {
  switch (k) {
    case 22: return nfx_file_read(arg);
    case 23: return nfx_file_write(arg);
    case 24: return nfx_file_move(arg);
    case 25: return nfx_file_remove(arg);
    case 26: return nfx_read_begin(arg);
    case 27: return nfx_read_poll();
    case 28: return nfx_stream_write(arg);
    case 29: return nfx_mem_read(arg);
    case 30: return nfx_mem_block(arg);
    default: return NULL;
  }
}
