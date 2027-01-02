param([string]$Root, [string]$Heap, [string]$Mouse, [int]$Rounds)
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true') { throw 'CI only' }
$name = 'dart_pdf_editor_app.exe'
$exe = (Get-ChildItem $Root -Recurse -Filter $name | Select-Object -First 1).FullName
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class W {
  delegate bool CB(IntPtr h, IntPtr d);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] static extern bool EnumWindows(CB c, IntPtr d);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint c);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
  public static IntPtr Find(int pid) { IntPtr w = IntPtr.Zero;
    EnumWindows((h, d) => { uint o; GetWindowThreadProcessId(h, out o);
      if (o != pid || !IsWindowVisible(h) || GetWindow(h, 4) != IntPtr.Zero) return true; w = h; return false; }, IntPtr.Zero);
    return w; }
}
'@
$ifeo = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$name"
New-Item -Path $ifeo -Force | Out-Null
if ($Heap -eq 'full') {
  New-ItemProperty $ifeo GlobalFlag -Value 0x02000000 -PropertyType DWord -Force | Out-Null
  New-ItemProperty $ifeo PageHeapFlags -Value 3 -PropertyType DWord -Force | Out-Null
} elseif ($Heap -eq 'segment') {
  New-ItemProperty $ifeo FrontEndHeapDebugOptions -Value 8 -PropertyType DWord -Force | Out-Null
}
$crashes = 0; $times = @(); $start = Get-Date
foreach ($i in 1..$Rounds) {
  [void][W]::SetCursorPos(5, 5)
  $p = Start-Process $exe -PassThru; $null = $p.Handle
  $t = [Diagnostics.Stopwatch]::StartNew(); $w = [IntPtr]::Zero
  while ($w -eq [IntPtr]::Zero -and $t.Elapsed.TotalSeconds -lt 40 -and -not $p.HasExited) { Start-Sleep -Milliseconds 100; $w = [W]::Find($p.Id) }
  if ($p.WaitForExit($(if ($Heap -eq 'full') {7000} else {4000}))) { Write-Host "$i exited early $('0x{0:X8}' -f $p.ExitCode)"; continue }
  $r = New-Object W+RECT; [void][W]::GetWindowRect($w, [ref]$r); [void][W]::SetForegroundWindow($w)
  if ($Mouse -eq 'true') { [void][W]::SetCursorPos($r.R - 25, $r.T + 15); Start-Sleep -Milliseconds 300 }
  $t.Restart()
  [void][W]::PostMessageW($w, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
  if ($Mouse -eq 'true') {
    Start-Sleep -Milliseconds 120
    for ($k = 0; $k -lt 120 -and -not $p.HasExited; $k++) {
      # Relative movement is real input, from the title bar down into the page.
      [W]::mouse_event(1, -3, 6, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 12
    }
  }
  if (-not $p.WaitForExit(40000)) { Write-Host "$i still running"; $p.Kill(); continue }
  $s = [math]::Round($t.Elapsed.TotalSeconds, 2); $times += $s
  if ($p.ExitCode -ne 0) { $crashes++ }
  Write-Host ("{0}: exit 0x{1:X8} after {2} s" -f $i, $p.ExitCode, $s)
}
Start-Sleep -Seconds 4
Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = $start } -ErrorAction SilentlyContinue | ForEach-Object {
  $f = @{}; foreach ($d in ([xml]$_.ToXml()).Event.EventData.Data) { $f[$d.Name] = $d.InnerText }
  "$($f.ModuleName) $($f.ExceptionCode) $($f.FaultingOffset)" } | Group-Object | ForEach-Object { Write-Host "FAULT x$($_.Count) $($_.Name)" }
Write-Host "RESULT heap=$Heap mouse=$Mouse crashes=$crashes of $Rounds median=$(($times | Sort-Object)[[int]($times.Count/2)]) s"
exit 0
