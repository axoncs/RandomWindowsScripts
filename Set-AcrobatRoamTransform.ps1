#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Registers the ROAMIDENTITY / ROAMLICENSING transform on an already-installed
    Adobe Acrobat so Acrobat updates keep ROAMIDENTITY=1 and ROAMLICENSING=1.

.DESCRIPTION
    Self-contained: the transform (1033.mst, cached as 102e1c.mst) is embedded below.
      1. Finds the per-machine Adobe Acrobat install (Adobe product code AC76BA86-...,
         name starting "Adobe Acrobat", Reader excluded) and works out its packed GUID.
         If there's more than one, pass -ProductCode to pick.
      2. Backs up the registry keys it is about to change (reg export)
      3. Writes the transform into C:\Windows\Installer (SHA-256 checked)
      4. Registers it:
           HKLM\SOFTWARE\Classes\Installer\Products\<packed>  "Transforms" (REG_EXPAND_SZ)
           HKLM\...\Installer\UserData\S-1-5-18\Products\<packed>\Transforms (path -> cached file)
      5. Sets the two keys those properties create, so it works now instead of after the
         next update (REG_SZ "1", in both the 64-bit and 32-bit registry views):
           HKLM\SOFTWARE\Adobe\Licensing\UserSpecificLicensing  Enabled = "1"
           HKLM\SOFTWARE\Adobe\Identity\UserSpecificIdentity    Enabled = "1"
      6. Verifies through the Windows Installer API with the UI suppressed (no popup)
    Safe to re-run: anything already correct is left alone.

.PARAMETER ProductCode
    Optional. Target this product code instead of auto-detecting, e.g.
    {AC76BA86-1033-FFFF-7760-BC15014EA700}

.PARAMETER Force
    Replace an existing, different Transforms value (it is backed up first).

.PARAMETER SkipLicensingKeys
    Don't set the UserSpecificLicensing / UserSpecificIdentity keys (transform only).

.PARAMETER SkipVerify
    Skip the Windows Installer check at the end.

.PARAMETER BackupPath
    Folder for the registry backups. Default: C:\ProgramData\AcrobatTransformFix

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Set-AcrobatRoamTransform.ps1
#>
[CmdletBinding()]
param(
    [string]$ProductCode,
    [switch]$Force,
    [switch]$SkipLicensingKeys,
    [switch]$SkipVerify,
    [string]$BackupPath = (Join-Path $env:ProgramData 'AcrobatTransformFix')
)

$ErrorActionPreference = 'Stop'

# ---- Values taken from the working server ------------------------------------------
# $OrigPath is only a lookup name inside the registry (it never has to exist on disk),
# so the same value works for any Acrobat product code.
$OrigPath       = 'C:\Users\LOCALA~1\AppData\Local\Temp\{F8876209-9B20-4CBD-8D06-CE7393A7BB58}\Acrobat_DC_Web_x64_WWMUI\Adobe Acrobat\TRANSFORMS\1033.mst'
$TransformsValue = '|' + $OrigPath     # leading '|' = secure transform, full path
$PreferredName   = '102e1c.mst'
$MstSha256       = 'CF045BE08DED25AA9BE4A1BF624E48EEF4BFDEF1383A545BBA19228C5757FADC'
$LicensingKeys   = 'SOFTWARE\Adobe\Licensing\UserSpecificLicensing', 'SOFTWARE\Adobe\Identity\UserSpecificIdentity'
$ProductsRoot    = 'SOFTWARE\Classes\Installer\Products'
$UserDataRoot    = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18\Products'
$InstallerDir   = Join-Path $env:SystemRoot 'Installer'

# 102e1c.mst (20,480 bytes): gzip-compressed, then base64.
# Contents: Property table -> ROAMIDENTITY=1, ROAMLICENSING=1, drops InstallShieldTempProp.
$MstB64 = @'
H4sIAAAAAAAC/+2cz0sUYRjH35ldy8rKyn4QEQMJBu3qzO7Mriaoqzvqgj/C9eJxdNdcWXdkdiRDhAg6dugvCG9BEFRXDx47BHkK
OgQGHgo6hKc65Pa8M+/qYhGuBal9P8PzvvP+/L77zlzmeV529c2ZtaXnlz+wHXSwINss1bEjoixVmEc9Y7Iob5ZKpXJ1CRwoGAAA
AAAAAACA/4Lv9A24WWEAAAAAAAAAAAA4fIwwmy6XKcxkBcoddrcq/8EFVrMV8w9Q+X59nVe/4jf3VvZdWVp+NbPwXuL9uoJ+XVf/
mLmRnDLjfXvzX9QxWao2ni37xxeEfmfnHTOfnO54kWzpr16/XugHxdmH3YzhZyYaduq3r5uNe9SXxG+qJp7fIvIalmZzbIYuy3v2
KXoLJumNcLwal+XovvCbea6TcrX7z5//QODv+bBK//g8A/ShD33oQx/60Ic+9KEPfegfBP3K2H/Q+x5k3pn/o2S1ZMfIjpOd8L61
GTtJdorstPiGxpkBAAAAAAAAAABg/zMynBhMJc2h0dTomMYLA6kecyidGupLFYqulc+np3LZfGY0OzN7y7Fnf/IfrAe5X0CiSybf
gMTOb/9DwK6QZD5SkgNeBDvIqvdfcP+E/MsY+9qDxxvfhqfqnz6qZTeaXr5Tqe5KwPdf8PZ5ETe/J2LST8QKloUf5LXwhXwWvo9L
NOgs5Y2Un6M8I/l+krzk+0q+SL6/xJV9jbqA7yNpCLCtFV4lU8gSGXs8qyQmHHvcchWx11lHoU2ezk64Xj/uc9lqKfpjj5THirku
VvYJDaZToaTlWuNWMeu3XyPrsQuuNeHeVJQxe85R8vaElVeszEyukCu6juXaDp1D4Itbbfr46etbiY8ztuf134BnSkTVIkp61skV
bithvtDJbLGYsws0mZnJuXSnaG3l+L4s1sdPk8zH9HY1pKnRaCiiGhG6i7TypI3X8QY9yu8MnsR4ovGEd9G9Vl7U+TBd5wnvp/N+
Op/A4K0xb3reavCpDN7FaGX7aA0PyRYSPfFYd6I1FubrCPcS4Xg8poa7ezRD1XQzEVfVxYjWrKpaM+121Gj/oyEq4SfekLjZmtAN
1WOx/JxCkp9LDAAAAAAAAHDY+QFL8fnxAFAAAA==
'@

# ---- Helpers --------------------------------------------------------------------------
function Write-Step([string]$Msg, [string]$Color = 'Cyan') {
    Write-Host "[*] $Msg" -ForegroundColor $Color
}

function Get-Sha256([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try     { return (-join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('X2') })) }
    finally { $sha.Dispose() }
}

function Expand-Mst([string]$B64) {
    $in  = New-Object System.IO.MemoryStream(, [Convert]::FromBase64String(($B64 -replace '\s', '')))
    $gz  = New-Object System.IO.Compression.GZipStream($in, [System.IO.Compression.CompressionMode]::Decompress)
    $out = New-Object System.IO.MemoryStream
    try     { $gz.CopyTo($out) }
    finally { $gz.Dispose(); $in.Dispose() }
    return , $out.ToArray()
}

function Test-MstFile([string]$Path) {
    (Test-Path -LiteralPath $Path) -and ((Get-Sha256 ([IO.File]::ReadAllBytes($Path))) -eq $MstSha256)
}

function Backup-RegKey([string]$SubKey, [string]$Label) {
    $file = Join-Path $BackupPath ('{0}-{1:yyyyMMdd-HHmmss}.reg' -f $Label, (Get-Date))
    & "$env:SystemRoot\System32\reg.exe" export "HKLM\$SubKey" $file /y /reg:64 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Backup of HKLM\$SubKey failed (reg.exe exit code $LASTEXITCODE)." }
    Write-Step "Backed up HKLM\$SubKey -> $file" 'DarkGray'
}

# MSI "packed" GUID <-> normal GUID. The same shuffle works in both directions:
# reverse the first three groups, then swap the two hex digits of each remaining byte.
#   {AC76BA86-1033-FFFF-7760-BC15014EA700}  <->  68AB67CA3301FFFF7706CB5110E47A00
function Convert-GuidPacking([string]$Value) {
    $g = ($Value -replace '[{}-]', '').ToUpper()
    if ($g -notmatch '^[0-9A-F]{32}$') { throw "'$Value' is not a valid GUID." }
    $s = (-join $g[7..0]) + (-join $g[11..8]) + (-join $g[15..12])
    for ($i = 16; $i -lt 32; $i += 2) { $s += "$($g[$i + 1])$($g[$i])" }
    return $s
}

function ConvertTo-GuidString([string]$Hex32) {
    '{{{0}-{1}-{2}-{3}-{4}}}' -f $Hex32.Substring(0, 8), $Hex32.Substring(8, 4),
        $Hex32.Substring(12, 4), $Hex32.Substring(16, 4), $Hex32.Substring(20, 12)
}

# Per-machine installs whose product code is Adobe's (AC76BA86-...) and whose name starts
# with "Adobe Acrobat" - Reader and other Adobe MSIs (Refresh Manager etc.) are skipped.
function Find-AcrobatProduct($Hklm) {
    $root = $Hklm.OpenSubKey($ProductsRoot)
    if (-not $root) { return }
    try {
        foreach ($packed in $root.GetSubKeyNames()) {
            if ($packed -notmatch '^[0-9A-Fa-f]{32}$') { continue }
            $code = ConvertTo-GuidString (Convert-GuidPacking $packed)
            if ($code -notlike '{AC76BA86-*') { continue }
            $k = $root.OpenSubKey($packed)
            try { $name = [string]$k.GetValue('ProductName') } finally { $k.Close() }
            if ($name -notlike 'Adobe Acrobat*' -or $name -like '*Reader*') { continue }
            $ip = $Hklm.OpenSubKey("$UserDataRoot\$($packed.ToUpper())\InstallProperties")
            if (-not $ip) { continue }   # not installed per-machine
            try { $ver = [string]$ip.GetValue('DisplayVersion') } finally { $ip.Close() }
            [PSCustomObject]@{ Name = $name; Version = $ver; ProductCode = $code; PackedCode = $packed.ToUpper() }
        }
    } finally { $root.Close() }
}

# ---- Main -----------------------------------------------------------------------------
$exitCode = 0
$prodKey = $udKey = $tKey = $null
try {
    # 64-bit registry view, so this also works from a 32-bit host (e.g. an RMM agent)
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)

    # 1. Find Adobe Acrobat (or use -ProductCode) and work out the packed GUID
    if ($ProductCode) {
        $PackedCode = Convert-GuidPacking $ProductCode
    } else {
        $found = @(Find-AcrobatProduct $hklm)
        if ($found.Count -eq 0) {
            throw 'No per-machine Adobe Acrobat install found. Use -ProductCode to target one manually.'
        }
        if ($found.Count -gt 1) {
            $found | Format-Table Name, Version, ProductCode -AutoSize | Out-String | Write-Host
            throw 'More than one Adobe Acrobat install found - re-run with -ProductCode <code> from the list above.'
        }
        $PackedCode = $found[0].PackedCode
    }
    $ProductCode = ConvertTo-GuidString (Convert-GuidPacking $PackedCode)   # normalised {GUID}
    $ProductKey  = "$ProductsRoot\$PackedCode"
    $UserDataKey = "$UserDataRoot\$PackedCode"

    $prodKey = $hklm.OpenSubKey($ProductKey, $true)
    $udKey   = $hklm.OpenSubKey($UserDataKey, $true)
    if (-not $prodKey -or -not $udKey) {
        throw "Product $ProductCode is not installed per-machine on this computer."
    }
    Write-Step "Target: $($prodKey.GetValue('ProductName'))  $ProductCode  (packed $PackedCode)"

    # 2. Work out what (if anything) needs changing
    $current = $prodKey.GetValue('Transforms', $null,
        [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($current -and $current -ne $TransformsValue) {
        if (-not $Force) {
            throw "A different transform is already registered:`n    $current`nRe-run with -Force to replace it (it is backed up first)."
        }
        Write-Step "Replacing existing Transforms value (-Force): $current" 'Yellow'
    }

    $mst = [byte[]](Expand-Mst $MstB64)
    if ((Get-Sha256 $mst) -ne $MstSha256) { throw 'Embedded transform failed its SHA-256 check - the script is damaged.' }

    $tKey   = $udKey.OpenSubKey('Transforms', $true)
    $mapped = if ($tKey) { $tKey.GetValue($OrigPath) } else { $null }

    # Reuse the existing cached copy if it's good; otherwise use 102e1c.mst, or a random
    # name if some other product already owns a file called that.
    if ($mapped -and (Test-MstFile (Join-Path $InstallerDir $mapped))) {
        $cachedName = $mapped
    } else {
        $cachedName = $PreferredName
        while ((Test-Path -LiteralPath (Join-Path $InstallerDir $cachedName)) -and
               -not (Test-MstFile (Join-Path $InstallerDir $cachedName))) {
            $cachedName = '{0:x6}.mst' -f (Get-Random -Maximum 0xFFFFFF)
        }
    }
    $cachedPath = Join-Path $InstallerDir $cachedName

    $needFile = -not (Test-MstFile $cachedPath)
    $needMap  = $mapped -ne $cachedName
    $needProd = $current -ne $TransformsValue

    if (-not ($needFile -or $needMap -or $needProd)) {
        Write-Step 'Transform is already registered - nothing to change.' 'Green'
    } else {
        # 3. Backup
        New-Item -ItemType Directory -Path $BackupPath -Force | Out-Null
        Backup-RegKey $ProductKey 'Classes-Installer-Product'
        if ($tKey) { Backup-RegKey "$UserDataKey\Transforms" 'UserData-Transforms' }

        # 4. Cached transform file
        if ($needFile) {
            [IO.File]::WriteAllBytes($cachedPath, $mst)
            if (-not (Test-MstFile $cachedPath)) { throw "Wrote $cachedPath but its hash doesn't match." }
            Write-Step "Wrote $cachedPath"
        }

        # 5. UserData mapping: original path -> cached file name
        if ($needMap) {
            if (-not $tKey) { $tKey = $udKey.CreateSubKey('Transforms') }
            $tKey.SetValue($OrigPath, $cachedName, [Microsoft.Win32.RegistryValueKind]::String)
            Write-Step "Mapped transform -> $cachedName in UserData\...\Transforms"
        }

        # 6. Product's transform list (what Windows Installer actually reads)
        if ($needProd) {
            $prodKey.SetValue('Transforms', $TransformsValue, [Microsoft.Win32.RegistryValueKind]::ExpandString)
            Write-Step 'Set Transforms value on Classes\Installer\Products'
        }
        Write-Step 'Transform registered - Adobe updates will now keep ROAMIDENTITY / ROAMLICENSING.' 'Green'
    }

    # 7. Licensing / identity keys - what ROAMLICENSING / ROAMIDENTITY create at install.
    #    Written to both registry views so it covers 64-bit and 32-bit Acrobat.
    if (-not $SkipLicensingKeys) {
        $views = @([Microsoft.Win32.RegistryView]::Registry64)
        if ([Environment]::Is64BitOperatingSystem) { $views += [Microsoft.Win32.RegistryView]::Registry32 }
        foreach ($view in $views) {
            $where = if ($view -eq [Microsoft.Win32.RegistryView]::Registry32) { '32-bit view' } else { '64-bit view' }
            $base  = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $view)
            try {
                foreach ($sub in $LicensingKeys) {
                    $k = $base.CreateSubKey($sub)
                    try {
                        $v = $k.GetValue('Enabled')
                        if ($v -is [string] -and $v -eq '1') {
                            Write-Step "HKLM\$sub Enabled=1 already set ($where)" 'DarkGray'
                        } else {
                            $k.SetValue('Enabled', '1', [Microsoft.Win32.RegistryValueKind]::String)
                            Write-Step "Set HKLM\$sub Enabled=1 ($where)"
                        }
                    } finally { $k.Close() }
                }
            } finally { $base.Close() }
        }
    }

    # 8. Verify through Windows Installer - UILevel None means no popup to cancel
    if (-not $SkipVerify) {
        Write-Step 'Verifying with Windows Installer...'
        $installer = $session = $null
        try {
            $installer = New-Object -ComObject WindowsInstaller.Installer
            $installer.UILevel = 2   # msiUILevelNone
            $session = $installer.OpenProduct($ProductCode)
            $rows = foreach ($p in 'ROAMIDENTITY', 'ROAMLICENSING', 'TRANSFORMS', 'DISABLE_ARM_SERVICE_INSTALL', 'DISABLEDESKTOPSHORTCUT') {
                [PSCustomObject]@{ Property = $p; Value = $session.ProductProperty($p) }
            }
        } finally {
            foreach ($o in @($session, $installer)) {
                if ($o) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($o) }
            }
            $session = $installer = $null
            [GC]::Collect(); [GC]::WaitForPendingFinalizers()
        }
        $rows | Format-Table -AutoSize -Wrap | Out-String | Write-Host
        if ($rows[0].Value -ne '1' -or $rows[1].Value -ne '1') {
            throw 'Verification failed: ROAMIDENTITY / ROAMLICENSING are not 1 (see table above).'
        }
        Write-Step 'Verified: ROAMIDENTITY=1 and ROAMLICENSING=1' 'Green'
    }
}
catch {
    Write-Host "[!] $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
}
finally {
    foreach ($k in @($tKey, $udKey, $prodKey)) { if ($k) { $k.Close() } }
}

# Exit code for RMM / scheduled runs (skipped if the code was pasted into a console)
if ($PSCommandPath) { exit $exitCode }
