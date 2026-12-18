# crocometer

Reverse engineering a cheap walking pad with an oscilloscope and an ESP32. Named after the Croc that was its first user.

**[Read the full story on silios.gr](https://www.silios.gr/2026/12/i-taught-my-dumb-walking-pad-to-count-steps-and-calibrated-it-with-a-croc/)**

A cheap walking pad (ForAll 791 / GymGus) with a remote control and no Bluetooth, turned into one that
streams its speed and **counts your steps** over Wi-Fi. An ESP32 listens to two wires between the
display board and the motor board. No extra sensors.

![The bench: the opened pad, the scope on the ribbon cable, the ESP32 next to it](photos/bench-lab.jpg)

Both boards talking, on the oscilloscope:

![Both boards talking, on the oscilloscope](captures/conversation.png)

> **Warning:** there is mains voltage and there are charged capacitors inside these things, and a
> motor that does not care about your fingers. Unplug it, verify that the low-voltage cable is isolated
> from mains before you connect anything to it, and do this only if you know what you are doing.

## How it works

The display tells the motor board how fast to go in 13-bit messages, pulse-width coded at 5 V:

![How to read a message](figures/02-anatomy-of-a-frame.png)

The same message at five speeds, straight off the scope:

![Five speeds on the oscilloscope](figures/04-five-speeds-scope.png)

The motor board talks back, and part of what it says is how much load is on the belt.
That load rises once per footfall, which makes it a pedometer.

![A Croc on the belt changes the message](figures/05-croc-before-after.png)

## Results

Blind tests, same firmware and parameters, against steps counted out loud:

| Speed    | Counted by hand | Counted by the pad | Error  |
|----------|-----------------|--------------------|--------|
| 2.0 km/h | 96              | 108                | +12.5% |
| 3.0 km/h | 112             | 109                | -2.7%  |
| 4.5 km/h | 120             | 118                | -1.7%  |

Slow steps get double-counted sometimes. One person, one pad. At 10 km/h an empty belt already reads as load.

## Stack

- ESP32 (LOLIN32 Lite), Arduino framework, PlatformIO
- LM2596S buck converter from the pad's 8.45 V rail, two 10k/20k voltage dividers
- Python 3 (standard library only) for capture and analysis, Rigol DS1054Z over LAN
- ImageMagick, only to render the figures as PNG

## Wiring

![Wiring: two 10k/20k dividers into GPIO34 and GPIO35, LM2596S from the ribbon's 8.45 V into the ESP32's USB port](figures/07-wiring.png)

```
wire 1 ----[10k]----+---- GPIO34        wire 2 ----[10k]----+---- GPIO35
                    |                                       |
                  [20k]                                   [20k]
                    |                                       |
ribbon minus -------+---- ESP32 GND ------------------------+

ribbon + (8.45 V) ---- LM2596S set to 5.0 V ---- ESP32 USB port
```

## Run it from a clean clone

1. Install [PlatformIO Core](https://docs.platformio.org/en/latest/core/installation/index.html).
2. `cd firmware`
3. `cp include/secrets.example.h include/secrets.h` and fill in your Wi-Fi and an OTA password.
4. Connect the ESP32 by USB: `pio run -e lolin32_lite -t upload`
5. Watch it: `nc walkpad.local 23` (speed and steps) or `pio device monitor`.
6. Later updates go over the air: `OTA_PASSWORD=yourpassword pio run -e ota -t upload`

Open `http://walkpad.local/` for a live page (speed, steps, distance, today's totals). Finished walks are kept on the ESP32 and listed at `/sessions`; `POST /ack?id=N` marks one as handed over.

![The live page on a desktop, mid-walk](figures/08-live-page-desktop.png)

<img src="figures/09-live-page-mobile.png" alt="The live page on a phone" width="320">

Raw wire 2 messages stream on port 24: `python3 tools/record.py my_walk 60`.

The scope scripts read the oscilloscope's address from `SCOPE_IP`, e.g. `SCOPE_IP=192.168.1.100 python3 tools/look.py test`.

## What's in here

- `REPORT.md` - the full story: protocol, experiments, wrong turns, results
- `firmware/` - the ESP32 code
- `captures/` - raw captures and scope screenshots, including the walks above
- `figures/` - explainer images
- `photos/` - the pad and its boards
- `*.py` - scope capture, recording and figure scripts

## Credits

The idea that the bus might be pulse-width coded and not UART came from
[MathieuMart/flexispot-motionx](https://github.com/MathieuMart/flexispot-motionx).

## License

[MIT](LICENSE)
