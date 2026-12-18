#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""Scope screenshots involving wire 2, for the write-up.
usage: shot2.py talk    both wires, one full 45.8 ms cycle      -> captures/conversation.png
       shot2.py normal  one wire 2 message, belt untouched      -> captures/wire2_normal.png
       shot2.py load    one wire 2 message, with load on belt   -> captures/wire2_load.png
For normal/load it retries until the message on screen really is of that kind."""
import os, socket, sys, time
s = socket.create_connection((os.environ.get("SCOPE_IP", "192.168.1.100"), 5555), timeout=10)
f = s.makefile("rb")
def w(c): s.sendall((c + "\n").encode()); time.sleep(0.1)
def block(c):
    w(c); assert f.read(1) == b"#"
    n = int(f.read(1)); d = f.read(int(f.read(n))); f.read(1); return d
def pulse_trigger(ch, when):
    w(":TRIG:MODE PULS"); w(f":TRIG:PULS:SOUR CHAN{ch}"); w(f":TRIG:PULS:WHEN {when}")
    w(":TRIG:PULS:WIDT 0.01"); w(":TRIG:PULS:LEV 3.8"); w(":TRIG:SWE NORM")

def kind():
    """Classify the wire 2 message on screen: 'normal', 'load', or None if unreadable."""
    w(":WAV:SOUR CHAN2"); w(":WAV:MODE NORM"); w(":WAV:FORM BYTE"); w(":WAV:STAR 1"); w(":WAV:STOP 1200")
    w(":WAV:PRE?"); p = [float(x) for x in f.readline().decode().split(",")]
    hi = [(b - p[8] - p[9]) * p[7] > 3 for b in block(":WAV:DATA?")]
    runs, a = [], None
    for i, h in enumerate(hi + [False]):
        if h and a is None: a = i
        elif not h and a is not None:
            runs.append((a * p[4] * 1e3, i * p[4] * 1e3)); a = None
    # drop noise spikes, and the idle-high gap before the message starts (trigger sits at 2 ms)
    runs = [(a, b) for a, b in runs if b - a > 0.3 and a > 2.5]
    if len(runs) < 2: return None
    low1, high1, low2 = runs[0][0] - 2, runs[0][1] - runs[0][0], runs[1][0] - runs[0][1]
    if not (2.6 < low1 < 3.5 and 0.6 < high1 < 1.4): return None
    if 4.1 < low2 < 5.4: return "normal"
    if 3.1 < low2 < 3.9: return "load"
    return None

what = sys.argv[1]
w(":MEAS:CLE ALL")
if what == "talk":
    name = "conversation"
    w(":CHAN1:DISP ON"); w(":CHAN2:DISP ON"); w(":CHAN1:OFFS 1"); w(":CHAN2:OFFS -7")
    w(":TIM:MAIN:SCAL 0.005"); w(":TIM:MAIN:OFFS 0.026"); pulse_trigger(1, "NGR")
    w(":RUN"); time.sleep(2.5); w(":STOP"); time.sleep(0.5)
else:
    name = "wire2_" + what
    w(":CHAN1:DISP OFF"); w(":CHAN2:DISP ON"); w(":CHAN2:OFFS -2")
    w(":TIM:MAIN:SCAL 0.002"); w(":TIM:MAIN:OFFS 0.010"); pulse_trigger(2, "PGR")
    for attempt in range(60):
        w(":RUN"); time.sleep(0.8); w(":STOP"); time.sleep(0.3)
        if kind() == what: break
    else:
        sys.exit(f"no '{what}' message in 60 tries")
    print(f"attempt {attempt + 1}: {what}")
open(f"{sys.path[0]}/../captures/{name}.png", "wb").write(block(":DISP:DATA? ON,OFF,PNG"))
# put the scope back the way the other scripts expect it
w(":CHAN1:DISP ON"); w(":CHAN2:DISP ON"); w(":CHAN1:OFFS 0"); w(":CHAN2:OFFS 0")
w(":TIM:MAIN:OFFS 0"); w(":TIM:MAIN:SCAL 0.05"); w(":TRIG:MODE EDGE"); w(":TRIG:SWE AUTO"); w(":RUN")
