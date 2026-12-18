/* Win32 publication shared by the checkout publisher and its native control.
 * Every move uses an already pinned source and refuses to replace a target.
 * Allocate both destinations before the original directory changes names. */
#ifndef NOEMA_CHECKOUT_WIN_H
#define NOEMA_CHECKOUT_WIN_H

#include <windows.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

typedef enum {
    CHECKOUT_REFUSED, CHECKOUT_PUBLISHED, CHECKOUT_ROLLBACK_FAILED, CHECKOUT_RETIRE_FAILED
} CheckoutOutcome;

static FILE_RENAME_INFO *checkout_move_info(const wchar_t *name, const wchar_t *suffix) {
    size_t n = wcslen(name), m = wcslen(suffix);
    if (n + m > (MAXDWORD - sizeof(FILE_RENAME_INFO)) / sizeof(wchar_t)) return NULL;
    size_t bytes = (n + m) * sizeof(wchar_t);
    FILE_RENAME_INFO *info = calloc(1,sizeof(*info) + bytes);
    if (info) {
        /* In particular, ReplaceIfExists is FALSE, including for rollback. */
        info->FileNameLength = (DWORD)bytes;
        memcpy(info->FileName,name,n * sizeof(wchar_t));
        memcpy(info->FileName+n,suffix,m * sizeof(wchar_t));
    }
    return info;
}

static int checkout_move(HANDLE source, FILE_RENAME_INFO *target) {
    return SetFileInformationByHandle(source,FileRenameInfo,target,
                                     (DWORD)sizeof(*target) + target->FileNameLength);
}

/* Recheck the parked directory before publication. A child may have been
 * created through the old destination name just before we renamed it. */
static int checkout_empty(const wchar_t *path) {
    size_t n = wcslen(path);
    wchar_t *pattern = calloc(n+3,sizeof(*pattern));
    if (!pattern) return 0;
    memcpy(pattern,path,n * sizeof(*pattern));
    wcscpy(pattern+n,L"\\*");
    WIN32_FIND_DATAW entry;
    HANDLE search = FindFirstFileW(pattern,&entry);
    DWORD error = GetLastError();
    free(pattern);
    if (search == INVALID_HANDLE_VALUE) return error == ERROR_FILE_NOT_FOUND;
    int empty = 1;
    do {
        if (wcscmp(entry.cFileName,L".") && wcscmp(entry.cFileName,L"..")) {
            empty = 0;
            break;
        }
    } while (FindNextFileW(search,&entry));
    if (GetLastError() != ERROR_NO_MORE_FILES) empty = 0;
    FindClose(search);
    return empty;
}

/* The caller holds stage, original (if any) and their parent through cleanup.
 * A failed rollback leaves the original intact at <stage>.previous. Never
 * unlink a concurrent destination, even if it is itself an empty directory. */
static CheckoutOutcome checkout_commit(HANDLE stage, HANDLE original,
                                       const wchar_t *stage_path, const wchar_t *dest) {
    FILE_RENAME_INFO *target = checkout_move_info(dest,L"");
    FILE_RENAME_INFO *saved = original ? checkout_move_info(stage_path,L".previous") : NULL;
    CheckoutOutcome result = CHECKOUT_REFUSED;
    if (!target || (original && !saved)) goto done;
    if (original && !checkout_move(original,saved)) goto done;
    if ((original && !checkout_empty(saved->FileName)) || !checkout_move(stage,target)) {
        if (original && !checkout_move(original,target)) result = CHECKOUT_ROLLBACK_FAILED;
        goto done;
    }
    result = CHECKOUT_PUBLISHED;
    if (original) {
        FILE_DISPOSITION_INFO dispose = {TRUE};
        if (!SetFileInformationByHandle(original,FileDispositionInfo,&dispose,sizeof(dispose)))
            result = CHECKOUT_RETIRE_FAILED;
    }
done:
    free(saved);
    free(target);
    return result;
}

#endif
