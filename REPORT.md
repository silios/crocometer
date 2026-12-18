# Reverse engineering a ForAll 791 walking pad

Author: silios <marios.tsalkidis@gmail.com>  
Date: 2026-12-17

How a walking pad with a remote control and no Bluetooth ended up streaming its speed and counting steps,
with the protocol, the experiments, the wrong turns and what still doesn't work.
If you only want to build it, the [README](README.md) is enough.

## Short version

- The display board and the motor board are connected by a 4-wire ribbon: 8.45 V, ground, and two 5 V data wires.
- **Wire 1** (display to motor) carries the speed the motor should run at. Decoded.
- **Wire 2** (motor to display) carries, among other things, how much load is on the belt. Partly decoded.
- The load rises once per footfall, so counting the waves in it gives a pedometer: within 3% at 3 and 4.5 km/h
  in blind tests, 12.5% over at 2 km/h.
- All of it runs on an ESP32 powered from the pad, with Wi-Fi output and OTA updates.

![Both wires, one full 45.8 ms cycle: display in yellow, motor board in blue](captures/conversation.png)

## Why the first attempt failed

The first time I put a scope on it I assumed UART and found nothing. It is pulse-width coded, so a UART decoder
has nothing to lock on to. What made me try again was someone who had reversed a FlexiSpot MotionX and found
pulse-width coding there: [MathieuMart/flexispot-motionx](https://github.com/MathieuMart/flexispot-motionx).
The timings and messages on this pad are different, the idea carried over.

## Setup

- Rigol DS1054Z, controlled over LAN with raw SCPI from plain Python sockets.
- CH1 on wire 1, CH2 on wire 2, ground clip on the ribbon's minus.
- "Wire 1" and "wire 2" are just what I wrote on the two data wires.

## Wire 1: speed

One message every 45.8 ms: 13 bits, then about 27 ms of silence. Every bit takes 1.5 ms, and there are only two shapes:

![A 0 is 0.5 ms low then 1 ms high, a 1 is 1 ms low then 0.5 ms high](figures/01-the-two-shapes.png)

A message is a 6-bit header, always `101010`, followed by a 7-bit value, most significant bit first. I saw no checksum.

![One message at 1.5 km/h, decoded step by step](figures/02-anatomy-of-a-frame.png)

- `value = floor(8.1 * kmh + 9)` fits every speed in the table below
- `kmh ≈ (value - 9) / 8.1` to read it back, good to about 0.1 km/h
- `0` is stopped. `9` is zero speed: when you press stop, the soft-stop ramp counts down to 1 before the value goes to 0.

### How it was found

Change one thing on the pad, capture, diff. As soon as there was a hypothesis, predict the bits *before* measuring.

| Display | Message          | Value |
|---------|------------------|-------|
| stopped | `101010 0000000` | 0     |
| 1.0     | `101010 0010001` | 17    |
| 1.1     | `101010 0010001` | 17    |
| 1.2     | `101010 0010010` | 18    |
| 1.3     | `101010 0010011` | 19    |
| 1.5     | `101010 0010101` | 21    |
| 2.0     | `101010 0011001` | 25    |
| 4.0     | `101010 0101001` | 41    |
| 10.0    | `101010 1011010` | 90    |

The same thing on the scope. The fuzz is motor noise:

![One message at stopped, 1, 2, 4 and 10 km/h, stacked](figures/04-five-speeds-scope.png)

Things I got wrong on the way:

- The header first looked like 8 bits. The speed field kept growing as we tested higher speeds.
- The last bit looked like a run/stop flag, until 1.2 km/h showed it is the lowest bit of the speed.
- 10 km/h was predicted as 89 and measured 90, which is what moved the slope from 8 to 8.1.

## Wire 2: load

Same 45.8 ms cycle. With nothing on the belt, a message starts 3 ms low, 1 ms high, then 4.5 to 5 ms low.
Press something on the running belt and that changes:

![Wire 2 with the belt untouched and with a Croc pressed on it](figures/05-croc-before-after.png)

At that point the pad was opened up on a desk and could not be walked on, so the first load tests were done with a Croc.
A detector that only asked "is there load, yes or no" counted 20 taps out of 20:

![20 Croc taps, 20 bursts of load messages](figures/06-the-pedometer.png)

## Then I walked on it

And it didn't count at all. A Croc comes off the belt between taps. When you walk, one foot is always down,
so "is there load" is yes from the first step to the last.

But the message doesn't only say *that* there is load, it says roughly *how much*:

| First low | Second low     | Level    |
|-----------|----------------|----------|
| over 5 ms | -              | 3, heavy |
| about 3   | 4.1 ms or more | 0, none  |
| about 3   | 2.6 to 4.1 ms  | 1        |
| about 3   | under 2.6 ms   | 2        |

I recorded exactly 100 steps at 3 km/h over Wi-Fi. That walk took about 61 seconds, so if the steps are in there,
the level should oscillate at about 1.64 Hz. The strongest peak in its spectrum was at 1.64 Hz.

So the step counter counts waves: smooth the level (EMA, 0.4), subtract a slow baseline (EMA, 0.03), count every swing
above +0.15 that follows a swing below -0.15, and never two within 300 ms. It only counts while wire 1 says the belt is running.

## Results

The parameters were picked on that one 100-step walk. Then three blind walks, same firmware, no retuning,
against steps counted out loud:

| Speed    | Counted by hand | Counted by the pad | Error  | Raw recording |
|----------|-----------------|--------------------|--------|---------------|
| 2.0 km/h | 96              | 108                | +12.5% | [blind2_2.0.txt](captures/walk/blind2_2.0.txt) |
| 3.0 km/h | 112             | 109                | -2.7%  | [blind1_3.0.txt](captures/walk/blind1_3.0.txt) |
| 4.5 km/h | 120             | 118                | -1.7%  | [blind3_4.5.txt](captures/walk/blind3_4.5.txt) |

## The hardware

![Wiring: two 10k/20k dividers into GPIO34 and GPIO35, LM2596S from the ribbon's 8.45 V into the ESP32's USB port](figures/07-wiring.png)

- LOLIN32 Lite (a classic ESP32).
- Each data wire goes through a 10k / 20k divider, 5 V down to 3.3 V: wire 1 to GPIO34, wire 2 to GPIO35.
- Power comes from the ribbon's 8.45 V through an LM2596S set to 5 V, into the board's USB port (the Lite has no 5 V pin).

The firmware decodes on one core and does Wi-Fi on the other, so the network can't disturb the pulse timing.

## Walks, the clock and the live page (firmware 0.2.0)

Counting steps is only useful if the walks are kept, so the net core also records them. `sessions.h` watches the
decoder's speed and step counter (read only, so the pulse timing is untouched): a walk starts when the belt runs and
ends 60 s after it stops, walks under 30 s or with no steps are dropped, and the running walk is checkpointed to
flash every 60 s so a power cut loses at most a minute. Records are one JSON line each in LittleFS, newest last, capped
at 500. Times are UTC epoch seconds from NTP; a walk that happens before the clock syncs is flagged `time_ok: false`.
`webapi.h` serves the page and a small HTTP API (see the README); `web/index.html` is copied into the firmware at
build time. In a real test a walk was recorded (150 steps, 97 m), and a walk cut short by pulling the plug came back after the
reboot, up to its last checkpoint.

## Known limitations

- **Slow walking overcounts.** At 2 km/h the cadence is detected correctly (1.37 Hz), but a slow step has a second bump
  in it and some feet get counted twice. A minimum step time that follows the cadence would probably fix it. Not done.
- **Not for running.** At 10 km/h, about half the messages already report load with nobody on the belt.
- **It's the set speed.** Wire 1 is what the display asks for, not a measurement of the belt.
- **Wire 2 is only partly understood.** I use two of the pulse widths in each message. The rest changes too and I don't know what it says.
- **Sample size:** one pad, one person, three blind walks of about 100 steps each.

## If you try this

The motor board runs on mains and its capacitors stay charged after unplugging. A scope's ground clip is earthed, and on
many cheap motor controllers the logic ground is *not* isolated from mains. I clipped onto the ribbon's ground without
verifying that first, and it happened to be fine. Don't copy that part: unplug it and check for continuity between
the ribbon and mains before you connect a scope, a laptop or anything else.

## Reproducing things

| File | What it does |
|------|--------------|
| `tools/look.py`, `tools/edges.py` | capture both wires from the scope, pulse-width histograms |
| `tools/wire2.py` | longer scope recording of wire 2 |
| `tools/shot.py`, `tools/shot2.py` | the scope screenshots, triggered and checked before saving |
| `tools/record.py` | record raw wire 2 messages from the ESP32 over Wi-Fi |
| `firmware/src/sessions.h`, `firmware/src/webapi.h` | the walk log and the HTTP API |
| `web/index.html`, `firmware/embed_page.py` | the live page and the build step that embeds it |
| `tools/figures.py` | redraw figures 01, 02, 03 and 06 from the captures (04 and 05 are cropped scope screenshots) |
| `captures/*.json` | edge timings from the scope experiments |
| `captures/walk/*.txt` | walking recordings, one message per line: `millis speed_value low_us high_us low_us ...` |
