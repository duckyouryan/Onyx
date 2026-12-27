#!/bin/sh
addr=20:7D:74:58:4E:49
log=/home/toli/shenanigans/onyx-host.log
: > "$log"
bluetoothctl power on >>"$log" 2>&1
bluetoothctl --timeout 25 scan on >>"$log" 2>&1 &
scan=$!
i=0
while [ "$i" -lt 20 ]; do
	if bluetoothctl info "$addr" 2>>"$log" | grep -q Connected; then
		break
	fi
	if bluetoothctl devices 2>>"$log" | grep -qi "$addr"; then
		break
	fi
	i=$((i + 1))
	sleep 1
done
kill "$scan" 2>/dev/null || true
bluetoothctl --agent NoInputNoOutput pair "$addr" >>"$log" 2>&1
bluetoothctl trust "$addr" >>"$log" 2>&1
bluetoothctl --agent NoInputNoOutput connect "$addr" >>"$log" 2>&1
sleep 2
sudo btmon -t -w /home/toli/shenanigans/onyx-btmon.log >>"$log" 2>&1 &
mon=$!
sudo python3 - << 'PY' >>"$log" 2>&1
import os, struct, select, time
names = []
base = "/sys/class/input"
for ev in sorted(os.listdir(base)):
    if not ev.startswith("event"):
        continue
    path = os.path.join(base, ev, "device", "name")
    try:
        name = open(path).read().strip()
    except OSError:
        continue
    names.append((ev, name))
print("inputs", names)
interesting = []
for ev, name in names:
    low = name.lower()
    if "onyx" in low or "hid" in low or "keyboard" in low or "mouse" in low:
        interesting.append(ev)
if not interesting:
    interesting = [ev for ev, name in names]
end = time.time() + 8
fds = []
for ev in interesting:
    try:
        fds.append((ev, os.open("/dev/input/" + ev, os.O_RDONLY | os.O_NONBLOCK)))
    except OSError as e:
        print("open", ev, e)
print("watching", [ev for ev, fd in fds])
while time.time() < end and fds:
    r, _, _ = select.select([fd for ev, fd in fds], [], [], 0.5)
    for ev, fd in fds:
        if fd not in r:
            continue
        data = os.read(fd, 24 * 16)
        for i in range(0, len(data), 24):
            chunk = data[i:i+24]
            if len(chunk) < 24:
                break
            sec, usec, typ, code, val = struct.unpack("llHHi", chunk)
            print("event", ev, typ, code, val)
PY
kill "$mon" 2>/dev/null || true
wait "$mon" 2>/dev/null || true
echo HOST_DONE
