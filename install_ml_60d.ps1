<#
.SYNOPSIS
    Copy Magic Lantern onto a formatted SD card for the Canon EOS 60D.

.DESCRIPTION
    Idiot-proof installer for `autoexec.bin` + the `ML` folder from a downloaded
    ML build into the root of the SD card. Nothing is deleted: if ML files are
    already on the card the script stops and tells you.

    Run this AFTER formatting the card inside the camera
    (60D -> MENU -> wrench tab -> Format card), and AFTER the card has been
    re-inserted into the PC and mounted with a drive letter.

.PARAMETER Card
    Drive letter of the SD card, e.g. E:   (the trailing colon is optional).
    Omit it and the script will list removable drives and ask you to pick one.

.PARAMETER Source
    Folder holding the ML download. Defaults to
    C:\Users\<you>\Downloads\magiclantern.2025-06-20.60D.111

.EXAMPLE
    .\install_ml_60d.ps1 -Card E:
    .\install_ml_60d.ps1 -Card E -Source "D:\ml-builds\magiclantern.2025-06-20.60D.111"

.NOTES
    Requires PowerShell 5.1+ (Windows default). Read-only until you confirm.
    Safety rule: never pull the card while this script is copying.
#>
[CmdletBinding()]
param(
    [string]$Card,
    [string]$Source = "$env:USERPROFILE\Downloads\magiclantern.2025-06-20.60D.111"
)

$ErrorActionPreference = 'Stop'

function Write-Head($text) {
    Write-Host ""
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
    Write-Host $text -ForegroundColor Cyan
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
}

# --- 1. Validate the ML build folder ---------------------------------------
Write-Head "1/4  Checking the Magic Lantern build"
if (-not (Test-Path -LiteralPath $Source)) {
    throw "ML folder not found: $Source`nPass -Source <path> if you moved it."
}

$autoexec = Join-Path $Source 'autoexec.bin'
$mlFolder = Join-Path $Source 'ML'
foreach ($item in @($autoexec, $mlFolder)) {
    if (-not (Test-Path -LiteralPath $item)) {
        throw "This build looks incomplete: '$item' is missing. Re-download or check the archive was fully extracted."
    }
}

# The 60D build must be named for the 60D + firmware 1.1.1.
$setupFir = Get-ChildItem -LiteralPath $Source -Filter '*.FIR' -File -ErrorAction SilentlyContinue
$autoexecSize = (Get-Item -LiteralPath $autoexec).Length
Write-Host "Source : $Source"
Write-Host ("Files  : autoexec.bin ({0:N0} bytes), ML\ folder" -f $autoexecSize)
if ($setupFir) { Write-Host "Helper : $($setupFir.Name) (only needed to update an existing ML install)" }

# --- 2. Find the card ------------------------------------------------------
Write-Head "2/4  Finding the SD card"
# Card readers are reported as BusType USB (or SD), not 'Removable Media', so
# match on bus + capacity and then exclude anything that looks like a real drive.
$smallDisks = Get-CimInstance Win32_DiskDrive |
    Where-Object {
        ($_.MediaType -eq 'Removable Media' -or $_.InterfaceType -in @('USB', 'SD')) -and
        $_.Size -gt 0 -and $_.Size -lt 64GB
    }

$removable = foreach ($disk in $smallDisks) {
    $parts = $disk | Get-CimAssociatedInstance -ResultClassName Win32_DiskPartition
    $logicals = $parts | Get-CimAssociatedInstance -ResultClassName Win32_LogicalDisk
    if ($logicals) {
        $logicals | Select-Object @{n = 'Disk'; e = { $disk.DeviceID }},
                        @{n = 'Model'; e = { $disk.Model }},
                        DeviceID, VolumeName,
                        @{n = 'SizeGB'; e = { [math]::Round($_.Size / 1GB, 1) }},
                        @{n = 'FreeGB'; e = { [math]::Round($_.FreeSpace / 1GB, 1) }}
    } else {
        [pscustomobject]@{
            Disk       = $disk.DeviceID
            Model      = $disk.Model
            DeviceID   = '(no drive letter)'
            VolumeName = 'partition not mounted - format the card in the 60D'
            SizeGB     = [math]::Round($disk.Size / 1GB, 1)
            FreeGB     = $null
        }
    }
}

if (-not $removable) {
    throw "No card reader / small USB or SD disk found at all. Re-insert the card (try another reader/USB port)."
}

$removable | Format-Table -AutoSize | Out-String | Write-Host

if (-not $Card) {
    if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
        throw "No -Card given and stdin is not interactive. Re-run with -Card <letter>, e.g. .\install_ml_60d.ps1 -Card E"
    }
    $Card = Read-Host "Card drive letter (e.g. E)"
}
$Card = $Card.Trim().TrimEnd('\', ':', ' ')
if ($Card.Length -ne 1) { throw "Give just the drive letter, e.g. E" }
$root = "$Card`:\"
if (-not (Test-Path -LiteralPath $root)) { throw "Drive $root is not accessible." }

# Refuse to touch a system drive.
$driveRoot = (Get-Item -LiteralPath $root).PSDrive.Root
if ($driveRoot -eq 'C:\') { throw "Refusing to write to C:. Point -Card at the SD card only." }
# Never offer a large internal disk as a target.
$targetDisk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($Card):'"
if ($targetDisk.Size -gt 64GB) { throw "$root is larger than 64 GB - that is not an SD card. Aborting." }

# --- 3. Confirm nothing is already there ----------------------------------
Write-Head "3/4  Card contents check"
$existing = @()
foreach ($name in 'autoexec.bin', 'ML', 'ML-SETUP.FIR') {
    if (Test-Path -LiteralPath ($root + $name)) { $existing += $name }
}
if ($existing) {
    Write-Head "ML is ALREADY on this card ($($existing -join ', '))."
    Write-Host "Delete those items from the card (or use a different card) before re-installing."
    Write-Host "To update an existing ML install instead, copy only ML-SETUP.FIR + autoexec.bin + ML\ and let the camera handle it."
    throw "Aborted - nothing was changed."
}

Write-Host "Target : $root  (volume: '$((Get-Volume -DriveLetter $Card -ErrorAction SilentlyContinue).FileSystemLabel)')"
Write-Host "Will copy: autoexec.bin, ML\$(if ($setupFir) { ', ' + $setupFir.Name })"
$confirm = Read-Host "Copy now? [y/N]"
if ($confirm -notmatch '^[Yy]') { throw "Cancelled - nothing was changed." }

# --- 4. Copy --------------------------------------------------------------
Write-Head "4/4  Copying (do NOT remove the card)"
Copy-Item -LiteralPath $autoexec -Destination $root -Force
if ($setupFir) { Copy-Item -LiteralPath $setupFir.FullName -Destination $root -Force }
Copy-Item -LiteralPath $mlFolder -Destination $root -Recurse -Force

Write-Host "`nVerifying..."
$srcCount = (Get-ChildItem -LiteralPath $mlFolder -Recurse -File).Count
$dstCount = (Get-ChildItem -LiteralPath ($root + 'ML') -Recurse -File).Count
$srcBytes = (Get-ChildItem -LiteralPath $mlFolder -Recurse -File | Measure-Object Length -Sum).Sum
$dstBytes = (Get-ChildItem -LiteralPath ($root + 'ML') -Recurse -File | Measure-Object Length -Sum).Sum

if ($srcCount -ne $dstCount -or $srcBytes -ne $dstBytes) {
    throw "VERIFY FAILED: source $srcCount files / $srcBytes bytes, card $dstCount files / $dstBytes bytes. Do not use this card - re-copy."
}

Write-Head "Done. $dstCount files, $([math]::Round($dstBytes/1MB,1)) MB on $root"
Write-Host @"

Next steps, in this order:
  1. Use 'Safely Remove Hardware' before pulling the card (a half-written card can
     make the 60D hang on boot because ML sets the DISKBOOT flag).
  2. Put the card in the 60D, power on.
  3. MENU -> third (gear) tab -> 'Magic Lantern menu' must be present. If it is, ML runs.
  4. ML Modules tab -> enable lua, adv_int, img_name, dual_iso/ettr as wanted, then save.
     (Modules are OFF in this build until you enable them.)
  5. Battery above 50% while using ML. Never pull power/battery while the card is writing.

To undo: format the card in the camera, or delete autoexec.bin + ML\ while the camera
is off - then remove ML-SETUP.FIR too.

NOTE ON 'NO USB CABLE': the 60D has no WiFi hardware and this ML build ships no
network module, so the app's ML WiFi tab cannot reach the camera. For cable-free
operation use a card reader (see docs\MAGIC_LANTERN_SETUP.md section 3).
"@
