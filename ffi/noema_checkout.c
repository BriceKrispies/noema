/* Atomic checkout publisher (WG-7196). The validated plan lists directories
 * parent-first. Each node names a parent index and ONE component. Create a
 * private sibling, reopen and compare every file, then rename the whole tree.
 * Cleanup only touches entries we created, never a recursive path walk. */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include <lean/lean.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>

#define item(a,i) lean_array_get_core((a),(i))
#define string(o) lean_string_cstr(o)
#define parent(o) lean_unbox(lean_ctor_get((o),0))
#define leaf(o) string(lean_ctor_get((o),1))

/* Exact UTF-8 directory entries, independent of the host's lookup rules.
 * The plan owns the names for the duration of the call. */
typedef struct {
    size_t owner;
    const char *name;
    int directory, seen;
} Entry;

static int compare_entry(const void *x, const void *y) {
    const Entry *a = x, *b = y;
    if (a->owner != b->owner) return a->owner < b->owner ? -1 : 1;
    return strcmp(a->name,b->name);
}

static int match_entry(Entry *plan, size_t n, size_t owner, const char *name, int directory) {
    if (!n) return 0;
    Entry key = {owner,name,directory,0};
    Entry *e = bsearch(&key,plan,n,sizeof(*plan),compare_entry);
    if (!e || e->seen || e->directory != directory) return 0;
    e->seen = 1;
    return 1;
}

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>

typedef struct { wchar_t *path; HANDLE lock; } Dir;

static wchar_t *wide(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    wchar_t *p = n ? calloc(n, sizeof(*p)) : NULL;
    if (p && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, p, n)) {
        free(p);
        return NULL;
    }
    return p;
}

static wchar_t *child(Dir d, const char *s) {
    wchar_t *name = wide(s);
    if (!name) return NULL;
    size_t m = wcslen(d.path), n = wcslen(name);
    wchar_t *p = calloc(m+n+2, sizeof(*p));
    if (p) {
        wcscpy(p,d.path);
        if (p[m-1] != L'\\') p[m++] = L'\\';
        wcscpy(p+m,name);
    }
    free(name);
    return p;
}

/* Compare the stored long name of each pinned component. A successful
 * CreateFileW also permits case aliases and filesystem-issued short names. */
static int exact_entry(const wchar_t *path) {
    const wchar_t *sep = wcsrchr(path,L'\\');
    if (!sep || !sep[1]) return 0;
    WIN32_FIND_DATAW data;
    HANDLE found = FindFirstFileW(path,&data);
    if (found == INVALID_HANDLE_VALUE) return 0;
    FindClose(found);
    return !wcscmp(data.cFileName,sep+1);
}

/* Do not follow junctions, mount points or symlinks. Keep each ancestor
 * open without sharing deletion while operating on its children. */
static HANDLE pin(const wchar_t *p, DWORD access) {
    HANDLE h = CreateFileW(p, FILE_READ_ATTRIBUTES | access, FILE_SHARE_READ, NULL, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    BY_HANDLE_FILE_INFORMATION i;
    if (!GetFileInformationByHandle(h,&i) || !(i.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
        || (i.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) || !exact_entry(p)) {
        CloseHandle(h);
        return NULL;
    }
    return h;
}

static void release(Dir d) {
    if (d.lock) CloseHandle(d.lock);
    free(d.path);
}

static int make_dir(Dir parent_dir, const char *name, Dir *d) {
    wchar_t *p = child(parent_dir,name);
    if (!p) return 0;
    if (CreateDirectoryW(p,NULL)) {
        HANDLE h = pin(p,parent_dir.lock ? 0 : DELETE);
        if (h) { *d = (Dir){p,h}; return 1; }
        RemoveDirectoryW(p);
    }
    free(p);
    return 0;
}

static void discard_dir(Dir d) {
    if (d.lock) CloseHandle(d.lock);
    RemoveDirectoryW(d.path);
    free(d.path);
}

static void discard_file(Dir d, const char *name) {
    wchar_t *p = child(d,name);
    if (p) { DeleteFileW(p); free(p); }
}

static int put(Dir d, const char *name, const uint8_t *data, size_t size, int executable) {
    if (executable) return 0;
    wchar_t *p = child(d,name);
    if (!p) return 0;
    HANDLE h = CreateFileW(p, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID_HANDLE_VALUE) { free(p); return 0; }
    DWORD used;
    int ok = 1;
    for (size_t i=0; i<size; i+=used) {
        DWORD n = size-i > 65536 ? 65536 : (DWORD)(size-i);
        if (!WriteFile(h,data+i,n,&used,NULL) || used != n) { ok = 0; break; }
    }
    if (!CloseHandle(h)) ok = 0;
    h = CreateFileW(p, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    BY_HANDLE_FILE_INFORMATION info;
    if (h == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(h,&info)
        || (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY))
        || info.nNumberOfLinks != 1 || (((uint64_t)info.nFileSizeHigh<<32) | info.nFileSizeLow) != size) ok = 0;
    uint8_t buf[16384];
    for (size_t i=0; ok && i<size; i+=used) {
        DWORD n = size-i > sizeof(buf) ? sizeof(buf) : (DWORD)(size-i);
        if (!ReadFile(h,buf,n,&used,NULL) || used != n || memcmp(buf,data+i,n)) ok = 0;
    }
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    if (!ok) DeleteFileW(p);
    free(p);
    return ok;
}

static int check_children(Dir d, size_t owner, Entry *plan, size_t n) {
    wchar_t *glob = child(d,"*");
    if (!glob) return 0;
    WIN32_FIND_DATAW data;
    HANDLE h = FindFirstFileW(glob,&data);
    DWORD error = GetLastError();
    free(glob);
    if (h == INVALID_HANDLE_VALUE) return error == ERROR_FILE_NOT_FOUND;
    int ok = 1;
    do {
        if (!wcscmp(data.cFileName,L".") || !wcscmp(data.cFileName,L"..")) continue;
        /* cFileName is the stored long spelling, never the 8.3 alias. */
        char name[4 * MAX_PATH];
        if ((data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
            !WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,data.cFileName,-1,name,sizeof(name),NULL,NULL) ||
            !match_entry(plan,n,owner,name,!!(data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))) {
            ok = 0;
            break;
        }
    } while (FindNextFileW(h,&data));
    if (GetLastError() != ERROR_NO_MORE_FILES) ok = 0;
    FindClose(h);
    return ok;
}

/* The source of the rename must be the directory we populated, even
 * when a second process can write beside it. */
static int publish(HANDLE stage, const wchar_t *dest) {
    size_t bytes = wcslen(dest)*sizeof(wchar_t);
    size_t size = sizeof(FILE_RENAME_INFO)+bytes;
    FILE_RENAME_INFO *info = calloc(1,size);
    if (!info) return 0;
    info->FileNameLength = (DWORD)bytes;
    memcpy(info->FileName,dest,bytes);
    int ok = SetFileInformationByHandle(stage,FileRenameInfo,info,(DWORD)size);
    free(info);
    return ok;
}

#else
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <dirent.h>
#include <unistd.h>

typedef struct { int fd; int owner; const char *name; } Dir;
#define DIR_FLAGS (O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)

static void release(Dir d) { close(d.fd); }

static int make_dir(Dir owner, const char *name, Dir *d) {
    if (mkdirat(owner.fd,name,0700)) return 0;
    int fd = openat(owner.fd,name,DIR_FLAGS);
    if (fd < 0) { unlinkat(owner.fd,name,AT_REMOVEDIR); return 0; }
    *d = (Dir){fd,owner.fd,name};
    return 1;
}

static void discard_dir(Dir d) {
    unlinkat(d.owner,d.name,AT_REMOVEDIR);
    release(d);
}

static void discard_file(Dir d, const char *name) { unlinkat(d.fd,name,0); }

/* A successful lookup can still be an alias on a case-insensitive or
 * normalizing mount. Check the stored bytes at every existing level. */
static int exact_entry(Dir owner, const char *name) {
    /* A probe in the stage must leave its later inventory at offset zero. */
    int fd = openat(owner.fd,".",DIR_FLAGS);
    if (fd < 0) return 0;
    DIR *stream = fdopendir(fd);
    if (!stream) { close(fd); return 0; }
    struct dirent *e;
    int found = 0;
    while ((e = readdir(stream))) {
        if (!strcmp(e->d_name,name)) { found = 1; break; }
    }
    closedir(stream);
    return found;
}

static int put(Dir d, const char *name, const uint8_t *data, size_t size, int executable) {
    mode_t mode = executable ? 0755 : 0644;
    int fd = openat(d.fd,name,O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,0600);
    if (fd < 0) return 0;
    int ok = 1;
    for (size_t i=0; i<size;) {
        ssize_t n = write(fd,data+i,size-i);
        if (n <= 0) { ok = 0; break; }
        i += (size_t)n;
    }
    if (fchmod(fd,mode)) ok = 0;
    if (close(fd)) ok = 0;
    fd = openat(d.fd,name,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    struct stat info;
    if (fd < 0 || fstat(fd,&info) || !S_ISREG(info.st_mode) || info.st_nlink != 1
        || (info.st_mode & 07777) != mode || (uint64_t)info.st_size != size) ok = 0;
    uint8_t buf[16384];
    for (size_t i=0; ok && i<size;) {
        ssize_t n = read(fd,buf,size-i < sizeof(buf) ? size-i : sizeof(buf));
        if (n <= 0 || memcmp(buf,data+i,(size_t)n)) { ok = 0; break; }
        i += (size_t)n;
    }
    if (fd >= 0) close(fd);
    if (!ok) discard_file(d,name);
    return ok;
}

static int check_children(Dir d, size_t owner, Entry *plan, size_t n) {
    int fd = dup(d.fd);
    if (fd < 0) return 0;
    DIR *stream = fdopendir(fd);
    if (!stream) { close(fd); return 0; }
    int ok = 1;
    for (;;) {
        errno = 0;
        struct dirent *e = readdir(stream);
        if (!e) { ok = errno == 0; break; }
        if (!strcmp(e->d_name,".") || !strcmp(e->d_name,"..")) continue;
        struct stat info;
        if (fstatat(d.fd,e->d_name,&info,AT_SYMLINK_NOFOLLOW) ||
            !(S_ISDIR(info.st_mode) || S_ISREG(info.st_mode)) ||
            !match_entry(plan,n,owner,e->d_name,!!S_ISDIR(info.st_mode))) {
            ok = 0;
            break;
        }
    }
    closedir(stream);
    return ok;
}
#endif

static int check_tree(Dir *nodes, b_lean_obj_arg dirs, b_lean_obj_arg files) {
    size_t nd = lean_array_size(dirs), nf = lean_array_size(files);
    if (nf > SIZE_MAX - nd) return 0;
    size_t n = nd + nf;
    Entry *plan = n ? calloc(n,sizeof(*plan)) : NULL;
    if (n && !plan) return 0;
    for (size_t i=0; i<n; ++i) {
        b_lean_obj_arg e = i < nd ? item(dirs,i) : item(files,i-nd);
        plan[i] = (Entry){parent(e),leaf(e),i < nd,0};
    }
    if (n) qsort(plan,n,sizeof(*plan),compare_entry);
    int ok = 1;
    for (size_t i=0; ok && i<=nd; ++i) ok = check_children(nodes[i],i,plan,n);
    for (size_t i=0; ok && i<n; ++i) ok = plan[i].seen;
    free(plan);
    return ok;
}

static lean_obj_res refused(const char *why) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(why)));
}

/* Target is absolute and locally rooted. Reserve the staging tree and
 * destination against concurrent changes. On POSIX the caller must also
 * keep ancestor names stable: an open descriptor follows a moved directory.
 * A vacant destination can be occupied only by renaming a complete tree. */
LEAN_EXPORT lean_obj_res noema_publish_checkout(b_lean_obj_arg target, b_lean_obj_arg stage,
        b_lean_obj_arg dirs, b_lean_obj_arg files, b_lean_obj_arg modes,
        b_lean_obj_arg payloads, lean_obj_arg world) {
    (void)world;
    const char *why = "checkout: destination must be absent or empty under an existing, unlinked parent";
    size_t nd = lean_array_size(dirs), nf = lean_array_size(files);
    if (lean_array_size(payloads) != nf || lean_sarray_size(modes) != nf)
        return refused("checkout: inconsistent plan");
    Dir *nodes = calloc(nd+1,sizeof(*nodes));
    size_t created = 0, written = 0;
    int ok = 0, cleanup = 1;
#ifdef _WIN32
    wchar_t *path = wide(string(target)), *dest = NULL;
    HANDLE *pins = NULL, old_lock = NULL;
    size_t held = 0;
    if (!nodes || !path || wcslen(path) < 4 || path[1] != L':' || path[2] != L'\\') goto end;
    dest = _wcsdup(path);
    pins = calloc(wcslen(path),sizeof(*pins));
    if (!dest || !pins) goto end;
    wchar_t *last = wcsrchr(path,L'\\');
    for (wchar_t *p = path+3; p <= last; ++p) {
        if (*p != L'\\') continue;
        *p = 0;
        HANDLE h = pin(path,0);
        if (!h) goto end;
        pins[held++] = h;
        *p = L'\\';
    }
    last[last == path+2 ? 1 : 0] = 0;
    Dir owner = {path,NULL};
    DWORD attr = GetFileAttributesW(dest);
    int empty = attr != INVALID_FILE_ATTRIBUTES;
    if (empty) {
        old_lock = pin(dest,DELETE);
        Dir old = {dest,old_lock};
        if (!old.lock || !check_children(old,0,NULL,0)) goto end;
    } else if (GetLastError() != ERROR_FILE_NOT_FOUND) goto end;
#else
    char *path = strdup(string(target));
    Dir owner = {-1,-1,NULL};
    if (!nodes || !path || *path != '/') goto end;
    owner.fd = open("/",DIR_FLAGS);
    if (owner.fd < 0) goto end;
    char *name = path+1, *slash;
    while ((slash = strchr(name,'/'))) {
        *slash = 0;
        if (!exact_entry(owner,name)) goto end;
        int fd = openat(owner.fd,name,DIR_FLAGS);
        if (fd < 0) goto end;
        close(owner.fd);
        owner.fd = fd;
        name = slash+1;
    }
    struct stat old;
    int absent = fstatat(owner.fd,name,&old,AT_SYMLINK_NOFOLLOW) != 0;
    if (!absent) {
        if (!S_ISDIR(old.st_mode) || !exact_entry(owner,name)) goto end;
    } else if (errno != ENOENT) goto end;
#endif
    why = "checkout: could not stage and verify the requested paths, bytes and modes";
    if (!make_dir(owner,string(stage),nodes)) goto end;
    ++created;
#ifndef _WIN32
    /* A normalizing mount may rewrite even a previously absent basename.
     * Check it inside the private sibling before creating any output. */
    if (absent) {
        why = "checkout: cannot preserve the exact destination basename";
        if (mkdirat(nodes[0].fd,name,0700)) goto end;
        int exact = exact_entry(nodes[0],name);
        if (unlinkat(nodes[0].fd,name,AT_REMOVEDIR) || !exact) goto end;
        why = "checkout: could not stage and verify the requested paths, bytes and modes";
    }
#endif
    for (size_t i=0; i<nd; ++i) {
        b_lean_obj_arg node = item(dirs,i);
        if (parent(node) >= created || !make_dir(nodes[parent(node)],leaf(node),nodes+created)) goto end;
        ++created;
    }
    for (; written<nf; ++written) {
        b_lean_obj_arg node = item(files,written), data = item(payloads,written);
        if (parent(node) >= created || !put(nodes[parent(node)],leaf(node),
            lean_sarray_cptr(data),lean_sarray_size(data),lean_sarray_cptr(modes)[written])) goto end;
    }
    why = "checkout: staged directory entries differ from the exact requested paths";
    if (!check_tree(nodes,dirs,files)) goto end;
    why = "checkout: cannot publish into a nonempty, redirected or unavailable destination";
#ifdef _WIN32
    /* Win32 refuses a rename over an existing directory. Remove only an
     * empty directory, and restore the empty placeholder if rename fails. */
    if (empty) {
        FILE_DISPOSITION_INFO disposition = {TRUE};
        if (!SetFileInformationByHandle(old_lock,FileDispositionInfo,&disposition,sizeof(disposition))) goto end;
        CloseHandle(old_lock);
        old_lock = NULL;
    }
    for (size_t i=1; i<created; ++i) {
        CloseHandle(nodes[i].lock);
        nodes[i].lock = NULL;
    }
    ok = publish(nodes[0].lock,dest);
    if (!ok && empty) CreateDirectoryW(dest,NULL);
    /* Re-pin parent-first before any path-based cleanup. On interference,
     * leave the private tree alone instead of descending through an alias. */
    if (!ok) for (size_t i=1; i<created; ++i) {
        nodes[i].lock = pin(nodes[i].path,0);
        if (!nodes[i].lock) { cleanup = 0; break; }
    }
#else
    struct stat live, held;
    if (fstatat(owner.fd,string(stage),&live,AT_SYMLINK_NOFOLLOW) || fstat(nodes[0].fd,&held)
        || live.st_dev != held.st_dev || live.st_ino != held.st_ino) goto end;
    ok = !renameat(owner.fd,string(stage),owner.fd,name);
#endif
end:
    if (!ok && cleanup) while (written) {
        b_lean_obj_arg node = item(files,--written);
        discard_file(nodes[parent(node)],leaf(node));
    }
    while (created) {
        Dir d = nodes[--created];
        if (ok || !cleanup) release(d); else discard_dir(d);
    }
    free(nodes);
#ifdef _WIN32
    if (old_lock) CloseHandle(old_lock);
    while (held) CloseHandle(pins[--held]);
    free(pins);
    free(dest);
#else
    if (owner.fd >= 0) release(owner);
#endif
    free(path);
    return ok ? lean_io_result_mk_ok(lean_box(0)) : refused(why);
}
