# Builds a setup program from the project's NSIS script with makensis, defining VERSION,
# VERSION_NUMBERS (MAJOR.MINOR.PATCH without a pre-release suffix, for VIProductVersion,
# which takes numbers only), ARCH, and OUTFILE (where the script's OutFile should point),
# plus the project's defines.
# A define's value may use ${NAME} for environment variables, or be
# powershell-encoded:<file>, as for package-msi.
#
# Env: SCRIPT, OUTPUT, OUTPUT_DIR, VERSION, ARCH, DEFINES (NAME=value lines or a JSON object),
# MAKENSIS. OUTPUT may hold {name}, {version}, and {arch}.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot '..' 'package-msi' 'common.ps1')

$script = $env:SCRIPT
if (-not $script -or -not (Test-Path -LiteralPath $script -PathType Leaf)) { Fail "There's no NSIS script at '$script'." }
if (-not $env:VERSION) { Fail 'No version was given (version, or SHIP_VERSION).' }
$arch = Get-WindowsArch $env:ARCH
$name = Get-OutputName $env:OUTPUT '{name}-{version}-windows-{arch}-setup.exe' ([IO.Path]::GetFileNameWithoutExtension($script)) $arch '.exe'
$outDir = New-Item -ItemType Directory -Force $env:OUTPUT_DIR
$setup = Join-Path $outDir.FullName $name

$numbers = Get-VersionNumbers $env:VERSION
$arguments = @('/V3', '/INPUTCHARSET', 'UTF8', "/DVERSION=$env:VERSION", "/DVERSION_NUMBERS=$numbers", "/DARCH=$arch")
foreach ($define in (Get-Defines $env:DEFINES)) {
    $arguments += "/D$($define.Name)=$($define.Value)"
}
$arguments += @("/DOUTFILE=$setup", $script)

$makensis = if ($env:MAKENSIS) { $env:MAKENSIS } else { 'makensis' }
& $makensis @arguments
if ($LASTEXITCODE -ne 0) { Fail "makensis exited with $LASTEXITCODE." }
if (-not (Test-Path -LiteralPath $setup)) { Fail "makensis made no $name; point the script's OutFile at `${OUTFILE}." }

Write-Outputs @{ path = $setup; name = $name; arch = $arch }
Write-Output "Built $name."
