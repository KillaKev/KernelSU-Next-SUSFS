#!/usr/bin/env bash
# kodiak: install the KernelSU-Next manager that belongs to the kernel just flashed, and remove
# the manager(s) it replaces. Runs on the PC (Git Bash, Linux, macOS) and talks to the phone
# over adb. The phone must be booted on the new kernel; it does NOT need working root yet.
#
#   bash swap-manager.sh <manager.apk> [-s SERIAL] [-y] [-n]
#     -s SERIAL   adb device serial, when more than one device is attached
#     -y          do not ask before uninstalling the old manager(s)
#     -n          dry run: show what would be installed and removed, change nothing
#   ADB=/path/to/adb overrides the adb on PATH.
#
# WHY (2026-12-13, the CP4A.261205.008.B2 upgrade)
#   The kernel hands root to ONE app: the installed APK whose signing certificate it was
#   compiled to accept. After that OTA the new kernel came up next to the previous manager:
#     * the previous manager (older uapi) could not talk to the kernel, so there was no `su`;
#     * it carried the same certificate as the new one, so the kernel kept "crowning" it and the
#       new manager showed "Not installed" until the old PACKAGE was uninstalled - a second
#       spoofed manager is a different package, installing it does not replace the first;
#     * the new manager is a new app, so root for adb shell had to be switched on again in it.
#   Kernels from this repo now accept only the manager built in their own CI run, so an old one
#   can no longer be crowned - but it is dead weight with a random package name, and the new
#   one still has to be installed before root works. This script does both, in the right order.
#
# HOW IT TELLS MANAGERS APART
#   Spoofed managers have random package names, so names are useless. Every KernelSU manager
#   ships ksud as lib/arm64-v8a/libksud.so, so "a user-installed APK containing that file" is a
#   manager; the one whose APK hashes the same as the file given here is the new one, and every
#   other one is old.
set -u

ADB_BIN="${ADB:-adb}"
SERIAL=""
YES=0
DRY=0
APK=""

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    -s) SERIAL="${2:-}"; shift 2 ;;
    -y) YES=1; shift ;;
    -n) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    *)  APK="$1"; shift ;;
  esac
done
[ -n "$APK" ] && [ -f "$APK" ] || { echo "error: give the manager APK from the kernel's artifact" >&2; usage >&2; exit 2; }

# Git Bash rewrites anything that looks like a Unix path before a Windows program sees it,
# which turns `adb shell ls /data/app` into a path under C:\Program Files\Git. Switch that off
# for the whole script and hand adb a real Windows path for the one local file instead.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'
APK_ARG="$APK"
if command -v cygpath >/dev/null 2>&1; then APK_ARG="$(cygpath -w "$APK")"; fi

adb_() { if [ -n "$SERIAL" ]; then "$ADB_BIN" -s "$SERIAL" "$@"; else "$ADB_BIN" "$@"; fi; }
sh_()  { adb_ shell "$@" | tr -d '\r'; }

command -v "$ADB_BIN" >/dev/null 2>&1 || [ -x "$ADB_BIN" ] || { echo "error: adb not found (set ADB=/path/to/adb)" >&2; exit 2; }
STATE="$(adb_ get-state 2>/dev/null | tr -d '\r')"
[ "$STATE" = "device" ] || { echo "error: no phone in normal (booted) adb mode - state: ${STATE:-none}" >&2; exit 1; }
[ "$(sh_ getprop sys.boot_completed)" = "1" ] || { echo "error: the phone has not finished booting" >&2; exit 1; }

if command -v sha256sum >/dev/null 2>&1; then NEW_SHA="$(sha256sum "$APK" | awk '{print $1}')"
else NEW_SHA="$(shasum -a 256 "$APK" | awk '{print $1}')"; fi

echo "phone  : $(sh_ getprop ro.product.device) $(sh_ getprop ro.build.id), kernel $(sh_ uname -r)"
echo "apk    : $(basename "$APK") (sha256 $NEW_SHA)"

# Every user-installed package whose base.apk contains ksud, with that APK's hash.
list_managers() {
  sh_ 'for l in $(pm list packages -3 -f); do l=${l#package:}; p=${l%=*}; n=${l##*=}; if unzip -l "$p" 2>/dev/null | grep -q "lib/arm64-v8a/libksud.so"; then echo "$n $(sha256sum "$p" | cut -d" " -f1)"; fi; done'
}

echo
echo "KernelSU managers on the phone now:"
BEFORE="$(list_managers)"
if [ -n "$BEFORE" ]; then
  echo "$BEFORE" | while read -r n s; do
    if [ "$s" = "$NEW_SHA" ]; then echo "  $n   <- already the new one"; else echo "  $n   (old)"; fi
  done
else
  echo "  (none)"
fi

if [ "$DRY" = "1" ]; then
  echo
  echo "dry run: would install $(basename "$APK") and uninstall every manager marked (old)."
  exit 0
fi

# ---- 1. install the new manager (a new package: it never replaces the old one by itself)
if ! echo "$BEFORE" | grep -q " $NEW_SHA\$"; then
  echo
  echo "installing $(basename "$APK") ..."
  adb_ install -r "$APK_ARG" || { echo "error: adb install failed" >&2; exit 1; }
fi
AFTER="$(list_managers)"
NEW_PKG="$(echo "$AFTER" | awk -v s="$NEW_SHA" '$2 == s { print $1 }' | head -1)"
[ -n "$NEW_PKG" ] || { echo "error: the APK was installed but cannot be found on the phone - nothing was removed" >&2; exit 1; }
echo "new manager package: $NEW_PKG"

# ---- 2. remove every other manager
OLD="$(echo "$AFTER" | awk -v s="$NEW_SHA" '$2 != s { print $1 }')"
if [ -n "$OLD" ]; then
  echo
  echo "old manager package(s) to uninstall:"
  echo "$OLD" | sed 's/^/  /'
  if [ "$YES" != "1" ]; then
    printf 'uninstall them? [y/N] '
    read -r ans </dev/tty || ans=""
    case "$ans" in y|Y|yes|YES) ;; *) echo "left in place. Root may stay off while an old manager is installed."; OLD="" ;; esac
  fi
  for p in $OLD; do
    printf '  %s: ' "$p"
    sh_ pm uninstall "$p"
  done
else
  echo "no old manager to remove."
fi

# ---- 3. open the new manager once: on first start it installs its own ksud to /data/adb/ksud
echo
echo "opening the new manager ..."
sh_ monkey -p "$NEW_PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 10

# ---- 4. report
echo
ROOT="$(sh_ 'su -c id 2>&1' | head -1)"
case "$ROOT" in
  uid=0*)
    echo "adb root : OK"
    echo "ksud     : $(sh_ 'su -c "/data/adb/ksud -V" 2>&1' | head -1)"
    ;;
  *)
    echo "adb root : not available ($ROOT)"
    echo "           That is expected right after a swap: the new manager is a new app, so root for"
    echo "           adb shell is off again. Check the manager's home screen says \"Working\", then"
    echo "           turn the shell's root access back on in it (Superuser tab -> show system apps"
    echo "           -> Shell)."
    ;;
esac
echo
echo "Next: reboot the phone once, so the modules load with the ksud that matches this kernel."
