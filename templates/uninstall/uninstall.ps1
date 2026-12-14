# Removes {{APP_NAME}} from a Windows PC, however it was installed. Attach this script to each
# release, so people can run, in PowerShell:
#
#   irm https://github.com/{{OWNER}}/{{REPO}}/releases/latest/download/uninstall.ps1 | iex
#
# With options:
#
#   & ([scriptblock]::Create((irm https://github.com/{{OWNER}}/{{REPO}}/releases/latest/download/uninstall.ps1))) -DeleteSettings
#
#   -DeleteSettings   delete the settings too; they're kept otherwise
#   -Yes              answer yes to every question
#
# The app's own `uninstall` command is the one place that knows how to remove it: this finds
# the installed program, runs `<command>.exe uninstall` with the options, and waits for the
# program to be gone. A self-contained tool without that command ($HasUninstallCommand
# false) is removed here instead. Without a program to run, it offers to delete the files the
# app left. Either way it takes the install folder off the user's Path, where install.ps1
# put it.
# Written for Windows PowerShell 5.1 and PowerShell 7.
param(
    [switch] $DeleteSettings,
    [switch] $Yes
)

# ==== Configuration: fill these in once ==========================================
$AppName = '{{APP_NAME}}'
$DisplayName = '{{APP_NAME}}'
$Publisher = '{{PUBLISHER}}'
$ProgramName = '{{APP_COMMAND}}.exe'
$InstallFolder = Join-Path $env:LOCALAPPDATA 'Programs\{{APP_NAME}}'
# Kept unless -DeleteSettings is given.
$SettingsFolder = Join-Path $env:APPDATA '{{APP_NAME}}'
# Offered for deletion when the program is already gone.
$OtherFolders = @(
    (Join-Path $env:LOCALAPPDATA '{{APP_NAME}}')
)
# How long the installer's uninstaller may take after the app exits.
$RemovalWaitSeconds = 120
# Whether the program has an `uninstall` command; false for a self-contained tool, which
# this removes itself (one from an installer is left to Settings > Apps).
$HasUninstallCommand = $true
# ==== End of configuration =======================================================

function Write-Line([string] $Text) { Write-Host $Text }

function Confirm-Step([string] $Question) {
    if ($Yes) { return $true }
    $answer = Read-Host "$Question [y/N]"
    return $answer -match '^[yY]'
}

# The installed program: where its uninstall entry says, or else the usual folder.
function Find-Program {
    $keys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($key in $keys) {
        $entries = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
            Where-Object {
                $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -eq $DisplayName -and
                $_.PSObject.Properties['Publisher'] -and $_.Publisher -eq $Publisher -and
                $_.PSObject.Properties['InstallLocation'] -and $_.InstallLocation
            }
        foreach ($entry in $entries) {
            $program = Join-Path $entry.InstallLocation $ProgramName
            if (Test-Path -LiteralPath $program) { return $program }
        }
    }
    $program = Join-Path $InstallFolder $ProgramName
    if (Test-Path -LiteralPath $program) { return $program }
    return $null
}

function Invoke-Uninstall([string] $Program) {
    $arguments = @('uninstall')
    if ($DeleteSettings) { $arguments += '--delete-settings' }
    if ($Yes) { $arguments += '--yes' }
    $process = Start-Process -FilePath $Program -ArgumentList $arguments -NoNewWindow -PassThru
    # Reading the handle first keeps the exit code, which Windows PowerShell otherwise loses.
    $null = $process.Handle
    $process.WaitForExit()
    return $process.ExitCode
}

# Waits for the uninstaller the app handed its program to as it exited.
function Wait-Removal([string] $Program) {
    $deadline = (Get-Date).AddSeconds($RemovalWaitSeconds)
    while ((Test-Path -LiteralPath $Program) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 500
    }
    return -not (Test-Path -LiteralPath $Program)
}

# Tells running programs that the environment changed, so new terminals see the new Path.
function Send-EnvironmentChange {
    if (-not ('Ship.Environment' -as [type])) {
        Add-Type -Namespace Ship -Name Environment -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, UIntPtr wParam, string lParam, uint flags, uint timeout, out UIntPtr result);
'@
    }
    $result = [UIntPtr]::Zero
    # HWND_BROADCAST, WM_SETTINGCHANGE, SMTO_ABORTIFHUNG, five seconds.
    $null = [Ship.Environment]::SendMessageTimeout([IntPtr] 0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref] $result)
}

# Takes $Folder off the user's Path, reading and writing it unexpanded so other entries stay
# as they were.
function Remove-FromUserPath([string] $Folder) {
    $key = Get-Item -LiteralPath 'HKCU:\Environment'
    $current = [string] $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    if (-not $current) { return }
    $entries = @($current -split ';' | Where-Object { $_ })
    $kept = @($entries | Where-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') -ne $Folder.TrimEnd('\') })
    if ($kept.Count -eq $entries.Count) { return }
    Set-ItemProperty -LiteralPath 'HKCU:\Environment' -Name Path -Value ($kept -join ';') -Type $key.GetValueKind('Path')
    Send-EnvironmentChange
    Write-Line "Took $Folder off your Path."
}

# Removes the program's folder, for a tool without an uninstall command. A copy from an
# installer has an entry in Settings > Apps, which removes it properly.
function Remove-Program([string] $Program) {
    $folder = Split-Path $Program
    if ($folder.TrimEnd('\') -ne $InstallFolder.TrimEnd('\')) {
        Write-Line "$AppName was installed with its installer. Uninstall it in Settings > Apps > Installed apps."
        return $false
    }
    if (-not (Confirm-Step "Remove $folder?")) { return $false }
    Remove-Item -LiteralPath $folder -Recurse -Force
    Write-Line "Removed $folder."
    return $true
}

function Invoke-LeftoverCleanup {
    $found = @($OtherFolders | Where-Object { Test-Path -LiteralPath $_ })
    if ($DeleteSettings -and (Test-Path -LiteralPath $SettingsFolder)) {
        $found += $SettingsFolder
    }
    if ($found.Count -eq 0) {
        if (Test-Path -LiteralPath $SettingsFolder) {
            Write-Line "Your settings are still in $SettingsFolder. Add -DeleteSettings to delete them."
        }
        return
    }
    Write-Line "$AppName's files are still here:"
    $found | ForEach-Object { Write-Line "  $_" }
    if (Confirm-Step 'Delete them?') {
        $found | ForEach-Object { Remove-Item -LiteralPath $_ -Recurse -Force }
        Write-Line 'Deleted them.'
    }
}

$program = Find-Program
if (-not $program) {
    Write-Line "$AppName isn't installed."
    Remove-FromUserPath $InstallFolder
    Invoke-LeftoverCleanup
    return
}
if (-not $HasUninstallCommand) {
    if (Remove-Program $program) {
        Remove-FromUserPath (Split-Path $program)
        Invoke-LeftoverCleanup
    }
    return
}
$status = Invoke-Uninstall $program
if ($status -eq 0) {
    if (Wait-Removal $program) {
        Remove-FromUserPath (Split-Path $program)
        Write-Line 'Done.'
    } else {
        Write-Line "$AppName's program is still there. Uninstall it in Settings > Apps > Installed apps."
    }
}
