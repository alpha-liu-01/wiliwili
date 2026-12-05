#!/bin/sh
# Measures wiliwili on the phone while it plays, for the video tests (docs/ut-click/roadmap.md, phases 2
# and 3). The sampler runs on the phone as a user service, so it keeps going with the USB cable out:
# unplug for power readings (on the cable the battery readings show charging, not use).
#
#   scripts/ubuntu-touch/measure.sh start <seconds> <label>   starts sampling once a second, on the phone
#   scripts/ubuntu-touch/measure.sh report <label> [<from> <to>]
#       pulls the samples and prints a summary; from and to (the phone's clock, e.g. 13:20:05) limit it to
#       part of a recording, so one long recording can hold several tests
#
# Each sample: wiliwili's CPU time, the whole CPU's, the battery's current, voltage, temperature, level
# and state, the GPU's busy share and clock, the hottest CPU and GPU sensors. The report adds mpv's
# dropped frames over the same time, from the journal of the app-grid launcher (push.sh's -d -t).
# Results: ~/wiliwili-ut/measure/<label>.csv on the phone, build-ut/measure/<label>.csv here.
set -eu
SRC=$(cd "$(dirname "$0")/../.." && pwd)
PHONE_DIR=/home/phablet/wiliwili-ut/measure
RUNTIME="export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus"
usage() { echo "usage: measure.sh start <seconds> <label> | report <label> [<from> <to>]" >&2; exit 2; }
[ $# -ge 2 ] || usage

case "$1" in
start)
    [ $# -eq 3 ] || usage
    SECONDS_=$2 LABEL=$3
    adb shell "mkdir -p $PHONE_DIR && cat > $PHONE_DIR/sampler.sh && chmod 755 $PHONE_DIR/sampler.sh" <<'EOF'
#!/bin/sh
# sampler.sh <seconds> <csv>: one line a second.
N=$1 OUT=$2
PS=/sys/class/power_supply/battery KGSL=/sys/class/kgsl/kgsl-3d0
CPU_ZONES= GPU_ZONES=
for z in /sys/class/thermal/thermal_zone*; do
    case $(cat $z/type) in cpu-*) CPU_ZONES="$CPU_ZONES $z/temp" ;; gpuss-*) GPU_ZONES="$GPU_ZONES $z/temp" ;; esac
done
echo "time,app_ticks,cpu_busy,cpu_total,current,voltage,batt_temp,capacity,status,gpu_busy,gpu_clock,cpu_temp_max,gpu_temp_max" > $OUT
i=0
while [ $i -lt $N ]; do
    pid=$(pgrep -x wiliwili | head -1)
    app=0; [ -n "$pid" ] && app=$(awk '{print $14+$15}' /proc/$pid/stat 2>/dev/null || echo 0)
    cpu=$(awk '/^cpu /{busy=$2+$3+$4+$7+$8+$9; total=busy+$5+$6; print busy "," total}' /proc/stat)
    gb=$(cut -d' ' -f1 $KGSL/gpu_busy_percentage 2>/dev/null | tr -d ' %')
    ct=$(cat $CPU_ZONES 2>/dev/null | sort -n | tail -1)
    gt=$(cat $GPU_ZONES 2>/dev/null | sort -n | tail -1)
    echo "$(date +%s),$app,$cpu,$(cat $PS/current_now),$(cat $PS/voltage_now),$(cat $PS/temp),$(cat $PS/capacity),$(cat $PS/status),$gb,$(cat $KGSL/gpuclk),$ct,$gt" >> $OUT
    i=$((i + 1))
    sleep 1
done
EOF
    adb shell "$RUNTIME; systemctl --user stop wiliwili-measure 2>/dev/null; systemctl --user reset-failed wiliwili-measure 2>/dev/null; systemd-run --user --unit=wiliwili-measure --collect $PHONE_DIR/sampler.sh $SECONDS_ $PHONE_DIR/$LABEL.csv > /dev/null"
    echo "sampling for ${SECONDS_}s on the phone: $PHONE_DIR/$LABEL.csv (then: measure.sh report $LABEL)"
    ;;
report)
    LABEL=$2
    mkdir -p "$SRC/build-ut/measure"
    CSV=$SRC/build-ut/measure/$LABEL.csv
    adb pull "$PHONE_DIR/$LABEL.csv" "$CSV" > /dev/null
    first=$(sed -n 2p "$CSV" | cut -d, -f1) last=$(tail -1 "$CSV" | cut -d, -f1)
    if [ $# -eq 4 ]; then
        first=$(adb shell "date -d '$3' +%s" | tr -d '\r') last=$(adb shell "date -d '$4' +%s" | tr -d '\r')
    fi
    # mpv's status line ("AV: ... Dropped: N"), the highest count in the time: mpv counts per video, so
    # a range should start with its video.
    DROPS=$(adb shell "$RUNTIME; journalctl --user --since @$first --until @$((last + 1)) --no-pager -o cat" \
        | grep -o 'Dropped: [0-9]*' | awk '{if ($2 > m) m = $2} END {print m + 0}')
    TICKS=$(adb shell getconf CLK_TCK | tr -d '\r')
    python3 -I - "$CSV" "$DROPS" "$TICKS" "$first" "$last" <<'EOF'
import csv, sys
first, last = int(sys.argv[4]), int(sys.argv[5])
rows = [r for r in csv.DictReader(open(sys.argv[1])) if first <= int(r["time"]) <= last]
drops, ticks = int(sys.argv[2]), int(sys.argv[3])
if len(rows) < 2:
    sys.exit("too few samples")
# With the cable out for part of the time, only those samples count: the cable hides the use.
on_battery = [r for r in rows if r["status"] == "Discharging"]
note = f" (the {len(on_battery)} of {len(rows)} samples taken on battery)" if len(on_battery) >= 2 else ""
if note:
    rows = on_battery
f = lambda r, k: float(r[k] or 0)
dt = f(rows[-1], "time") - f(rows[0], "time")
app = (f(rows[-1], "app_ticks") - f(rows[0], "app_ticks")) / ticks / dt * 100
busy = f(rows[-1], "cpu_busy") - f(rows[0], "cpu_busy")
total = f(rows[-1], "cpu_total") - f(rows[0], "cpu_total")
# current_now in mA on this phone (positive while discharging), voltage_now in µV.
watts = [f(r, "current") * f(r, "voltage") / 1e9 for r in rows]
states = sorted({r["status"] for r in rows})
avg = lambda k: sum(f(r, k) for r in rows) / len(rows)
print(f"samples: {len(rows)} over {dt:.0f} s{note}; battery state: {', '.join(states)}")
print(f"wiliwili CPU: {app:.0f}% of one core; whole CPU busy: {busy / total * 100:.0f}% (8 cores)")
print(f"GPU: {avg('gpu_busy'):.0f}% busy, {avg('gpu_clock') / 1e6:.0f} MHz on average")
print(f"power from the battery: {sum(watts) / len(watts):.2f} W on average"
      + ("" if states == ["Discharging"] else "  (not discharging the whole time: not a use figure)"))
print(f"battery: {rows[0]['capacity']}% -> {rows[-1]['capacity']}%, {f(rows[0], 'batt_temp') / 10:.1f} -> {f(rows[-1], 'batt_temp') / 10:.1f} °C")
print(f"hottest CPU sensor: {max(f(r, 'cpu_temp_max') for r in rows) / 1000:.1f} °C, GPU: {max(f(r, 'gpu_temp_max') for r in rows) / 1000:.1f} °C")
print(f"mpv dropped frames: {drops}")
EOF
    ;;
*) usage ;;
esac
