# Builds a Windows Installer package from the project's WiX source with wix build.
# Defines: Version (the version's numbers, as Windows Installer needs) and Arch always, plus
# the project's own. A define's value may use ${NAME} for environment variables, or be
# powershell-encoded:<file>, the file as PowerShell's -EncodedCommand takes it (base64 of its
# UTF-16 text), for a custom action that runs a script.
#
# Env: SOURCE, OUTPUT, OUTPUT_DIR, VERSION, ARCH, EXTENSIONS, DEFINES (NAME=value lines or a
# JSON object), WIX (the wix command). OUTPUT may hold {name}, {version}, and {arch}.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot 'common.ps1')

$source = $env:SOURCE
if (-not $source -or -not (Test-Path -LiteralPath $source -PathType Leaf)) { Fail "There's no WiX source at '$source'." }
if (-not $env:VERSION) { Fail 'No version was given (version, or SHIP_VERSION).' }
$arch = Get-WindowsArch $env:ARCH
$numbers = Get-VersionNumbers $env:VERSION
$name = Get-OutputName $env:OUTPUT '{name}-{version}-windows-{arch}.msi' ([IO.Path]::GetFileNameWithoutExtension($source)) $arch '.msi'
$outDir = New-Item -ItemType Directory -Force $env:OUTPUT_DIR
$msi = Join-Path $outDir.FullName $name

$arguments = @('build', $source, '-arch', $arch)
foreach ($extension in (Split-List $env:EXTENSIONS)) {
    $arguments += @('-ext', ($extension -split '/')[0])
}
$arguments += @('-d', "Version=$numbers", '-d', "Arch=$arch")
foreach ($define in (Get-Defines $env:DEFINES)) {
    $arguments += @('-d', "$($define.Name)=$($define.Value)")
}
$arguments += @('-o', $msi)

$wix = if ($env:WIX) { $env:WIX } else { 'wix' }
Write-Output "+ wix $(($arguments | ForEach-Object { if ($_.Length -gt 120) { $_.Substring(0, 40) + '…' } else { $_ } }) -join ' ')"
& $wix @arguments
if ($LASTEXITCODE -ne 0) { Fail "wix build exited with $LASTEXITCODE." }
# WiX leaves its debug symbols beside the package; only the package is released.
Remove-Item ([IO.Path]::ChangeExtension($msi, '.wixpdb')) -ErrorAction SilentlyContinue

Write-Outputs @{ path = $msi; name = $name; arch = $arch }
Write-Output "Built $name."
