// Calls src/system/remove.c for tools/test/removal.ps1: removal.exe PATH bin|forever|wrong|check
// `check` only asks whether Shinku would protect the folder, and prints 1 or 0.
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <wchar.h>

int32_t shinku_remove(const uint16_t *path, uint64_t id, uint32_t forever);
BOOL shinku_protected(const wchar_t *path);

int wmain(int argc, wchar_t **argv) {
    if (argc != 3) return 1;
    if (!wcscmp(argv[2], L"check")) { printf("%d\n", shinku_protected(argv[1])); return 0; }
    BOOL forever = wcscmp(argv[2], L"bin") != 0, wrong = !wcscmp(argv[2], L"wrong");
    if (forever && !wrong && wcscmp(argv[2], L"forever")) return 1;
    BY_HANDLE_FILE_INFORMATION info = {0};
    HANDLE h = CreateFileW(argv[1], FILE_READ_ATTRIBUTES, 7, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h != INVALID_HANDLE_VALUE) { GetFileInformationByHandle(h, &info); CloseHandle(h); }
    uint64_t id = ((uint64_t)info.nFileIndexHigh << 32) | info.nFileIndexLow;
    printf("%d\n", shinku_remove((const uint16_t *)argv[1], wrong ? id + 1 : id, forever));
    return 0;
}
