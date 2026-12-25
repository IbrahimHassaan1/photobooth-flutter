<#
  One-shot: rebuild the SD card (Disk 2) as single-partition MBR/FAT32 and copy
  Magic Lantern for the EOS 60D onto it. DESTRUCTIVE to the card. Runs elevated.
  Throwaway prep tool; the reusable installer is install_ml_60d.ps1.
#>
[CmdletBinding()]
param(
    [int]$DiskNumber = 2,
    [string]$DriveLetter = 'E',
    [string]$Source = "$env:USERPROFILE\Downloads\magiclantern.2025-06-20.60D.111"
)
$ErrorActionPreference = 'Stop'
function Step($m) { Write-Host "`n==> $m" -ForegroundColor Cyan }

# --- Guard 1: right disk? --------------------------------------------------
Step "Identifying disk $DiskNumber"
$d = Get-Disk -Number $DiskNumber
Write-Host "  FriendlyName=$($d.FriendlyName)  Size=$([math]::Round($d.Size/1GB,1))GB  Style=$($d.PartitionStyle)"
if ($d.Size -gt 64GB) { throw "Disk $DiskNumber is >64 GB - not the SD card. Aborting." }
if ($d.IsBoot -or $d.Bootable) { throw "Disk $DiskNumber is a boot/system disk. Aborting." }
if ($d.NumberOfPartitions -ge 0) {
    $sys = Get-Partition -ErrorAction SilentlyContinue |
        Where-Object { $_.AccessPaths -match '\\?(C:|\\\w+\\)' } |
        Where-Object { $_.DiskNumber -eq $DiskNumber }
    # Refuse if the disk hosts the Windows boot/page files.
    if ((Get-CimInstance Win32_DiskPartition -Filter "DiskIndex=$DiskNumber" |
            Get-CimAssociatedInstance -ResultClassName Win32_LogicalDisk |
            Where-Object { $_.DeviceID -eq 'C:' })) { throw "Disk $DiskNumber hosts C:. Aborting." }
}

# --- Guard 2: ML source present? ------------------------------------------
Step "Checking Magic Lantern build"
$autoexec = Join-Path $Source 'autoexec.bin'
$mlFolder = Join-Path $Source 'ML'
foreach ($i in @($autoexec, $mlFolder)) {
    if (-not (Test-Path -LiteralPath $i)) { throw "Missing $i - wrong -Source path?" }
}
Write-Host "  OK: autoexec.bin + ML\ found"

# --- Rebuild the partition table with diskpart (state-aware) ----------------
Step "Rebuilding disk $DiskNumber as MBR + single FAT32 partition via diskpart"
$d = Get-Disk -Number $DiskNumber
$dp = Join-Path $env:TEMP "dp_$DiskNumber.txt"
# Canonical wipe: always clean -> MBR -> single full-size primary -> FAT32 -> assign -> active.
# Doing this unconditionally avoids state races (clean empties the partition table, so
# `create partition` MUST follow it even if the disk had partitions when we started).
$lines = @(
    "select disk $DiskNumber",
    'online disk noerr',
    'clean',
    'convert mbr',
    'create partition primary',
    'format fs=fat32 quick label="CANON60D"',
    "assign letter=$DriveLetter",
    'active', 'exit')
$lines -join "`r`n" | Set-Content -LiteralPath $dp -Encoding ascii
Write-Host ("  diskpart script:`n" + ($lines -join "`n"))
& diskpart /s $dp
Remove-Item $dp -ErrorAction SilentlyContinue

# Give Windows a moment to register the new volume; retry before giving up.
$vol = $null
for ($i = 0; $i -lt 10; $i++) {
    Start-Sleep -Seconds 2
    $vol = Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -eq $DriveLetter }
    if ($vol) { break }
    $part = Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($part) { Add-PartitionAccessPath -DiskNumber $DiskNumber -PartitionNumber $part.PartitionNumber -AccessPath "$DriveLetter`:\" }
}
if (-not $vol) { throw "No volume appeared on $DriveLetter`: after partitioning - re-check DiskNumber." }
Write-Host "  Now: $DriveLetter : $($vol.FileSystem) '$($vol.FileSystemLabel)' $([math]::Round($vol.Size/1GB,1))GB"
if ($vol.FileSystem -notmatch 'FAT') { throw "Not FAT - got '$($vol.FileSystem)'." }
if ((Get-Disk -Number $DiskNumber).PartitionStyle -ne 'MBR') { throw "Disk is not MBR." }

$root = "$DriveLetter`:\"
# --- Copy Magic Lantern -----------------------------------------------------
Step "Copying Magic Lantern to $root"
Copy-Item -LiteralPath $autoexec -Destination $root -Force
Copy-Item -LiteralPath $mlFolder -Destination $root -Recurse -Force
$fir = Get-ChildItem -LiteralPath $Source -Filter '*.FIR' -File -ErrorAction SilentlyContinue
if ($fir) { Copy-Item -LiteralPath $fir.FullName -Destination $root -Force }

# --- Verify -----------------------------------------------------------------
Step "Verifying copy (file + byte counts)"
$sCount = (Get-ChildItem -LiteralPath $mlFolder -Recurse -File).Count
$dCount = (Get-ChildItem -LiteralPath ($root + 'ML') -Recurse -File).Count
$sBytes = (Get-ChildItem -LiteralPath $mlFolder -Recurse -File | Measure-Object Length -Sum).Sum
$dBytes = (Get-ChildItem -LiteralPath ($root + 'ML') -Recurse -File | Measure-Object Length -Sum).Sum
if ($sCount -ne $dCount -or $sBytes -ne $dBytes) { throw "VERIFY FAILED: src $sCount/$sBytes vs card $dCount/$dBytes." }
if (-not (Test-Path ($root + 'autoexec.bin'))) { throw "autoexec.bin missing!" }
Write-Host "  ML: $dCount files / $([math]::Round($dBytes/1MB,1)) MB  [matches source]; autoexec.bin present"

Step "Done."
Write-Host @"
Card = MBR/FAT32 'CANON60D' with Magic Lantern at root:
  $root\autoexec.bin
  $root\ML\$(if ($fir){"`n  $root\$($fir.Name)"})

NEXT: safely-eject -> card in 60D -> MENU/gear tab shows 'Magic Lantern menu'.
If ML does not auto-start: MENU -> wrench -> 'Firmware update' -> picks ML-SETUP.FIR
to set the boot flag. Do NOT reformat in-camera afterwards (that would erase ML).
Then enable modules (lua, adv_int, img_name, dual_iso/ettr) - they are OFF by default.
"@
