#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""Screenshot a single wire-1 frame, zoomed in so the individual bits are readable (for the write-up).
Triggers on the end of the 27 ms gap between frames, so the frame always lands in the same place.
usage: shot.py name  ->  captures/<name>.png"""
import os, socket, sys, time
s = socket.create_connection((os.environ.get("SCOPE_IP", "192.168.1.100"), 5555), timeout=10)
f = s.makefile("rb")
def w(c): s.sendall((c + "\n").encode()); time.sleep(0.1)
def block(c):
    w(c); assert f.read(1) == b"#"
    n = int(f.read(1)); d = f.read(int(f.read(n))); f.read(1); return d

w(":MEAS:CLE ALL")  # no measurement boxes in the picture
w(":CHAN2:DISP OFF"); w(":CHAN1:SCAL 2"); w(":CHAN1:OFFS -2")
w(":TIM:MAIN:SCAL 0.002"); w(":TIM:MAIN:OFFS 0.010")
w(":TRIG:MODE PULS"); w(":TRIG:PULS:SOUR CHAN1"); w(":TRIG:PULS:WHEN NGR"); w(":TRIG:PULS:WIDT 0.01"); w(":TRIG:PULS:LEV 3.8")  # above the motor noise (~2.5 V peaks), below the 5 V signal
w(":TRIG:SWE NORM")

def decode():
    """Decode what is on the screen. Returns the speed value, or None if it is not one whole message."""
    w(":WAV:SOUR CHAN1"); w(":WAV:MODE NORM"); w(":WAV:FORM BYTE")
    w(":WAV:STAR 1"); w(":WAV:STOP 1200")  # RAW captures leave these pointing elsewhere
    w(":WAV:PRE?"); p = [float(x) for x in f.readline().decode().split(",")]
    hi = [(b - p[8] - p[9]) * p[7] > 3 for b in block(":WAV:DATA?")]
    runs, s = [], None
    for i, h in enumerate(hi + [False]):
        if h and s is None: s = i
        elif not h and s is not None:
            runs.append((s, i)); s = None
    runs = [(a, b) for a, b in runs if (b - a) * p[4] > 250e-6]  # drop noise spikes
    if len(runs) != 13 or runs[0][0] * p[4] > 4e-3: return None
    bits = "".join("1" if (b - a) * p[4] < 750e-6 else "0" for a, b in runs)
    return int(bits[6:], 2) if bits.startswith("101010") else None

# noise can fire the trigger early, so retry until the screen holds one clean, decodable message
for attempt in range(25):
    w(":RUN"); time.sleep(1.2); w(":STOP"); time.sleep(0.4)
    value = decode()
    if value is not None: break
else:
    sys.exit("no clean message in 25 tries")
print(f"attempt {attempt + 1}: value {value}" + (" (stopped)" if value == 0 else f" = {(value - 9) / 8.1:.1f} km/h"))
open(f"{sys.path[0]}/../captures/{sys.argv[1]}.png", "wb").write(block(":DISP:DATA? ON,OFF,PNG"))
# put the scope back the way edges.py expects it
w(":CHAN2:DISP ON"); w(":CHAN1:OFFS 0"); w(":TIM:MAIN:OFFS 0"); w(":TIM:MAIN:SCAL 0.05")
w(":TRIG:MODE EDGE"); w(":TRIG:SWE AUTO"); w(":RUN")
