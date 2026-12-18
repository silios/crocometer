#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""Record 12 s of wire 2 (CH2), split it into 45.8 ms frames and summarise them.
Saves edges + screenshot to captures/<name>.json / .png. usage: wire2.py name [s/div]
The window is 12 divisions, so the default 1 s/div records 12 s and 5 s/div records a minute."""
import os, socket, sys, time, json, collections, statistics as st
s = socket.create_connection((os.environ.get("SCOPE_IP", "192.168.1.100"), 5555), timeout=30)
f = s.makefile("rb")
def w(c): s.sendall((c + "\n").encode()); time.sleep(0.05)
def q(c): w(c); return f.readline().decode().strip()
def block(c):
    w(c); assert f.read(1) == b"#"
    n = int(f.read(1)); d = f.read(int(f.read(n))); f.read(1); return d

GLITCH = 100e-6  # the shortest real pulse is ~900 us, so this is safe against motor noise
w(":CHAN1:DISP OFF"); w(":CHAN2:DISP ON"); w(":TRIG:MODE EDGE"); w(":TRIG:EDG:SOUR CHAN2"); w(":TRIG:SWE AUTO")
TDIV = float(sys.argv[2]) if len(sys.argv) > 2 else 1
w(f":TIM:MAIN:SCAL {TDIV:g}"); w(":RUN"); time.sleep(27 if TDIV == 1 else TDIV * 12 + 3); w(":STOP"); time.sleep(1)
open(f"{sys.path[0]}/../captures/{sys.argv[1]}.png", "wb").write(block(":DISP:DATA? ON,OFF,PNG"))
w(":WAV:SOUR CHAN2"); w(":WAV:MODE RAW"); w(":WAV:FORM BYTE")
p = [float(x) for x in q(":WAV:PRE?").split(",")]
npts, dt = int(p[2]), p[4]
raw = bytearray()
for a in range(1, npts + 1, 250000):
    w(f":WAV:STAR {a}"); w(f":WAV:STOP {min(a + 249999, npts)}"); raw += block(":WAV:DATA?")
raw = raw.translate(bytes(int((b - p[8] - p[9]) * p[7] > 2.5) for b in range(256)))
g = max(1, int(GLITCH / dt)); lvl = raw[0]; i = 0; edges = []
while True:
    i = raw.find(bytes([1 - lvl]) * g, i)
    if i < 0: break
    lvl = 1 - lvl; edges.append((round(i * dt * 1e6), lvl))
json.dump(edges, open(f"{sys.path[0]}/../captures/{sys.argv[1]}.json", "w"))
# a high longer than 20 ms is the gap between frames
frames, cur = [], None
for a, b in zip(edges, edges[1:]):
    ms = (b[0] - a[0]) / 1000
    if a[1] and ms > 20:
        if cur: frames.append(cur)
        cur = []
    elif cur is not None: cur.append((a[1], ms))
print(f"{npts} pts, dt {dt*1e6:.2f} us, {npts*dt:.1f} s, {len(edges)} edges, {len(frames)} frames")
low = [sum(ms for l, ms in fr if not l) for fr in frames]
span = [sum(ms for l, ms in fr) for fr in frames]
for name, v in (("low ms/frame", low), ("active ms/frame", span)):
    if v: print(f"{name}: min {min(v):.1f}  median {st.median(v):.1f}  mean {st.mean(v):.2f}  max {max(v):.1f}  stdev {st.pstdev(v):.2f}")
c = collections.Counter(" ".join(("H" if l else "L") + f"{round(ms*2)/2:g}" for l, ms in fr) for fr in frames)
print(f"{len(c)} distinct frame shapes, most common:")
for k, n in c.most_common(12): print(f"  {n:3d}x  {k}")
w(":CHAN1:DISP ON"); w(":TIM:MAIN:SCAL 0.05"); w(":RUN")
