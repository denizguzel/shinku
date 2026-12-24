# Drives a window for tests without touching the user: the program runs on a desktop of its own that is
# never shown, so it takes no focus, and only posted messages reach it, never the real mouse or keys.
# Do not post SC_MOVE or a frame drag on a PC that is in use: Windows then moves the real pointer, even
# from here.
#   . tools/test/hidden-window.ps1
#   $w = Open-TestWindow dist/Shinku.exe 'C:\Windows'
#   $w.Hit(700, 20); $w.Click(700, 20); Save-Shot $w shot.png; $w.Close()
# Coordinates are pixels of the client area.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public sealed class TestWindow : IDisposable {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int L, T, R, B; public int W { get { return R - L; } } public int H { get { return B - T; } } }
    [StructLayout(LayoutKind.Sequential)] struct Point { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct Gui { public int Size, Flags; public IntPtr Active, Focus, Capture, Menu, Move, Caret; public Rect At; }
    [StructLayout(LayoutKind.Sequential)] struct Monitor { public int Size; public Rect All, Work; public int Flags; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup {
        public int Size; public string Reserved, Desktop, Title; public int X, Y, W, H, Cols, Rows, Fill, Flags; public short Show, More; public IntPtr Extra, In, Out, Err; }
    [StructLayout(LayoutKind.Sequential)] struct Started { public IntPtr Process, Thread; public int ProcessId, ThreadId; }
    [StructLayout(LayoutKind.Sequential)] struct Header { public int Size, W, H; public short Planes, Bits; public int Compression, ImageSize, XRes, YRes, Used, Important; }
    delegate bool EachWindow(IntPtr window, IntPtr data);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktopW(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
    [DllImport("user32.dll", SetLastError = true)] static extern bool SetThreadDesktop(IntPtr desktop);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll")] static extern bool EnumDesktopWindows(IntPtr desktop, EachWindow each, IntPtr data);
    [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr window, StringBuilder text, int size);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out Rect r);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window, out Rect r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr window, ref Point p);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr window, uint message, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeoutW(IntPtr window, uint message, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr result);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, uint flags);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr window, int how);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr window);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(int thread, ref Gui info);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
    [DllImport("user32.dll")] static extern bool GetMonitorInfoW(IntPtr monitor, ref Monitor info);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr window);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr window, IntPtr dc);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc, ref Header header, uint usage, out IntPtr bits, IntPtr section, uint offset);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr thing);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr thing);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessW(string app, StringBuilder line, IntPtr a, IntPtr b, bool inherit, uint flags, IntPtr env, string dir, ref Startup startup, out Started started);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);

    readonly BlockingQueue work = new BlockingQueue();
    readonly Thread thread;
    IntPtr desktop, window;
    int guiThread;
    public Process App;

    sealed class BlockingQueue {
        readonly Queue<Action> items = new Queue<Action>();
        public void Add(Action a) { lock (items) { items.Enqueue(a); System.Threading.Monitor.Pulse(items); } }
        public Action Take() { lock (items) { while (items.Count == 0) System.Threading.Monitor.Wait(items); return items.Dequeue(); } }
    }

    // Windows only lets a thread of the same desktop work with the window.
    T There<T>(Func<T> f) {
        T result = default(T); Exception error = null;
        using (var done = new ManualResetEvent(false)) {
            work.Add(delegate { try { result = f(); } catch (Exception e) { error = e; } finally { done.Set(); } });
            done.WaitOne();
        }
        if (error != null) throw new Exception(error.Message, error);
        return result;
    }

    public TestWindow(string exe, string arguments, int seconds) {
        string name = "shinku-test-" + Guid.NewGuid().ToString("N");
        desktop = CreateDesktopW(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
        if (desktop == IntPtr.Zero) throw new Win32Exception();
        thread = new Thread(delegate() { for (;;) { Action a = work.Take(); if (a == null) return; a(); } });
        thread.IsBackground = true; thread.Start();
        There(delegate {
            SetThreadDpiAwarenessContext((IntPtr)(-4));
            if (!SetThreadDesktop(desktop)) throw new Win32Exception();
            return 0;
        });
        var startup = new Startup(); startup.Size = Marshal.SizeOf(typeof(Startup)); startup.Desktop = name;
        Started started;
        var line = new StringBuilder("\"" + exe + "\" " + arguments);
        if (!CreateProcessW(exe, line, IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, null, ref startup, out started)) throw new Win32Exception();
        App = Process.GetProcessById(started.ProcessId);
        IntPtr keep = App.Handle; // or the exit code is lost
        CloseHandle(started.Process); CloseHandle(started.Thread);
        var clock = Stopwatch.StartNew();
        while (window == IntPtr.Zero) {
            if (App.HasExited) throw new Exception("The program ended with " + App.ExitCode);
            if (clock.Elapsed.TotalSeconds > seconds) { App.Kill(); throw new Exception("No window after " + seconds + " s"); }
            Thread.Sleep(20);
            There(delegate {
                EnumDesktopWindows(desktop, delegate(IntPtr w, IntPtr d) {
                    int process; int t = GetWindowThreadProcessId(w, out process);
                    if (process == App.Id && IsWindowVisible(w) && GetWindowTextW(w, new StringBuilder(64), 64) > 0) { window = w; guiThread = t; return false; }
                    return true;
                }, IntPtr.Zero);
                return 0;
            });
        }
    }

    static IntPtr Pair(int x, int y) { return (IntPtr)((y & 0xffff) << 16 | (x & 0xffff)); }
    IntPtr OnScreen(int x, int y) { var p = new Point(); p.X = x; p.Y = y; ClientToScreen(window, ref p); return Pair(p.X, p.Y); }

    public string Title { get { return There(delegate { var b = new StringBuilder(256); GetWindowTextW(window, b, 256); return b.ToString(); }); } }
    public Rect Frame { get { return There(delegate { Rect r; GetWindowRect(window, out r); return r; }); } }
    public Rect Client { get { return There(delegate { Rect r; GetClientRect(window, out r); var p = new Point(); ClientToScreen(window, ref p); r.L += p.X; r.R += p.X; r.T += p.Y; r.B += p.Y; return r; }); } }
    public Rect WorkArea { get { return There(delegate { var m = new Monitor(); m.Size = Marshal.SizeOf(typeof(Monitor)); GetMonitorInfoW(MonitorFromWindow(window, 2), ref m); return m.Work; }); } }
    public double Scale { get { return There(delegate { return GetDpiForWindow(window) / 96.0; }); } }
    public bool Maximized { get { return There(delegate { return IsZoomed(window); }); } }
    public bool Minimized { get { return There(delegate { return IsIconic(window); }); } }
    // Whether Windows is in its loop for moving, sizing or a menu.
    public bool Moving { get { return (Flags() & 2) != 0; } }
    public bool InMenu { get { return (Flags() & 4) != 0; } }
    int Flags() { return There(delegate { var g = new Gui(); g.Size = Marshal.SizeOf(typeof(Gui)); GetGUIThreadInfo(guiThread, ref g); return g.Flags; }); }

    public void Post(uint message, long w, long l) { There(delegate { return PostMessageW(window, message, (IntPtr)w, (IntPtr)l); }); }
    public void Restore() { There(delegate { return ShowWindow(window, 9); }); }
    public void Resize(int w, int h) { There(delegate { return SetWindowPos(window, IntPtr.Zero, 0, 0, w, h, 0x16); }); }
    // The answer to WM_NCHITTEST. Throws when the window does not respond.
    public int Hit(int x, int y) {
        return There(delegate {
            IntPtr result;
            if (SendMessageTimeoutW(window, 0x84, IntPtr.Zero, OnScreen(x, y), 2, 5000, out result) == IntPtr.Zero) throw new Exception("The window does not respond");
            return (int)result;
        });
    }
    // Presses and releases the left button, on the frame or in the client area as Windows would.
    public void Click(int x, int y, bool twice) {
        int hit = Hit(x, y);
        There(delegate {
            IntPtr at = hit == 1 ? Pair(x, y) : OnScreen(x, y); IntPtr code = (IntPtr)(hit == 1 ? 1 : hit);
            uint down = hit == 1 ? 0x201u : 0xA1u;
            if (hit == 1) PostMessageW(window, 0x200, IntPtr.Zero, at);
            PostMessageW(window, down, code, at); PostMessageW(window, down + 1, hit == 1 ? IntPtr.Zero : code, at);
            if (twice) { PostMessageW(window, down + 2, code, at); PostMessageW(window, down + 1, hit == 1 ? IntPtr.Zero : code, at); }
            return 0;
        });
    }
    public void Click(int x, int y) { Click(x, y, false); }

    // The client area as rows of BGRA from the top.
    public byte[] Pixels(out int width, out int height) {
        int w = 0, h = 0;
        byte[] all = There(delegate {
            Rect r; GetClientRect(window, out r); w = r.R; h = r.B;
            var head = new Header(); head.Size = 40; head.W = w; head.H = -h; head.Planes = 1; head.Bits = 32;
            IntPtr screen = GetDC(IntPtr.Zero), dc = CreateCompatibleDC(screen), bits;
            IntPtr image = CreateDIBSection(dc, ref head, 0, out bits, IntPtr.Zero, 0), old = SelectObject(dc, image);
            PrintWindow(window, dc, 3); // only the client area, with what the GPU drew
            var b = new byte[w * h * 4]; Marshal.Copy(bits, b, 0, b.Length);
            SelectObject(dc, old); DeleteObject(image); DeleteDC(dc); ReleaseDC(IntPtr.Zero, screen);
            return b;
        });
        width = w; height = h;
        return all;
    }

    // Counts different pictures among `count`, taken `ms` apart.
    public int Pictures(int count, int ms) {
        var seen = new HashSet<string>();
        using (var sha = System.Security.Cryptography.SHA256.Create())
            for (int i = 0; i < count; i++) { int w, h; seen.Add(Convert.ToBase64String(sha.ComputeHash(Pixels(out w, out h)))); Thread.Sleep(ms); }
        return seen.Count;
    }

    // How many pixels of an area are light, as text and icons are.
    public int Light(int x, int y, int w, int h) {
        int width, height, n = 0;
        byte[] p = Pixels(out width, out height);
        for (int j = Math.Max(0, y); j < Math.Min(height, y + h); j++)
            for (int i = Math.Max(0, x); i < Math.Min(width, x + w); i++) {
                int at = (j * width + i) * 4;
                if (p[at] > 150 && p[at + 1] > 150 && p[at + 2] > 150) n++;
            }
        return n;
    }

    // Closes the window as the user would, and returns the exit code.
    public int Close() {
        Post(0x10, 0, 0);
        bool ended = App.WaitForExit(15000);
        int code = ended ? App.ExitCode : -1;
        Dispose();
        if (!ended) throw new Exception("The window did not close");
        return code;
    }
    public void Dispose() {
        if (App != null && !App.HasExited) App.Kill();
        if (desktop != IntPtr.Zero) { work.Add(null); thread.Join(2000); CloseDesktop(desktop); desktop = IntPtr.Zero; }
    }
}
'@

function Open-TestWindow([string]$Exe, [string]$Arguments = '', [int]$Seconds = 30) {
    New-Object TestWindow((Resolve-Path -LiteralPath $Exe).ProviderPath, $Arguments, $Seconds)
}

function Save-Shot([TestWindow]$Window, [string]$Path) {
    Add-Type -AssemblyName System.Drawing
    $w = 0; $h = 0
    $pixels = $Window.Pixels([ref]$w, [ref]$h)
    $image = New-Object Drawing.Bitmap($w, $h, [Drawing.Imaging.PixelFormat]::Format32bppRgb)
    $area = New-Object Drawing.Rectangle(0, 0, $w, $h)
    $data = $image.LockBits($area, 'WriteOnly', $image.PixelFormat)
    [Runtime.InteropServices.Marshal]::Copy($pixels, 0, $data.Scan0, $pixels.Length)
    $image.UnlockBits($data)
    $image.Save($Path, [Drawing.Imaging.ImageFormat]::Png)
    $image.Dispose()
}
