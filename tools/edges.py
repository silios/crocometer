#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""Capture 600 ms of CH1+CH2 raw samples, reduce them to edge timestamps (glitch filtered),
save to captures/<name>.json and print pulse-width stats. Run look.py once first to set up the scope.
usage: edges.py name"""
import os, socket, sys, time, json, collections
s = socket.create_connection((os.environ.get("SCOPE_IP", "192.168.1.100"), 5555), timeout=15)
f = s.makefile("rb")
def w(c): s.sendall((c + "\n").encode()); time.sleep(0.05)
def q(c): w(c); return f.readline().decode().strip()
def block(c):
    w(c); assert f.read(1) == b"#"
    n = int(f.read(1)); d = f.read(int(f.read(n))); f.read(1); return d

GLITCH = 20e-6  # a level must hold this long to count as an edge
w(":TIM:MAIN:SCAL 0.05"); w(":RUN"); time.sleep(4); w(":STOP"); time.sleep(0.8)
# screenshot of exactly what is being analysed (scope is stopped here), for the write-up
open(f"{sys.path[0]}/../captures/{sys.argv[1]}.png", "wb").write(block(":DISP:DATA? ON,OFF,PNG"))
out = {}
for ch in (1, 2):
    w(f":WAV:SOUR CHAN{ch}"); w(":WAV:MODE RAW"); w(":WAV:FORM BYTE")
    p = [float(x) for x in q(":WAV:PRE?").split(",")]
    npts, dt = int(p[2]), p[4]
    raw = bytearray()
    for a in range(1, npts + 1, 250000):
        w(f":WAV:STAR {a}"); w(f":WAV:STOP {min(a + 249999, npts)}"); raw += block(":WAV:DATA?")
    # map every sample to 0/1 at 2.5 V, then search for runs with bytes.find (fast)
    raw = raw.translate(bytes(int((b - p[8] - p[9]) * p[7] > 2.5) for b in range(256)))
    g = max(1, int(GLITCH / dt)); lvl = raw[0]; i = 0; edges = []
    while True:
        i = raw.find(bytes([1 - lvl]) * g, i)
        if i < 0: break
        lvl = 1 - lvl; edges.append((round(i * dt * 1e6), lvl))
    out[ch] = edges
    print(f"CH{ch}: {npts} pts, dt {dt*1e6:.2f} us, {len(edges)} edges")
    for L, label in ((0, "low"), (1, "high")):
        h = collections.Counter(round((b[0] - a[0]) / 50) * 50 for a, b in zip(edges, edges[1:]) if a[1] == L)
        print(f"  {label:4s} widths (us:count):", dict(sorted(h.items())))
json.dump(out, open(f"{sys.path[0]}/../captures/{sys.argv[1]}.json", "w"))
w(":RUN")
