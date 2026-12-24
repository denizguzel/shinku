// Shinku's header is the title bar. This takes the caption off the UI library's window and
// answers for it: what is where comes from `shinku_title_hit` and the accessibility tree.
#include <windows.h>
#include <shellapi.h>
#include <objbase.h>
#include <uiautomation.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

#pragma comment(lib, "shell32.lib")

extern void *ui_win_hwnd_for_host(uint64_t host);
extern void *ui_win_a11y_root_for_host(uint64_t host);
extern uint64_t blood_ui_upload_external_pixels(uint64_t host, uint64_t slot, const uint8_t *pixels,
    uint64_t pixels_len, uint64_t w, uint64_t h, uint64_t row_bytes, uint64_t order);
extern int32_t shinku_title_hit(int32_t x, int32_t y, int32_t w, int32_t top, int32_t dpi, int32_t control);

static const GUID IID_Simple =
    { 0xD6DD68D1u, 0x86FDu, 0x4332u, { 0x86u, 0x66u, 0x9Au, 0xBEu, 0xDEu, 0xA2u, 0xD2u, 0x4Cu } };
static const GUID IID_FragmentRoot =
    { 0x620CE2A5u, 0xAB8Fu, 0x40A9u, { 0x86u, 0xCBu, 0xDEu, 0x3Cu, 0x75u, 0x59u, 0x9Bu, 0x58u } };

static uint64_t g_host;
static WNDPROC g_old;
static WPARAM g_pressed;   // the caption button under a held mouse button
static BOOL g_left;        // the UI has been told that the pointer is gone

// Windows moves and resizes the window, and shows its menu, in a loop of its own that returns when
// the user is done. That loop runs on this second stack, so that the app can draw a frame whenever
// a message lets it switch back.
static void *g_app, *g_loop;
static BOOL g_busy;        // the second stack has something to finish
static MSG g_task;         // what it was started for
static ULONGLONG g_drawn;  // when the app last had its turn, in performance counts
#define FRAME_TIMER 0x5348u

static BOOL is_button(WPARAM hit) { return hit == HTMINBUTTON || hit == HTMAXBUTTON || hit == HTCLOSE; }

static int frame_height(HWND hwnd) {
    UINT dpi = GetDpiForWindow(hwnd);
    return GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

// The caption glyphs, drawn here because only the window knows when maximize means restore.
// They go to the external texture slots that `caption_buttons` shows: minimize, maximize, close.
static void draw_glyphs(HWND hwnd) {
    static uint8_t px[32 * 32 * 4];
    float scale = (float)GetDpiForWindow(hwnd) / 96.0f;
    int n = (int)lroundf(10.0f * scale);
    if (n > 32) n = 32;
    int t = scale < 2.0f ? 1 : (int)scale;
    int k = 2 * t;
    for (int slot = 1; slot <= 3; slot++) {
        for (int y = 0; y < n; y++) {
            for (int x = 0; x < n; x++) {
                float a = 0.0f;
                if (slot == 1) {
                    a = y >= n / 2 && y < n / 2 + t;
                } else if (slot == 2 && !IsZoomed(hwnd)) {
                    a = x < t || y < t || x >= n - t || y >= n - t;
                } else if (slot == 2) {
                    int front = x < n - k && y >= k && (x < t || y < k + t || x >= n - k - t || y >= n - t);
                    int back = (y < t && x >= k) || (x >= n - t && y < n - k) ||
                               (x >= k && x < k + t && y < k) || (y >= n - k - t && y < n - k && x >= n - k);
                    a = front || back;
                } else {
                    float one = fabsf((float)(x - y)), two = fabsf((float)(x + y - (n - 1)));
                    float d = (one < two ? one : two) * 0.7071f;
                    a = 0.5f * (float)t + 0.5f - d;
                    a = a < 0.0f ? 0.0f : a > 1.0f ? 1.0f : a;
                }
                uint8_t *p = px + (size_t)(y * n + x) * 4;
                p[0] = 0xF4; p[1] = 0xEA; p[2] = 0xE4; p[3] = (uint8_t)(a * 255.0f);
            }
        }
        // Order 0 is RGBA.
        blood_ui_upload_external_pixels(g_host, (uint64_t)slot, px, (uint64_t)n * n * 4, n, n, (uint64_t)n * 4, 0);
    }
}

// Whether the UI has a button or a field at this screen point.
static BOOL over_control(POINT at) {
    IRawElementProviderSimple *root = (IRawElementProviderSimple *)ui_win_a11y_root_for_host(g_host);
    if (!root) return FALSE;
    BOOL found = FALSE;
    IRawElementProviderFragmentRoot *tree = NULL;
    if (SUCCEEDED(root->lpVtbl->QueryInterface(root, &IID_FragmentRoot, (void **)&tree))) {
        IRawElementProviderFragment *node = NULL;
        if (SUCCEEDED(tree->lpVtbl->ElementProviderFromPoint(tree, at.x, at.y, &node)) && node) {
            IRawElementProviderSimple *it = NULL;
            if (SUCCEEDED(node->lpVtbl->QueryInterface(node, &IID_Simple, (void **)&it))) {
                VARIANT type;
                VariantInit(&type);
                if (SUCCEEDED(it->lpVtbl->GetPropertyValue(it, UIA_ControlTypePropertyId, &type)) && type.vt == VT_I4) {
                    found = type.lVal == UIA_ButtonControlTypeId || type.lVal == UIA_EditControlTypeId ||
                            type.lVal == UIA_CheckBoxControlTypeId || type.lVal == UIA_ListItemControlTypeId;
                }
                VariantClear(&type);
                it->lpVtbl->Release(it);
            }
            node->lpVtbl->Release(node);
        }
        tree->lpVtbl->Release(tree);
    }
    root->lpVtbl->Release(root);
    return found;
}

static int32_t hit_at(HWND hwnd, POINT screen) {
    POINT at = screen;
    RECT client;
    ScreenToClient(hwnd, &at);
    GetClientRect(hwnd, &client);
    return shinku_title_hit(at.x, at.y, client.right, IsZoomed(hwnd) ? 0 : frame_height(hwnd),
        (int32_t)GetDpiForWindow(hwnd), over_control(screen));
}

// Windows sends no client messages over the caption buttons, so the hover styles need these.
static void point_ui(HWND hwnd, int x, int y) {
    CallWindowProcW(g_old, hwnd, WM_MOUSEMOVE, 0, MAKELPARAM(x, y));
}

static void forget_pointer(HWND hwnd) {
    POINT at;
    g_pressed = 0;
    if (!g_left && GetCursorPos(&at) && WindowFromPoint(at) != hwnd) {
        g_left = TRUE;
        point_ui(hwnd, -1, -1);
    }
}

// A maximized window that covers an auto-hidden taskbar's edge would keep it from coming up.
static void leave_taskbar_edge(HWND hwnd, RECT *r) {
    MONITORINFO mi = { .cbSize = sizeof(mi) };
    if (!GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mi)) return;
    for (UINT edge = ABE_LEFT; edge <= ABE_BOTTOM; edge++) {
        APPBARDATA bar = { .cbSize = sizeof(bar), .uEdge = edge, .rc = mi.rcMonitor };
        if (!SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &bar)) continue;
        if (edge == ABE_LEFT) r->left += 2;
        else if (edge == ABE_TOP) r->top += 2;
        else if (edge == ABE_RIGHT) r->right -= 2;
        else r->bottom -= 2;
    }
}

// The default handling shows this menu only for a caption of its own.
static void system_menu(HWND hwnd, LPARAM at) {
    HMENU menu = GetSystemMenu(hwnd, FALSE);
    BOOL zoomed = IsZoomed(hwnd);
    EnableMenuItem(menu, SC_RESTORE, zoomed ? MF_ENABLED : MF_GRAYED);
    EnableMenuItem(menu, SC_MAXIMIZE, zoomed ? MF_GRAYED : MF_ENABLED);
    EnableMenuItem(menu, SC_MOVE, zoomed ? MF_GRAYED : MF_ENABLED);
    EnableMenuItem(menu, SC_SIZE, zoomed ? MF_GRAYED : MF_ENABLED);
    SetMenuDefaultItem(menu, SC_CLOSE, FALSE);
    int command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, (short)LOWORD(at), (short)HIWORD(at), 0, hwnd, NULL);
    if (command) PostMessageW(hwnd, WM_SYSCOMMAND, (WPARAM)command, 0);
}

// Whether Windows answers this message with a loop of its own.
static BOOL has_loop(UINT msg, WPARAM wp) {
    WPARAM command = wp & 0xFFF0u;
    return (msg == WM_NCLBUTTONDOWN && !is_button(wp)) || (msg == WM_NCRBUTTONUP && wp == HTCAPTION) ||
           (msg == WM_SYSCOMMAND && (command == SC_MOVE || command == SC_SIZE || command == SC_KEYMENU || command == SC_MOUSEMENU));
}

static BOOL in_loop(void) { return g_busy && GetCurrentFiber() == g_loop; }

static ULONGLONG counts(void) {
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return (ULONGLONG)now.QuadPart;
}

// Lets the app draw, unless it did in the last 4 ms.
static void yield_frame(void) {
    LARGE_INTEGER second;
    QueryPerformanceFrequency(&second);
    if (!in_loop() || counts() - g_drawn < (ULONGLONG)second.QuadPart / 250u) return;
    SwitchToFiber(g_app);
}

static LRESULT CALLBACK title_wndproc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);

static void CALLBACK run_loops(void *unused) {
    (void)unused;
    for (;;) {
        SetTimer(g_task.hwnd, FRAME_TIMER, USER_TIMER_MINIMUM, NULL);
        // Without a move, Windows waits half a second for one before it lets any message through.
        if (g_task.message == WM_NCLBUTTONDOWN) {
            POINT at = { (short)LOWORD(g_task.lParam), (short)HIWORD(g_task.lParam) };
            ScreenToClient(g_task.hwnd, &at);
            PostMessageW(g_task.hwnd, WM_MOUSEMOVE, MK_LBUTTON, MAKELPARAM(at.x, at.y));
        }
        title_wndproc(g_task.hwnd, g_task.message, g_task.wParam, g_task.lParam);
        KillTimer(g_task.hwnd, FRAME_TIMER);
        g_busy = FALSE;
        SwitchToFiber(g_app);
    }
}

// Runs a loop of Windows until the next frame is due. Zero when there is none. Otherwise the messages
// belong to that loop, so the app must not read events, and this is the size of the client area in
// points: the width in the low half and the height in the high one.
uint32_t shinku_title_turn(void) {
    RECT client;
    if (!g_busy) return 0;
    SwitchToFiber(g_loop);
    g_drawn = counts();
    if (!g_busy || !GetClientRect(g_task.hwnd, &client)) return 0;
    float scale = (float)GetDpiForWindow(g_task.hwnd) / 96.0f;
    return (uint32_t)lroundf((float)client.right / scale) | (uint32_t)lroundf((float)client.bottom / scale) << 16;
}

static LRESULT CALLBACK title_wndproc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    // Full screen has no caption to take away.
    BOOL framed = (GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_CAPTION) == WS_CAPTION;
    if (g_loop && !g_busy && has_loop(msg, wp)) {
        g_task = (MSG){ .hwnd = hwnd, .message = msg, .wParam = wp, .lParam = lp };
        g_busy = TRUE;
        return 0;
    }
    switch (msg) {
        case WM_TIMER:
            if (wp == FRAME_TIMER) { yield_frame(); return 0; }
            break;
        case WM_WINDOWPOSCHANGED: {
            LRESULT result = CallWindowProcW(g_old, hwnd, msg, wp, lp);
            yield_frame();
            return result;
        }
        case WM_NCCALCSIZE:
            if (wp && framed) {
                RECT *r = &((NCCALCSIZE_PARAMS *)lp)->rgrc[0];
                LONG top = r->top;
                LRESULT result = CallWindowProcW(g_old, hwnd, msg, wp, lp);
                // The sides and the bottom keep their resize borders; the client gets the caption.
                r->top = top;
                if (IsZoomed(hwnd)) {
                    r->top += frame_height(hwnd);
                    leave_taskbar_edge(hwnd, r);
                }
                return result;
            }
            break;
        case WM_NCHITTEST: {
            POINT screen = { (short)LOWORD(lp), (short)HIWORD(lp) }, at = screen;
            RECT client;
            ScreenToClient(hwnd, &at);
            GetClientRect(hwnd, &client);
            if (framed && PtInRect(&client, at)) return hit_at(hwnd, screen);
            break;
        }
        case WM_GETMINMAXINFO: {
            LRESULT result = CallWindowProcW(g_old, hwnd, msg, wp, lp);
            RECT frame = { 0 };
            if (framed && AdjustWindowRectExForDpi(&frame, (DWORD)GetWindowLongPtrW(hwnd, GWL_STYLE), FALSE,
                    (DWORD)GetWindowLongPtrW(hwnd, GWL_EXSTYLE), GetDpiForWindow(hwnd))) {
                // The library counted a caption above the smallest client.
                ((MINMAXINFO *)lp)->ptMinTrackSize.y += frame.top;
            }
            return result;
        }
        case WM_NCMOUSEMOVE: {
            POINT at = { (short)LOWORD(lp), (short)HIWORD(lp) };
            ScreenToClient(hwnd, &at);
            g_left = FALSE;
            point_ui(hwnd, at.x, at.y);
            TRACKMOUSEEVENT leave = { .cbSize = sizeof(leave), .dwFlags = TME_LEAVE | TME_NONCLIENT, .hwndTrack = hwnd };
            TrackMouseEvent(&leave);
            break;
        }
        case WM_MOUSEMOVE:
            g_left = FALSE;
            break;
        case WM_MOUSELEAVE:
        case WM_NCMOUSELEAVE: {
            LRESULT result = CallWindowProcW(g_old, hwnd, msg, wp, lp);
            forget_pointer(hwnd);
            return result;
        }
        // The default handling of these would draw the old buttons over the header.
        case WM_NCLBUTTONDOWN:
        case WM_NCLBUTTONDBLCLK:
            g_pressed = is_button(wp) ? wp : 0;
            if (g_pressed) return 0;
            break;
        case WM_NCLBUTTONUP:
            if (is_button(wp)) {
                if (g_pressed == wp) {
                    WPARAM command = wp == HTMINBUTTON ? SC_MINIMIZE : wp == HTCLOSE ? SC_CLOSE
                        : IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE;
                    PostMessageW(hwnd, WM_SYSCOMMAND, command, lp);
                }
                g_pressed = 0;
                return 0;
            }
            break;
        case WM_NCRBUTTONUP:
            if (framed && wp == HTCAPTION) { system_menu(hwnd, lp); return 0; }
            break;
        case WM_SIZE:
            if (wp != SIZE_MINIMIZED) draw_glyphs(hwnd);
            break;
    }
    return CallWindowProcW(g_old, hwnd, msg, wp, lp);
}

void shinku_title_install(uint64_t host) {
    HWND hwnd = (HWND)ui_win_hwnd_for_host(host);
    if (!hwnd || g_old) return;
    g_host = host;
    g_app = IsThreadAFiber() ? GetCurrentFiber() : ConvertThreadToFiber(NULL);
    if (g_app) g_loop = CreateFiber(1024 * 1024, run_loops, NULL);
    g_old = (WNDPROC)SetWindowLongPtrW(hwnd, GWLP_WNDPROC, (LONG_PTR)title_wndproc);
    draw_glyphs(hwnd);
    SetWindowPos(hwnd, NULL, 0, 0, 0, 0, SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
}
