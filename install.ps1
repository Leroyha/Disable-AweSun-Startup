param(
    [string]$TargetPath,

    [ValidateRange(1, 1440)]
    [int]$MonitorMinutes = 20,

    [ValidateRange(1, 3600)]
    [int]$IntervalSeconds = 30,

    [switch]$RunElevated
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$TaskName = "AweSunStartupGuard"
$GuardScript = Join-Path $PSScriptRoot "Disable-AweSunStartup.ps1"
$PowerShellExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

function Test-IsAdministrator {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function ConvertTo-TaskArgument {
    param([Parameter(Mandatory = $true)][string]$Value)
    return '"' + ($Value -replace '"', '\"') + '"'
}

function Resolve-AweSunPath {
    param([string]$InputPath)

    $path = $InputPath
    while ([string]::IsNullOrWhiteSpace($path)) {
        $path = Read-Host "Enter the full path to AweSun.exe"
    }

    $path = $path.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "File not found: $path"
    }

    $resolvedPath = (Resolve-Path -LiteralPath $path).Path
    $fileName = [System.IO.Path]::GetFileName($resolvedPath)
    if ($fileName -ine "AweSun.exe") {
        throw "The selected file must be AweSun.exe. Current file: $fileName"
    }

    return $resolvedPath
}

if (-not (Test-Path -LiteralPath $GuardScript -PathType Leaf)) {
    throw "Guard script not found: $GuardScript"
}

if ($RunElevated -and -not (Test-IsAdministrator)) {
    throw "Run this installer from an Administrator PowerShell session when using -RunElevated."
}

$ResolvedTargetPath = Resolve-AweSunPath -InputPath $TargetPath

$ArgumentParts = @(
    "-NoProfile",
    "-ExecutionPolicy", "Bypass",
    "-WindowStyle", "Hidden",
    "-File", (ConvertTo-TaskArgument $GuardScript),
    "-TargetPath", (ConvertTo-TaskArgument $ResolvedTargetPath),
    "-MonitorMinutes", $MonitorMinutes,
    "-IntervalSeconds", $IntervalSeconds
)

$Action = New-ScheduledTaskAction -Execute $PowerShellExe -Argument ($ArgumentParts -join " ")
$Trigger = New-ScheduledTaskTrigger -AtLogOn
$Settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes ($MonitorMinutes + 5)) `
    -MultipleInstances IgnoreNew

$CurrentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$RunLevel = if ($RunElevated) { "Highest" } else { "LeastPrivilege" }
$Principal = New-ScheduledTaskPrincipal -UserId $CurrentUser -LogonType Interactive -RunLevel $RunLevel

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $Action `
    -Trigger $Trigger `
    -Settings $Settings `
    -Principal $Principal `
    -Description "Disable AweSun.exe startup entries after user logon, then exit." `
    -Force | Out-Null

Write-Host "Installed scheduled task: $TaskName"
Write-Host "Target: $ResolvedTargetPath"
Write-Host "Monitor window: $MonitorMinutes minutes"
Write-Host "Check interval: $IntervalSeconds seconds"

Write-Host "Running one immediate check..."
& $PowerShellExe `
    -NoProfile `
    -ExecutionPolicy Bypass `
    -File $GuardScript `
    -TargetPath $ResolvedTargetPath `
    -MonitorMinutes 1 `
    -IntervalSeconds 5

Write-Host "Done. Log file: $(Join-Path $PSScriptRoot 'AweSunStartupGuard.log')"
