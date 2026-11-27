#requires -Version 5.1
<#
.SYNOPSIS
  Makes the Windows taskbar step aside for a borderless window that covers part of it.

.DESCRIPTION
  Windows hides the taskbar behind a window only when that window covers the whole monitor. A borderless game or
  video that fills the full height but not the full width, such as a 16:9 game in the middle of a 32:9 monitor,
  gets the taskbar drawn over its bottom edge.

  taskbar-yield watches the focused window. When it is borderless and covers the taskbar's full thickness, the
  script marks it as a full-screen window with the shell's own ITaskbarList2::MarkFullscreenWindow call. From then
  on Windows treats it as it treats any full-screen window: the taskbar goes behind it while it has focus, and
  comes back when focus moves to another window or to the Start menu.

.PARAMETER Action
  run        Watch in this console until Ctrl+C. The default.
  install    Copy the script to %LOCALAPPDATA%\taskbar-yield, start it hidden now and at every sign-in.
  uninstall  Stop it, remove the sign-in entry and the installed copy.
  start      Start the installed copy hidden.
  stop       Stop the running instance. Windows it marked are unmarked.
  status     Say whether it runs, whether it starts at sign-in, and show the last log lines.

.PARAMETER Exclude
  Process names, without .exe, that are never marked. Stored by install.

.PARAMETER IncludeCaptioned
  Also mark windows that have a title bar. Stored by install.

.PARAMETER LogPath
  Append what is marked and unmarked to this file. install sets it to the installed folder.

.EXAMPLE
  .\taskbar-yield.ps1 install

.EXAMPLE
  .\taskbar-yield.ps1 install -Exclude Discord,Spotify

.LINK
  https://github.com/serionist/taskbar-yield
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('run', 'install', 'uninstall', 'start', 'stop', 'status', 'load')]
  [string]$Action = 'run',

  [string[]]$Exclude = @(),

  [switch]$IncludeCaptioned,

  [string]$LogPath
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$Name = 'taskbar-yield'
$Version = '0.1.1'
$InstallDir = Join-Path $env:LOCALAPPDATA $Name
$InstalledScript = Join-Path $InstallDir "$Name.ps1"
$InstalledLog = Join-Path $InstallDir "$Name.log"
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

# With -File, PowerShell passes "-Exclude a,b" as one string.
$Exclude = @($Exclude | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$Source = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace TaskbarYield
{
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect
    {
        public int Left, Top, Right, Bottom;

        public Rect(int left, int top, int right, int bottom)
        {
            Left = left; Top = top; Right = right; Bottom = bottom;
        }

        public int Width { get { return Right - Left; } }
        public int Height { get { return Bottom - Top; } }

        public static Rect Intersect(Rect a, Rect b)
        {
            return new Rect(Math.Max(a.Left, b.Left), Math.Max(a.Top, b.Top),
                            Math.Min(a.Right, b.Right), Math.Min(a.Bottom, b.Bottom));
        }

        public override string ToString()
        {
            return string.Format("{0},{1} {2}x{3}", Left, Top, Width, Height);
        }
    }

    /// <summary>The decision, kept free of Win32 calls so that it can be tested.</summary>
    public static class Rules
    {
        /// <summary>Shortest stretch of taskbar, in pixels, a window must cover.</summary>
        public const int MinSpan = 100;

        /// <summary>Thinnest taskbar, in pixels, taken as shown. An auto-hidden taskbar leaves about two.</summary>
        public const int MinThickness = 8;

        public static bool ShouldYield(Rect window, Rect taskbar, Rect monitor, bool hasCaption, bool includeCaptioned)
        {
            if (hasCaption && !includeCaptioned) return false;

            // Windows already puts the taskbar behind a window that covers the whole monitor.
            if (window.Left <= monitor.Left && window.Top <= monitor.Top &&
                window.Right >= monitor.Right && window.Bottom >= monitor.Bottom) return false;

            Rect bar = Rect.Intersect(taskbar, monitor);
            if (bar.Width <= 0 || bar.Height <= 0) return false;

            bool horizontal = bar.Width >= bar.Height;
            int thickness = horizontal ? bar.Height : bar.Width;
            if (thickness < MinThickness) return false;

            Rect covered = Rect.Intersect(window, bar);
            if (covered.Width <= 0 || covered.Height <= 0) return false;

            int coveredThickness = horizontal ? covered.Height : covered.Width;
            int coveredSpan = horizontal ? covered.Width : covered.Height;
            return coveredThickness >= thickness && coveredSpan >= MinSpan;
        }
    }

    public sealed class Options
    {
        public string[] Exclude = new string[0];
        public bool IncludeCaptioned;
        public string LogPath;
        public bool LogToConsole;
    }

    [ComImport, Guid("602D4995-B13A-429b-A66E-1935E44F4317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface ITaskbarList2
    {
        [PreserveSig] int HrInit();
        [PreserveSig] int AddTab(IntPtr hwnd);
        [PreserveSig] int DeleteTab(IntPtr hwnd);
        [PreserveSig] int ActivateTab(IntPtr hwnd);
        [PreserveSig] int SetActiveAlt(IntPtr hwnd);
        [PreserveSig] int MarkFullscreenWindow(IntPtr hwnd, [MarshalAs(UnmanagedType.Bool)] bool fullscreen);
    }

    [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090"), ClassInterface(ClassInterfaceType.None)]
    internal class TaskbarList { }

    public static class Engine
    {
        public const string StopEventName = @"Local\taskbar-yield.stop";
        public const string InstanceName = @"Local\taskbar-yield.instance";

        private const uint EVENT_SYSTEM_FOREGROUND = 0x0003;
        private const uint WINEVENT_OUTOFCONTEXT = 0x0000;
        private const uint WINEVENT_SKIPOWNPROCESS = 0x0002;
        private const int GWL_STYLE = -16;
        private const int GWL_EXSTYLE = -20;
        private const long WS_CAPTION = 0x00C00000L;
        private const long WS_CHILD = 0x40000000L;
        private const long WS_EX_TOPMOST = 0x00000008L;
        private const long WS_EX_TOOLWINDOW = 0x00000080L;
        private const long WS_EX_APPWINDOW = 0x00040000L;
        private const uint GW_OWNER = 4;
        private const uint MONITOR_DEFAULTTONEAREST = 2;
        private const int DWMWA_EXTENDED_FRAME_BOUNDS = 9;
        private const int DWMWA_CLOAKED = 14;
        private const uint QS_ALLINPUT = 0x04FF;
        private const uint MWMO_INPUTAVAILABLE = 0x0004;
        private const uint PM_REMOVE = 0x0001;
        private const uint WAIT_TIMEOUT = 258;
        private const int TickMilliseconds = 1000;
        private const int SettleMilliseconds = 700;
        private const int MaxRepeats = 5;

        private delegate void WinEventProc(IntPtr hook, uint evt, IntPtr hwnd, int idObject, int idChild,
                                           uint thread, uint time);

        [StructLayout(LayoutKind.Sequential)]
        private struct MONITORINFO { public int cbSize; public Rect rcMonitor; public Rect rcWork; public uint dwFlags; }

        [StructLayout(LayoutKind.Sequential)]
        private struct MSG
        {
            public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam;
            public uint time; public int x; public int y;
        }

        [DllImport("user32.dll")] private static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint tid, uint flags);
        [DllImport("user32.dll")] private static extern bool UnhookWinEvent(IntPtr hook);
        [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] private static extern bool IsWindow(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr hwnd, uint cmd);
        [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hwnd, out Rect rect);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] private static extern IntPtr GetWindowLongPtr64(IntPtr hwnd, int index);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetWindowLong32(IntPtr hwnd, int index);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, StringBuilder text, int max);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
        [DllImport("user32.dll")] private static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint flags);
        [DllImport("user32.dll")] private static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);
        [DllImport("user32.dll")] private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll")] private static extern uint MsgWaitForMultipleObjectsEx(uint count, IntPtr[] handles, uint ms, uint wakeMask, uint flags);
        [DllImport("user32.dll")] private static extern bool PeekMessage(out MSG msg, IntPtr hwnd, uint min, uint max, uint remove);
        [DllImport("user32.dll")] private static extern bool TranslateMessage(ref MSG msg);
        [DllImport("user32.dll")] private static extern IntPtr DispatchMessage(ref MSG msg);
        [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out Rect value, int size);
        [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out int value, int size);

        private static readonly string[] ShellClasses =
        {
            "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "Progman", "WorkerW", "Windows.UI.Core.CoreWindow",
            "XamlExplorerHostIslandWindow", "MultitaskingViewFrame", "ForegroundStaging"
        };

        private static readonly HashSet<IntPtr> Marked = new HashSet<IntPtr>();
        private static readonly Dictionary<IntPtr, int> LastMarked = new Dictionary<IntPtr, int>();
        private static readonly Dictionary<IntPtr, int> Repeats = new Dictionary<IntPtr, int>();
        private static readonly IntPtr[] WaitHandles = new IntPtr[1];
        private static Options _options;
        private static ITaskbarList2 _taskbar;
        private static WinEventProc _proc;     // held so that the delegate is not collected while hooked
        private static IntPtr _hook;
        private static Mutex _instance;
        private static EventWaitHandle _stop;
        private static int _lastTick;

        /// <summary>True when an instance runs in this session.</summary>
        public static bool IsRunning()
        {
            Mutex existing;
            if (!Mutex.TryOpenExisting(InstanceName, out existing)) return false;
            existing.Dispose();
            return true;
        }

        /// <summary>Asks the running instance to stop. False when none runs.</summary>
        public static bool SignalStop()
        {
            EventWaitHandle stop;
            if (!EventWaitHandle.TryOpenExisting(StopEventName, out stop)) return false;
            stop.Set();
            stop.Dispose();
            return true;
        }

        /// <summary>Starts watching on the calling thread. False when another instance already runs.</summary>
        public static bool Start(Options options)
        {
            bool created;
            _instance = new Mutex(false, InstanceName, out created);
            if (!created)
            {
                _instance.Dispose();
                _instance = null;
                return false;
            }

            _options = options ?? new Options();
            _stop = new EventWaitHandle(false, EventResetMode.ManualReset, StopEventName);
            WaitHandles[0] = _stop.SafeWaitHandle.DangerousGetHandle();

            // Per-monitor DPI awareness, so that every rectangle is in physical pixels. Windows 10 1607 and later.
            try { SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch (EntryPointNotFoundException) { }

            _taskbar = (ITaskbarList2)new TaskbarList();
            int hr = _taskbar.HrInit();
            if (hr < 0) throw new COMException("ITaskbarList2::HrInit failed", hr);

            _proc = OnForegroundChanged;
            _hook = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, IntPtr.Zero, _proc, 0, 0,
                                    WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
            if (_hook == IntPtr.Zero) throw new InvalidOperationException("SetWinEventHook failed");

            // Ctrl+C in a console run asks for the same clean stop as the stop command.
            Console.CancelKeyPress += OnCancelKeyPress;

            _lastTick = Environment.TickCount;
            Log("started" + (_options.IncludeCaptioned ? ", captioned windows included" : "") +
                (_options.Exclude.Length > 0 ? ", excluding " + string.Join(", ", _options.Exclude) : ""));
            Consider(GetForegroundWindow());
            return true;
        }

        /// <summary>Handles events for up to the given time. True when a stop was asked for.</summary>
        public static bool Pump(int milliseconds)
        {
            int end = Environment.TickCount + milliseconds;
            while (true)
            {
                int left = unchecked(end - Environment.TickCount);
                if (left < 0) left = 0;
                uint result = MsgWaitForMultipleObjectsEx(1, WaitHandles, (uint)left, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
                if (result == 0) return true;
                if (result == 1)
                {
                    MSG msg;
                    while (PeekMessage(out msg, IntPtr.Zero, 0, 0, PM_REMOVE))
                    {
                        TranslateMessage(ref msg);
                        DispatchMessage(ref msg);
                    }
                }
                if (unchecked(Environment.TickCount - _lastTick) >= TickMilliseconds)
                {
                    _lastTick = Environment.TickCount;
                    Tick();
                }
                if (result == WAIT_TIMEOUT || left == 0) return false;
            }
        }

        /// <summary>Stops watching and unmarks every window this instance marked.</summary>
        public static void Shutdown()
        {
            Console.CancelKeyPress -= OnCancelKeyPress;
            if (_hook != IntPtr.Zero) { UnhookWinEvent(_hook); _hook = IntPtr.Zero; }
            foreach (IntPtr hwnd in new List<IntPtr>(Marked)) Unmark(hwnd, "stopping");
            if (_instance != null) Log("stopped");
            if (_stop != null) { _stop.Dispose(); _stop = null; }
            if (_instance != null) { _instance.Dispose(); _instance = null; }
            _taskbar = null;
        }

        private static void OnCancelKeyPress(object sender, ConsoleCancelEventArgs e)
        {
            EventWaitHandle stop = _stop;
            if (stop == null) return;
            e.Cancel = true;
            try { stop.Set(); } catch (ObjectDisposedException) { }
        }

        private static void OnForegroundChanged(IntPtr hook, uint evt, IntPtr hwnd, int idObject, int idChild,
                                                uint thread, uint time)
        {
            if (idObject != 0) return;
            try { Consider(hwnd); }
            catch (Exception e) { Log("error: " + e.Message); }
        }

        // A game often takes focus first and its final size a moment later, so the focused window is looked at
        // again on every tick. Marked windows that moved away, shrank or closed are unmarked.
        private static void Tick()
        {
            try
            {
                foreach (IntPtr hwnd in new List<IntPtr>(Marked))
                {
                    if (!IsWindow(hwnd)) { Forget(hwnd); continue; }
                    if (!Qualifies(hwnd)) Unmark(hwnd, "no longer covers the taskbar");
                }
                IntPtr focused = GetForegroundWindow();
                Consider(focused);
                Reassert(focused);
            }
            catch (Exception e) { Log("error: " + e.Message); }
        }

        private static void Consider(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero || Marked.Contains(hwnd) || !Qualifies(hwnd)) return;
            int hr = _taskbar.MarkFullscreenWindow(hwnd, true);
            if (hr < 0)
            {
                Log(string.Format("could not mark {0}: 0x{1:X8}", Describe(hwnd), hr));
                return;
            }
            Marked.Add(hwnd);
            LastMarked[hwnd] = Environment.TickCount;
            Log("marked " + Describe(hwnd));
        }

        // Windows can drop a mark, for one when a game hides and shows its window while it loads. While a marked
        // window has focus the taskbar it covers must not be always-on-top; if it still is, the mark is made
        // again, up to MaxRepeats times in a row.
        private static void Reassert(IntPtr hwnd)
        {
            if (!Marked.Contains(hwnd)) return;
            int last;
            if (LastMarked.TryGetValue(hwnd, out last) &&
                unchecked(Environment.TickCount - last) < SettleMilliseconds) return;

            IntPtr bar = CoveredTaskbar(hwnd);
            if (bar == IntPtr.Zero) return;
            if ((GetWindowLong(bar, GWL_EXSTYLE) & WS_EX_TOPMOST) == 0)
            {
                Repeats.Remove(hwnd);
                return;
            }

            int repeats;
            Repeats.TryGetValue(hwnd, out repeats);
            if (repeats >= MaxRepeats) return;
            _taskbar.MarkFullscreenWindow(hwnd, true);
            LastMarked[hwnd] = Environment.TickCount;
            Repeats[hwnd] = repeats + 1;
            Log("marked again " + Describe(hwnd) +
                (repeats + 1 == MaxRepeats ? ", for the last time until Windows acts on the mark" : ""));
        }

        private static void Unmark(IntPtr hwnd, string reason)
        {
            Forget(hwnd);
            if (!IsWindow(hwnd)) return;
            _taskbar.MarkFullscreenWindow(hwnd, false);
            Log("unmarked " + Describe(hwnd) + " (" + reason + ")");
        }

        private static void Forget(IntPtr hwnd)
        {
            Marked.Remove(hwnd);
            LastMarked.Remove(hwnd);
            Repeats.Remove(hwnd);
        }

        private static bool Qualifies(IntPtr hwnd)
        {
            return CoveredTaskbar(hwnd) != IntPtr.Zero;
        }

        // The taskbar that a qualifying window covers, or zero when the window does not qualify.
        private static IntPtr CoveredTaskbar(IntPtr hwnd)
        {
            if (!IsWindowVisible(hwnd) || IsIconic(hwnd)) return IntPtr.Zero;

            long style = GetWindowLong(hwnd, GWL_STYLE);
            long exStyle = GetWindowLong(hwnd, GWL_EXSTYLE);
            if ((style & WS_CHILD) != 0) return IntPtr.Zero;
            if (GetWindow(hwnd, GW_OWNER) != IntPtr.Zero) return IntPtr.Zero;
            if ((exStyle & WS_EX_TOOLWINDOW) != 0 && (exStyle & WS_EX_APPWINDOW) == 0) return IntPtr.Zero;
            if (Array.IndexOf(ShellClasses, ClassName(hwnd)) >= 0) return IntPtr.Zero;

            int cloaked;
            if (DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, out cloaked, sizeof(int)) == 0 && cloaked != 0)
                return IntPtr.Zero;

            bool hasCaption = (style & WS_CAPTION) == WS_CAPTION;
            Rect window = FrameRect(hwnd);
            IntPtr monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
            MONITORINFO info = new MONITORINFO();
            info.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
            if (!GetMonitorInfo(monitor, ref info)) return IntPtr.Zero;

            IntPtr covered = IntPtr.Zero;
            foreach (IntPtr bar in Taskbars())
            {
                if (!IsWindowVisible(bar) || MonitorFromWindow(bar, MONITOR_DEFAULTTONEAREST) != monitor) continue;
                Rect barRect;
                if (!GetWindowRect(bar, out barRect)) continue;
                if (Rules.ShouldYield(window, barRect, info.rcMonitor, hasCaption, _options.IncludeCaptioned))
                {
                    covered = bar;
                    break;
                }
            }
            if (covered == IntPtr.Zero) return IntPtr.Zero;

            // The process name is only looked up when there is an exclude list.
            if (_options.Exclude.Length > 0)
            {
                string process = ProcessName(hwnd);
                foreach (string name in _options.Exclude)
                {
                    if (string.Equals(name, process, StringComparison.OrdinalIgnoreCase)) return IntPtr.Zero;
                }
            }
            return covered;
        }

        private static IEnumerable<IntPtr> Taskbars()
        {
            foreach (string cls in new[] { "Shell_TrayWnd", "Shell_SecondaryTrayWnd" })
            {
                IntPtr bar = IntPtr.Zero;
                while ((bar = FindWindowEx(IntPtr.Zero, bar, cls, null)) != IntPtr.Zero) yield return bar;
            }
        }

        // The visible frame, without the invisible resize border that GetWindowRect includes.
        private static Rect FrameRect(IntPtr hwnd)
        {
            Rect rect;
            if (DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, out rect, Marshal.SizeOf(typeof(Rect))) == 0)
                return rect;
            GetWindowRect(hwnd, out rect);
            return rect;
        }

        private static long GetWindowLong(IntPtr hwnd, int index)
        {
            return IntPtr.Size == 8 ? GetWindowLongPtr64(hwnd, index).ToInt64() : GetWindowLong32(hwnd, index);
        }

        private static string ClassName(IntPtr hwnd)
        {
            StringBuilder text = new StringBuilder(256);
            GetClassName(hwnd, text, text.Capacity);
            return text.ToString();
        }

        private static string ProcessName(IntPtr hwnd)
        {
            uint pid;
            GetWindowThreadProcessId(hwnd, out pid);
            try { using (Process process = Process.GetProcessById((int)pid)) return process.ProcessName; }
            catch (ArgumentException) { return ""; }
            catch (InvalidOperationException) { return ""; }
        }

        private static string Describe(IntPtr hwnd)
        {
            StringBuilder title = new StringBuilder(128);
            GetWindowText(hwnd, title, title.Capacity);
            return string.Format("\"{0}\" [{1}] at {2}", title, ClassName(hwnd), FrameRect(hwnd));
        }

        private static void Log(string message)
        {
            string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + message;
            if (_options == null) return;
            if (_options.LogToConsole) Console.WriteLine(line);
            if (string.IsNullOrEmpty(_options.LogPath)) return;
            try { File.AppendAllText(_options.LogPath, line + Environment.NewLine); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
'@

function Import-Engine {
  if (-not ('TaskbarYield.Engine' -as [type])) {
    Add-Type -TypeDefinition $Source -Language CSharp
  }
}

# The command line of a hidden instance. conhost --headless gives PowerShell a console that is never shown.
function Get-BackgroundArgument {
  param([string]$Script, [string]$Log)
  $arguments = @('--headless', 'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Script`"",
    'run', '-LogPath', "`"$Log`"")
  if ($IncludeCaptioned) { $arguments += '-IncludeCaptioned' }
  if ($Exclude.Count -gt 0) { $arguments += @('-Exclude', "`"$($Exclude -join ',')`"") }
  return $arguments
}

function Start-Background {
  if (-not (Test-Path -LiteralPath $InstalledScript)) {
    throw "Not installed. Run '$Name.ps1 install' first."
  }
  Import-Engine
  if ([TaskbarYield.Engine]::IsRunning()) {
    Write-Output "$Name is already running."
    return
  }
  # The log starts again when it has grown past 512 KB.
  if ((Test-Path -LiteralPath $InstalledLog) -and (Get-Item -LiteralPath $InstalledLog).Length -gt 512KB) {
    Remove-Item -LiteralPath $InstalledLog
  }
  $arguments = Get-BackgroundArgument -Script $InstalledScript -Log $InstalledLog
  Start-Process -FilePath 'conhost.exe' -ArgumentList $arguments -WindowStyle Hidden
  foreach ($attempt in 1..30) {
    if ([TaskbarYield.Engine]::IsRunning()) { break }
    Start-Sleep -Milliseconds 200
  }
  if ([TaskbarYield.Engine]::IsRunning()) { Write-Output "$Name is running." }
  else { Write-Warning "$Name did not start. See $InstalledLog." }
}

function Stop-Background {
  Import-Engine
  if (-not [TaskbarYield.Engine]::SignalStop()) {
    Write-Output "$Name is not running."
    return
  }
  foreach ($attempt in 1..30) {
    if (-not [TaskbarYield.Engine]::IsRunning()) { break }
    Start-Sleep -Milliseconds 200
  }
  if ([TaskbarYield.Engine]::IsRunning()) { Write-Warning "$Name is still stopping." }
  else { Write-Output "$Name stopped." }
}

switch ($Action) {
  'load' {
    Import-Engine
  }

  'run' {
    Import-Engine
    $options = New-Object TaskbarYield.Options
    $options.Exclude = [string[]]$Exclude
    $options.IncludeCaptioned = [bool]$IncludeCaptioned
    $options.LogPath = $LogPath
    $options.LogToConsole = -not $LogPath
    try {
      if (-not [TaskbarYield.Engine]::Start($options)) {
        Write-Warning "$Name is already running. Stop it with '$Name.ps1 stop'."
        exit 1
      }
      while (-not [TaskbarYield.Engine]::Pump(500)) { }
    }
    finally {
      [TaskbarYield.Engine]::Shutdown()
    }
  }

  'install' {
    Stop-Background | Out-Null
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    if ($PSCommandPath -ne $InstalledScript) {
      Copy-Item -LiteralPath $PSCommandPath -Destination $InstalledScript -Force
    }
    $arguments = Get-BackgroundArgument -Script $InstalledScript -Log $InstalledLog
    Set-ItemProperty -Path $RunKey -Name $Name -Value ("conhost.exe " + ($arguments -join ' '))
    Write-Output "Installed $Name $Version to $InstallDir. It starts at every sign-in."
    Start-Background
  }

  'uninstall' {
    Stop-Background
    if (Get-ItemProperty -Path $RunKey -Name $Name -ErrorAction SilentlyContinue) {
      Remove-ItemProperty -Path $RunKey -Name $Name
    }
    foreach ($file in @($InstalledScript, $InstalledLog)) {
      if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force }
    }
    if ((Test-Path -LiteralPath $InstallDir) -and -not (Get-ChildItem -LiteralPath $InstallDir -Force)) {
      Remove-Item -LiteralPath $InstallDir
    }
    Write-Output "Uninstalled $Name."
  }

  'start' {
    Start-Background
  }

  'stop' {
    Stop-Background
  }

  'status' {
    Import-Engine
    $running = [TaskbarYield.Engine]::IsRunning()
    $entry = Get-ItemProperty -Path $RunKey -Name $Name -ErrorAction SilentlyContinue
    Write-Output ("{0} {1}" -f $Name, $Version)
    Write-Output ("Running:            {0}" -f $(if ($running) { 'yes' } else { 'no' }))
    Write-Output ("Starts at sign-in:  {0}" -f $(if ($entry) { 'yes' } else { 'no' }))
    if (Test-Path -LiteralPath $InstalledLog) {
      Write-Output "Last log lines ($InstalledLog):"
      Get-Content -LiteralPath $InstalledLog -Tail 10 | ForEach-Object { "  $_" }
    }
  }
}
