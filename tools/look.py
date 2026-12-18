#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""First look at the two ribbon wires: set up CH1/CH2, grab one window, print levels, save a screenshot.
usage: look.py name [s/div]"""
import os, socket, sys, time
s = socket.create_connection((os.environ.get("SCOPE_IP", "192.168.1.100"), 5555), timeout=5)
f = s.makefile("rb")
def w(c): s.sendall((c + "\n").encode()); time.sleep(0.08)
def q(c): w(c); return f.readline().decode().strip()
def block(c):
    # IEEE 488.2 definite length block: #<n><len><data>\n
    w(c); assert f.read(1) == b"#"
    n = int(f.read(1)); d = f.read(int(f.read(n))); f.read(1); return d

name = sys.argv[1]; tdiv = float(sys.argv[2]) if len(sys.argv) > 2 else 0.05
for n in (1, 2):
    for c in ("DISP ON", "PROB 10", "COUP DC", "BWL 20M", "SCAL 2", "OFFS %d" % (0 if n == 1 else -0)):
        w(f":CHAN{n}:{c}")
for n in (3, 4): w(f":CHAN{n}:DISP OFF")
w(f":TIM:MAIN:SCAL {tdiv}"); w(":TIM:MAIN:OFFS 0")
w(":TRIG:MODE EDGE"); w(":TRIG:EDG:SOUR CHAN1"); w(":TRIG:EDG:SLOP NEG"); w(":TRIG:EDG:LEV 1.5"); w(":TRIG:SWE AUTO")
w(":RUN"); time.sleep(tdiv * 12 * 3 + 2); w(":STOP"); time.sleep(0.5)
for n in (1, 2):
    w(f":WAV:SOUR CHAN{n}"); w(":WAV:MODE NORM"); w(":WAV:FORM BYTE")
    p = [float(x) for x in q(":WAV:PRE?").split(",")]
    v = [(b - p[8] - p[9]) * p[7] for b in block(":WAV:DATA?")]
    sv = sorted(v); m = len(v)
    edges = sum((a > 1.5) != (b > 1.5) for a, b in zip(v, v[1:]))
    print(f"CH{n}: min {sv[0]:6.2f}  p5 {sv[m//20]:6.2f}  median {sv[m//2]:6.2f}  p95 {sv[m*19//20]:6.2f}  max {sv[-1]:6.2f}  crossings@1.5V {edges}")
open(f"{sys.path[0]}/../captures/{name}.png", "wb").write(block(":DISP:DATA? ON,OFF,PNG"))
w(":RUN")
