param([Parameter(Mandatory)][string]$App)

$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true') {
  throw 'Windows close check changes machine-wide registry settings and runs only in CI.'
}

$name = 'dart_pdf_editor_app.exe'
$exe = (Resolve-Path (Join-Path $App $name)).Path
$pdf = (Resolve-Path "$PSScriptRoot/../../test_corpora/pdfjs/calrgb.pdf").Path
$dumps = Join-Path $env:RUNNER_TEMP 'windows-close-dumps'
New-Item -ItemType Directory -Force -Path $dumps | Out-Null

Add-Type @'
using System;
using System.Runtime.InteropServices;

public static class CloseCheck {
  delegate bool Callback(IntPtr hwnd, IntPtr data);
  [DllImport("user32.dll")] static extern bool EnumWindows(Callback callback, IntPtr data);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr hwnd, uint command);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);

  public static IntPtr FindWindow(int pid) {
    IntPtr window = IntPtr.Zero;
    EnumWindows((hwnd, data) => {
      uint owner;
      GetWindowThreadProcessId(hwnd, out owner);
      if (owner != pid || !IsWindowVisible(hwnd) ||
          GetWindow(hwnd, 4 /* GW_OWNER */) != IntPtr.Zero) return true;
      window = hwnd;
      return false;
    }, IntPtr.Zero);
    return window;
  }
}
'@

function Show-ApplicationError($since) {
  # Windows Error Reporting can publish the event after process exit.
  $filter = @{ LogName = 'Application'; ProviderName = 'Application Error'
               Id = 1000; StartTime = $since }
  for ($i = 0; $i -lt 10; $i++) {
    $event = Get-WinEvent -FilterHashtable $filter -ErrorAction SilentlyContinue |
      Where-Object { $_.Properties[0].Value -eq $name } | Select-Object -First 1
    if ($event) {
      # Application Error 1000 includes the module, exception code and offset.
      $fields = @{}
      foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) {
        $fields[$field.Name] = $field.InnerText
      }
      Write-Host "Faulting module $($fields.ModuleName), exception code $($fields.ExceptionCode), fault offset $($fields.FaultingOffset)"
      return
    }
    Start-Sleep -Seconds 1
  }
  Write-Warning "No Application Error event found for $name."
}

function Test-WindowClose($scenario, [string[]]$arguments) {
  Write-Host "Launching $scenario under full page heap"
  $since = Get-Date
  $process = if ($arguments.Count) {
    Start-Process $exe -ArgumentList $arguments -PassThru
  } else {
    Start-Process $exe -PassThru
  }
  try {
    $null = $process.Handle
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while (-not $process.HasExited) {
      $window = [CloseCheck]::FindWindow($process.Id)
      if ($window -ne [IntPtr]::Zero) { break }
      if ($timer.Elapsed.TotalSeconds -ge 40) { throw 'No visible window within 40 seconds' }
      Start-Sleep -Milliseconds 100
    }
    if ($process.HasExited -or $process.WaitForExit(8000)) {
      throw ('Exited before WM_CLOSE with code 0x{0:X8}' -f $process.ExitCode)
    }
    if (-not [CloseCheck]::PostMessageW($window, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)) {
      throw 'Could not post WM_CLOSE'
    }
    if (-not $process.WaitForExit(40000)) { throw 'Still running 40 seconds after WM_CLOSE' }
    if ($process.ExitCode -ne 0) {
      throw ('Exited after WM_CLOSE with code 0x{0:X8}' -f $process.ExitCode)
    }
    Write-Host "$scenario closed cleanly"
  } catch {
    Show-ApplicationError $since
    throw "$scenario failed. $_"
  } finally {
    if (-not $process.HasExited) { $process.Kill() }
    $process.Dispose()
  }
}

$wer = "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\$name"
$ifeo = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$name"
try {
  foreach ($key in $wer, $ifeo) {
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
  }
  New-ItemProperty $wer DumpFolder -Value $dumps -PropertyType ExpandString -Force | Out-Null
  New-ItemProperty $wer DumpType -Value 2 -PropertyType DWord -Force | Out-Null
  New-ItemProperty $ifeo GlobalFlag -Value 0x02000000 -PropertyType DWord -Force | Out-Null
  New-ItemProperty $ifeo PageHeapFlags -Value 3 -PropertyType DWord -Force | Out-Null

  foreach ($round in 1..2) {
    Test-WindowClose "empty-$round" @()
    Test-WindowClose "pdf-$round" @("`"$pdf`"")
  }
} finally {
  Remove-ItemProperty $ifeo -Name GlobalFlag, PageHeapFlags -ErrorAction Continue
  Remove-ItemProperty $wer -Name DumpFolder, DumpType -ErrorAction Continue
}
