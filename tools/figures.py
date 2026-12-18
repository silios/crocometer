#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""Draw the blog figures from the real captured edge timings in captures/*.json.
Writes SVG + PNG (via ImageMagick, if present) into figures/. No scope needed."""
import json, os, shutil, subprocess, sys
D = os.path.abspath(sys.path[0] + "/..")  # repo root (this script lives in tools/)
BG, FG, DIM, HDR, SPD = "#0f1117", "#e8e8e8", "#8b93a3", "#7aa2f7", "#f6c945"
X0, BW = 230, 98          # left margin, pixels per 1.5 ms bit
W = X0 + 13 * BW + 250

def frame(name):
    """High-pulse widths (us) of the first complete frame on wire 1."""
    e = json.load(open(f"{D}/captures/{name}.json"))["1"]
    cur, started = [], False
    for a, b in zip(e, e[1:]):
        w = b[0] - a[0]
        if w > 10000:
            if started and len(cur) == 13: return cur
            cur, started = [], True
        elif a[1] and started: cur.append(w)
    raise SystemExit("no frame in " + name)

def text(x, y, s, size=16, color=FG, anchor="middle", weight="normal"):
    return f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}" text-anchor="{anchor}" font-weight="{weight}" font-family="DejaVu Sans Mono, monospace">{s}</text>'

def poly(pts, color, width):
    # every segment is horizontal or vertical, so draw it as a filled rect:
    # ImageMagick's SVG renderer does not reliably stroke paths/polylines/lines
    p = [tuple(map(float, q.split(","))) for q in pts.split()]
    h = width / 2
    return "".join(f'<rect x="{min(a,c)-h}" y="{min(b,d)-h}" width="{abs(c-a)+width}" height="{abs(d-b)+width}" fill="{color}"/>' for (a, b), (c, d) in zip(p, p[1:]))

def wave(highs, y, h):
    """One frame as a square wave. Every bit is a low part followed by a high part."""
    out, lo, hi = [], y + h, y
    for i, w in enumerate(highs):
        bit = int(w < 750); c = HDR if i < 6 else SPD
        x = X0 + i * BW; r = x + BW * (2 / 3 if bit else 1 / 3)
        out.append(poly(f"{x},{hi if i else lo} {x},{lo} {r},{lo} {r},{hi} {x+BW},{hi}", c, 2.5))
        out.append(f'<line x1="{x}" y1="{y-8}" x2="{x}" y2="{lo+34}" stroke="{DIM}" stroke-opacity=".25" stroke-dasharray="3 4"/>')
        out.append(text(x + BW / 2, lo + 30, str(bit), 22, c, weight="bold"))
    x = X0 + 13 * BW
    out.append(poly(f"{x},{hi} {x},{lo} {x+25},{lo}", SPD, 2.5))
    return "".join(out)

def save(name, height, body):
    p = f"{D}/figures/{name}.svg"
    open(p, "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{height}" viewBox="0 0 {W} {height}"><rect width="100%" height="100%" fill="{BG}"/>{body}</svg>')
    if shutil.which("magick"):
        subprocess.run(["magick", "-density", "144", p, p[:-3] + "png"], check=True)
    os.makedirs(f"{D}/figures", exist_ok=True)

# Figure 1: the alphabet - what a 0 and a 1 look like
b = text(W / 2, 50, "There are only two shapes. Every bit takes 1.5 ms.", 26, weight="bold")
for k, (bit, lowms, highms, hint) in enumerate(((0, 0.5, 1.0, "short low, LONG high"), (1, 1.0, 0.5, "LONG low, short high"))):
    x, s = 290 + k * 620, 220
    r = x + s * lowms / 1.5
    b += poly(f"{x},130 {x},250 {r},250 {r},130 {x+s},130 {x+s},250", SPD, 4)
    b += text((x + r) / 2, 285, f"{lowms} ms", 17, DIM) + text((r + x + s) / 2, 110, f"{highms} ms", 17, DIM)
    b += text(x + s / 2, 370, f"= {bit}", 54, weight="bold") + text(x + s / 2, 420, hint, 19, DIM)
save("01-the-two-shapes", 470, b)

# Figure 2: anatomy of one frame
b = text(W / 2, 50, "One message from the display to the motor: 1.5 km/h", 26, weight="bold")
b += text(X0 + 3 * BW, 125, "header: always 101010", 19, HDR) + text(X0 + 9.5 * BW, 125, "speed: 7 bits", 19, SPD)
b += wave(frame("run_1.5"), 160, 110)
y = 390
for line in ("1. read the last 7 bits:     0 0 1 0 1 0 1", "2. add up where the 1s are:  64 32 16 8 4 2 1  ->  16 + 4 + 1 = 21", "3. convert:                  (21 - 9) / 8.1 = 1.48  ->  1.5 km/h"):
    b += text(X0, y, line.replace(">", "&gt;"), 21, anchor="start"); y += 44
save("02-anatomy-of-a-frame", 540, b)

# Figure 3: same message at different speeds, aligned
rows = (("idle", "stopped"), ("run_1.0", "1.0 km/h"), ("run_2.0", "2.0 km/h"), ("run_4.0", "4.0 km/h"), ("run_10.0", "10 km/h"))
b = text(W / 2, 50, "Same message, five speeds. The blue part never moves.", 26, weight="bold")
for i, (f, label) in enumerate(rows):
    y = 115 + i * 150; hs = frame(f)
    v = int("".join(str(int(w < 750)) for w in hs[6:]), 2)
    b += wave(hs, y, 70) + text(X0 - 25, y + 45, label, 20, anchor="end", weight="bold") + text(X0 + 13 * BW + 50, y + 45, f"= {v}", 26, SPD, "start", "bold")
save("03-five-speeds", 115 + len(rows) * 150 + 20, b)

# Figure 6: the pedometer - every load burst in the blind 20-tap recording
def load_bursts(name):
    """[(start_s, end_s)] where wire 2 sends a load message instead of its usual one."""
    e = json.load(open(f"{D}/captures/{name}.json"))
    fr, cur = [], None
    for a, b in zip(e, e[1:]):
        ms = (b[0] - a[0]) / 1000
        if a[1] and ms > 20:
            if cur: fr.append(cur)
            cur = (b[0], [])
        elif cur: cur[1].append(round(ms * 2) / 2)
    out = []
    for t, s in fr:
        t = (t - fr[0][0]) / 1e6
        if s[:3] not in ([3, 1, 4.5], [3, 1, 5]):
            if out and t - out[-1][1] < 0.06: out[-1][1] = t
            else: out.append([t, t])
    return [(a, b + 0.0458) for a, b in out]

bursts = load_bursts("w2_3.0_croc_20taps")
L, R, T1 = 110, W - 110, 24
sx = lambda t: L + t / T1 * (R - L)
b = text(W / 2, 50, f"Tapped a Croc on the belt 20 times. Motor board reported {len(bursts)}.", 26, weight="bold")
b += f'<rect x="{L}" y="300" width="{R-L}" height="2" fill="{DIM}"/>'
for n, (a, z) in enumerate(bursts, 1):
    y = 145 if n % 2 else 110  # alternate label height so close taps stay readable
    b += f'<rect x="{sx(a)}" y="170" width="{max(sx(z)-sx(a), 5)}" height="130" fill="{SPD}"/>'
    b += text((sx(a) + sx(z)) / 2, y, str(n), 17, SPD, weight="bold")
for s in range(0, T1 + 1, 4):
    b += text(sx(s), 340, f"{s} s", 17, DIM)
b += text(W / 2, 395, "yellow = messages on wire 2 that say there is load on the belt", 19, DIM)
save("06-the-pedometer", 430, b)
