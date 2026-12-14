# Installs {{APP_NAME}} on a Windows PC, or updates it to the latest release. Attach this
# script to each release, so people can run, in PowerShell:
#
#   irm https://github.com/{{OWNER}}/{{REPO}}/releases/latest/download/install.ps1 | iex
#
# With options:
#
#   & ([scriptblock]::Create((irm https://github.com/{{OWNER}}/{{REPO}}/releases/latest/download/install.ps1))) -Msi
#
#   -Msi            install the Windows Installer package instead of running the setup program
#   -NoModifyPath   don't add the install folder to your Path; say what to add instead
#   -NoOpen         don't open the app afterwards
#
# It downloads the latest release's setup program (or, for a command-line tool, its .zip)
# for this PC into a temporary folder, checks it against the release's SHA256SUMS, and runs
# it silently, for the current user (or unpacks the .zip). Run again, it updates with the same
# kind of installer it was installed with, or says it's up to date. With AddToPath, it puts
# the install folder on the user's Path (no administrator needed); uninstall.ps1 takes it off.
#
# Written for Windows PowerShell 5.1 and PowerShell 7. Everything runs inside one script
# block, so piped to iex it leaves nothing behind in the session, and it never calls exit,
# which would close the window.
& {
    [CmdletBinding()]
    param(
        [switch] $Msi,
        [switch] $NoModifyPath,
        [switch] $NoOpen
    )
    $ErrorActionPreference = 'Stop'
    # Windows PowerShell's progress bar slows downloads down many times over.
    $ProgressPreference = 'SilentlyContinue'

    # ==== Configuration: fill these in once ======================================
    # File names may hold {version} and {arch} (x64 or arm64).
    $AppName = '{{APP_NAME}}'
    # The uninstall entry's DisplayName and Publisher, which find an installed copy.
    $DisplayName = '{{APP_NAME}}'
    $Publisher = '{{PUBLISHER}}'
    $ReleasesDefault = 'https://github.com/{{OWNER}}/{{REPO}}/releases'
    # What comes before the version in a release tag.
    $TagPrefix = 'v'
    # An environment variable that points the script at a local copy of the releases, for tests.
    $ReleasesOverrideVar = '{{ENV_PREFIX}}_RELEASES_URL'
    # A file every release holds, whose name carries the version.
    $VersionAnchor = '{{APP_NAME}}-{version}-macos-universal.pkg'
    $SetupFile = '{{APP_NAME}}-{version}-windows-{arch}-setup.exe'
    $MsiFile = '{{APP_NAME}}-{version}-windows-{arch}.msi'
    # A command-line tool shipped as a .zip (ship's archive, one top folder holding the
    # program): name it, and leave SetupFile and MsiFile empty. It's unpacked into InstallFolder.
    $ZipFile = ''
    # The program the installers put in place, and where they put it by default.
    $ProgramName = '{{APP_COMMAND}}.exe'
    $InstallFolder = Join-Path $env:LOCALAPPDATA 'Programs\{{APP_NAME}}'
    # Put InstallFolder on the user's Path, for a command people type: true for a command-line
    # tool; false for an app opened from the Start menu, or when its installer does it itself.
    $AddToPath = $false
    # Architectures with builds.
    $Architectures = @('x64', 'arm64')
    # Windows 11's first build; 0 for no check.
    $MinimumBuild = 22000
    # ==== End of configuration ===================================================

    # Exit codes from msiexec that mean it installed: done, and done once Windows restarts.
    $InstalledCodes = @(0, 1641, 3010)

    function Write-Line([string] $Text) { Write-Host $Text }

    function Format-Name([string] $Template, [string] $Version, [string] $Arch) {
        $Template.Replace('{version}', $Version).Replace('{arch}', $Arch)
    }

    # The installed copy: its version, its folder, and whether it came from the .msi.
    function Find-Installed {
        $keys = @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        foreach ($key in $keys) {
            $entries = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
                Where-Object {
                    $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -eq $DisplayName -and
                    $_.PSObject.Properties['Publisher'] -and $_.Publisher -eq $Publisher
                }
            foreach ($entry in $entries) {
                $folder = $InstallFolder
                if ($entry.PSObject.Properties['InstallLocation'] -and $entry.InstallLocation) {
                    $folder = $entry.InstallLocation
                }
                # A per-user .msi can be listed under HKLM, so an entry counts only where its program is.
                if (-not (Test-Path -LiteralPath (Join-Path $folder $ProgramName))) { continue }
                return [pscustomobject]@{
                    Version = [string] $entry.DisplayVersion
                    Folder  = $folder
                    FromMsi = [bool] ($entry.PSObject.Properties['WindowsInstaller'] -and $entry.WindowsInstaller -eq 1)
                }
            }
        }
        return $null
    }

    # The copy unpacked from the .zip, with its version from --version, or nothing.
    function Get-ZipInstalled {
        $program = Join-Path $InstallFolder $ProgramName
        if (-not (Test-Path -LiteralPath $program)) { return $null }
        $said = & $program --version 2>$null | Out-String
        $found = if ($said -match '(\d+\.\d+\.\d+)') { $Matches[1] } else { '' }
        return [pscustomobject]@{ Version = $found; Folder = $InstallFolder; FromMsi = $false }
    }

    # Unpacks the .zip's top folder into InstallFolder. A running program can be renamed but not
    # replaced, so old files are moved aside first and deleted on the next run.
    function Install-Zip([string] $Zip) {
        $unpacked = Join-Path $work 'unpacked'
        Expand-Archive -LiteralPath $Zip -DestinationPath $unpacked
        $top = @(Get-ChildItem -LiteralPath $unpacked)
        $source = if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $top[0].FullName } else { $unpacked }
        if (-not (Test-Path -LiteralPath (Join-Path $source $ProgramName))) {
            throw "The download doesn't hold $ProgramName where expected."
        }
        $null = New-Item -ItemType Directory -Force -Path $InstallFolder
        Get-ChildItem -LiteralPath $InstallFolder -Filter '*.old' -Recurse -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
        foreach ($file in (Get-ChildItem -LiteralPath $source -Recurse -File)) {
            $target = Join-Path $InstallFolder $file.FullName.Substring($source.Length).TrimStart('\', '/')
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $target)
            if (Test-Path -LiteralPath $target) { Move-Item -LiteralPath $target -Destination "$target.old" -Force }
            Copy-Item -LiteralPath $file.FullName -Destination $target
        }
    }

    # Tells running programs that the environment changed, so terminals opened from now on
    # see the new Path.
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

    # Adds $Folder to the user's Path, once. The value is read and written unexpanded, so
    # entries like %USERPROFILE%\bin stay as they were. Returns whether it changed anything.
    function Add-ToUserPath([string] $Folder) {
        $key = Get-Item -LiteralPath 'HKCU:\Environment'
        $current = [string] $key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
        $entries = @($current -split ';' | Where-Object { $_ })
        $expanded = $entries | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }
        if ($expanded -contains $Folder.TrimEnd('\')) { return $false }
        $kind = if ($current) { $key.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }
        Set-ItemProperty -LiteralPath 'HKCU:\Environment' -Name Path -Value (($entries + $Folder) -join ';') -Type $kind
        Send-EnvironmentChange
        return $true
    }

    # Runs a program, waits for it, and returns its exit code.
    function Invoke-Program([string] $Program, [string[]] $Arguments) {
        $process = Start-Process -FilePath $Program -ArgumentList $Arguments -PassThru
        # Reading the handle first keeps the exit code, which Windows PowerShell otherwise loses.
        $null = $process.Handle
        $process.WaitForExit()
        return $process.ExitCode
    }

    $work = $null
    try {
        if ([Environment]::OSVersion.Version.Build -lt $MinimumBuild) {
            throw "$AppName needs a newer version of Windows."
        }
        $Releases = [Environment]::GetEnvironmentVariable($ReleasesOverrideVar)
        if (-not $Releases) { $Releases = $ReleasesDefault }

        # The PC's own architecture, which an emulated PowerShell doesn't report.
        $native = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment').PROCESSOR_ARCHITECTURE
        $arch = switch ($native) {
            'AMD64' { 'x64' }
            'ARM64' { 'arm64' }
            default { $native }
        }
        if ($Architectures -notcontains $arch) {
            throw "$AppName runs on $($Architectures -join ' and ') PCs, and this one is $native."
        }

        $work = Join-Path ([IO.Path]::GetTempPath()) ('install-' + [Guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $work

        Write-Line 'Finding the latest release...'
        $sums = Join-Path $work 'SHA256SUMS'
        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$Releases/latest/download/SHA256SUMS" -OutFile $sums
        } catch {
            throw "Couldn't reach GitHub to find the latest release. Check your connection and try again."
        }
        $anchor = '^[0-9a-fA-F]{64} [ *]' + [regex]::Escape($VersionAnchor).Replace('\{version}', '([0-9][0-9.]*)') + '$'
        $version = Get-Content -LiteralPath $sums |
            ForEach-Object { if ($_ -match $anchor) { $Matches[1] } } |
            Select-Object -First 1
        if (-not $version) { throw "The latest release doesn't list $AppName's files. Try again later." }
        Write-Line "The latest release is $AppName $version."

        $installed = if ($ZipFile) { Get-ZipInstalled } else { Find-Installed }
        if ($ZipFile -and $Msi) { throw "-Msi is for an app with a Windows Installer package; $AppName comes as a .zip." }
        if ($installed -and $installed.Version) {
            if ($installed.Version -eq $version) {
                Write-Line "$AppName $version is already installed, the latest release."
                return
            }
            if ([version] $installed.Version -gt [version] $version) {
                Write-Line "$AppName $($installed.Version) is installed, which is newer than the latest release, $version."
                return
            }
        }
        # The two kinds of installer don't know about each other, so an update uses the one
        # that installed the app.
        $useMsi = [bool] $Msi
        if ($installed) {
            if ($Msi -and -not $installed.FromMsi) {
                throw "$AppName is installed with the setup program. Run this without -Msi to update it, or uninstall $AppName first."
            }
            $useMsi = $installed.FromMsi
        }

        $file = if ($ZipFile) { Format-Name $ZipFile $version $arch }
        elseif ($useMsi) { Format-Name $MsiFile $version $arch }
        else { Format-Name $SetupFile $version $arch }
        $path = Join-Path $work $file
        Write-Line "Downloading $file..."
        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$Releases/download/$TagPrefix$version/$file" -OutFile $path
        } catch {
            throw "Couldn't download $file. Check your connection and try again."
        }
        $expected = Get-Content -LiteralPath $sums |
            ForEach-Object { $fields = $_ -split '\s+', 2; if ($fields.Count -eq 2 -and $fields[1].TrimStart('*') -eq $file) { $fields[0] } } |
            Select-Object -First 1
        $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
        if (-not $expected -or $expected -ne $actual) {
            throw "$file doesn't match the release's SHA256SUMS, so it wasn't installed. Try again later."
        }

        Write-Line "Installing $AppName..."
        if ($ZipFile) {
            Install-Zip $path
        } elseif ($useMsi) {
            $code = Invoke-Program 'msiexec.exe' @('/i', "`"$path`"", '/passive', '/norestart')
            if ($InstalledCodes -notcontains $code) { throw "$AppName wasn't installed. The installer stopped with code $code." }
        } else {
            $code = Invoke-Program $path @('/S')
            if ($code -ne 0) { throw "$AppName wasn't installed. The setup program stopped with code $code." }
        }

        $now = if ($ZipFile) { Get-ZipInstalled } else { Find-Installed }
        $program = if ($now) { Join-Path $now.Folder $ProgramName } else { Join-Path $InstallFolder $ProgramName }
        if (-not (Test-Path -LiteralPath $program)) { throw "$AppName wasn't installed. Its program isn't in $(Split-Path $program)." }
        if ($installed -and $installed.Version) {
            Write-Line "Updated $AppName from $($installed.Version) to $version."
        } else {
            Write-Line "Installed $AppName $version."
        }
        if ($AddToPath) {
            $folder = Split-Path $program
            $onPath = @($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }) -contains $folder.TrimEnd('\')
            if ($NoModifyPath) {
                if (-not $onPath) { Write-Line "To run $ProgramName from a terminal, add $folder to your Path." }
            } elseif (Add-ToUserPath $folder) {
                $env:Path = "$env:Path;$folder"
                Write-Line "Added $folder to your Path. Open a new terminal to run $ProgramName there."
            }
        }
        if (-not $NoOpen -and -not $ZipFile) {
            Write-Line "Opening $AppName..."
            Start-Process -FilePath $program
        }
    } catch {
        Write-Line $_.Exception.Message
    } finally {
        if ($work -and (Test-Path -LiteralPath $work)) {
            Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
} @args
