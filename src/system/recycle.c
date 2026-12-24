// Moves a folder into the Recycle Bin of Windows. When the bin cannot take something, Windows wants to
// delete it for good instead, after a question in a window of its own. Shinku finds that out first.
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <objbase.h>
#include <stdint.h>
#include <wchar.h>

#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "advapi32.lib")

static BOOL setting(HKEY root, const wchar_t *key, const wchar_t *name, DWORD *value) {
    DWORD size = sizeof *value;
    return RegGetValueW(root, key, name, RRF_RT_REG_DWORD, NULL, value, &size) == ERROR_SUCCESS;
}

// Whether the bin of the drive takes a folder with so many bytes, whose longest path has `longest`
// characters. Without a setting for the drive this uses less than the default size of Windows.
BOOL shinku_bin_takes(const wchar_t *path, uint64_t bytes, size_t longest) {
    static const wchar_t policies[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Policies\\Explorer";
    wchar_t drive[] = { path[0], L':', L'\\', 0 }, volume[64], key[160];
    DWORD value = 0;
    ULARGE_INTEGER total;
    if (longest >= MAX_PATH || GetDriveTypeW(drive) != DRIVE_FIXED) return FALSE;
    if (setting(HKEY_CURRENT_USER, policies, L"NoRecycleFiles", &value) && value) return FALSE;
    if (setting(HKEY_LOCAL_MACHINE, policies, L"NoRecycleFiles", &value) && value) return FALSE;
    if (!GetDiskFreeSpaceExW(drive, NULL, &total, NULL) || !GetVolumeNameForVolumeMountPointW(drive, volume, 64)) return FALSE;
    // \\?\Volume{...}\ without what is around the number.
    wchar_t *id = wcschr(volume, L'{'), *end = id ? wcschr(id, L'}') : NULL;
    if (!end) return FALSE;
    end[1] = 0;
    swprintf_s(key, 160, L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\BitBucket\\Volume\\%ls", id);
    if (setting(HKEY_CURRENT_USER, key, L"NukeOnDelete", &value) && value) return FALSE;
    uint64_t most = setting(HKEY_CURRENT_USER, key, L"MaxCapacity", &value) ? (uint64_t)value << 20 : total.QuadPart / 20;
    return bytes < most;
}

// Stops the shell when it would delete instead of recycle, and remembers what became of the folder.
typedef struct {
    IFileOperationProgressSink face;
    BOOL refused;
    HRESULT result;
} Sink;

static HRESULT STDMETHODCALLTYPE sink_query(IFileOperationProgressSink *s, REFIID id, void **out) {
    if (IsEqualIID(id, &IID_IUnknown) || IsEqualIID(id, &IID_IFileOperationProgressSink)) { *out = s; return S_OK; }
    *out = NULL;
    return E_NOINTERFACE;
}
static ULONG STDMETHODCALLTYPE sink_count(IFileOperationProgressSink *s) { (void)s; return 1; } // lives on the stack
static HRESULT STDMETHODCALLTYPE sink_ok(IFileOperationProgressSink *s) { (void)s; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_finish(IFileOperationProgressSink *s, HRESULT r) { (void)s; (void)r; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_pre_rename(IFileOperationProgressSink *s, DWORD f, IShellItem *i, LPCWSTR n) { (void)s; (void)f; (void)i; (void)n; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_post_rename(IFileOperationProgressSink *s, DWORD f, IShellItem *i, LPCWSTR n, HRESULT r, IShellItem *c) { (void)s; (void)f; (void)i; (void)n; (void)r; (void)c; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_pre_to(IFileOperationProgressSink *s, DWORD f, IShellItem *i, IShellItem *t, LPCWSTR n) { (void)s; (void)f; (void)i; (void)t; (void)n; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_post_to(IFileOperationProgressSink *s, DWORD f, IShellItem *i, IShellItem *t, LPCWSTR n, HRESULT r, IShellItem *c) { (void)s; (void)f; (void)i; (void)t; (void)n; (void)r; (void)c; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_pre_new(IFileOperationProgressSink *s, DWORD f, IShellItem *t, LPCWSTR n) { (void)s; (void)f; (void)t; (void)n; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_post_new(IFileOperationProgressSink *s, DWORD f, IShellItem *t, LPCWSTR n, LPCWSTR m, DWORD a, HRESULT r, IShellItem *c) { (void)s; (void)f; (void)t; (void)n; (void)m; (void)a; (void)r; (void)c; return S_OK; }
static HRESULT STDMETHODCALLTYPE sink_progress(IFileOperationProgressSink *s, UINT a, UINT b) { (void)s; (void)a; (void)b; return S_OK; }

static HRESULT STDMETHODCALLTYPE sink_pre_delete(IFileOperationProgressSink *s, DWORD flags, IShellItem *item) {
    (void)item;
    if (flags & TSF_DELETE_RECYCLE_IF_POSSIBLE) return S_OK;
    ((Sink *)s)->refused = TRUE;
    return E_ABORT;
}
static HRESULT STDMETHODCALLTYPE sink_post_delete(IFileOperationProgressSink *s, DWORD flags, IShellItem *item, HRESULT result, IShellItem *in_bin) {
    (void)flags; (void)item; (void)in_bin;
    ((Sink *)s)->result = result;
    return S_OK;
}

static IFileOperationProgressSinkVtbl g_sink = {
    sink_query, sink_count, sink_count, sink_ok, sink_finish, sink_pre_rename, sink_post_rename,
    sink_pre_to, sink_post_to, sink_pre_to, sink_post_to, sink_pre_delete, sink_post_delete,
    sink_pre_new, sink_post_new, sink_progress, sink_ok, sink_ok, sink_ok,
};

// `refused` says that Windows wanted to delete the folder for good. If the checks above miss a case,
// FOF_WANTNUKEWARNING still makes Windows ask the user first.
HRESULT shinku_recycle(const wchar_t *path, BOOL *refused) {
    IFileOperation *op = NULL;
    IShellItem *item = NULL;
    Sink sink = { { &g_sink }, FALSE, S_OK };
    BOOL stopped = FALSE;
    HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    if (FAILED(hr)) return hr;
    hr = CoCreateInstance(&CLSID_FileOperation, NULL, CLSCTX_ALL, &IID_IFileOperation, (void **)&op);
    if (SUCCEEDED(hr)) hr = op->lpVtbl->SetOperationFlags(op, FOF_NO_UI | FOF_ALLOWUNDO | FOF_WANTNUKEWARNING | FOFX_ADDUNDORECORD | FOFX_RECYCLEONDELETE | FOFX_EARLYFAILURE);
    if (SUCCEEDED(hr)) hr = SHCreateItemFromParsingName(path, NULL, &IID_IShellItem, (void **)&item);
    if (SUCCEEDED(hr)) hr = op->lpVtbl->DeleteItem(op, item, &sink.face);
    if (SUCCEEDED(hr)) hr = op->lpVtbl->PerformOperations(op);
    if (op) op->lpVtbl->GetAnyOperationsAborted(op, &stopped);
    if (item) item->lpVtbl->Release(item);
    if (op) op->lpVtbl->Release(op);
    CoUninitialize();
    *refused = sink.refused;
    if (FAILED(sink.result)) return sink.result;
    return SUCCEEDED(hr) && stopped ? E_ABORT : hr;
}
