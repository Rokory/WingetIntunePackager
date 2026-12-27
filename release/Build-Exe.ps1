#Builds the EXE from the source commit with the same options as Create_New_Version.yml, and a second EXE for tests
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force out\results, out\src | Out-Null
git checkout $env:SourceCommit -- sources
if ($LASTEXITCODE) { throw "The source commit was not found." }
$Source = ".\sources\WingetIntunePackager.ps1"
$Text = [IO.File]::ReadAllText((Resolve-Path $Source))
if ($Text -notmatch "WingetIntunePackager = ""$([regex]::Escape($env:Version))""") { throw "The source has a different version." }

#The test EXE signs in and creates the app without a tenant. Everything else is the same code
$Stub = @'
function Connect-MicrosoftGraph ($TenantId, $Account) {
    $ExpiresOn = [datetime]::UtcNow.AddHours(1)
    $Global:AccessToken = [pscustomobject]@{ AccessToken = "test"; ExpiresOn = [datetimeoffset]$ExpiresOn; Account = [pscustomobject]@{ Username = "test@example.com" } }
    $Global:AccessTokenTenantID = "00000000-0000-0000-0000-000000000000"
    $Global:AuthenticationHeader = @{ Authorization = "Bearer test"; ExpiresOn = $ExpiresOn }
    $Global:AuthenticationHeader
}
function New-IntuneApp ($Package, $IconFile, $Win32AppArgs, $Architectures) {
    Import-Module -Name IntuneWin32App -RequiredVersion $IntuneWin32AppVers
    $Rule = New-IntuneWin32AppDetectionRuleScript -ScriptFile $Package.DetectionScript
    $Icon = if ($IconFile) { New-IntuneWin32AppIcon -FilePath $IconFile }
    $Result = [ordered]@{ PackageBytes = (Get-Item $Package.IntuneWinFile).Length; HasRule = [bool]$Rule; IconLength = "$Icon".Length; Token = $Global:AuthenticationHeader.Authorization; Architectures = $Architectures; Install = $Win32AppArgs.InstallCommandLine; Name = $Win32AppArgs.DisplayName }
    $Result | ConvertTo-Json | Set-Content "$env:TEMP\CreatedApp.json"
    [pscustomobject]@{ id = "test" }
}

'@
$Marker = "### PREREQUISITES ###"
if ($Text.IndexOf($Marker) -lt 0) { throw "The marker was not found." }
[IO.File]::WriteAllText("$PWD\out\src\Test.ps1", $Text.Replace($Marker, $Stub + $Marker))

Install-Module ps2exe -Scope CurrentUser -Force
Import-Module ps2exe
"ps2exe $((Get-Module ps2exe).Version)"
$Options = @{ iconFile = ".\sources\WingetIntunePackager.ico"; product = "Winget Intune Packager"; version = $env:Version; title = "Intune Winget app packager"; copyright = "Romanitho"; noConsole = $true; noError = $true; ErrorAction = "Stop" }
Invoke-PS2EXE -inputFile $Source -outputFile .\out\WingetIntunePackager.exe @Options
Invoke-PS2EXE -inputFile .\out\src\Test.ps1 -outputFile .\out\Test.exe @Options
foreach ($File in "WingetIntunePackager.exe", "Test.exe") {
    if (!(Test-Path "out\$File")) { throw "$File was not created." }
}
$Exe = Get-Item out\WingetIntunePackager.exe
$Exe.VersionInfo | Format-List ProductName, ProductVersion, FileVersion, FileDescription
if ($Exe.VersionInfo.FileVersion -notlike "$env:Version*") { throw "The EXE has a different version." }
"$($Exe.Length) bytes, SHA256 $((Get-FileHash $Exe).Hash)"

#ZIP with the PowerShell version
$Folder = "out\zip"
New-Item -ItemType Directory -Force "$Folder\images" | Out-Null
git checkout $env:SourceCommit -- README.md LICENSE config.env.example images
if ($LASTEXITCODE) { throw "The files for the ZIP were not found." }
Copy-Item $Source, README.md, LICENSE, config.env.example, .\release\Start-WingetIntunePackager.cmd $Folder
Copy-Item images\wizard.png "$Folder\images"
Compress-Archive "$Folder\*" "out\WingetIntunePackager_$($env:Version)_PowerShell.zip"
Get-FileHash out\*.zip | Format-List Hash, Path
