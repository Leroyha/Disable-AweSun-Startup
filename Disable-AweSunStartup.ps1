param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$TargetPath,

    [ValidateRange(0, 1440)]
    [int]$MonitorMinutes = 20,

    [ValidateRange(1, 3600)]
    [int]$IntervalSeconds = 30,

    [ValidateNotNullOrEmpty()]
    [string]$LogPath = "$PSScriptRoot\AweSunStartupGuard.log"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$DisabledStartupBytes = [byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

function Write-GuardLog {
    param([Parameter(Mandatory = $true)][string]$Message)

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -LiteralPath $LogPath -Value "[$timestamp] $Message" -Encoding UTF8
}

function Normalize-PathText {
    param([string]$PathText)

    if ([string]::IsNullOrWhiteSpace($PathText)) {
        return ""
    }

    try {
        return ([System.IO.Path]::GetFullPath($PathText.Trim('"'))).ToLowerInvariant()
    }
    catch {
        return $PathText.Trim('"').ToLowerInvariant()
    }
}

function Test-IsAdministrator {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-TargetCommand {
    param(
        [Parameter(Mandatory = $true)][string]$CommandText,
        [Parameter(Mandatory = $true)][string]$TargetPathNormalized,
        [Parameter(Mandatory = $true)][string]$TargetFileName
    )

    if ([string]::IsNullOrWhiteSpace($CommandText)) {
        return $false
    }

    $normalizedCommand = $CommandText.ToLowerInvariant().Trim()
    return ($normalizedCommand.Contains($TargetPathNormalized) -or $normalizedCommand.Contains($TargetFileName))
}

function Get-StartupApprovedState {
    param(
        [Parameter(Mandatory = $true)][string]$ApprovedPath,
        [Parameter(Mandatory = $true)][string]$Name
    )

    if (-not (Test-Path -LiteralPath $ApprovedPath)) {
        return "Missing"
    }

    try {
        $value = (Get-ItemProperty -LiteralPath $ApprovedPath -Name $Name -ErrorAction Stop).$Name
        if ($null -eq $value -or $value.Count -eq 0) {
            return "Missing"
        }

        switch ([byte]$value[0]) {
            2 { return "Enabled" }
            3 { return "Disabled" }
            default { return "Unknown" }
        }
    }
    catch {
        return "Missing"
    }
}

function Set-StartupApprovedDisabled {
    param(
        [Parameter(Mandatory = $true)][string]$ApprovedPath,
        [Parameter(Mandatory = $true)][string]$Name
    )

    if (-not (Test-Path -LiteralPath $ApprovedPath)) {
        New-Item -Path $ApprovedPath -Force | Out-Null
    }

    try {
        Set-ItemProperty -LiteralPath $ApprovedPath -Name $Name -Value $DisabledStartupBytes -ErrorAction Stop
    }
    catch {
        New-ItemProperty -LiteralPath $ApprovedPath -Name $Name -PropertyType Binary -Value $DisabledStartupBytes -Force | Out-Null
    }
}

function Disable-RegistryRunEntries {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPathNormalized,
        [Parameter(Mandatory = $true)][string]$TargetFileName
    )

    $changed = $false
    $runLocations = @(
        @{
            RunPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
            ApprovedPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"
        },
        @{
            RunPath = "HKCU:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"
            ApprovedPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32"
        },
        @{
            RunPath = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run"
            ApprovedPath = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"
        },
        @{
            RunPath = "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"
            ApprovedPath = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32"
        }
    )

    foreach ($location in $runLocations) {
        if (-not (Test-Path -LiteralPath $location.RunPath)) {
            continue
        }

        $item = Get-ItemProperty -LiteralPath $location.RunPath
        foreach ($property in $item.PSObject.Properties) {
            if ($property.Name -like "PS*") {
                continue
            }

            $command = [string]$property.Value
            if (-not (Test-TargetCommand -CommandText $command -TargetPathNormalized $TargetPathNormalized -TargetFileName $TargetFileName)) {
                continue
            }

            $state = Get-StartupApprovedState -ApprovedPath $location.ApprovedPath -Name $property.Name
            if ($state -eq "Disabled") {
                continue
            }

            try {
                Set-StartupApprovedDisabled -ApprovedPath $location.ApprovedPath -Name $property.Name
                Write-GuardLog "Disabled registry startup entry '$($property.Name)' at '$($location.RunPath)'."
                $changed = $true
            }
            catch {
                Write-GuardLog "Could not disable registry startup entry '$($property.Name)' at '$($location.RunPath)': $($_.Exception.Message)"
            }
        }
    }

    return $changed
}

function Get-ShortcutTarget {
    param([Parameter(Mandatory = $true)][string]$ShortcutPath)

    try {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($ShortcutPath)
        return "$($shortcut.TargetPath) $($shortcut.Arguments)"
    }
    catch {
        Write-GuardLog "Could not inspect shortcut '$ShortcutPath': $($_.Exception.Message)"
        return ""
    }
}

function Disable-StartupFolderEntries {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPathNormalized,
        [Parameter(Mandatory = $true)][string]$TargetFileName
    )

    $changed = $false
    $startupFolders = @(
        @{
            Folder = [Environment]::GetFolderPath("Startup")
            ApprovedPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"
        },
        @{
            Folder = [Environment]::GetFolderPath("CommonStartup")
            ApprovedPath = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"
        }
    )

    foreach ($startupFolder in $startupFolders) {
        if ([string]::IsNullOrWhiteSpace($startupFolder.Folder) -or -not (Test-Path -LiteralPath $startupFolder.Folder)) {
            continue
        }

        $shortcuts = Get-ChildItem -LiteralPath $startupFolder.Folder -Filter "*.lnk" -ErrorAction SilentlyContinue
        foreach ($shortcutFile in $shortcuts) {
            $target = Get-ShortcutTarget -ShortcutPath $shortcutFile.FullName
            if (-not (Test-TargetCommand -CommandText $target -TargetPathNormalized $TargetPathNormalized -TargetFileName $TargetFileName)) {
                continue
            }

            $state = Get-StartupApprovedState -ApprovedPath $startupFolder.ApprovedPath -Name $shortcutFile.Name
            if ($state -eq "Disabled") {
                continue
            }

            try {
                Set-StartupApprovedDisabled -ApprovedPath $startupFolder.ApprovedPath -Name $shortcutFile.Name
                Write-GuardLog "Disabled startup folder shortcut '$($shortcutFile.FullName)'."
                $changed = $true
            }
            catch {
                Write-GuardLog "Could not disable startup folder shortcut '$($shortcutFile.FullName)': $($_.Exception.Message)"
            }
        }
    }

    return $changed
}

function Disable-ScheduledTaskEntries {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPathNormalized,
        [Parameter(Mandatory = $true)][string]$TargetFileName
    )

    if (-not (Test-IsAdministrator)) {
        return $false
    }

    $changed = $false

    try {
        $tasks = Get-ScheduledTask -ErrorAction Stop
    }
    catch {
        Write-GuardLog "Could not enumerate scheduled tasks: $($_.Exception.Message)"
        return $false
    }

    foreach ($task in $tasks) {
        $actionText = (($task.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join " ")
        if (-not (Test-TargetCommand -CommandText $actionText -TargetPathNormalized $TargetPathNormalized -TargetFileName $TargetFileName)) {
            continue
        }

        if ($task.State -eq "Disabled") {
            continue
        }

        try {
            Disable-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction Stop | Out-Null
            Write-GuardLog "Disabled scheduled task '$($task.TaskPath)$($task.TaskName)'."
            $changed = $true
        }
        catch {
            Write-GuardLog "Could not disable scheduled task '$($task.TaskPath)$($task.TaskName)': $($_.Exception.Message)"
        }
    }

    return $changed
}

function Invoke-GuardCheck {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPathNormalized,
        [Parameter(Mandatory = $true)][string]$TargetFileName
    )

    $changed = $false

    try {
        if (Disable-RegistryRunEntries -TargetPathNormalized $TargetPathNormalized -TargetFileName $TargetFileName) {
            $changed = $true
        }
    }
    catch {
        Write-GuardLog "Registry startup check failed: $($_.Exception.Message)"
    }

    try {
        if (Disable-StartupFolderEntries -TargetPathNormalized $TargetPathNormalized -TargetFileName $TargetFileName) {
            $changed = $true
        }
    }
    catch {
        Write-GuardLog "Startup folder check failed: $($_.Exception.Message)"
    }

    try {
        if (Disable-ScheduledTaskEntries -TargetPathNormalized $TargetPathNormalized -TargetFileName $TargetFileName) {
            $changed = $true
        }
    }
    catch {
        Write-GuardLog "Scheduled task check failed: $($_.Exception.Message)"
    }

    return $changed
}

$resolvedTargetPath = $TargetPath.Trim('"')
if (Test-Path -LiteralPath $resolvedTargetPath) {
    $resolvedTargetPath = (Resolve-Path -LiteralPath $resolvedTargetPath).Path
}

$targetPathNormalized = Normalize-PathText $resolvedTargetPath
$targetFileName = [System.IO.Path]::GetFileName($resolvedTargetPath).ToLowerInvariant()

if ([string]::IsNullOrWhiteSpace($targetFileName)) {
    Write-GuardLog "Invalid target path: '$TargetPath'."
    exit 2
}

Write-GuardLog "Guard started. TargetPath='$resolvedTargetPath'; MonitorMinutes=$MonitorMinutes; IntervalSeconds=$IntervalSeconds."

$deadline = (Get-Date).AddMinutes($MonitorMinutes)
do {
    if (Invoke-GuardCheck -TargetPathNormalized $targetPathNormalized -TargetFileName $targetFileName) {
        Write-GuardLog "AweSun startup entry was disabled. Guard exiting."
        exit 0
    }

    if ((Get-Date) -ge $deadline) {
        break
    }

    Start-Sleep -Seconds $IntervalSeconds
}
while ((Get-Date) -lt $deadline)

Write-GuardLog "No enabled AweSun startup entry found before timeout. Guard exiting."
exit 0
