/* Run inside one fresh fixture directory. Only this test translation unit
 * can introduce a competing destination at the exact publication boundary. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>

static HANDLE stage;
static int attempts, competing, retirement, late_child;
static BY_HANDLE_FILE_INFORMATION entrant;

static BY_HANDLE_FILE_INFORMATION destination_id(void) {
    HANDLE h = CreateFileW(L"dest",FILE_READ_ATTRIBUTES,FILE_SHARE_READ | FILE_SHARE_DELETE,
                           NULL,OPEN_EXISTING,FILE_FLAG_BACKUP_SEMANTICS,NULL);
    BY_HANDLE_FILE_INFORMATION id;
    if (h == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(h,&id)) ExitProcess(21);
    CloseHandle(h);
    return id;
}

static BOOL observe_commit(HANDLE h, FILE_INFO_BY_HANDLE_CLASS kind, LPVOID data, DWORD size) {
    if (late_child && kind == FileRenameInfo && h != stage) {
        late_child = 0;
        if (!CreateDirectoryW(L"dest\\late",NULL)) ExitProcess(22);
    }
    if (kind == FileRenameInfo && h == stage) {
        ++attempts;
        if (competing && !CreateDirectoryW(L"dest",NULL)) ExitProcess(20);
        if (competing) entrant = destination_id();
    }
    if (retirement && kind == FileDispositionInfo) {
        SetLastError(ERROR_ACCESS_DENIED);
        return FALSE;
    }
    return SetFileInformationByHandle(h,kind,data,size);
}

#define SetFileInformationByHandle observe_commit
#include "../../ffi/noema_checkout_win.h"
#undef SetFileInformationByHandle

static HANDLE directory(const wchar_t *name, DWORD access) {
    return CreateFileW(name,FILE_READ_ATTRIBUTES | access,FILE_SHARE_READ,NULL,OPEN_EXISTING,
                       FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,NULL);
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    competing = !strcmp(argv[1],"competing");
    retirement = !strcmp(argv[1],"retirement");
    int late = late_child = !strcmp(argv[1],"late");
    int occupied = !strcmp(argv[1],"occupied");
    int denied = !strcmp(argv[1],"denied");
    if (!competing && !occupied && !denied && !retirement && !late) return 2;
    static wchar_t source[32768], dest[32768];
    DWORD n = GetFullPathNameW(L"stage",32768,source,NULL);
    DWORD m = GetFullPathNameW(L"dest",32768,dest,NULL);
    if (!n || !m || n >= 32768 || m >= 32768) return 3;
    /* Omit DELETE on the stage only. Windows must reject the real rename
     * after the original directory has already been parked by handle. */
    stage = directory(source,denied ? 0 : DELETE);
    HANDLE old = directory(dest,DELETE);
    if (stage == INVALID_HANDLE_VALUE || old == INVALID_HANDLE_VALUE) return 4;
    CheckoutOutcome result = checkout_commit(stage,old,source,dest);
    CloseHandle(old);
    CloseHandle(stage);
    if (attempts != !(occupied || late)) return 5;
    if (competing) {
        BY_HANDLE_FILE_INFORMATION after = destination_id();
        if (after.dwVolumeSerialNumber != entrant.dwVolumeSerialNumber ||
            after.nFileIndexHigh != entrant.nFileIndexHigh ||
            after.nFileIndexLow != entrant.nFileIndexLow) return 7;
    }
    CheckoutOutcome expected = competing ? CHECKOUT_ROLLBACK_FAILED :
        retirement ? CHECKOUT_RETIRE_FAILED : CHECKOUT_REFUSED;
    return result == expected ? 0 : 6;
}
