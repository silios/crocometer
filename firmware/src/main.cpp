// Author: silios <marios.tsalkidis@gmail.com>
// Date: 2026-12-17
// Walking pad decoder: prints belt speed and a step count over USB serial and over Wi-Fi.
//   live output: nc walkpad.local 23
//   flashing:    OTA_PASSWORD=... pio run -e ota -t upload
//   live page:   http://walkpad.local/   (sessions, status and acks: see webapi.h and sessions.h)
//
// Wire 1 (display -> motor), GPIO34: the speed.
//   13 bits per frame, one frame every 45.8 ms, 1.5 ms per bit.
//   bit 1 = 1.0 ms low + 0.5 ms high, bit 0 = 0.5 ms low + 1.0 ms high
//   so the width of the HIGH part alone gives the bit. Frames are separated by ~27 ms low.
//   Frame: 6-bit header 101010 + 7-bit speed value. value = floor(8.1 * kmh + 9), 0 = stopped.
//
// Wire 2 (motor -> display), GPIO35: load on the belt.
//   Frames are separated by > 20 ms high. The first pulse widths of a frame give a load level, 0-3.
//   While walking one foot is always down, so "load yes/no" would stay on. The level rises once
//   per footfall instead, and steps are counted as waves in it. See loadLevel() and wire2Edge().
//   For walking speeds: at 10 km/h an empty belt already reads as load.
#include <Arduino.h>
#include <WiFi.h>
#include <ArduinoOTA.h>
#include "secrets.h"
#include "sessions.h"
#include "webapi.h"

// Lines to send over Wi-Fi. The decoder (core 1) only drops text in here and never waits.
QueueHandle_t netLines;
typedef char Line[64];

// Raw wire 2 messages for analysis, streamed on port 24.
QueueHandle_t netFrames;
struct RawFrame {
  uint32_t ms;                        // when the message ended
  uint8_t speed;                      // speed value from wire 1 at that moment
  uint8_t n;                          // how many pulses follow
  uint16_t us[20];                    // pulse widths, starting with a low, alternating
};
RawFrame raw2;
bool rawOpen = false;

// Collects every pulse of a wire 2 message and queues the message once the next gap has passed.
void rawEdge(int endedLevel, uint32_t width, int speedNow) {
  if (endedLevel == HIGH && width > 20000) {
    if (rawOpen && raw2.n) {
      raw2.ms = millis();
      raw2.speed = speedNow;
      xQueueSend(netFrames, &raw2, 0);  // drop rather than block the decoder
    }
    raw2.n = 0;
    rawOpen = true;
  } else if (rawOpen && raw2.n < 20) {
    raw2.us[raw2.n++] = width > 65535 ? 65535 : width;
  }
}

const uint32_t GLITCH_US = 100;       // a new level must hold this long to count
const uint32_t GAP_US = 5000;         // wire 1: low for longer than this = frame is over
const uint32_t W2_GAP_US = 20000;     // wire 2: high for longer than this = a new frame follows
const int CONFIRM = 3;                // identical frames needed before we believe a speed

// One input pin with a glitch filter.
struct Wire {
  int pin;
  int level = LOW;                    // filtered level
  uint32_t edgeAt = 0;                // when the filtered level last changed
  uint32_t pendingAt = 0;             // when the raw pin started disagreeing, 0 = it agrees

  Wire(int p) : pin(p) {}

  // True when a new edge is confirmed; `width` is then how long the previous level lasted.
  bool poll(uint32_t now, uint32_t &width) {
    int raw = digitalRead(pin);
    if (raw == level) { pendingAt = 0; return false; }
    if (!pendingAt) { pendingAt = now | 1; return false; }   // |1 so it can never be 0
    if (now - pendingAt < GLITCH_US) return false;
    width = pendingAt - edgeAt;       // dated to when the edge actually started
    level = raw;
    edgeAt = pendingAt;
    pendingAt = 0;
    return true;
  }
};

Wire wire1(34), wire2(35);            // input-only pins, each behind a 10k/20k divider

// ---- wire 1: speed
uint16_t bits = 0;
int nbits = 0;
int last = -1, same = 0, shown = -1;
volatile int speed = 0;               // last confirmed speed value (the net task reads it too)
volatile int steps = 0;

void printState() {
  Line line;
  if (speed == 0) snprintf(line, sizeof line, "stopped     steps: %d\n", steps);
  else if (speed <= 9) snprintf(line, sizeof line, "stopping    steps: %d\n", steps);
  else snprintf(line, sizeof line, "%4.1f km/h   steps: %d\n", (speed - 9) / 8.1, steps);
  Serial.print(line);
  xQueueSend(netLines, line, 0);      // 0 = drop the line rather than block the decoder
}

void frameDone() {
  if (nbits == 13 && (bits >> 7) == 0b101010) {
    int value = bits & 0x7F;
    same = (value == last) ? same + 1 : 1;
    last = value;
    if (same >= CONFIRM && value != shown) {
      if (speed == 0 && value > 0) steps = 0;   // belt starting = new session
      shown = speed = value;
      printState();
    }
  }
  bits = 0;
  nbits = 0;
}

// ---- wire 2: load
int idx = -1;                         // position inside the current frame, -1 = not looking
uint32_t seg[3];                      // first low, first high, second low

// How much load the message reports: 0 = none ... 3 = heavy.
int loadLevel() {
  if (seg[0] > 5000) return 3;
  if (seg[2] >= 4100) return 0;
  if (seg[2] >= 2600) return 1;
  return 2;
}

// Wave counter, tuned on a recording of 100 real steps at 3 km/h.
const float FAST = 0.4;               // smoothing of the level itself
const float SLOW = 0.03;              // the slow baseline the waves ride on
const float HYST = 0.15;              // how far above/below the baseline a wave has to swing
const uint32_t MIN_STEP_MS = 300;     // two steps can't be closer than this
float fastAvg = 0, slowAvg = 0;
bool armed = true;
uint32_t lastStepMs = 0;

void wire2Edge(int endedLevel, uint32_t width) {
  if (endedLevel == HIGH && width > W2_GAP_US) { idx = 0; return; }
  if (idx < 0) return;
  seg[idx++] = width;
  if (idx < 3) return;
  idx = -1;

  int x = loadLevel();
  fastAvg += FAST * (x - fastAvg);
  slowAvg += SLOW * (x - slowAvg);
  float wave = fastAvg - slowAvg;
  if (wave < -HYST) armed = true;
  else if (wave > HYST && armed && slowAvg > 0.4 && millis() - lastStepMs > MIN_STEP_MS) {
    armed = false;
    lastStepMs = millis();
    if (speed > 9) { steps++; printState(); }   // only while the belt is actually running
  }
}

// ---- Wi-Fi: OTA updates and a plain-text live log on port 23. Runs on core 0,
// so nothing in here can disturb the pulse timing on core 1.
void netTask(void *) {
  WiFi.mode(WIFI_STA);
  WiFi.setHostname("walkpad");
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  sessionsBegin();                    // sessions are recorded even while Wi-Fi is down

  ArduinoOTA.setHostname("walkpad");
  ArduinoOTA.setPassword(OTA_PASSWORD);
  WiFiServer server(23);
  WiFiClient client;
  WiFiServer rawServer(24);
  WiFiClient rawClient;
  bool netUp = false;                 // the servers start once Wi-Fi first connects

  for (;;) {
    if (!netUp && WiFi.status() == WL_CONNECTED) {
      netUp = true;
      Serial.printf("wifi up: %s (walkpad.local)\n", WiFi.localIP().toString().c_str());
      configTzTime(TZ_ATHENS, "pool.ntp.org", "time.google.com");   // SNTP keeps re-syncing by itself
      ArduinoOTA.begin();
      server.begin();
      rawServer.begin();
      webBegin();
    }
    sessionsTick();
    if (netUp) http.handleClient();
    if (netUp && rawServer.hasClient()) { rawClient.stop(); rawClient = rawServer.available(); }
    RawFrame fr;
    while (xQueueReceive(netFrames, &fr, 0)) {
      if (!rawClient.connected()) continue;
      char out[180];
      int len = snprintf(out, sizeof out, "%u %u", (unsigned)fr.ms, fr.speed);
      for (int i = 0; i < fr.n; i++) len += snprintf(out + len, sizeof out - len, " %u", fr.us[i]);
      out[len++] = '\n';
      rawClient.write((const uint8_t *)out, len);
    }
    if (netUp) ArduinoOTA.handle();
    if (netUp && server.hasClient()) {
      client.stop();                  // one viewer at a time, the newest wins
      client = server.available();
      client.print("walkpad connected - this line arrived over the air\n");
    }
    Line line;
    while (xQueueReceive(netLines, line, 0))
      if (client.connected()) client.print(line);
    vTaskDelay(pdMS_TO_TICKS(20));
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(wire1.pin, INPUT);
  pinMode(wire2.pin, INPUT);
  Serial.println("walkpad decoder ready");
  netLines = xQueueCreate(32, sizeof(Line));
  netFrames = xQueueCreate(64, sizeof(RawFrame));
  xTaskCreatePinnedToCore(netTask, "net", 8192, nullptr, 1, nullptr, 0);
}

void loop() {
  uint32_t now = micros();
  uint32_t width;

  if (wire1.poll(now, width) && wire1.level == LOW) {   // a high pulse just ended = one bit
    bits = (bits << 1) | (width < 750);
    nbits++;
  }
  if (wire1.level == LOW && nbits > 0 && now - wire1.edgeAt > GAP_US) frameDone();

  if (wire2.poll(now, width)) {
    wire2Edge(!wire2.level, width);
    rawEdge(!wire2.level, width, speed);
  }
}
