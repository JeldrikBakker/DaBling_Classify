# Probe (task 17 part E+G): an app started from a cmd window. What does its end do to a running job?
param([string]$code, [string]$out)
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class Con {
  [DllImport("kernel32.dll")] public static extern bool AttachConsole(uint p);
  [DllImport("kernel32.dll")] public static extern bool FreeConsole();
  [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
  [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] l, uint n);
  [DllImport("kernel32.dll")] public static extern bool GenerateConsoleCtrlEvent(uint e, uint g);
  [DllImport("kernel32.dll")] public static extern bool SetConsoleCtrlHandler(IntPtr h, bool add);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w, uint m, IntPtr a, IntPtr b);
}
"@
function Say($t) { "$(Get-Date -Format HH:mm:ss.ff) $t" | Add-Content $out }
$lib = "$env:R_LIBS"
foreach ($how in "ends normally", "Ctrl+C", "window closed") {
  $r = "$env:RUNNER_TEMP\con_$($how -replace '\W','')"; New-Item -ItemType Directory -Force "$r\runs" | Out-Null
  $wait = if ($how -eq "ends normally") { "" } else { "wait" }
  "@echo off`r`ncd /d $code`r`nRscript tests\windows\starter.R $($code -replace '\\','/') $($r -replace '\\','/') $wait > $r\starter.log 2>&1" | Set-Content -Encoding ascii "$r\go.cmd"
  try { $p = Start-Process -FilePath $env:ComSpec -ArgumentList "/c", "$r\go.cmd" -PassThru -ErrorAction Stop } catch { Say "START FAILED: $_"; continue }
  Say "== $how, cmd pid $($p.Id)"
  for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 500; if ((Test-Path "$r\starter.log") -and (Get-Content "$r\starter.log" | Select-String "waiting|just before")) { break } }
  $starter = Get-Content "$r\starter.log"; Say ($starter -join " | ")
  if ($how -ne "ends normally") {
    [Con]::FreeConsole() | Out-Null; $a = [Con]::AttachConsole([uint32]$p.Id); $l = New-Object 'uint32[]' 64; $n = [Con]::GetConsoleProcessList($l, 64); $w = [Con]::GetConsoleWindow()
    Say "attached $a, processes in this console: $($l[0..([Math]::Max(0, $n - 1))] -join ' '), me $PID, window $w"
    if ($how -eq "Ctrl+C") { [Con]::SetConsoleCtrlHandler([IntPtr]::Zero, $true) | Out-Null; $s = [Con]::GenerateConsoleCtrlEvent(0, 0); Start-Sleep 1; [Con]::FreeConsole() | Out-Null }
    else { [Con]::FreeConsole() | Out-Null; $s = [Con]::PostMessage($w, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) }
    Say "sent: $s"
  }
  Start-Sleep 3; Say "cmd window gone: $($p.HasExited)"
  $id = [regex]::Match(($starter -join " "), "starter (\d+) supervisor (\d+) child (\d+)").Groups
  foreach ($k in 1, 2, 3) { $q = Get-Process -Id $id[$k].Value -ErrorAction SilentlyContinue; Say "  $(('', 'starter', 'supervisor', 'child')[$k]) $($id[$k].Value) alive: $($null -ne $q)" }
  Start-Process -FilePath $env:ComSpec -ArgumentList "/c", "Rscript tests\windows\probe.R look $($r -replace '\\','/') > $r\look.log 2>&1" -Wait -WindowStyle Hidden
  Get-Content "$r\look.log" | Add-Content $out
  if (-not $p.HasExited) { taskkill /T /F /PID $p.Id 2>&1 | Out-Null }
}
