## Downloads

- **WingetIntunePackager.exe**: The tool as a single executable. Start it with a double-click.
- **WingetIntunePackager_2.0.0_PowerShell.zip**: The PowerShell version without an executable. Unpack the ZIP file and start `Start-WingetIntunePackager.cmd`. To use PowerShell 7, run `pwsh -ExecutionPolicy Bypass -File .\WingetIntunePackager.ps1` in the unpacked folder.

Both need Windows and [winget](https://learn.microsoft.com/windows/package-manager/winget/). At the first start, the tool installs the PowerShell module IntuneWin32App, which needs admin rights and can take a few minutes. The executable is not signed, so Windows or Microsoft Defender can warn about it or block it.

## What is new

- **Wizard**: Sign in, select an app, check the details and create it in Intune, step by step.
- **Sign-in without your own Entra app**: By default, the tool uses *Microsoft Graph Command Line Tools* from Microsoft. An administrator has to approve it once.
- **Your own Entra app**: You can still use one, and select or create it in the connection settings.
- **App icons**: Loaded automatically from winget or UniGetUI. You can also use a file, a URL, the clipboard or drag and drop.
- **More app details**: Developer, owner, device architectures (including ARM64) and the minimum Windows version.
- **PowerShell 7**: The script also runs in PowerShell 7 on Windows.
