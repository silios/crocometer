# Changelog

Author: silios <marios.tsalkidis@gmail.com>  
Date: 2026-12-17

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Android app in `app/` (Flutter, app version 1.1.0): live tab with speed graph and totals, history with JSON and CSV export, and a Sync button that copies walks into Health Connect without duplicates.

## [0.2.0] - 2026-12-18

### Added

- Walk sessions (start, end, steps, distance, average and top speed) kept on LittleFS, with a checkpoint every minute that survives a power cut (0.2.0).
- NTP clock, Europe/Athens for display and UTC in the records (0.2.0).
- HTTP on port 80: the live page `/`, `/status`, `/sessions` (`?all=1` for every walk), `POST /ack`, `POST /unack`, `POST /reset` (0.2.0).
- Live page with a speed graph, today's totals, an expandable history, JSON and CSV export, and a mobile layout (0.2.0).
- `firmware/embed_page.py` builds `web/index.html` into the firmware (0.2.0).

### Changed

- Scope, recording and figure scripts moved into `tools/` (0.2.0).
- Wi-Fi no longer blocks the net task, so walks are recorded while the network is down (0.2.0).
- `POST /reset` only drops the walk in progress. Finished walks are never deleted from the pad (0.2.0).

## [0.1.0] - 2026-12-17

### Added

- Protocol notes for both data wires between the display and motor boards (0.1.0).
- ESP32 firmware: belt speed and step count over USB and Wi-Fi, OTA updates, raw message stream (0.1.0).
- Scope capture scripts, raw captures, blind walking tests and explainer figures (0.1.0).
- MIT license (0.1.0).
