#Starts the EXE files and uses them through UI Automation
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$Results = "$PWD\out\results"
$Auto = [System.Windows.Automation.AutomationElement]

function Save-Screen ($Name) {
    $Area = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $Bitmap = New-Object System.Drawing.Bitmap $Area.Width, $Area.Height
    $Graphics = [System.Drawing.Graphics]::FromImage($Bitmap)
    try { $Graphics.CopyFromScreen($Area.Location, [System.Drawing.Point]::Empty, $Area.Size); $Bitmap.Save("$Results\$Name.png") } catch { "No screenshot: $_" }
    #Small copy in the log
    $Small = New-Object System.Drawing.Bitmap $Bitmap, ([int]($Area.Width * 0.7)), ([int]($Area.Height * 0.7))
    $Stream = New-Object System.IO.MemoryStream
    $Small.Save($Stream, [System.Drawing.Imaging.ImageFormat]::Jpeg)
    Write-Host "IMAGE $Name $([Convert]::ToBase64String($Stream.ToArray()))"
    $Graphics.Dispose(); $Bitmap.Dispose(); $Small.Dispose()
}
function Wait-For ($Text, $Seconds, [scriptblock]$Condition) {
    $End = (Get-Date).AddSeconds($Seconds)
    do {
        $Value = try { & $Condition } catch { $null }
        if ($Value) { Write-Host "OK    $Text"; return $Value }
        Start-Sleep -Milliseconds 300
    } while ((Get-Date) -lt $End)
    Save-Screen "failed"
    foreach ($Window in $Auto::RootElement.FindAll("Children", [System.Windows.Automation.Condition]::TrueCondition)) {
        Write-Host "Window: $($Window.Current.ProcessId) $($Window.Current.Name)"
        if ($Window.Current.ProcessId -eq $App.Id) {
            $Window.FindAll("Descendants", [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { Write-Host "  $($_.Current.AutomationId) | $($_.Current.Name)" }
        }
    }
    throw "Failed: $Text"
}
function Get-Element ($Id) {
    $OfApp = New-Object System.Windows.Automation.PropertyCondition $Auto::ProcessIdProperty, $App.Id
    $HasId = New-Object System.Windows.Automation.PropertyCondition $Auto::AutomationIdProperty, $Id
    foreach ($Window in $Auto::RootElement.FindAll("Children", $OfApp)) {
        $Element = $Window.FindFirst("Descendants", $HasId)
        if ($Element) { return $Element }
    }
}
function Get-Value ($Id) { (Get-Element $Id).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }
function Invoke-Button ($Id) { (Wait-For "$Id is enabled" 30 { $e = Get-Element $Id; if ($e.Current.IsEnabled) { $e } }).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Get-Child { Get-CimInstance Win32_Process -Filter "ParentProcessId = $($App.Id)" }

#Start the sign-in of the running app and report how its process ends
function Test-SignIn ($Name) {
    Invoke-Button "NextButton"
    $SignIn = Wait-For "The hidden sign-in process starts" 30 { Get-Child | Where-Object { $_.CommandLine -like "*SignIn.ps1*" } }
    $Process = [System.Diagnostics.Process]::GetProcessById($SignIn.ProcessId)
    $null = $Process.Handle
    $Start = Get-Date
    foreach ($Second in 45, 90) {
        if (!$Process.WaitForExit(45000)) { Save-Screen "$Name-after-$Second-s" }
    }
    $Ended = $Process.WaitForExit(150000)
    Write-Host "Sign-in process ended: $Ended after $([int]((Get-Date) - $Start).TotalSeconds) s, exit code: $(if ($Ended) { '0x{0:X8}' -f $Process.ExitCode })"
    Start-Sleep 2
    Save-Screen $Name
    $Message = Get-Element "SignInPage"
    $OfApp = New-Object System.Windows.Automation.PropertyCondition $Auto::ProcessIdProperty, $App.Id
    $Texts = New-Object System.Windows.Automation.PropertyCondition $Auto::ControlTypeProperty, ([System.Windows.Automation.ControlType]::Text)
    foreach ($Window in $Auto::RootElement.FindAll("Children", $OfApp)) {
        $Window.FindAll("Descendants", $Texts) | Where-Object { $_.Current.Name -match "sign-in window|not signed in\." } | ForEach-Object { Write-Host "  Text: $($_.Current.Name)" }
    }
    Get-Process | Where-Object MainWindowTitle | ForEach-Object { Write-Host "  Window: $($_.Name): $($_.MainWindowTitle)" }
    $SignIn
}

"--- Release EXE: start and sign-in process"
#The first start installs the module IntuneWin32App from the PowerShell Gallery, which can fail
Get-Module IntuneWin32App -ListAvailable | ForEach-Object { Remove-Item (Split-Path $_.ModuleBase) -Recurse -Force }
foreach ($Try in 1) {
    $Start = Get-Date
    $App = Start-Process .\out\WingetIntunePackager.exe -PassThru
    $null = $App.Handle
    #The window does not answer while the module is installed, so look at the child processes until they end
    $LastText = ""
    while (!$App.HasExited -and ((Get-Date) - $Start).TotalSeconds -lt 420) {
        $Child = @(Get-Child | Where-Object { $_.Name -eq "powershell.exe" })[0]
        $Text = "$($Child.CommandLine)"
        if ($Text -ne $LastText) { "  $([int]((Get-Date) - $Start).TotalSeconds) s, child process: $Text"; $LastText = $Text }
        $App.Refresh()
        if (!$Child -and $App.Responding -and $(try { Get-Element "NextButton" } catch {})) { break }
        Start-Sleep -Milliseconds 300
    }
    if (!$App.HasExited) { break }
    throw "Start $Try ended after $([int]((Get-Date) - $Start).TotalSeconds) s, exit code $($App.ExitCode)"
}
$Next = Wait-For "The main window opens" 5 { Get-Element "NextButton" }
Wait-For "The window title has the version" 5 { (Get-Process -Id $App.Id).MainWindowTitle -eq "Winget Intune Packager $env:Version" } | Out-Null
"Button: $($Next.Current.Name), account: $((Get-Element 'AccountText').Current.Name)"
Save-Screen "1-start"
$SignIn = Test-SignIn "2-sign-in"
$App.CloseMainWindow() | Out-Null
Wait-For "The EXE ends after closing" 30 { $App.HasExited } | Out-Null
Wait-For "The sign-in process ends too" 10 { !(Get-Process -Id $SignIn.ProcessId -ErrorAction SilentlyContinue) } | Out-Null
#The tool removes its temp folder 3 seconds after it ends
Wait-For "The temp folder is removed" 30 { !(Test-Path "$env:ProgramData\WingetIntunePackagerTemp") } | Out-Null

"--- Test EXE: the whole wizard with a simulated sign-in and upload"
Remove-Item "$env:TEMP\CreatedApp.json" -ErrorAction SilentlyContinue
$App = Start-Process .\out\Test.exe -PassThru
Wait-For "The main window opens" 120 { Get-Element "NextButton" } | Out-Null
Invoke-Button "NextButton"
$Box = Wait-For "The search page opens" 30 { Get-Element "SearchBox" }
$Box.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue("7zip.7zip")
Invoke-Button "SearchButton"
Wait-For "The search finds apps in the background" 120 { (Get-Element "SearchStatus").Current.Name -match "found" } | Out-Null
(Get-Element "SearchStatus").Current.Name
Save-Screen "3-search"
Invoke-Button "NextButton"
Wait-For "The app details are loaded" 120 { (Get-Value "NameBox") -match "7-Zip" } | Out-Null
Wait-For "The versions are loaded" 60 { (Get-Element "VersionBox").Current.IsEnabled } | Out-Null
"Name: $(Get-Value 'NameBox'), publisher: $(Get-Value 'PublisherBox'), owner: $(Get-Value 'OwnerBox')"
Save-Screen "4-details"
Invoke-Button "NextButton"
Wait-For "The review page opens" 30 { Get-Element "ReviewName" } | Out-Null
Save-Screen "5-review"
Start-Sleep 2
Invoke-Button "NextButton"
Wait-For "The package is built and the last page opens" 180 { (Get-Element "DoneTitle").Current.Name -like "*is in Intune" } | Out-Null
Save-Screen "6-done"
$Created = Get-Content "$env:TEMP\CreatedApp.json" -Raw
$Created
$Created = $Created | ConvertFrom-Json
if ($Created.PackageBytes -lt 1000 -or !$Created.HasRule -or $Created.Token -ne "Bearer test") { throw "The package data is wrong." }
$App.CloseMainWindow() | Out-Null
Wait-For "The EXE ends after closing" 30 { $App.HasExited } | Out-Null

"--- ZIP: start from the unpacked folder"
$Folder = "$env:TEMP\Unpacked folder"
Expand-Archive ".\out\WingetIntunePackager_$($env:Version)_PowerShell.zip" $Folder
Get-ChildItem $Folder -Recurse | ForEach-Object { "  $($_.FullName.Substring($Folder.Length + 1))" }
foreach ($Shell in "Start-WingetIntunePackager.cmd", "pwsh.exe") {
    "Start with $Shell"
    if ($Shell -like "*.cmd") { Start-Process "$Folder\$Shell" | Out-Null }
    else { Start-Process $Shell "-NoProfile -ExecutionPolicy Bypass -File ""$Folder\WingetIntunePackager.ps1""" | Out-Null }
    $Id = (Wait-For "The PowerShell process starts" 30 { Get-CimInstance Win32_Process | Where-Object { $_.Name -in "powershell.exe", "pwsh.exe" -and $_.CommandLine -like "*Unpacked folder*" } }).ProcessId
    $App = [System.Diagnostics.Process]::GetProcessById($Id)
    Wait-For "The main window opens" 120 { Get-Element "NextButton" } | Out-Null
    Save-Screen "7-$Shell"
    if ($Shell -like "*.cmd") { Test-SignIn "8-zip-sign-in" | Out-Null }
    $OfApp = New-Object System.Windows.Automation.PropertyCondition $Auto::ProcessIdProperty, $App.Id
    $Auto::RootElement.FindFirst("Children", $OfApp).GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close()
    Wait-For "The app ends after closing" 30 { $App.HasExited } | Out-Null
    Wait-For "The temp folder is removed" 30 { !(Test-Path "$env:ProgramData\WingetIntunePackagerTemp") } | Out-Null
}

"All tests passed."
