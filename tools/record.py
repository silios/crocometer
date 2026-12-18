#!/usr/bin/env python3
# Author: silios <marios.tsalkidis@gmail.com>
# Date: 2026-12-17
"""Record raw wire 2 messages from the ESP32 over Wi-Fi into captures/walk/<name>.txt
One line per message: millis speed_value low_us high_us low_us ...
usage: record.py name [seconds]"""
import socket, sys, time, os
name, secs = sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 60
os.makedirs(f"{sys.path[0]}/../captures/walk", exist_ok=True)
path = f"{sys.path[0]}/../captures/walk/{name}.txt"
s = socket.create_connection(("walkpad.local", 24), timeout=10)
data, t0 = b"", time.time()
while time.time() - t0 < secs:
    chunk = s.recv(4096)
    if not chunk: sys.exit("connection closed by the ESP32")
    data += chunk
    print(f"\r{time.time() - t0:5.0f} / {secs:.0f} s   {data.count(10)} messages", end="", flush=True)
open(path, "wb").write(data)
print(f"\nsaved {path}")
