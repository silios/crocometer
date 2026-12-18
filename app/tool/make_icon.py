#!/usr/bin/env python3
# Draws the Walkpad launcher icon (a speedometer gauge) and writes the Android resources.
# usage: python3 tool/make_icon.py [preview]   - "preview" only writes tool/icon-preview.png
import math, os, sys
from PIL import Image, ImageDraw

BG = (20, 24, 31, 255)          # dark charcoal, same family as the web page
GREEN = (61, 220, 132, 255)     # Android green, matches the app theme
WHITE = (232, 234, 237, 255)
SS = 4                          # supersampling for smooth edges

def gauge(size, color_ring, color_needle, ring_scale=1.0):
    """Gauge drawn on a transparent square. Content stays inside the middle 66% (adaptive-icon safe zone)."""
    S = size * SS
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = S / 2
    r = S * 0.255 * ring_scale            # ring radius (centre of the stroke)
    w = S * 0.062 * ring_scale            # ring thickness
    box = [c - r - w / 2, c - r - w / 2, c + r + w / 2, c + r + w / 2]
    # 270 degree arc with the opening at the bottom (PIL angles: 0 = east, clockwise)
    d.arc(box, start=135, end=405, fill=color_ring, width=int(w))
    for a in (135, 405):                  # round caps
        x, y = c + r * math.cos(math.radians(a)), c + r * math.sin(math.radians(a))
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=color_ring)
    # needle pointing to about 3 km/h on the dial (upper right)
    a = math.radians(-50)
    L = r * 0.80
    nx, ny = c + L * math.cos(a), c + L * math.sin(a)
    nw = S * 0.040 * ring_scale
    d.line([c, c, nx, ny], fill=color_needle, width=int(nw))
    d.ellipse([nx - nw / 2, ny - nw / 2, nx + nw / 2, ny + nw / 2], fill=color_needle)
    hub = S * 0.058 * ring_scale
    d.ellipse([c - hub, c - hub, c + hub, c + hub], fill=color_needle)
    # two little footprints under the hub, in the gap of the gauge
    for dx, dy in ((-0.06, 0.20), (0.06, 0.255)):
        fx, fy = c + dx * S * ring_scale, c + dy * S * ring_scale
        d.ellipse([fx - S * 0.026 * ring_scale, fy - S * 0.036 * ring_scale, fx + S * 0.026 * ring_scale, fy + S * 0.036 * ring_scale], fill=color_ring)
    return im.resize((size, size), Image.LANCZOS)

def rounded(size, radius_frac):
    m = Image.new("L", (size * SS, size * SS), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size * SS - 1, size * SS - 1], radius=int(size * SS * radius_frac), fill=255)
    return m.resize((size, size), Image.LANCZOS)

def legacy(size):
    """Full icon for pre-Android-8 launchers: rounded dark square with the gauge, slightly larger."""
    base = Image.new("RGBA", (size, size), BG)
    base.alpha_composite(gauge(size, GREEN, WHITE, ring_scale=1.3))
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(base, (0, 0), rounded(size, 0.22))
    return out

if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    if len(sys.argv) > 1 and sys.argv[1] == "preview":
        sheet = Image.new("RGBA", (1100, 560), (60, 64, 72, 255))
        big = legacy(512); sheet.alpha_composite(big, (20, 24))
        # the adaptive icon as a launcher shows it: circle mask over bg + foreground
        ad = Image.new("RGBA", (512, 512), BG); ad.alpha_composite(gauge(512, GREEN, WHITE))
        circ = Image.new("RGBA", (512, 512), (0, 0, 0, 0)); circ.paste(ad, (0, 0), rounded(512, 0.5))
        sheet.alpha_composite(circ.resize((256, 256), Image.LANCZOS), (560, 24))
        sheet.alpha_composite(legacy(96), (560, 320)); sheet.alpha_composite(legacy(48), (680, 344))
        mono = Image.new("RGBA", (256, 256), (230, 230, 230, 255)); mono.paste(Image.new("RGBA", (256, 256), (20, 20, 20, 255)), (0, 0), gauge(256, (255,255,255,255), (255,255,255,255)).split()[3])
        sheet.alpha_composite(mono, (830, 24))
        sheet.convert("RGB").save(os.path.join(here, "icon-preview.png")); print("preview written"); sys.exit()
    res = os.path.join(here, "..", "android", "app", "src", "main", "res")
    dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, f in dens.items():
        d = os.path.join(res, f"mipmap-{name}"); os.makedirs(d, exist_ok=True)
        legacy(int(48 * f)).save(os.path.join(d, "ic_launcher.png"))
        gauge(int(108 * f), GREEN, WHITE, ring_scale=1.1).save(os.path.join(d, "ic_launcher_foreground.png"))
        gauge(int(108 * f), (255, 255, 255, 255), (255, 255, 255, 255), ring_scale=1.1).save(os.path.join(d, "ic_launcher_monochrome.png"))
    os.makedirs(os.path.join(res, "mipmap-anydpi-v26"), exist_ok=True)
    open(os.path.join(res, "mipmap-anydpi-v26", "ic_launcher.xml"), "w").write(
        '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n</adaptive-icon>\n')
    os.makedirs(os.path.join(res, "values"), exist_ok=True)
    open(os.path.join(res, "values", "ic_launcher_background.xml"), "w").write(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="ic_launcher_background">#14181F</color>\n</resources>\n')
    print("icon resources written")
