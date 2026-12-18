# Changelog

Author: silios <marios.tsalkidis@gmail.com>  
Date: 2026-12-17

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Scope, recording and figure scripts moved into `tools/`.
- `POST /reset` now only drops the walk in progress, and the page's button is "Reset current walk". The erase-everything option is gone: finished walks are never deleted from the pad.

### Added

- `POST /unack?id=N` offers a synced walk again, for testing the phone's duplicate guard.
- Walk sessions (start, end, steps, distance, speeds) kept on LittleFS, NTP time (Europe/Athens), HTTP on port 80: live page `/`, `/status`, `/sessions`, `/ack`. Firmware 0.2.0.

## [0.1.0] - 2026-12-17

### Added

- Protocol notes for both data wires between the display and motor boards (0.1.0).
- ESP32 firmware: belt speed and step count over USB and Wi-Fi, OTA updates, raw message stream (0.1.0).
- Scope capture scripts, raw captures, blind walking tests and explainer figures (0.1.0).
- MIT license (0.1.0).
