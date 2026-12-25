# Magic Lantern on the EOS 60D — what works, what doesn't, and the cable-free options

This document is deliberately honest. Read section 1 before you try to use the
**ML WiFi** tab; it changes the plan you had.

Your build: `magiclantern.2025-06-20.60D.111` → Magic Lantern for **EOS 60D,
firmware 1.1.1**. That is the correct build for your camera (ML does **not**
support the 80D at all, so 60D + ML is actually the better pairing).

---

## 1. The showstopper: the 60D has no WiFi hardware

Two independent facts, both verified against your download:

| Check | Result |
|-------|--------|
| EOS 60D built-in WiFi (or Bluetooth) | **None.** DIGIC 4 body from 2010; Canon added WiFi to the 80D, not the 60D. |
| Network modules in your build (`ML/modules/`) | **None.** Present modules: `adv_int`, `arkanoid`, `autoexpo`, `bench`, `deflick`, `dual_iso`, `edmac`, `ettr`, `file_man`, `img_name`, `lua`, `mlv_lite`, `mlv_play`, `mlv_snd`, `pic_view`, `selftest`, `silent`. No `wifi`, no `tcp`, no `mlnet`. |
| TCP/Lua remote script in `ML/scripts/` | **None.** Only demos: `hello`, `calc`, `pong`, `sokoban`, `editor`, `api_test`, `scrnshot`, `recdelay`, `copy2m`, `menutest`, `unload`. No `wifi_tuner`-style server. |

**Consequence:** the **ML WiFi** tab in this app opens a TCP socket to a Lua
remote server on the camera. On a 60D with this build there is **no radio and no
such server**, so it can only ever fail with *"could not connect"* (a
classified, retryable error — never a crash). Selecting it against real hardware
will not do anything until you add a network path (section 4).

What the app *did* buy you: the ML adapter, its wire codec and its tests run
against a **simulated** ML module, so the code path is proven. It is the radio
that's missing, not the software on the laptop side.

---

## 2. Installing ML on the card (the part you asked for)

A helper script does the copy + verification for you once the card is mounted
with a drive letter:

```powershell
cd C:\Users\ibrah\Downloads\Photobooth
.\install_ml_60d.ps1 -Card E
```

It refuses to delete anything, refuses `C:`, asks for confirmation, and verifies
file/byte counts after copying. If it prints the card as
`\\.\PHYSICALDRIVE2  SDHC Card  (no drive letter)`, the card is detected but not
mounted — see **§2b** below. (Card readers report to Windows as `BusType USB`,
not "Removable Media", which is why plain removable-drive detection often misses
them.)

Do this in the camera, not on the PC — it is the only reliably correct way.

1. **Format the card inside the 60D**: menu → wrench tab → **Format card**.
   A low-level format in-camera is important: ML needs a clean FAT and the
   card must be bootable by the camera.
2. **Copy exactly two things to the card root** (after it re-mounts on the PC):
   - `autoexec.bin`
   - `ML/` (the whole folder)
   `ML-SETUP.FIR` is the *installer/update* helper. Copy it to the root too
   **only if** you are installing over an older ML and need to update the
   camera-side setup; for a first install `autoexec.bin` + `ML/` is enough.
   Do **not** copy the folder named `magiclantern.2025-06-20.60D.111` itself —
   its *contents* go to the root.
3. **Insert the card, power on.** ML loads from the card automatically. Open
   **MENU → third tab (gear) → Magic Lantern menu** to confirm it is running.
   No firmware-update step is needed on the 60D when `autoexec.bin` is present;
   use the firmware-update path only if ML does not start.
4. **Modules are off by default** (there is no `ML/lua_task.id` in this build).
   Enable the ones you want in the ML **Modules** tab → press **Set** → save.

### Safety notes (from the build's own `ML/README`, worth repeating)

- Once ML is installed the camera **requires** `autoexec.bin` on the card. If
  you delete ML's files but leave the card in, the camera can hang on boot —
  remove the battery to recover, then format the card in-camera.
- ML is unsigned community firmware: it can brick firmware-flashed behaviour in
  theory. Never pull the battery or the card **while the camera is writing**.
  Wait for the access lamp to stop.
- Keep the battery above ~50% while ML runs; a brown-out mid-write is the real
  risk on this body.
- Removing ML entirely = delete `autoexec.bin` + `ML/` (and `ML-SETUP.FIR`) from
  the card while the camera is off, then format in-camera.

---

## 2b. If Windows sees the card but gives you no drive letter

Measured on your machine: the reader shows up as **Disk 2, "Multiple Card
Reader", 14.8 GB, MBR, one partition typed `0C FAT32 XINT13` at offset 4 MiB —
with no access path and no mounted volume**. `Get-Volume` returns nothing for it,
which means Windows cannot read the FAT32 boot sector, so there is nothing to
assign a letter to. That is normal for a card a Canon formatted with a
camera-specific layout.

**Fix — in this order:**

1. **Format it in the 60D** (MENU → wrench → Format card). This writes the layout
   the camera wants and usually makes the card mount normally on the PC afterwards.
   ⚠️ This erases every photo on the card.
2. Re-insert into the reader. If a letter still does not appear, mount it from an
   **elevated** PowerShell (admin):
   ```powershell
   Add-PartitionAccessPath -DiskNumber 2 -PartitionNumber 1 -AccessPath "E:\"
   ```
   (`diskpart` → `select disk 2` → `select partition 1` → `assign letter=e` does the
   same thing.) Non-admin attempts fail with *"requires elevation"*.
3. Only if step 1 is impossible (camera will not format the card) initialize it on
   the PC: `Initialize-Disk -Number 2 -PartitionStyle MBR` →
   `New-Partition -DiskNumber 2 -UseAllSpace -DriveLetter E` →
   `Format-Volume -DriveLetter E -FileSystem FAT32 -NewFileSystemLabel CANON`.
   **This wipes the card and is destructive — prefer the camera.**

> If ML was ever installed on this card, the camera has the DISKBOOT flag set and
> will **hang on boot** when `autoexec.bin` is missing — remove the battery, then
> either put a fresh ML `autoexec.bin` back on the card or format it in-camera
> after re-inserting.

---

## 2c. The photobooth-useful modules in your build

| Module | Why it matters here |
|--------|---------------------|
| `lua` | Lets you run custom scripts — the escape hatch for anything the app can't do. |
| `adv_int` (intervalometer) | Hands-free shooting timer; camera-side countdown. |
| `ettr` (Extrapolated Auto-Tone) | Dynamic-range bracketing — a "Hulk mode" guest gimmick. |
| `dual_iso` | Two ISOs in one frame; useful for mixed booth lighting. |
| `silent` / `mlv_lite` | Silent shutter / MLV video capture. |
| `img_name` | Predictable file naming — makes the card-reader workflow in §3 trivial to automate. |

---

## 3. Cable-free without any network (recommended)

If your goal was "no USB cable to the laptop", the 60D gives you a simpler and
100%-reliable answer that needs none of the app's Canon code at all:

```
60D + ML  ──shoots──►  SD card  ──pull card──►  USB card reader  ──►  this app
```

1. Shoot the session on the camera (ML `adv_int` for automatic bursts, or a
   remote shutter release — a cheap IR/cable trigger works and is not a data
   cable to the laptop).
2. Pop the card into any USB card reader. Windows mounts it as a normal drive,
   and the reader **enumerates as a mass-storage device, not a camera**, so no
   EDSDK is required.
3. Point **Settings → Photo save folder** at the card, or import the JPEGs from
   the gallery flow. Because ML's `img_name` can pin the naming, an import step
   is easy to script.

This is the path I'd use for a real event on a 60D. Trade-off: no live preview
on the laptop and no instant transfer — photos land on the card first.

---

## 4. If you truly want wireless transfer on the 60D

Only these exist, and all are experimental:

- **Eye-Fi SD card.** The 60D is one of the last Canons with Eye-Fi support, and
  ML's `lua`/core has historical Eye-Fi hooks. Caveats that matter: Eye-Fi cards
  are **discontinued**, the vendor cloud service is **shut down**, and the
  "Eye-Fi Direct" local mode only does an HTTP upload to a preconfigured
  endpoint — it is **not** a general TCP socket, so this app's ML adapter cannot
  speak to it as-is. Treat this as a research spike, and verify ML even boots
  with your specific card revision before buying anything.
- **USB WiFi dongle via a host:** impossible — the 60D has no USB host mode.
- **Swap to a body with built-in WiFi** (80D/R): ironically ML does **not** run
  on the 80D, so you'd use Canon's own Camera Access Point + EDSDK-over-WiFi
  instead of the ML tab.

**Bottom line:** for a 60D, use **USB + EDSDK** (`docs/CANON_SETUP.md`) for a
tethered booth, or the **card-reader** workflow above. Keep the ML WiFi tab for a
future network-capable body or a custom Lua-over-Eye-Fi experiment.

---

## 5. Using the ML WiFi tab today (mock mode)

**Settings → Camera → ML WiFi**, turn **on** *Use mock devices*: you get a
simulated camera (`mock-ml-wifi`) that streams real JPEG frames and answers
capture, so the whole countdown → shoot → review → strip pipeline can be walked
end to end with no hardware. Turn *Use mock devices* **off** and the tab will
report a connection failure against `Settings → Camera address (host:port)` —
expected on a 60D, by design.

## 6. If you later get a network-capable ML body

The app already speaks the protocol; you only need the camera side:

- a Lua script that accepts **newline-delimited JSON**:
  `{"id":1,"method":"eval","expr":"<lua>"}` → `{"id":1,"success":true,"ret":[...]}`
- streamed JPEGs as `{"jpeg":"<base64>"}` lines
- **trigger** and **live-view** expressions are configurable — the defaults
  (`press("SHUTTER_1");release("SHUTTER_1")`, `lv.start()`/`lv.stop()`) and the
  host/port live in Settings, so no rebuild is needed to match your script.

## 7. Honest status table

| Item | State |
|------|-------|
| ML installed on 60D card (steps in §2 + `install_ml_60d.ps1`) | ✅ ready; card currently has NO drive letter, so do §2b first |
| 60D WiFi capability | ⛔ **does not exist** — no radio, no network module in this build |
| ML adapter + codec + state-machine integration + tests | ✅ implemented, `flutter test` green (simulated module) |
| ML WiFi tab against a real 60D | ⛔ cannot connect, by design — shows a retryable error |
| Card-reader cable-free workflow (§3) | ✅ works today, needs no Canon SDK |
| Canon 60D over USB/EDSDK | ⏳ PENDING HARDWARE + SDK sign-off (`docs/CANON_SETUP.md`) |
| Full-res CR2 download over the network path | ⛔ not implemented — consumes streamed JPEGs |
