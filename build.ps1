$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'

if (-not (Test-Path $csc)) {
    throw "C# compiler not found at $csc"
}

$outExe = Join-Path $root 'WPMPill.exe'
$manifest = Join-Path $root 'src\app.manifest'
$dmRegular = Join-Path $root 'assets\DMSans-Regular.ttf'
$dmBold = Join-Path $root 'assets\DMSans-Bold.ttf'

$sources = @(
    (Join-Path $root 'src\AssemblyInfo.cs'),
    (Join-Path $root 'src\FontLibrary.cs'),
    (Join-Path $root 'src\Settings.cs'),
    (Join-Path $root 'src\DailyStats.cs'),
    (Join-Path $root 'src\AutoUpdater.cs'),
    (Join-Path $root 'src\WpmTracker.cs'),
    (Join-Path $root 'src\CaretTracker.cs'),
    (Join-Path $root 'src\PillOverlay.cs'),
    (Join-Path $root 'src\ModernControls.cs'),
    (Join-Path $root 'src\SettingsForm.cs'),
    (Join-Path $root 'src\Program.cs')
)

# Stop any running instance before overwriting WPMPill.exe
Get-Process -Name 'WPMPill','LiveWPM' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 150

$extraArgs = @()
if (Test-Path $dmRegular) { $extraArgs += "/resource:$dmRegular,LiveWPM.DMSans-Regular.ttf" }
if (Test-Path $dmBold) { $extraArgs += "/resource:$dmBold,LiveWPM.DMSans-Bold.ttf" }

& $csc `
    /nologo `
    /target:winexe `
    /platform:anycpu `
    /optimize+ `
    /win32manifest:"$manifest" `
    /reference:System.dll `
    /reference:System.Drawing.dll `
    /reference:System.Windows.Forms.dll `
    /reference:Accessibility.dll `
    @extraArgs `
    /out:"$outExe" `
    @sources

if ($LASTEXITCODE -ne 0) {
    throw "Compilation failed with exit code $LASTEXITCODE"
}

$item = Get-Item $outExe
Write-Host ("Built {0} ({1:N1} KB)" -f $item.FullName, ($item.Length / 1024))
