#Checks the very first start, which installs IntuneWin32App, without touching the window until the main window is there
param ($Mode)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type 'using System; using System.Text; using System.Runtime.InteropServices; public class Win { public delegate bool P(IntPtr h, IntPtr l); [DllImport("user32.dll")] public static extern bool EnumWindows(P p, IntPtr l); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint id); [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h); [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, int[] r); public static int Width(uint pid) { int w = 0; EnumWindows((h, l) => { uint id; GetWindowThreadProcessId(h, out id); if (id == pid && IsWindowVisible(h)) { var r = new int[4]; GetWindowRect(h, r); w = Math.Max(w, r[2] - r[0]); } return true; }, IntPtr.Zero); return w; } }'
function Save-Screen ($Name) {
    $Area = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $Bitmap = New-Object System.Drawing.Bitmap $Area.Width, $Area.Height
    [System.Drawing.Graphics]::FromImage($Bitmap).CopyFromScreen($Area.Location, [System.Drawing.Point]::Empty, $Area.Size)
    $Small = New-Object System.Drawing.Bitmap $Bitmap, ([int]($Area.Width * 0.7)), ([int]($Area.Height * 0.7))
    $Stream = New-Object System.IO.MemoryStream
    $Small.Save($Stream, [System.Drawing.Imaging.ImageFormat]::Jpeg)
    Write-Host "IMAGE $Name $([Convert]::ToBase64String($Stream.ToArray()))"
}
$Failed = 0
foreach ($Try in 1..1) {
    Get-Module IntuneWin32App -ListAvailable | ForEach-Object { Remove-Item (Split-Path $_.ModuleBase) -Recurse -Force }
    if (Get-Module IntuneWin32App -ListAvailable) { throw "The module is still there." }
    $Start = Get-Date
    $App = if ($Mode -eq "script") { Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File .\out\zip\WingetIntunePackager.ps1" -PassThru } else { Start-Process .\out\WingetIntunePackager.exe -PassThru }
    $null = $App.Handle
    $Width = 0
    #The main window is wider than 800 pixels, the start message is 280 pixels wide
    while (!$App.HasExited -and $Width -lt 700 -and ((Get-Date) - $Start).TotalSeconds -lt 400) {
        Start-Sleep -Milliseconds 500
        $Width = [Win]::Width($App.Id)
    }
    if ($Width -ge 700) { Start-Sleep 5 }
    $Seconds = [int]((Get-Date) - $Start).TotalSeconds
    "RESULT $Mode $Try`: $(if ($App.HasExited) { 'ended, exit code 0x{0:X8}' -f $App.ExitCode } else { "window width $Width" }) after $Seconds s, module installed: $([bool](Get-Module IntuneWin32App -ListAvailable))"
    if ($App.HasExited -or $Width -lt 700) { $Failed++; Save-Screen "$Mode-$Try-failed" }
    Get-WinEvent -FilterHashtable @{ LogName = "Application"; Level = 2; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "WingetIntune|powershell" } | ForEach-Object { "EVENT $($_.ProviderName)"; $_.Message }
    if (!$App.HasExited -and $Try -eq 9 -and $Width -ge 700) {
        #Look at the sign-in window of the unchanged tool
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $Auto = [System.Windows.Automation.AutomationElement]
        $Window = $Auto::RootElement.FindFirst("Children", (New-Object System.Windows.Automation.PropertyCondition $Auto::ProcessIdProperty, $App.Id))
        $Window.FindFirst("Descendants", (New-Object System.Windows.Automation.PropertyCondition $Auto::AutomationIdProperty, "NextButton")).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep 60
        Save-Screen "$Mode-sign-in"
    }
    if (!$App.HasExited) { $App.CloseMainWindow() | Out-Null; if (!$App.WaitForExit(20000)) { $App.Kill() } }
    Start-Sleep 5
}
"$Failed of 1 starts failed"
