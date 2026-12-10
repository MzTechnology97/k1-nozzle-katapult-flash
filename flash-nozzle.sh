#!/bin/bash
# flash-nozzle.sh - build and flash Klipper on a serial MCU through Katapult,
# without an ST-Link. Made for the Creality K1 nozzle board with an STM32F103.
#
# Usage: ./flash-nozzle.sh [options]
#   -m NAME   Klipper MCU name in printer.cfg          (default: nozzle_mcu)
#   -c FILE   Klipper build config                       (default: configs/klipper-k1-nozzle-stm32f103.config)
#   -b BAUD   Katapult serial baud rate                  (default: 250000)
#   -d DEV    serial device       (default: "serial" of [mcu NAME], read from Moonraker)
#   -k BAUD   Klipper serial baud (default: "baud" of [mcu NAME], read from Moonraker)
#   -n        no build: flash the existing out-nozzle/klipper.bin
#   -y        do not ask for confirmation
# Environment: KLIPPER_DIR (~/klipper), KATAPULT_DIR (~/katapult), MOONRAKER (http://localhost:7125)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
KLIPPER_DIR="${KLIPPER_DIR:-$HOME/klipper}"
KATAPULT_DIR="${KATAPULT_DIR:-$HOME/katapult}"
MOONRAKER="${MOONRAKER:-http://localhost:7125}"
MCU=nozzle_mcu; CONFIG="$HERE/configs/klipper-k1-nozzle-stm32f103.config"
KATAPULT_BAUD=250000; DEV=""; KLIPPER_BAUD=""; BUILD=1; ASK=1; TRIES=3
OUT=out-nozzle

while getopts "m:c:b:d:k:nyh" o; do
  case $o in
    m) MCU=$OPTARG;; c) CONFIG=$(realpath "$OPTARG");; b) KATAPULT_BAUD=$OPTARG;;
    d) DEV=$OPTARG;; k) KLIPPER_BAUD=$OPTARG;; n) BUILD=0;; y) ASK=0;;
    *) sed -n '2,15p' "$0"; exit 0;;
  esac
done

die() { echo "ERROR: $*" >&2; exit 1; }
api() { curl -fsS "$MOONRAKER$1" 2>/dev/null; }
json() { python3 -c "import sys,json; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1"; }
klipper_state() { api /printer/info | json 'd["result"]["state"]' 2>/dev/null || echo unknown; }
mcu_version() { api "/printer/objects/query?mcu%20$MCU=mcu_version" | json "d['result']['status']['mcu $MCU']['mcu_version']" 2>/dev/null || echo "?"; }

[ -d "$KLIPPER_DIR" ] || die "Klipper not found in $KLIPPER_DIR"
[ -f "$KATAPULT_DIR/scripts/flashtool.py" ] || die "Katapult not found in $KATAPULT_DIR (git clone https://github.com/Arksine/katapult)"
[ "$BUILD" = 0 ] || [ -f "$CONFIG" ] || die "build config not found: $CONFIG"

# Never flash while printing
state=$(api "/printer/objects/query?print_stats=state" | json 'd["result"]["status"]["print_stats"]["state"]' 2>/dev/null || echo unknown)
case $state in printing|paused) die "printer is $state: flash it when idle";; esac

# Serial device and Klipper baud from printer.cfg, through Moonraker
if [ -z "$DEV" ] || [ -z "$KLIPPER_BAUD" ]; then
  cfg=$(api "/printer/objects/query?configfile=settings") || die "Moonraker not reachable: pass -d and -k"
  [ -n "$DEV" ] || DEV=$(echo "$cfg" | json "d['result']['status']['configfile']['settings']['mcu $MCU']['serial']") \
    || die "[mcu $MCU] not found in printer.cfg (use -m, or -d and -k)"
  [ -n "$KLIPPER_BAUD" ] || KLIPPER_BAUD=$(echo "$cfg" | json "d['result']['status']['configfile']['settings']['mcu $MCU'].get('baud', 250000)")
fi
[ -e "$DEV" ] || die "serial device $DEV does not exist"

old=$(mcu_version)
echo "MCU:      $MCU  ($DEV, Klipper $KLIPPER_BAUD baud, Katapult $KATAPULT_BAUD baud)"
echo "Firmware: $old"

# Build in a separate output folder: the host build in $KLIPPER_DIR/.config is not touched
if [ "$BUILD" = 1 ]; then
  echo "Building Klipper with $(basename "$CONFIG")..."
  tmpcfg="$KLIPPER_DIR/.config.flash-nozzle"
  cp "$CONFIG" "$tmpcfg"
  make -C "$KLIPPER_DIR" KCONFIG_CONFIG="$tmpcfg" olddefconfig >/dev/null
  make -C "$KLIPPER_DIR" KCONFIG_CONFIG="$tmpcfg" OUT=$OUT/ -j"$(nproc)" >/dev/null
fi
BIN="$KLIPPER_DIR/$OUT/klipper.bin"
[ -f "$BIN" ] || die "$BIN not found (build without -n)"
echo "New:      $(json 'd["version"]' <"$KLIPPER_DIR/$OUT/klipper.dict" 2>/dev/null || echo '?')"

if [ "$ASK" = 1 ]; then
  read -r -p "Flash $MCU now? Klipper will be stopped. [y/N] " a
  [[ $a =~ ^[yYsS] ]] || { echo "Cancelled."; exit 0; }
fi

restart_klipper() { curl -fsS -X POST "$MOONRAKER/machine/services/start?service=klipper" >/dev/null 2>&1 \
  || echo "Start Klipper by hand: sudo systemctl start klipper"; }
curl -fsS -X POST "$MOONRAKER/machine/services/stop?service=klipper" >/dev/null 2>&1 \
  || die "cannot stop Klipper through Moonraker (stop it by hand and run again)"
trap restart_klipper EXIT
sleep 3

cd "$KATAPULT_DIR"
ok=0
for t in $(seq 1 $TRIES); do
  # The request is one raw packet that Klipper may drop: retry. Never run "flashtool -s"
  # in between: it ends the session with COMPLETE and the MCU boots Klipper again.
  echo "Requesting Katapult (attempt $t/$TRIES)..."
  python3 scripts/flashtool.py -d "$DEV" -b "$KLIPPER_BAUD" -r >/dev/null 2>&1 || true
  sleep 2
  log=$(mktemp)
  if python3 scripts/flashtool.py -d "$DEV" -b "$KATAPULT_BAUD" -f "$BIN" >"$log" 2>&1; then ok=1; fi
  tr '\r' '\n' <"$log" | grep -aE 'Katapult Connected|Write complete|Verification|Programming Complete|Error' || true
  rm -f "$log"
  [ "$ok" = 1 ] && break
done
[ "$ok" = 1 ] || die "flash failed. If $MCU does not answer any more, power-cycle the printer: Katapult is untouched"

trap - EXIT; restart_klipper
wait_klipper() {
  s=unknown
  for _ in $(seq 1 45); do
    s=$(klipper_state)
    case $s in ready|error|shutdown) return;; esac
    sleep 2
  done
}
echo "Waiting for Klipper..."
wait_klipper
if [ "$s" != ready ]; then
  # Other MCUs (e.g. the mainboard) can stay "shutdown" after Klipper was stopped
  echo "Klipper is $s: sending FIRMWARE_RESTART..."
  curl -fsS -X POST "$MOONRAKER/printer/firmware_restart" >/dev/null 2>&1 || true
  sleep 3; wait_klipper
fi
echo "Klipper:  $s"
echo "Firmware: $(mcu_version)  (was $old)"
[ "$s" = ready ]
