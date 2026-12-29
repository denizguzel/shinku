// Tells Windows Explorer to re-read the icon of an updated Shinku.exe across the taskbar,
// Start menu and desktop. Updating each matching .lnk's write time before SHChangeNotify
// makes pinned Windows 10/11 taskbar icons reload without unpinning or restarting Explorer.
#include <windows.h>
#include <shlobj.h>
#include <knownfolders.h>
#include <objbase.h>
#include <stdint.h>
#include <wchar.h>

#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "uuid.lib")

// Normalizes a Windows path in place: strips \\?\ prefix, turns / into \, trims trailing \.
static void normalize_path(const wchar_t *in, wchar_t *out, size_t cap) {
    if (!in || cap == 0) {
        if (cap) out[0] = 0;
        return;
    }
    wchar_t expanded[MAX_PATH * 2];
    DWORD n = ExpandEnvironmentStringsW(in, expanded, (DWORD)(sizeof expanded / sizeof expanded[0]));
    const wchar_t *src = (n > 0 && n < sizeof expanded / sizeof expanded[0]) ? expanded : in;
    if (wcsncmp(src, L"\\\\?\\", 4) == 0) src += 4;
    size_t len = 0;
    for (; src[len] && len + 1 < cap; len++) {
        out[len] = src[len] == L'/' ? L'\\' : src[len];
    }
    while (len > 3 && out[len - 1] == L'\\') len--;
    out[len] = 0;
}

static BOOL same_path(const wchar_t *a, const wchar_t *b) {
    return a[0] != 0 && b[0] != 0 && _wcsicmp(a, b) == 0;
}

static void touch_file(const wchar_t *path) {
    HANDLE h = CreateFileW(path, FILE_WRITE_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    FILETIME now;
    GetSystemTimeAsFileTime(&now);
    SetFileTime(h, NULL, NULL, &now);
    CloseHandle(h);
}

static BOOL link_targets(IShellLinkW *link, IPersistFile *file, const wchar_t *lnk_path, const wchar_t *want_exe) {
    if (FAILED(file->lpVtbl->Load(file, lnk_path, STGM_READ))) return FALSE;
    wchar_t raw[MAX_PATH * 2] = { 0 };
    wchar_t norm[MAX_PATH * 2] = { 0 };
    if (SUCCEEDED(link->lpVtbl->GetPath(link, raw, MAX_PATH * 2, NULL, 0)) && raw[0]) {
        normalize_path(raw, norm, MAX_PATH * 2);
        if (same_path(norm, want_exe)) return TRUE;
    }
    int icon_idx = 0;
    raw[0] = 0;
    if (SUCCEEDED(link->lpVtbl->GetIconLocation(link, raw, MAX_PATH * 2, &icon_idx)) && raw[0]) {
        normalize_path(raw, norm, MAX_PATH * 2);
        if (same_path(norm, want_exe)) return TRUE;
    }
    return FALSE;
}

static void refresh_links_in(const wchar_t *dir, const wchar_t *want_exe, IShellLinkW *link, IPersistFile *file) {
    wchar_t pattern[MAX_PATH * 2];
    if (swprintf_s(pattern, MAX_PATH * 2, L"%ls\\*.lnk", dir) < 0) return;
    WIN32_FIND_DATAW entry;
    HANDLE find = FindFirstFileW(pattern, &entry);
    if (find == INVALID_HANDLE_VALUE) return;
    do {
        if (entry.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) continue;
        wchar_t lnk[MAX_PATH * 2];
        if (swprintf_s(lnk, MAX_PATH * 2, L"%ls\\%ls", dir, entry.cFileName) < 0) continue;
        if (link_targets(link, file, lnk, want_exe)) {
            touch_file(lnk);
            SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, lnk, NULL);
        }
    } while (FindNextFileW(find, &entry));
    FindClose(find);
}

void shinku_refresh_icon(const uint16_t *exe_path) {
    const wchar_t *exe = (const wchar_t *)exe_path;
    if (!exe || !exe[0]) return;

    wchar_t want[MAX_PATH * 2];
    normalize_path(exe, want, MAX_PATH * 2);

    HRESULT co = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    BOOL uninit = SUCCEEDED(co);
    if (SUCCEEDED(co) || co == RPC_E_CHANGED_MODE) {
        IShellLinkW *link = NULL;
        IPersistFile *file = NULL;
        if (SUCCEEDED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&link)) &&
            SUCCEEDED(link->lpVtbl->QueryInterface(link, &IID_IPersistFile, (void **)&file))) {
            PWSTR appdata = NULL;
            if (SUCCEEDED(SHGetKnownFolderPath(&FOLDERID_RoamingAppData, 0, NULL, &appdata)) && appdata) {
                wchar_t taskbar[MAX_PATH * 2];
                if (swprintf_s(taskbar, MAX_PATH * 2, L"%ls\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar", appdata) >= 0) {
                    refresh_links_in(taskbar, want, link, file);
                }
                CoTaskMemFree(appdata);
            }
            PWSTR programs = NULL;
            if (SUCCEEDED(SHGetKnownFolderPath(&FOLDERID_Programs, 0, NULL, &programs)) && programs) {
                refresh_links_in(programs, want, link, file);
                wchar_t sub[MAX_PATH * 2];
                if (swprintf_s(sub, MAX_PATH * 2, L"%ls\\Shinku", programs) >= 0) {
                    refresh_links_in(sub, want, link, file);
                }
                CoTaskMemFree(programs);
            }
            PWSTR desktop = NULL;
            if (SUCCEEDED(SHGetKnownFolderPath(&FOLDERID_Desktop, 0, NULL, &desktop)) && desktop) {
                refresh_links_in(desktop, want, link, file);
                CoTaskMemFree(desktop);
            }
        }
        if (file) file->lpVtbl->Release(file);
        if (link) link->lpVtbl->Release(link);
    }
    if (uninit) CoUninitialize();

    SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, want, NULL);
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, NULL, NULL);
}
