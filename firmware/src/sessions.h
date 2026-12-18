// Author: silios <marios.tsalkidis@gmail.com>
// Date: 2026-12-18
// Walk sessions: detect them from the decoder's speed + step counter, keep them on LittleFS
// and hand them out over HTTP (see webapi.h). Everything here runs on the net task (core 0)
// and only READS the decoder's two volatile counters, so it cannot disturb the pulse timing.
//
// Storage (one small JSON object per line):
//   /sessions.jsonl  finished sessions, oldest first. The line always ends in `"synced":0}` or
//                    `"synced":1}`, so an ack flips that single character in place.
//   /cur.json        checkpoint of the running session, written every 60 s, recovered at boot.
#pragma once
#include <Arduino.h>
#include <LittleFS.h>
#include <Preferences.h>
#include <time.h>

extern volatile int speed;            // decoder: last confirmed speed value (0 = stopped)
extern volatile int steps;            // decoder: steps since the belt last started

#define FW_VERSION "0.2.0"

const char *SESSIONS_FILE = "/sessions.jsonl";
const char *CURRENT_FILE = "/cur.json";
const int MAX_SESSIONS = 500;         // keep this many lines, then drop the oldest synced first
const uint32_t STOP_END_MS = 60000;   // belt stopped this long = session over
const uint32_t MIN_SESSION_S = 30;    // shorter walks are not recorded
const uint32_t CHECKPOINT_MS = 60000; // how often the running session is saved
const char *TZ_ATHENS = "EET-2EEST,M3.5.0/3,M10.5.0/4";

// One session. Times are UTC epoch seconds; 0 + time_ok=false means the clock was not synced.
struct Session {
  uint32_t id = 0;
  uint32_t start = 0, end = 0;
  uint32_t steps = 0;
  float dist_m = 0;
  float max_kmh = 0;
  uint32_t run_s = 0;                 // seconds the belt actually ran (for the average speed)
  bool time_ok = false;
};

Preferences prefs;
bool fsOk = false;

// ---- clock
bool clockOk() { return time(nullptr) > 1700000000; }   // anything before late 2023 = not synced

// Converts a millis() timestamp to UTC epoch using the current clock; 0 if not synced yet.
uint32_t epochAt(uint32_t ms) {
  if (!clockOk()) return 0;
  return (uint32_t)time(nullptr) - (millis() - ms) / 1000;
}

// ---- JSON lines (built with snprintf, no JSON library)
int sessionLine(char *out, size_t n, const Session &s, bool synced) {
  float avg = s.run_s ? s.dist_m / s.run_s * 3.6f : 0;
  return snprintf(out, n,
    "{\"id\":%u,\"start\":%u,\"end\":%u,\"steps\":%u,\"distance_m\":%.0f,\"avg_kmh\":%.1f,"
    "\"max_kmh\":%.1f,\"time_ok\":%s,\"run_s\":%u,\"synced\":%d}\n",
    (unsigned)s.id, (unsigned)s.start, (unsigned)s.end, (unsigned)s.steps, s.dist_m, avg,
    s.max_kmh, s.time_ok ? "true" : "false", (unsigned)s.run_s, synced ? 1 : 0);
}

// Reads one numeric field out of a line we wrote ourselves. Returns def if it is missing.
double fieldNum(const char *line, const char *key, double def = 0) {
  char pat[24];
  snprintf(pat, sizeof pat, "\"%s\":", key);
  const char *p = strstr(line, pat);
  return p ? atof(p + strlen(pat)) : def;
}

bool lineSynced(const char *line) {
  const char *p = strstr(line, "\"synced\":");
  return p && p[9] == '1';
}

// ---- running session state
bool open_ = false;                   // a session is in progress (belt running or paused < 60 s)
Session cur;
uint32_t curStartMs = 0;              // millis() at session start, used while the clock is unsynced
uint32_t lastRunMs = 0;               // millis() when the belt last ran
uint32_t lastTickMs = 0, lastCheckpointMs = 0;
uint32_t stepsBase = 0;
uint32_t runMs = 0;                   // milliseconds the belt ran, run_s is derived from it

// Finished-session totals for "today", cached so /status never scans the file.
struct Today { uint32_t steps = 0, seconds = 0, sessions = 0; float dist_m = 0; } today;
bool todayDirty = true;
int todayKey = -1;

int dayKeyNow() {
  struct tm t;
  time_t now = time(nullptr);
  localtime_r(&now, &t);
  return t.tm_year * 400 + t.tm_yday;
}

// Epoch of the last local midnight (Europe/Athens).
uint32_t localMidnight() {
  struct tm t;
  time_t now = time(nullptr);
  localtime_r(&now, &t);
  return (uint32_t)now - t.tm_hour * 3600 - t.tm_min * 60 - t.tm_sec;
}

void recomputeToday() {
  today = Today();
  todayDirty = false;
  if (!fsOk || !clockOk()) return;
  todayKey = dayKeyNow();
  uint32_t midnight = localMidnight();
  File f = LittleFS.open(SESSIONS_FILE, "r");
  if (!f) return;
  char line[256];
  while (f.available()) {
    size_t n = f.readBytesUntil('\n', line, sizeof line - 1);
    line[n] = 0;
    if ((uint32_t)fieldNum(line, "start") < midnight || !strstr(line, "\"time_ok\":true")) continue;
    today.steps += (uint32_t)fieldNum(line, "steps");
    today.dist_m += fieldNum(line, "distance_m");
    today.seconds += (uint32_t)fieldNum(line, "end") - (uint32_t)fieldNum(line, "start");
    today.sessions++;
  }
}

// ---- storage
void trimLog() {
  File f = LittleFS.open(SESSIONS_FILE, "r");
  if (!f) return;
  int total = 0, synced = 0;
  char line[256];
  while (f.available()) {
    size_t n = f.readBytesUntil('\n', line, sizeof line - 1);
    line[n] = 0;
    total++;
    if (lineSynced(line)) synced++;
  }
  if (total <= MAX_SESSIONS) return;
  int drop = total - MAX_SESSIONS;
  int skipSynced = min(drop, synced), skipOldest = drop - skipSynced;
  f.seek(0);
  File out = LittleFS.open("/trim.tmp", "w");
  while (f.available()) {
    size_t n = f.readBytesUntil('\n', line, sizeof line - 2);
    line[n] = 0;
    if (lineSynced(line) && skipSynced > 0) { skipSynced--; continue; }
    if (skipOldest > 0) { skipOldest--; continue; }
    out.print(line);
    out.print('\n');
  }
  f.close();
  out.close();
  LittleFS.remove(SESSIONS_FILE);
  LittleFS.rename("/trim.tmp", SESSIONS_FILE);
}

// Appends a finished session if it is long enough and has steps.
void saveFinished(const Session &s) {
  if (!fsOk || s.steps == 0 || s.run_s < MIN_SESSION_S) return;
  File f = LittleFS.open(SESSIONS_FILE, "a");
  if (!f) return;
  char line[256];
  int n = sessionLine(line, sizeof line, s, false);
  f.write((const uint8_t *)line, n);
  f.close();
  trimLog();
  todayDirty = true;
}

// Sets one session's synced flag by overwriting the single digit in place. True if it was found.
bool setSynced(uint32_t id, bool synced) {
  if (!fsOk) return false;
  File f = LittleFS.open(SESSIONS_FILE, "r+");
  if (!f) return false;
  char line[256];
  while (f.available()) {
    size_t at = f.position();
    size_t n = f.readBytesUntil('\n', line, sizeof line - 1);
    line[n] = 0;
    if ((uint32_t)fieldNum(line, "id") != id) continue;
    const char *p = strstr(line, "\"synced\":");
    if (!p) return false;
    f.seek(at + (p - line) + 9);
    f.write(synced ? '1' : '0');
    f.close();
    return true;
  }
  return false;
}

void writeCheckpoint() {
  if (!fsOk || !open_) return;
  File f = LittleFS.open(CURRENT_FILE, "w");
  if (!f) return;
  char line[256];
  int n = sessionLine(line, sizeof line, cur, false);
  f.write((const uint8_t *)line, n);
  f.close();
}

// Rebuilds a Session from a line written by sessionLine().
Session parseSession(const char *line) {
  Session s;
  s.id = fieldNum(line, "id");
  s.start = fieldNum(line, "start");
  s.end = fieldNum(line, "end");
  s.steps = fieldNum(line, "steps");
  s.dist_m = fieldNum(line, "distance_m");
  s.max_kmh = fieldNum(line, "max_kmh");
  s.run_s = fieldNum(line, "run_s");
  s.time_ok = strstr(line, "\"time_ok\":true") != nullptr;
  return s;
}

// ---- lifecycle
void sessionsBegin() {
  fsOk = LittleFS.begin(true);        // true = format on first boot
  prefs.begin("walkpad", false);
  if (!fsOk) { Serial.println("LittleFS failed, sessions will not be saved"); return; }
  // A checkpoint left over from a power cut: the walk happened, so keep it.
  File f = LittleFS.open(CURRENT_FILE, "r");
  if (f) {
    char line[256];
    size_t n = f.readBytesUntil('\n', line, sizeof line - 1);
    line[n] = 0;
    f.close();
    saveFinished(parseSession(line));
    LittleFS.remove(CURRENT_FILE);
  }
}

void sessionStart(uint32_t now) {
  open_ = true;
  cur = Session();
  cur.id = prefs.getUInt("nextid", 1);
  prefs.putUInt("nextid", cur.id + 1);
  curStartMs = now;
  runMs = 0;
  stepsBase = steps;
  lastCheckpointMs = now;
  cur.start = epochAt(now);
  cur.time_ok = cur.start != 0;
}

void sessionFinish() {
  open_ = false;
  // Convert from uptime now if the clock only synced during the walk.
  if (!cur.time_ok && clockOk()) { cur.start = epochAt(curStartMs); cur.time_ok = true; }
  cur.end = cur.time_ok ? epochAt(lastRunMs) : 0;
  saveFinished(cur);
  if (fsOk) LittleFS.remove(CURRENT_FILE);
}

// Call every ~20 ms from the net task.
void sessionsTick() {
  uint32_t now = millis();
  int sp = speed;                     // one read, the decoder may change it any time
  bool running = sp > 9;              // 1..9 is the belt winding down, same rule as the step counter
  uint32_t dt = now - lastTickMs;
  lastTickMs = now;

  if (running) {
    if (!open_) sessionStart(now);
    float kmh = (sp - 9) / 8.1f;
    cur.dist_m += kmh / 3.6f * dt / 1000.0f;
    if (kmh > cur.max_kmh) cur.max_kmh = kmh;
    lastRunMs = now;
    runMs += dt;
    cur.run_s = runMs / 1000;
  }
  if (open_) {
    int st = steps;
    if ((uint32_t)st < stepsBase) stepsBase = 0;    // the decoder reset the counter
    cur.steps = st - stepsBase;
    if (!cur.time_ok && clockOk()) { cur.start = epochAt(curStartMs); cur.time_ok = true; }
    if (cur.time_ok) cur.end = epochAt(lastRunMs);
    if (!running && now - lastRunMs > STOP_END_MS) sessionFinish();
    else if (now - lastCheckpointMs > CHECKPOINT_MS) { lastCheckpointMs = now; writeCheckpoint(); }
  }
  if (clockOk() && (todayDirty || dayKeyNow() != todayKey)) recomputeToday();
}
