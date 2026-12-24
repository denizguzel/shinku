// Which folders Shinku never removes on Windows, whatever the rest of it says. This does not rely on
// names or on the path that the app hands over: src/rules/guard.blood does that already.
#include <windows.h>
#include <shlobj.h>
#include <stdlib.h>
#include <wchar.h>

#pragma comment(lib, "shell32.lib")

#define LONGEST 32767

// The path that Windows itself has for a folder, after links and short names.
static BOOL real_path(const wchar_t *path, wchar_t out[LONGEST], DWORD link) {
    HANDLE h = CreateFileW(path, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | link, NULL);
    if (h == INVALID_HANDLE_VALUE) return FALSE;
    DWORD n = GetFinalPathNameByHandleW(h, out, LONGEST, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
    CloseHandle(h);
    return n > 0 && n < LONGEST;
}

// Whether `path` is `folder` or in it.
static BOOL within(const wchar_t *path, const wchar_t *folder) {
    size_t n = wcslen(folder);
    while (n && folder[n - 1] == L'\\') n--;
    return n && wcslen(path) >= n && CompareStringOrdinal(path, (int)n, folder, (int)n, TRUE) == CSTR_EQUAL &&
        (!path[n] || path[n] == L'\\');
}

// Nothing in these goes.
static const KNOWNFOLDERID *const g_system[] = { &FOLDERID_Windows, &FOLDERID_System, &FOLDERID_ProgramFiles, &FOLDERID_ProgramFilesX86, &FOLDERID_ProgramData };
// These stay themselves, wherever the user has moved them, and so does what they are in.
static const KNOWNFOLDERID *const g_personal[] = {
    &FOLDERID_Profile, &FOLDERID_UserProfiles, &FOLDERID_Public, &FOLDERID_Desktop, &FOLDERID_Documents, &FOLDERID_Downloads,
    &FOLDERID_Pictures, &FOLDERID_Music, &FOLDERID_Videos, &FOLDERID_SavedGames, &FOLDERID_SkyDrive, &FOLDERID_Contacts,
    &FOLDERID_Favorites, &FOLDERID_Links, &FOLDERID_LocalAppData, &FOLDERID_LocalAppDataLow, &FOLDERID_RoamingAppData,
    &FOLDERID_Programs, &FOLDERID_StartMenu, &FOLDERID_Startup, &FOLDERID_UserProgramFiles,
};

// Looks a known folder up. 1 when it is there, 0 when this PC has none, -1 when Windows does not say.
static int known(const KNOWNFOLDERID *id, wchar_t out[LONGEST]) {
    wchar_t *path = NULL;
    HRESULT hr = SHGetKnownFolderPath(id, KF_FLAG_DONT_VERIFY, NULL, &path);
    int found = FAILED(hr) || !path ? 0 : real_path(path, out, 0) ? 1 : GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES ? 0 : -1;
    CoTaskMemFree(path);
    return found;
}

// Whether the folder has to stay. It asks Windows where the important folders are instead of relying
// on names, and answers yes when it cannot tell.
BOOL shinku_protected(const wchar_t *path) {
    wchar_t *real = malloc(2 * LONGEST * sizeof(wchar_t)), *other = real ? real + LONGEST : NULL;
    BOOL stay = TRUE;
    if (!real || !real_path(path, real, FILE_FLAG_OPEN_REPARSE_POINT)) goto done;
    // \\?\C:\folder\folder at least: no network, no drive, no top folder.
    if (wcslen(real) < 8 || real[5] != L':' || real[6] != L'\\' || !wcschr(real + 7, L'\\')) goto done;
    static const wchar_t *const tops[] = { L"Windows", L"Windows.old", L"Program Files", L"Program Files (x86)", L"ProgramData", L"System Volume Information", L"Recovery", L"Boot", L"EFI" };
    if (real[7] == L'$') goto done;
    for (size_t i = 0; i < sizeof tops / sizeof *tops; i++) if (within(real + 7, tops[i])) goto done;
    for (size_t i = 0; i < sizeof g_system / sizeof *g_system; i++) {
        int found = known(g_system[i], other);
        if (found < 0 || (!found && i == 0) || (found && (within(real, other) || within(other, real)))) goto done;
    }
    for (size_t i = 0; i < sizeof g_personal / sizeof *g_personal; i++) {
        int found = known(g_personal[i], other);
        if (found < 0 || (!found && i == 0) || (found && within(other, real))) goto done;
        // The homes of others, and every folder right in this one.
        if (found && i < 2 && within(real, other) && !wcschr(real + wcslen(other) + 1, L'\\')) goto done;
    }
    // Shinku itself, and the folder that it works in.
    if (!GetModuleFileNameW(NULL, other, LONGEST) || !real_path(other, other, 0) || within(other, real)) goto done;
    if (!GetCurrentDirectoryW(LONGEST, other) || (real_path(other, other, 0) && within(other, real))) goto done;
    if (!GetTempPathW(LONGEST, other) || (real_path(other, other, 0) && within(other, real))) goto done;
    stay = FALSE;
done:
    free(real);
    return stay;
}
