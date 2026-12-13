# GKI + KernelSU-Next + SUSFS kernel for Pixel 11 Pro XL (kodiak)

Builds a **GKI kernel with KernelSU-Next and SUSFS** for:

| | |
|---|---|
| Device | Pixel 11 Pro XL / **kodiak** / Tensor G6 |
| Build | Android **17**, `CD1A.260905.001.B1` (16238327) |
| Kernel now on the phone | `6.12.69-android16-9-g84174099` (Wild Kernel) |
| Stock kernel lineage | `6.12.69-android16-6-g6a49175400c0-ab16238327-4k` |
| KMI | **android16-6.12** (GKI) |
| Output | AnyKernel3 zip + raw `Image` / `Image.lz4` |

This is the same shape as the Nothing Phone (2a) `KernelSU-Next-SUSFS` repo, but every
Pixel-specific decision below is pinned to evidence read off the device rather than to
habit. The one that matters is the KMI line.

---

## Why `android16-6.12`, and not `android17-6.18`

Android 17's ACK line is **6.18** (`common-android17-6.18-*`, confirmed from
`kernel/manifest`), and it would be easy to reach for it. It would also produce a kernel
whose vendor modules cannot load.

```
$ adb shell uname -r
6.12.69-android16-9-g84174099

$ adb shell su -c "strings /vendor/lib/modules/*.ko | grep -m1 vermagic="
vermagic=6.12.69-android16-6-g6a49175400c0-ab16238327-4k SMP preempt mod_unload modversions aarch64

$ adb shell su -c "ls /vendor/lib/modules | wc -l"
128
```

The device is **`CONFIG_MODVERSIONS=y`** (`modversions` in that vermagic), so the kernel
compares **symbol CRCs** against the 128 prebuilt modules Google ships in
`/vendor/lib/modules`. Those CRCs are frozen per **KMI generation** — which is exactly what
Google's branch names encode. Building from `android17-6.18` gives a different CRC set and
every vendor module rejects with `disagrees about version of symbol`: dead Wi-Fi, camera,
audio, or no boot at all.

Within the KMI line the dated branches are interchangeable for CRC purposes:

```
common-android16-6.12-2026-03   v6.12.69   <<< the sublevel the phone is running now
common-android16-6.12-2026-06   v6.12.81
common-android16-6.12-2026-09   newest dated release of this KMI line
common-android16-6.12-lts       moving target
```

The default here is **2026-03 / 6.12.69**, because that reproduces the sublevel the device
boots today — the least surprising thing to hand a Pixel. The workflow gates on the
`Makefile` `SUBLEVEL` matching `expected_sublevel`, so a wrong branch fails in two minutes
instead of after a two-hour build plus a flash.

Two further facts that make this work at all:

- **`# CONFIG_MODULE_SIG_FORCE is not set`** on the device → unsigned modules may load,
  which is what lets KernelSU/SUSFS work in the first place.
- With `CONFIG_MODVERSIONS=y` the kernel's `same_magic(..., has_crcs=true)` **skips the
  version token** of the vermagic and compares only the flag part, so the CRCs are the real
  gate, not the release string. That is why a kernel reading `6.12.69-android16-9-g84174099`
  happily loads modules built for `6.12.69-android16-6-…-ab16238327-4k`.

*(`CONFIG_MODULE_SCMVERSION` is therefore **not** pinned here — unlike the phone-2a build,
where the stock vendor modules carried it. This device's vermagic has no `scmversion`
token, so there is nothing to match.)*

---

## Where this lives

It is published into the repo that already hosts the Nothing Phone (pacman) pipeline —
`KillaKev/KernelSU-Next-SUSFS` — as a **second workflow**, on a branch so the change is reviewable:

| in the repo | what it is |
|---|---|
| `.github/workflows/build-kernel-kodiak.yml` | this workflow (pacman keeps `build-kernel.yml`) |
| `.github/scripts/kodiak/susfs.config` | the kconfig fragment (pacman keeps `.github/scripts/susfs.config`) |
| `.github/scripts/kodiak/verify_boot_img.py`, `verify_kernel_image.sh` | the gates |
| `.github/boot-template/kodiak/{stock-header.bin,init-boot-header.bin,boot_a-header.patched.bin,SOURCE.md}` | reference headers + provenance |
| `README-kodiak.md` | this document (the repo's root README is the pacman one) |

The `kodiak/` namespace is not cosmetic: the repo already contains `verify_boot_img.py`,
`susfs.config`, a `boot-template/` directory, a root `README.md` and `.gitattributes` for the Nothing
build, so writing to those paths would have silently broken a working pipeline.

## Publishing it

```powershell
# plan only: clones, checks for collisions, stages the additions, pushes nothing
powershell -ExecutionPolicy Bypass -File C:\Users\coolk\workspace\pixel11_kernel_ci\push_update.ps1

# create the branch and publish
powershell -ExecutionPolicy Bypass -File C:\Users\coolk\workspace\pixel11_kernel_ci\push_update.ps1 -Push
```

The script only ever **adds** files: it aborts if a destination already exists with different
content, and it aborts if the staged change is anything other than new files (status `A`). It pushes
to a branch (`kodiak-ci` by default), never to `main` — merge when you are happy, or delete the branch
to undo.

## Running the build

**Actions → Build GKI kernel (KernelSU-Next + SUSFS) - Pixel 11 Pro XL / kodiak → Run workflow**,
or from this folder:

```powershell
powershell -ExecutionPolicy Bypass -File C:\Users\coolk\workspace\pixel11_kernel_ci\trigger_run.ps1 -Watch
```

| Input | Default | Meaning |
|---|---|---|
| `factory_image` | *(required)* | The **Download link** of a kodiak image on <https://developers.google.com/android/images> (`https://dl.google.com/dl/android/aosp/kodiak-<build>-factory-<hash>.zip`). The workflow reads the stock `uname -r`, the build timestamp (`uname -v`), the KMI and the security patch level out of it, and uses its `boot.img` as the base of the new one. The page builds its list with JavaScript, so a script cannot pick a build for you. |
| `kernel` | `match` | `match` = the kernel that image ships, built from the exact commit named by the `-g<hash>` in its `uname -r`. Or another release of the **same KMI**: `2026-06`, `android16-6.12-2026-06`, `6.12.81`, `latest`, or a release tag such as `android16-6.12-2026-06_r5` (a branch means its newest tagged release). The `uname -r` is not typed in: for another release it is the one Google's certified GKI build of that release reports. The build timestamp is always the factory kernel's. |
| `patches` | `ksu-susfs` | `ksu-susfs`, `ksun-only` (no SUSFS), or `none` = **VANILLA CONTROL**. Anything but `none` also gets the full heybooboo feature set (phases 1-5) and NoMount. |

Everything else is fixed: KernelSU-Next is `pershoot/KernelSU-Next@dev-susfs`, SUSFS is the tip of the
GitLab branch for the KMI, and the userspace (the manager APK with `ksud` inside) is **built in the
same run from the same KernelSU commit** - see [The manager is built with the kernel](#the-manager-is-built-with-the-kernel).

Output: `<name>-manager-spoofed.apk` is the only KernelSU manager this kernel accepts, and
`<name>-swap-manager.sh` installs it and removes the one it replaces.
`<name>-boot.img` is the factory `boot.img` with its kernel swapped by `magiskboot` from the
**latest Magisk APK**, so the header, kernel compression, partition size and AVB footer are the
factory ones (`verify_boot_img.py` checks this and that the kernel inside is byte-identical to the
built `Image`). `<name>-AnyKernel3.zip` is still produced for KernelFlasher.

**Automatic gates** (no manual step): after the build, the workflow pulls the stock side out of the
factory image it already read and runs two checks. A red gate fails the job, but the artifacts are
still uploaded, and the run summary shows both results.

- `crc_gate.py` - every module the phone loads (the `vendor_kernel_boot` ramdisk + `vendor_dlkm` +
  `system_dlkm`, ~400 `.ko`; the running filesystem only shows about half) against this kernel's
  `Module.symvers`. `rust_binder` is excluded: its Rust symbol names carry a crate hash, so it cannot
  load on any non-Google build, and the phone uses the built-in binder.
- `struct_gate.py` - no struct that vendor modules access (`task_struct`, `tcp_sock`, `sk_buff`, ...)
  moved a member or changed size, compared with the stock kernel's own BTF (cut out of its `Image`).
  Other structs are only counted: hundreds legitimately differ between builds and no module touches them.

Reports: `<name>-crc-report.txt`, `<name>-struct-report.txt`.

Expect **~45–90 minutes** for `ksu-susfs` (kleaf `--config=fast --config=stamp`, one
architecture, no GKI module build), plus about 15 minutes up front for the manager job, which
has to finish before the kernel job starts.

### The manager is built with the kernel

The kernel and the KernelSU manager are a pair in two ways, and each has cost root once:

| What must match | What a mismatch looks like | When it bit |
|---|---|---|
| `KERNEL_SU_UAPI_VERSION` (kernel ↔ `ksud`/manager) | no `su`, modules do not load, nothing in the UI says why | 2026-10-04, 2026-12-13 |
| the manager APK's signing certificate (the kernel only "crowns" an APK whose certificate it was compiled to accept) | the manager says **Not installed** | 2026-12-13 |

Until 2026-12-13 the workflow downloaded the manager from upstream's "Build Manager CI". That
needed a token, the API call was refused on the run that mattered, and the kernel shipped alone.
On the phone, the previous manager carried the same upstream certificate as the new one, so the
kernel kept crowning the **old** one (wrong uapi, so no root) until it was uninstalled.

So the run now starts with a `manager` job (`.github/workflows/build-ksu-manager.yml`):

1. clones `pershoot/KernelSU-Next@dev-susfs` and records the commit;
2. builds `ksuinit`, `ksud` and the **spoofed** manager from it, the way the fork's own CI does;
3. signs the APK with a key generated for that job and destroyed afterwards;
4. publishes the commit and the certificate's size and SHA-256.

The kernel job then builds KernelSU from **that commit** and replaces `KSU_NEXT_MANAGER_LIST` in
KernelSU's `Kbuild` with **that certificate**. Three gates hold it together: commit and uapi are
compared before the compile (`ksu-userspace.sh`), the APK is checked the way the kernel checks it
(certificate, v2 signature only, `ksud` inside), and the finished `Image` must contain this run's
certificate and must not contain upstream's.

What this means in practice:

- **One kernel, one manager.** A kernel from run N accepts only the APK from run N. An older
  manager, an upstream release or a manager from another run shows "Not installed". The APK is in
  the kernel's artifact; if it is lost and the artifact has expired, rebuild.
- **A new kernel always needs its manager installed** before root works - see
  [After the flash: swap the manager](#after-the-flash-swap-the-manager).
- **The key is not kept anywhere.** This repository is public and the key decides which app the
  kernel gives root to, so it never leaves the runner. Only the certificate's hash is published,
  and that is in every APK anyway.
- The manager cannot patch boot images for LKM mode (the fork's LKMs are not built). This kernel has
  KernelSU built in, so nothing uses that.
- `build-ksu-manager.yml` can be run by hand to check that the recipe still builds. No kernel
  trusts the APK from such a run.

While it runs:

```powershell
powershell -ExecutionPolicy Bypass -File C:\Users\coolk\workspace\pixel11_kernel_ci\fetch_log.ps1 -StatusOnly
powershell -ExecutionPolicy Bypass -File C:\Users\coolk\workspace\pixel11_kernel_ci\fetch_log.ps1
```

### `patches: none` is not a toy

The vanilla control builds the *same* pinned tree, the *same* patched-`gki_defconfig` path and
the *same* release-string machinery, but with no KernelSU/SUSFS at all. If a build fails, that
separates "the recipe/kleaf is wrong" from "the patches are wrong" in one run — the same trick
that paid for itself on the phone-2a pipeline.

---

## What each step does

| # | Step | Why it exists |
|---|---|---|
| 1 | Free disk space | The runner died with `No space left on device` writing its own log on a previous project. Reclaims, then fails loudly if <45 GB is free. |
| 2 | Add swap | Plain 16 GB swapfile (no third-party action). clang/lld spikes past the runner's RAM; an OOM kill mid-compile looks like a mystery failure. |
| 3 | `repo init` + `repo sync` | kleaf needs the whole multi-repo tree (`common`, `build`, `prebuilts`). Asserts the branch exists first and prints the candidates if not. 3 attempts, since the sync pulls tens of GB. |
| 4 | Sublevel / KMI gate | The cheapest guard there is: `6.12` line + `SUBLEVEL == expected`. Wrong branch = wrong release string; wrong KMI line = modules do not load. |
| 5 | Pin the build clock | `SOURCE_DATE_EPOCH` / `KBUILD_BUILD_TIMESTAMP` derived from the device's patch level, so rebuilds are reproducible. |
| 0 | `manager` job | Builds the spoofed KernelSU-Next manager from the kernel's own KernelSU commit, signed with a per-run key. Runs first because the kernel compiles in its commit and certificate. |
| 6 | KernelSU-Next install | Its own `kernel/setup.sh` does the tree wiring, pinned to the commit the manager job built; `KSU_NEXT_MANAGER_LIST` is replaced with that manager's certificate. **Never** apply susfs4ksu's `10_enable_susfs_for_ksu.patch` on top - it targets upstream KernelSU and only produces rejects. |
| 6b | Manager pairing gate | `ksu-userspace.sh`: same commit, same uapi, `ksud` inside the APK; stages the APK and `swap-manager.sh` into the artifact. After the build a second gate greps the `Image` for the certificate. |
| 7 | KSU↔SUSFS API gate | Fails in ~2 min if the fork's `Kconfig` lacks `KSU_SUSFS`; otherwise every `CONFIG_KSU_SUSFS*` would be silently dropped and SUSFS would hide nothing. |
| 8 | SUSFS patch | GitLab clone, optional commit pin, the two **6.12 pre-patch fixups** (`>=58` drop the `dma-buf` include in `fs/exec.c`; `>=69` `vma_data_pages` → `vma_pages`) and the two **post-patch helpers** (`VMA_PAD_START`, `page_size_compat.h`). Any `.rej` fails the run. |
| 9 | Config | `.github/scripts/kodiak/susfs.config` patched into `gki_defconfig`, then re-grepped; the control build asserts `CONFIG_KSU*` is absent. |
| 10 | Disable `check_defconfig` | kleaf's own guard would fail the build for patching `gki_defconfig` - which is the point for us. Also drops the ABI protected-exports list, since KSU/SUSFS export extra symbols. |
| 11 | Kill `-dirty`/`-maybe-dirty` | Otherwise `UTS_RELEASE` ends in `-maybe-dirty`, and that string reaches the vermagic and the device. Also commits the tree so SCM sees it clean; then asserts. |
| 12 | kleaf build | `--config=fast --config=stamp //common:kernel_aarch64/Image //common:kernel_aarch64/Image.lz4`. Only the kernel Image: the 128 vendor modules are prebuilt on-device. |
| 13 | (optional) bypass Image | Only when the input asks. |
| 14 | Verify the Image | `.github/scripts/kodiak/verify_kernel_image.sh`: arm64 magic at `0x38`, release prefix, no dirty marker, and KernelSU/SUSFS markers present - or **absent** for the control. |
| 15 | boot.img (optional) | `mkbootimg.py --header_version 4 --kernel Image.lz4` (no `--os_version`, exactly like stock) from AOSP's `platform/system/tools/mkbootimg`, then `verify_boot_img.py` checks every header field against `.github/boot-template/kodiak/stock-header.bin` — the first 4 KB of **Google's factory `boot.img`**. `avb` mode adds an `avbtool add_hash_footer` and checks the size against the real partition. |
| 16 | AnyKernel3 | Clones the GKI AnyKernel3, forces `do.devicecheck=1` + `device.name1=kodiak` (upstream ships it OFF, i.e. flashable to any GKI device), drops in `Image`/`Image.lz4`, zips, uploads. |
| 17 | Summary | A run summary with the refs, the artifact name and both flashing routes. |

---

## Flashing — and the one thing to do first

**Back up the boot partition you are about to replace.** The phone is rooted, so this is one
command and it is the whole rollback story:

```powershell
$PT="C:\Users\coolk\Downloads\platform-tools"
& "$PT\adb.exe" shell su -c "dd if=/dev/block/by-name/boot_a of=/sdcard/boot_a-pre-ci.img"
& "$PT\adb.exe" pull /sdcard/boot_a-pre-ci.img C:\Users\coolk\workspace\pixel11\boot_a-pre-ci.img
```

*(The phone is on slot `_a`; on slot `_b` both the backup source and the flash target are
`boot_b`. The Wild Kernel zip you already have is a second, independent rollback path.)*

### Path 1 — AnyKernel3 (recommended)

Install `<artifact>-AnyKernel3.zip` with **KernelFlasher** (or any AnyKernel3 flasher).

Why this is the default: AK3 repacks the **live** boot partition **on the phone** with
`magiskboot`, so the boot header (kernel/ramdisk addresses, OS version, patch level), the
ramdisk and the AVB metadata are preserved byte-for-byte, and `patch_vbmeta_flag=auto` handles
the verification flags. It refuses a non-6.12 kernel outright, and this repo's zip has
`do.devicecheck=1` + `device.name1=kodiak`, so it will not flash to any other device.

### Path 2 — Image.lz4 + MagiskBoot (no flasher app)

```powershell
& "$PT\adb.exe" push <artifact>-Image.lz4 /data/local/tmp/
& "$PT\adb.exe" shell su -c "cd /data/local/tmp && magiskboot unpack /dev/block/by-name/boot_a && cp Image.lz4 kernel && magiskboot repack /dev/block/by-name/boot_a new-boot.img && dd if=new-boot.img of=/dev/block/by-name/boot_a"
```

MagiskBoot can be taken from any AnyKernel3 zip or the Magisk APK's `lib/arm64-v8a/`.

### Path 3 — `boot.img` through fastboot (`boot_img: plain` or `avb`)

```powershell
& "$PT\fastboot.exe" flash boot C:\path\to\<artifact>-boot.img
& "$PT\fastboot.exe" reboot
```

This is not guesswork — it is now *measured* against Google's own factory image for this build.

The header is **v4**, which carries no kernel/ramdisk/tags addresses and a fixed 4096-byte page
size — so the image is a 1584-byte header + padding to 4096 + the kernel. The fields that could
still be wrong are `os_version`, `os_patch_level`, `cmdline` and `signature_size`, and the trap
turned out to be `os_version`, because **Android writes that into `init_boot.img` and leaves it zero
in `boot.img`**:

```
                          header  kernel_size  ramdisk_size  os_version             cmdline
boot.img       (factory)  v4          20230712             0  0x0          0.0.0     ""
init_boot.img  (factory)  v4                 0       2667913  0x220001a9   17.0.0/09  ""
```

So stock kodiak `boot.img` has **`os_version = 0`** (patch level 0 too), while `init_boot.img` carries
17.0.0 / 2026-09. Two earlier revisions of this file got that wrong in opposite directions: the first
copied the *patched* `boot_a` (right value, wrong provenance), the second inferred from `init_boot`
(wrong value). That is precisely why the reference is now the factory image's `boot.img`.

`.github/boot-template/kodiak/stock-header.bin` is the first 4 KB of that file, so
`verify_boot_img.py` compares our header field-for-field against Google's. The build passes **no**
`--os_version` / `--os_patch_level` by default (mkbootimg then writes 0, like stock); the two inputs
exist only so a future OTA that changes this can be accommodated, and the verifier fails the run if the
result stops matching. Full provenance — including the failed attempts to obtain the image
programmatically — is in [`.github/boot-template/kodiak/SOURCE.md`](.github/boot-template/kodiak/SOURCE.md).

Use this route when the phone is **not booted** (a bad kernel → bootloop → fastboot is the only
way back in), or when you would rather not depend on a flasher app. On a normal, booted phone
Path 1 is still lower risk: it replaces only the kernel inside the live boot image, whereas this
replaces the whole boot partition.

`avb` mode additionally appends an `avbtool add_hash_footer` with a freshly generated test key,
sized to the real 64 MiB partition — what WildKernels ship. `plain` leaves `signature_size 0`,
exactly like stock; on an unlocked bootloader both flash and boot.

To refresh the reference after an OTA (re-extract the factory image, then):

```powershell
python -c "open(r'C:\Users\coolk\workspace\pixel11_kernel_ci\.github\boot-template\kodiak-stock-header.bin','wb').write(open(r'C:\Users\coolk\Downloads\<new-build>\boot.img','rb').read(4096))"
```

The other dumps in that folder are kept for the record: `kodiak-init_boot-header.bin` (the init_boot
header whose `os_version` misled an earlier revision) and `kodiak-boot_a-header.patched.bin` (the
patched slot-A header).

A note on what this purchase gives you: the footer is signed with a **generated test key**, so
the image is not "trusted" by Google in any cryptographic sense — that is not what AVB is for
here. It exists so that the partition has a well-formed footer of the right size, which is what
the flash path expects. Your device's `green`/`locked` state comes from your own boot-chain
setup, not from this signature.

---

## After the flash: swap the manager

Every kernel from this workflow accepts exactly one manager, the `<artifact>-manager-spoofed.apk`
from its own run. Until that APK is installed the phone has **no root**, however healthy the
kernel is. Do this on the first boot of a new kernel, before judging anything else:

```bash
# Git Bash, from the folder the artifact was extracted to
ADB="/c/Users/coolk/OneDrive/Documents/platform-tools/adb.exe" \
  bash <artifact>-swap-manager.sh <artifact>-manager-spoofed.apk
```

The script (`.github/scripts/kodiak/swap-manager.sh`, also shipped in the artifact):

1. installs the new APK - a spoofed manager has a random package name, so this never *replaces*
   the old one, it lands next to it;
2. finds every other user-installed app that contains `lib/arm64-v8a/libksud.so` (that is, every
   other KernelSU manager, whatever its package name) and uninstalls it after asking (`-y` skips
   the question, `-n` only shows what it would do);
3. opens the new manager once, which makes it install its own `ksud` to `/data/adb/ksud`;
4. reports whether `adb shell su` works.

Then, by hand:

- **Turn root for adb shell back on** if you use it: the new manager is a new app and the shell's
  grant does not carry over (Superuser tab → show system apps → Shell). App grants and module
  settings live in `/data/adb` and are untouched.
- **Reboot once.** On the first boot the old `ksud` was still in `/data/adb`, so the modules did
  not load (no Zygisk/LSPosed, bootloader state shows unlocked). After the reboot they do.

The same by hand, if the script is not available:

```powershell
& "$PT\adb.exe" install <artifact>-manager-spoofed.apk
& "$PT\adb.exe" shell pm list packages -3        # find the old manager's random package name
& "$PT\adb.exe" shell pm uninstall <old.manager.package>
```

Symptoms and what they mean:

| Symptom | Cause |
|---|---|
| Manager home screen says **Not installed** | This APK is not the one the running kernel accepts (wrong run), or - on kernels built before 2026-12-13 - an older manager is still installed and the kernel crowned that one. Uninstall the old one. |
| Manager says **Working** but `adb shell su` is "not found" | Root for the shell is off in the new manager. |
| Root works but no Zygisk / LSPosed / hiding | The modules were skipped on this boot because `ksud` was still the old one. Reboot. |

---

## Taking an OTA

Root lives in `boot`, and a full OTA replaces `boot`. The order that worked on 2026-12-13
(CP4A.261105.040.D1 → CP4A.261205.008.B2), with the traps it turned up:

1. **Build first.** Run this workflow against the **new** build's factory image and wait for green
   gates. Download the artifact: `boot.img`, the manager APK and `swap-manager.sh`.
2. **Back up** `/data/adb` (`adb shell su -c "tar --selinux -czf /sdcard/adb-backup.tgz -C /data adb"`,
   then `adb pull`) and anything that exists only on the phone. Nothing below wipes data; this is
   for the case where it stops booting.
3. **Note the active slot**: `adb shell getprop ro.boot.slot_suffix`. The OTA writes the *other* one.
4. **Sideload the full OTA zip** (not an incremental): `adb reboot sideload`, wait for the device
   to show up as `sideload`, then `adb sideload kodiak-ota-<build>.zip`.
   - Under this kernel the recovery **draws nothing** - the screen stays on the Google logo. It is
     running; `adb devices` shows `sideload`.
   - The transfer **ends at about 47 %** with `adb: failed to read command: No error`. That is the
     normal end on Windows, not a failure.
   - Recovery then drops **back into sideload mode by itself**. **Do not sideload again**: a second
     run starts from the new slot, begins overwriting the old one and marks it unbootable.
5. **Go to the bootloader and check what happened**: `adb reboot bootloader` (it works from sideload
   mode), then `fastboot getvar current-slot`. If it changed to the other slot, the OTA is in.
6. **Test the kernel without writing it**: `fastboot boot <artifact>-boot.img`. The phone should
   boot the new build with Wi-Fi and cellular working. Root will be **off** - that is the manager,
   not the kernel.
7. **Swap the manager** as described above. The manager should say "Working".
8. **Flash it**: `adb reboot bootloader`, confirm `fastboot getvar current-slot` once more, then
   `fastboot flash boot_<slot> <artifact>-boot.img` and `fastboot reboot`. That reboot is also the
   one that loads the modules.
9. Run the checks in the next section.

If the kernel does not boot at step 6, a reboot returns to the stock `boot` the OTA installed and
nothing has been lost. The stock `boot.img` for the new build is in its factory image, and inside
the OTA zip's `payload.bin`.

---

## Verify AFTER flashing — this is the step that matters

```powershell
& "$PT\adb.exe" shell uname -r                                   # expect 6.12.69-android16-... (NOT -maybe-dirty)
& "$PT\adb.exe" shell su -c id                                   # uid=0(root)
& "$PT\adb.exe" shell getprop ro.boot.verifiedbootstate          # green
& "$PT\adb.exe" shell getprop ro.boot.flash.locked               # 1
& "$PT\adb.exe" shell getprop ro.boot.vbmeta.device_state        # locked

# THE critical one - the 128 vendor modules must load
& "$PT\adb.exe" shell su -c "dmesg | grep -iE 'disagrees about version|module verification failed|Unknown symbol'"
```

| Check | Expected |
|---|---|
| `uname -r` | `6.12.69-android16-…` — same lineage, no `dirty` marker |
| `su -c id` | `uid=0(root)` |
| `verifiedbootstate` / `flash.locked` / `device_state` | `green` / `1` / `locked` — untouched by `boot`, so it must persist |
| **the dmesg grep** | **no output.** Any hit = KMI/CRC mismatch → roll back |
| Wi-Fi / camera / audio / cellular | all still working (they *are* vendor modules) |
| KernelSU-Next manager (the one from this kernel's run) | home screen says **Working**, **SuSFS Controls & Info** present. "Not installed" = wrong or old manager, see [After the flash](#after-the-flash-swap-the-manager) |

Then re-run whatever integrity checks matter to you (Play Integrity API Checker, Wallet if you
use it). A custom kernel changes the *kernel*; the hiding stack (SUSFS + your TrickyStore/keybox
setup) is what keeps PI happy — and the SUSFS options here are the same set the Wild Kernel you
run today uses, so that balance should not change.

---

## Rollback (20 seconds, no data loss)

Best option now that the factory image is on this PC — a **Google-signed stock image**, no backup
needed:

```powershell
& "$PT\fastboot.exe" flash boot C:\Users\coolk\Downloads\kodiak-cd1a.260905.001.b1\boot.img
& "$PT\fastboot.exe" reboot
```

That flashes the active slot (`boot`); add `boot_b` too if you want both slots stock. Alternatively
flash your own pre-change dump (`boot_a-pre-ci.img`) or reflash the Wild Kernel zip you were running.
With a Google-signed `boot.img` sitting on disk there is never a reason to tolerate a misbehaving
kernel.

---

## Things worth knowing

- **`/vendor/lib/modules` must keep loading.** That is the single most likely failure mode and
  the reason the ACK branch is pinned to the KMI line so precisely.
- **LTO mode does not affect CRCs or vermagic**, so `--config=fast` (no full LTO) is safe and
  much faster than a `--config=release` build.
- **`--config=stamp` is deliberate**: it is what makes kleaf derive `UTS_RELEASE` from SCM the
  way Google does (and what keeps `LOCALVERSION_AUTO`/`MODULE_SCMVERSION` selectable), with the
  `-maybe-dirty` suffix stripped in step 11.
- **The build produces no GKI modules** (`//common:kernel_aarch64/Image`, not `…_dist`). The
  device's modules are prebuilt and load by KMI; `_dist` would add tens of GB and hours for
  nothing.
- **This kernel is leaner than the Wild Kernel on the phone today.** WildKernels' 6.12 builds
  also add BBG (Baseband-guard), ipset/netfilter options, BBRv3, ntsync and assorted patches
  from `github.com/WildKernels/kernel_patches`. None of that is KernelSU/SUSFS, so it is not
  here — if you want it, port the relevant `Wild_Kernel_Builder/.github/actions/*` step into
  this workflow (each one is a small, self-contained patch + config list).
- **`CONFIG_KSU=y` is required** — it is not `default y` in this fork, and a kernel without it
  has no root at all.
- **The bypass kernel is a real trade**: it accepts modules whose CRCs do not match, which is
  what you want *only* if an official module refuses to load. It weakens exactly the check that
  protects you from running a mismatch, so keep it out of the normal chain.
- **A run is not proof until the phone is booted.** The verification table above is the actual
  acceptance test; the CI gates only make sure a *wrong* artifact is never produced.

## Where the recipe comes from

Everything Pixel-specific here was verified against working, published 6.12 GKI pipelines
rather than guessed:

- `github.com/WildKernels/Wild_Kernel_Builder` — the per-KMI-line GKI builder.
  `.github/config/android16-6.12.json` lists sublevel 69 = `2026-03`, which is exactly the
  sublevel this phone runs; it also provided the SUSFS config list, the two 6.12 SUSFS patch
  fixups, the commit pins (`commits.json`) and the `--config=fast --config=stamp` kleaf
  invocation.
- `github.com/WildKernels/AnyKernel3` (`gki-2.0`) — the packaging, its `block=boot`,
  `patch_vbmeta_flag=auto` and its 6.12 GKI check.
- `gitlab.com/simonpunk/susfs4ksu` — SUSFS itself, branch `gki-android16-6.12`.
- `github.com/pershoot/KernelSU-Next` — the KernelSU fork that carries SUSFS.
- Google's `kernel/manifest` refs — for the branch naming (`common-android16-6.12-*`,
  `common-android17-6.18-*`), so the KMI-line claim is checkable rather than folklore.

And the device itself, for the two facts the whole thing hangs on:

```
$ adb shell uname -r
6.12.69-android16-9-g84174099
$ adb shell su -c "strings /vendor/lib/modules/*.ko | grep -m1 vermagic="
vermagic=6.12.69-android16-6-g6a49175400c0-ab16238327-4k SMP preempt mod_unload modversions aarch64
```
