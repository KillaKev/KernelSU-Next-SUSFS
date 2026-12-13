#!/usr/bin/env bash
# pixel11 CI: prove that the KernelSU-Next manager built in this run MATCHES this kernel, and
# stage it for shipping.
#
# WHY THIS EXISTS
#   KernelSU's kernel<->userspace contract is KERNEL_SU_UAPI_VERSION, and a mismatch is silent:
#   no `su`, no root, and no dmesg to explain it.
#     2026-10-04 (run #38)  the kernel declared uapi 5, the phone and this workflow's own
#                           AnyKernel3 payload (a hard-pinned release APK) carried 4.
#     2026-12-13            the matching manager was to be downloaded from upstream's CI; the
#                           API call got a 403, the kernel shipped alone, and the phone came up
#                           unrooted after the OTA until a manager was fetched by hand.
#   Both were the same mistake: the userspace came from somewhere else. It is now BUILT in this
#   run (the `manager` job, build-ksu-manager.yml) from the commit the kernel is pinned to, and
#   signed with a per-run key the kernel is compiled to trust. This script checks that pairing
#   from files only (nothing aarch64 is executed on this x86 runner), before the long compile.
#
# INPUT (environment, set from the manager job's outputs)
#   KSU_PIN_SHA        commit the manager was built from
#   KSU_MANAGER_UAPI   KERNEL_SU_UAPI_VERSION of that commit
#   KSU_MANAGER_SIG    0x<cert size>:<cert sha256> of the APK's signer
#   KSU_MANAGER_APK    APK file name; the artifact was downloaded to userspace/manager/
#
# EXIT CODES:  0 = the pair is proven and staged, 1 = anything else. There is no "skipped":
# a kernel without its manager is exactly what this run exists to prevent.
set -o pipefail

KSU_TREE="${GITHUB_WORKSPACE}/kernel/KernelSU-Next"
KAPI="$KSU_TREE/uapi/supercall.h"
UD="${GITHUB_WORKSPACE}/userspace"
MD="$UD/manager"

fail() { echo "::error::$*"; exit 1; }

# ---- 1. the kernel tree is the commit the manager was built from
test -n "${KSU_PIN_SHA:-}" || fail "KSU_PIN_SHA is empty - the manager job published no commit"
HEAD_SHA="$(git -C "$KSU_TREE" rev-parse HEAD 2>/dev/null || true)"
[ "$HEAD_SHA" = "$KSU_PIN_SHA" ] \
  || fail "the kernel's KernelSU-Next is at ${HEAD_SHA:-<unreadable>} but the manager was built from $KSU_PIN_SHA"
echo "commit : kernel and manager are both built from $KSU_PIN_SHA"

# ---- 2. same uapi (true by construction when the commits match; asserted anyway, because this
#         is the number whose disagreement costs root)
test -f "$KAPI" || fail "$KAPI is missing - cannot read the kernel's uapi"
KUI="$(grep -oE 'KERNEL_SU_UAPI_VERSION[[:space:]]*=[[:space:]]*[0-9]+' "$KAPI" | grep -oE '[0-9]+' | head -1 || true)"
case "$KUI" in
  ''|*[!0-9]*) grep -n 'KERNEL_SU_UAPI_VERSION' "$KAPI" || true
               fail "cannot parse KERNEL_SU_UAPI_VERSION from $KAPI" ;;
esac
[ "$KUI" = "${KSU_MANAGER_UAPI:-}" ] \
  || fail "uapi MISMATCH - this kernel declares $KUI, the manager was built for '${KSU_MANAGER_UAPI:-}'"
echo "uapi   : kernel $KUI = manager $KSU_MANAGER_UAPI"

# ---- 3. the APK is here and ksud is inside it
APK=""
if [ -n "${KSU_MANAGER_APK:-}" ] && [ -f "$MD/$KSU_MANAGER_APK" ]; then
  APK="$MD/$KSU_MANAGER_APK"
else
  APK="$(find "$MD" -type f -iname '*.apk' 2>/dev/null | head -1 || true)"
fi
test -n "$APK" && test -f "$APK" || { ls -la "$MD" 2>/dev/null || true; fail "the manager artifact holds no APK"; }
echo "apk    : $(basename "$APK") ($(stat -c%s "$APK") bytes, sha256 $(sha256sum "$APK" | awk '{print $1}'))"
if [ -f "$MD/manager-info.txt" ]; then
  sed 's/^/         /' "$MD/manager-info.txt"
  INFO_SIG="$(grep -m1 '^manager_sig=' "$MD/manager-info.txt" | cut -d= -f2- || true)"
  [ "$INFO_SIG" = "${KSU_MANAGER_SIG:-}" ] \
    || fail "the APK's recorded certificate ($INFO_SIG) is not the one this kernel is being compiled to trust (${KSU_MANAGER_SIG:-})"
fi

rm -rf "$UD/ksud.d"
if unzip -o -j "$APK" 'lib/arm64-v8a/libksud.so' -d "$UD/ksud.d" >/dev/null 2>&1 \
   && [ -f "$UD/ksud.d/libksud.so" ]; then
  # The AnyKernel3 step copies userspace/ksud into the zip and ksu-install.sh installs it to
  # /data/adb/ksud during a KernelFlasher flash (the manager installs it itself otherwise).
  cp -f "$UD/ksud.d/libksud.so" "$UD/ksud"
  chmod 0755 "$UD/ksud"
  echo "ksud   : lifted out of the APK, $(stat -c%s "$UD/ksud") bytes, sha256 $(sha256sum "$UD/ksud" | awk '{print $1}')"
else
  fail "the manager APK has no lib/arm64-v8a/libksud.so"
fi

# ---- 4. ship it with the kernel: one artifact holds the kernel AND the only manager it trusts
mkdir -p "${GITHUB_WORKSPACE}/artifacts"
cp -f "$APK" "${GITHUB_WORKSPACE}/artifacts/${FILE_NAME}-manager-spoofed.apk"
echo "ship   : ${FILE_NAME}-manager-spoofed.apk"
# ...and the PC-side helper that installs it and removes the manager it replaces.
SWAP="${GITHUB_WORKSPACE}/.github/scripts/kodiak/swap-manager.sh"
test -f "$SWAP" || fail "$SWAP is missing - it must be published with the workflow"
cp -f "$SWAP" "${GITHUB_WORKSPACE}/artifacts/${FILE_NAME}-swap-manager.sh"
echo "ship   : ${FILE_NAME}-swap-manager.sh"

{
  echo "KSU_UAPI=$KUI"
  echo "KSU_MANAGER_APK_SHIPPED=${FILE_NAME}-manager-spoofed.apk"
} >> "${GITHUB_ENV:-/dev/null}"
echo "ok: this kernel and its manager are a pair (commit $KSU_PIN_SHA, uapi $KUI, signer $KSU_MANAGER_SIG)"
exit 0
