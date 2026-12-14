# Runs the project's signing command once for each file, with the file's absolute path in
# SHIP_SIGN_FILE. ship has no Windows signing of its own; this is where a code signing
# certificate or a cloud signing service plugs in.
# Env: COMMAND (PowerShell), FILES (paths or wildcard patterns, one per line), SHIP_SECRETS
# (NAME=value lines or a JSON object), SECRET_NAMES (names SHIP_SECRETS must hold).
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot '..' 'package-msi' 'common.ps1')

if (-not $env:COMMAND) { Fail 'No signing command was given.' }
# The secrets the command needs, from one secret of NAME=value lines or a JSON object: each
# is masked in the log and set as an environment variable for the command.
function ConvertFrom-Secrets([string] $Text) {
    $values = [ordered]@{}
    $text = "$Text".Trim()
    if (-not $text) { return $values }
    if ($text.StartsWith('{')) {
        foreach ($property in ($text | ConvertFrom-Json).PSObject.Properties) {
            $values[$property.Name] = [string]$property.Value
        }
    } else {
        foreach ($line in ($text -split "`r?`n")) {
            if (-not $line.Trim()) { continue }
            $at = $line.IndexOf('=')
            if ($at -lt 1) { Fail 'A line of the signing secrets isn''t NAME=value.' }
            $values[$line.Substring(0, $at).Trim()] = $line.Substring($at + 1)
        }
    }
    foreach ($name in $values.Keys) {
        if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { Fail "'$name' in the signing secrets isn't a valid variable name." }
    }
    $values
}

$secrets = ConvertFrom-Secrets $env:SHIP_SECRETS
foreach ($secretName in (Split-List $env:SECRET_NAMES)) {
    if (-not $secrets.Contains($secretName)) {
        Fail "The signing secrets hold no $secretName. Add it to WINDOWS_SIGNING_SECRETS, and pass that secret to the release workflow."
    }
}
foreach ($secretName in $secrets.Keys) {
    foreach ($line in ($secrets[$secretName] -split "`r?`n" | Where-Object { $_.Trim() })) {
        Write-Output "::add-mask::$line"
    }
    [Environment]::SetEnvironmentVariable($secretName, $secrets[$secretName])
}
Remove-Item Env:SHIP_SECRETS -ErrorAction SilentlyContinue
$count = 0
foreach ($pattern in ("$env:FILES" -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
    $matched = @(Get-Item -Path $pattern -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
    if ($matched.Count -eq 0) { Fail "Nothing matches $pattern." }
    foreach ($file in $matched) {
        Write-Output "Signing $($file.Name)"
        $env:SHIP_SIGN_FILE = $file.FullName
        $global:LASTEXITCODE = 0
        Invoke-Expression $env:COMMAND
        if ($LASTEXITCODE) { Fail "The signing command exited with $LASTEXITCODE for $($file.Name)." }
        $count++
    }
}
if ($count -eq 0) { Fail 'No files to sign were given.' }
Write-Output "Signed $count file(s)."
