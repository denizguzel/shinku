// Removes one folder on Windows: into the Recycle Bin, or for good. It first makes sure that the
// path still names the folder that was scanned, and leaves folders with online-only files alone.
#include <windows.h>
#include <stdint.h>
#include <stdlib.h>
#include <wchar.h>

// What `shinku_remove` returns. src/system/remove.blood has the texts.
enum { DONE, CHANGED, NO_BIN, IN_USE, DENIED, ONLINE, FAILED, PROTECTED };

#define LONGEST 32767

// In protect.c.
BOOL shinku_protected(const wchar_t *path);

// In recycle.c.
BOOL shinku_bin_takes(const wchar_t *path, uint64_t bytes, size_t longest);
HRESULT shinku_recycle(const wchar_t *path, BOOL *refused);

typedef struct {
    const wchar_t *path;
    uint64_t id;
    BOOL forever;
    int32_t result;
} Task;

// Opens the path itself, not what a link there leads to, and compares the file id.
static BOOL is_folder(const wchar_t *path, uint64_t id) {
    HANDLE h = CreateFileW(path, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID_HANDLE_VALUE) return FALSE;
    BY_HANDLE_FILE_INFORMATION info;
    BOOL ok = GetFileInformationByHandle(h, &info);
    CloseHandle(h);
    return ok && id != 0 && (((uint64_t)info.nFileIndexHigh << 32) | info.nFileIndexLow) == id &&
        (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && !(info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT);
}

static int32_t reason(DWORD error) {
    switch (error) {
    case ERROR_SHARING_VIOLATION: case ERROR_LOCK_VIOLATION: case ERROR_USER_MAPPED_FILE: case ERROR_DIR_NOT_EMPTY: return IN_USE;
    case ERROR_ACCESS_DENIED: return DENIED;
    default: return FAILED;
    }
}

typedef enum { LOOK, PROBE, ERASE } Mode;

// What LOOK found out about the folder.
typedef struct { uint64_t bytes; size_t longest; } Size;

// Whether another program keeps this file from being removed.
static int32_t probe(const wchar_t *path) {
    HANDLE h = CreateFileW(path, DELETE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
        OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID_HANDLE_VALUE) return reason(GetLastError());
    CloseHandle(h);
    return DONE;
}

// Goes through the folder in `path`, which has `n` characters and room for LONGEST. LOOK measures it
// and finds online-only files, PROBE finds files in use. ERASE removes everything in it, and links
// without what they lead to; one file that stays does not keep the others. Returns the first problem.
static int32_t walk(wchar_t *path, size_t n, Mode mode, Size *size) {
    if (n + 2 + MAX_PATH >= LONGEST) return FAILED;
    wcscpy_s(path + n, LONGEST - n, L"\\*");
    WIN32_FIND_DATAW it;
    HANDLE find = FindFirstFileExW(path, FindExInfoBasic, &it, FindExSearchNameMatch, NULL, FIND_FIRST_EX_LARGE_FETCH);
    if (find == INVALID_HANDLE_VALUE) { path[n] = 0; return reason(GetLastError()); }
    int32_t result = DONE;
    do {
        if (!wcscmp(it.cFileName, L".") || !wcscmp(it.cFileName, L"..")) continue;
        DWORD a = it.dwFileAttributes;
        int32_t now = DONE;
        wcscpy_s(path + n + 1, LONGEST - n - 1, it.cFileName);
        size_t end = n + 1 + wcslen(it.cFileName);
        BOOL folder = (a & FILE_ATTRIBUTE_DIRECTORY) != 0, link = (a & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
        if (mode == LOOK) {
            size->bytes += ((uint64_t)it.nFileSizeHigh << 32) | it.nFileSizeLow;
            if (end > size->longest) size->longest = end;
            if (a & (FILE_ATTRIBUTE_OFFLINE | FILE_ATTRIBUTE_RECALL_ON_OPEN | FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS)) now = ONLINE;
        }
        if (now == DONE && folder && !link) now = walk(path, end, mode, size);
        if (now == DONE && mode == PROBE) now = probe(path);
        if (now == DONE && mode == ERASE) {
            if (a & FILE_ATTRIBUTE_READONLY) SetFileAttributesW(path, a & ~(DWORD)FILE_ATTRIBUTE_READONLY & 0x7FFF);
            if (!(folder ? RemoveDirectoryW(path) : DeleteFileW(path))) now = reason(GetLastError());
        }
        if (result == DONE) result = now;
        if (mode != ERASE && result != DONE) break;
        SetLastError(ERROR_NO_MORE_FILES);
    } while (FindNextFileW(find, &it));
    if (result == DONE && GetLastError() != ERROR_NO_MORE_FILES) result = reason(GetLastError());
    FindClose(find);
    path[n] = 0;
    return result;
}

static DWORD WINAPI run(void *data) {
    Task *t = data;
    size_t n = wcslen(t->path);
    wchar_t *path = malloc((LONGEST + 1) * sizeof(wchar_t));
    Size size = { 0, n + 4 };
    // Only a full path on a drive, never the drive itself, and nothing that Windows would read as
    // another name: it drops dots and spaces at the end of one.
    BOOL plain = n > 3 && t->path[1] == L':' && t->path[2] == L'\\' && n + 8 < LONGEST;
    for (size_t i = 3; plain && i <= n; i++) {
        if (t->path[i] == L'\\' || !t->path[i]) plain = t->path[i - 1] != L'.' && t->path[i - 1] != L' ' && t->path[i - 1] != L'\\';
    }
    if (!path || !plain) { free(path); t->result = FAILED; return 0; }
    wcscpy_s(path, LONGEST, L"\\\\?\\");
    wcscpy_s(path + 4, LONGEST - 4, t->path);
    if (!is_folder(path, t->id) || !is_folder(t->path, t->id)) t->result = CHANGED;
    else if (shinku_protected(path)) t->result = PROTECTED;
    else if ((t->result = walk(path, n + 4, LOOK, &size)) != DONE) {}
    else if (t->forever) {
        t->result = walk(path, n + 4, ERASE, NULL);
        if (t->result == DONE && !RemoveDirectoryW(path)) t->result = reason(GetLastError());
    } else if (!shinku_bin_takes(t->path, size.bytes, size.longest - 4)) t->result = NO_BIN;
    else {
        BOOL refused = FALSE;
        HRESULT hr = shinku_recycle(t->path, &refused);
        // Believe the disk, not the shell: the folder is gone, or there was a problem.
        if (!is_folder(path, t->id)) t->result = SUCCEEDED(hr) ? DONE : FAILED;
        else if (refused) t->result = NO_BIN;
        else if ((t->result = walk(path, n + 4, PROBE, NULL)) == DONE) t->result = hr == E_ACCESSDENIED ? DENIED : FAILED;
    }
    free(path);
    return 0;
}

// Runs on a thread of its own: the shell wants one that it can set up, and deep folders need stack.
int32_t shinku_remove(const uint16_t *path, uint64_t id, uint32_t forever) {
    Task task = { (const wchar_t *)path, id, forever != 0, FAILED };
    HANDLE thread = CreateThread(NULL, 64 << 20, run, &task, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (!thread) return FAILED;
    WaitForSingleObject(thread, INFINITE);
    CloseHandle(thread);
    return task.result;
}
