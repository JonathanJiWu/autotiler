# Runs the tiler's tests at the same time, each file on its own invisible Windows desktop, so nothing on screen moves.
#   pwsh -File run.ps1                        all tests
#   pwsh -File run.ps1 -Only layout,release   only test_layout.ahk and test_release.ps1
# Exit code 1 if anything fails. Only ever stops what it or its tests have started.
param([string]$Only = '', [int]$TimeoutSec = 40, [string]$Exe = 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe')
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using System.Threading; using System.Threading.Tasks;
public static class InvisibleDesktop {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct STARTUPINFO { public int cb; public string r1, desktop, title; public int x, y, cx, cy, ccx, ccy, fill, flags; public short show, r2; public IntPtr r3, i, o, e; }
  [StructLayout(LayoutKind.Sequential)] struct PROCESS { public IntPtr process, thread; public int pid, tid; }
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr CreateDesktopW(string name, IntPtr device, IntPtr mode, uint flags, uint access, IntPtr security);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr h);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr p, IntPtr t, bool inherit, uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS pi);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr h, uint code);
  [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out uint code);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] static extern IntPtr CreateJobObjectW(IntPtr security, IntPtr name);
  [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int kind, byte[] info, int size);
  [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
  [DllImport("kernel32.dll")] static extern uint ResumeThread(IntPtr thread);
  static int count;
  // A job holds a test and everything the test starts. Windows ends them all when the job closes, so nothing stays behind
  // on the invisible desktop, even if the test or this runner is stopped
  static IntPtr NewJob() {
    const int EXTENDED_LIMITS = 9, SIZE = 144, FLAGS_AT = 16, KILL_ON_JOB_CLOSE = 0x2000;
    var limits = new byte[SIZE]; BitConverter.GetBytes(KILL_ON_JOB_CLOSE).CopyTo(limits, FLAGS_AT);
    IntPtr job = CreateJobObjectW(IntPtr.Zero, IntPtr.Zero); SetInformationJobObject(job, EXTENDED_LIMITS, limits, SIZE); return job;
  }
  static string Run(string cmd, string dir, uint ms) {
    string name = "AutoTilerTest" + Environment.ProcessId + "_" + Interlocked.Increment(ref count);
    IntPtr desktop = CreateDesktopW(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
    if (desktop == IntPtr.Zero) return "could not create an invisible desktop, error " + Marshal.GetLastWin32Error();
    var si = new STARTUPINFO { cb = Marshal.SizeOf<STARTUPINFO>(), desktop = @"WinSta0\" + name }; PROCESS pi; string result = "";
    const uint SUSPENDED = 4; IntPtr job = NewJob();    // Suspended, so that it is in the job before it can start anything
    if (!CreateProcessW(null, new StringBuilder(cmd), IntPtr.Zero, IntPtr.Zero, false, SUSPENDED, IntPtr.Zero, dir, ref si, out pi)) result = "could not start, error " + Marshal.GetLastWin32Error();
    else {
      AssignProcessToJobObject(job, pi.process); ResumeThread(pi.thread);
      if (WaitForSingleObject(pi.process, ms) != 0) { TerminateProcess(pi.process, 99); WaitForSingleObject(pi.process, 3000); result = "stopped after " + ms / 1000 + " seconds"; }
      else { GetExitCodeProcess(pi.process, out uint code); if (code != 0) result = "exit code " + code; }
      CloseHandle(pi.process); CloseHandle(pi.thread);
    }
    CloseHandle(job); CloseDesktop(desktop); return result;
  }
  public static string[] RunAll(string[] cmds, string dir, uint ms) {
    var tasks = new List<Task<string>>();
    foreach (var c in cmds) tasks.Add(Task.Factory.StartNew(() => Run(c, dir, ms), TaskCreationOptions.LongRunning));
    Task.WaitAll(tasks.ToArray()); return tasks.ConvertAll(t => t.Result).ToArray();
  }
}
'@
$names = $Only -split ',' | Where-Object { $_ }
$files = @(Get-ChildItem $PSScriptRoot -Include 'test_*.ahk', 'test_*.ps1' -Recurse -Depth 0 | Where-Object { -not $names -or $names -contains ($_.BaseName -replace '^test_') } | Sort-Object Name)
if (-not $files) { "No tests match '$Only'"; exit 1 }

# A script that does not load would show an error box, so check that first, all at once. PowerShell shows none.
$checks = foreach ($f in $files | Where-Object Extension -eq .ahk) {
  $p = [Diagnostics.ProcessStartInfo]::new($Exe, "/ErrorStdOut=UTF-8 /validate `"$($f.FullName)`"")
  $p.RedirectStandardOutput = $p.RedirectStandardError = $p.CreateNoWindow = $true; $p.UseShellExecute = $false; $p.StandardOutputEncoding = $p.StandardErrorEncoding = [Text.Encoding]::UTF8
  $x = [Diagnostics.Process]::Start($p); [pscustomobject]@{ File = $f; Process = $x; Out = $x.StandardOutput.ReadToEndAsync(); Err = $x.StandardError.ReadToEndAsync() }
}
$failed = 0; $passed = 0; $run = @($files | Where-Object Extension -eq .ps1)
foreach ($c in $checks) {
  if (-not $c.Process.WaitForExit(15000)) { $c.Process.Kill(); "$($c.File.BaseName): FAILED, the syntax check hung"; $failed++; continue }
  $text = ($c.Out.Result + $c.Err.Result).Trim()
  if ($c.Process.ExitCode -ne 0 -or $text) { "$($c.File.BaseName): FAILED to load`n$text"; $failed++ } else { $run += $c.File }
}
if ($run) {
  $out = $run | ForEach-Object { Join-Path ([IO.Path]::GetTempPath()) "AutoTilerTest_$PID`_$($_.BaseName).txt" }
  $cmds = for ($i = 0; $i -lt $run.Count; $i++) {
    $with = if ($run[$i].Extension -eq '.ps1') { 'pwsh -NoProfile -File' } else { "`"$Exe`" /ErrorStdOut=UTF-8" }
    "$with `"$($run[$i].FullName)`" `"$(@($out)[$i])`""
  }
  $results = [InvisibleDesktop]::RunAll([string[]]@($cmds), $PSScriptRoot, $TimeoutSec * 1000)
  for ($i = 0; $i -lt $run.Count; $i++) {
    $lines = @(if (Test-Path @($out)[$i]) { Get-Content @($out)[$i] -Encoding utf8; Remove-Item @($out)[$i] })
    $ok = @($lines -match '^ok ').Count; $bad = @($lines -match '^FAIL ').Count; $done = $lines -contains 'done'
    $passed += $ok; $failed += $bad
    $problem = if ($results[$i]) { $results[$i] } elseif (-not $done) { 'ended early' }
    if ($problem) { $failed++ }
    "$($run[$i].BaseName): $ok passed$(if ($bad) { ", $bad FAILED" })$(if ($problem) { ", FAILED: $problem after '$($lines | Select-Object -Last 1)'" })"
    $lines | Where-Object { $_ -notmatch '^(ok |done$)' } | ForEach-Object { "   $_" }
  }
}
if ($failed) { "FAILED: $failed, passed: $passed"; exit 1 }
"All $passed tests passed"; exit 0
