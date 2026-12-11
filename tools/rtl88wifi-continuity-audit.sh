#!/bin/bash
# RTL88WiFi Continuity/AWDL read-only preflight.
# No driver changes, Wi-Fi toggles, channel changes, NVRAM writes, or system patching.
set -euo pipefail

UPLOAD=0
case "${1:-}" in
  --upload) UPLOAD=1 ;;
  --help|-h)
    echo "Usage: bash tools/rtl88wifi-continuity-audit.sh [--upload]"
    echo "  --upload  Upload the redacted report to the private RTL88WiFi-Diagnostics repo."
    exit 0
    ;;
  "") ;;
  *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="$HOME/Desktop/RTL88WiFi-Continuity-Audit-${STAMP}.txt"
mkdir -p "$HOME/Desktop"
umask 077

{
  echo "RTL88WiFi Continuity / AWDL preflight"
  echo "Generated UTC: $STAMP"
  echo "Purpose: read-only capability discovery; no configuration was changed."
  echo

  echo "===== OS / KERNEL ====="
  /usr/bin/sw_vers 2>/dev/null || true
  /usr/bin/uname -a 2>/dev/null || true
  echo

  echo "===== MAC MODEL / T2 ====="
  /usr/sbin/system_profiler SPHardwareDataType -detailLevel mini 2>/dev/null |
    /usr/bin/awk '/Model Name:|Model Identifier:|Chip:|Processor Name:|Total Number of Cores:|Memory:|Boot ROM Version:|System Firmware Version:/ {print}'
  /usr/sbin/system_profiler SPiBridgeDataType -detailLevel mini 2>/dev/null |
    /usr/bin/awk '/Model Name:|Model Identifier:|Firmware Version:|Hardware Version:|Chipset:/ {print}'
  echo

  echo "===== REALTEK PCI IDs ====="
  /usr/sbin/ioreg -r -c IOPCIDevice -l -w0 2>/dev/null |
    /usr/bin/grep -iE '"(vendor-id|device-id)" = <(ec100000|21c80000|21b80000)>' |
    /usr/bin/sort -u || true
  /usr/sbin/system_profiler SPPCIDataType -detailLevel mini 2>/dev/null |
    /usr/bin/grep -i -B2 -A8 -E 'Realtek|RTL8821|8821CE' |
    /usr/bin/grep -viE 'Serial Number|UUID|MAC Address|Address:' || true
  echo

  echo "===== BLUETOOTH CONTROLLER (PAIRED DEVICES OMITTED) ====="
  /usr/sbin/system_profiler SPBluetoothDataType -detailLevel mini 2>/dev/null |
    /usr/bin/awk '
      /Bluetooth Controller:/ { in_controller=1; print; next }
      /Devices \(Paired|Devices \(Not Connected|Devices \(Connected/ { in_controller=0 }
      in_controller && /(State:|Chipset:|Firmware Version:|Bluetooth Low Energy Supported:|Handoff Supported:|Instant Hot Spot Supported:|Transport:|Vendor ID:|Product ID:|Supported services:)/ { print }
    '
  echo

  echo "===== LOADED WIRELESS / BLUETOOTH KEXTS ====="
  /usr/bin/kmutil showloaded --list-only 2>/dev/null |
    /usr/bin/grep -iE 'RTL88WiFi|RTLAirLink|RTLAirBridge|BlueToolFixup|RealtekBluetoothFirmware|IO80211FamilyLegacy|IOSkywalkFamily' || true
  echo

  echo "===== AWDL INTERFACE (ADDRESSES OMITTED) ====="
  if /sbin/ifconfig awdl0 >/dev/null 2>&1; then
    /sbin/ifconfig awdl0 2>/dev/null |
      /usr/bin/awk '/flags=|mtu |status:/ {print}'
  else
    echo "awdl0: not present"
  fi
  echo

  echo "===== RTL88WiFi AWDL STATUS PROPERTIES ====="
  /usr/sbin/ioreg -l -w0 2>/dev/null |
    /usr/bin/grep -E '"(AWDL_RADIO_POLICY|AWDL_SCHEDULER_STATE|AWDL_CONTROL_PLANE|AWDL_TEMPLATE_SOURCE|AWDL_APPLE_CONTROL_MASK|AWDL_ACTION_TX|AWDL_ACTION_PARSE_REJECTED|AWDL_ACTION_CLOCK_REJECTED|AWDL_DATA_RX|AWDL_DATA_RX_RESULT|AWDL_OBSERVED_PEERS|AWDL_MIF_RX|AWDL_VERSION_RX|AWDL_PEER_PRESENCE_POSTS|AWDL_LAST_DATA_INPUT_RAW|AWDL_LAST_ACTION_INPUT_RESULT)"' |
    /usr/bin/sort -u || true
  echo

  echo "===== SYSTEM SERVICE UUIDS (FOR OS-VERSION COMPATIBILITY ONLY) ====="
  for BIN in /usr/sbin/bluetoothd /usr/libexec/wifip2pd; do
    echo "-- $BIN"
    if [ -x "$BIN" ] && command -v dwarfdump >/dev/null 2>&1; then
      /usr/bin/dwarfdump --uuid "$BIN" 2>/dev/null | /usr/bin/head -n 4 || true
    else
      echo "not available at this path"
    fi
  done
  echo

  echo "===== SECURITY CONFIGURATION ====="
  /usr/bin/csrutil status 2>/dev/null || true
  echo
  echo "END OF REPORT"
} > "$OUT"

echo "REPORT CREATED: $OUT"
echo "The report omits Wi-Fi SSIDs, BSSIDs, MAC addresses, passwords and paired-device names."

if [ "$UPLOAD" -eq 1 ]; then
  REPO="shammu2bd/RTL88WiFi-Diagnostics"
  if ! command -v gh >/dev/null 2>&1; then
    echo "UPLOAD FAILED: GitHub CLI (gh) is not installed."
    exit 3
  fi
  if ! gh auth status >/dev/null 2>&1; then
    echo "UPLOAD FAILED: gh is not authenticated."
    exit 3
  fi
  PRIVATE="$(gh repo view "$REPO" --json isPrivate -q .isPrivate 2>/dev/null || true)"
  if [ "$PRIVATE" != "true" ]; then
    echo "UPLOAD REFUSED: $REPO could not be confirmed private."
    exit 3
  fi

  DEST="captures/continuity-preflight/$STAMP.txt"
  CONTENT="$(/usr/bin/base64 < "$OUT" | /usr/bin/tr -d '\n')"
  gh api --method PUT "repos/$REPO/contents/$DEST" \
    --field message="Add redacted RTL8821CE Continuity preflight" \
    --field content="$CONTENT" >/dev/null
  echo "UPLOAD SUCCESS: https://github.com/$REPO/blob/main/$DEST"
fi
