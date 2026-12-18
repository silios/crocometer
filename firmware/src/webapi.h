// Author: silios <marios.tsalkidis@gmail.com>
// Date: 2026-12-18
// HTTP on port 80 (synchronous WebServer from the Arduino-ESP32 core), served from the net task.
//   GET  /               the live page (web/index.html, embedded into the firmware at build time)
//   GET  /status         live state as JSON, CORS open so the page also works from a local file
//   GET  /sessions       JSON array of finished sessions that are not synced yet
//   GET  /sessions?all=1 every stored session, synced or not (history and export)
//   POST /reset?what=session|all  drop the running session / erase the whole history
//   POST /unack?id=N     the opposite: offer session N again (for testing the phone's duplicate guard)
//   POST /ack?id=N       mark session N synced; a comma list works too: /ack?id=1,2,3
#pragma once
#include <WebServer.h>
#include "sessions.h"

// web/index.html, copied to src/index.html by embed_page.py and linked in by `board_build.embed_txtfiles`.
extern const char pageStart[] asm("_binary_src_index_html_start");

WebServer http(80);

void handleStatus() {
  int sp = speed;
  bool running = sp > 9;
  bool ok = clockOk();
  char out[400];
  int n = snprintf(out, sizeof out,
    "{\"state\":\"%s\",\"speed_kmh\":%.1f,\"time_ok\":%s,\"fw\":\"" FW_VERSION "\",",
    running ? "running" : "stopped", running ? (sp - 9) / 8.1f : 0.0f, ok ? "true" : "false");
  Today t = today;
  if (open_) {
    uint32_t secs = cur.run_s;
    n += snprintf(out + n, sizeof out - n,
      "\"session\":{\"start\":%u,\"steps\":%u,\"distance_m\":%.0f},",
      (unsigned)(ok ? epochAt(curStartMs) : 0), (unsigned)cur.steps, cur.dist_m);
    t.steps += cur.steps; t.dist_m += cur.dist_m; t.seconds += secs;
    t.sessions++;
  } else {
    n += snprintf(out + n, sizeof out - n, "\"session\":null,");
  }
  snprintf(out + n, sizeof out - n,
    "\"today\":{\"steps\":%u,\"distance_m\":%.0f,\"seconds\":%u,\"sessions\":%u}}",
    (unsigned)t.steps, t.dist_m, (unsigned)t.seconds, (unsigned)t.sessions);
  http.sendHeader("Access-Control-Allow-Origin", "*");
  http.sendHeader("Cache-Control", "no-store");
  http.send(200, "application/json", out);
}

// Streams the unsynced lines as a JSON array, without holding the whole log in RAM.
void handleSessions() {
  bool all = http.arg("all") == "1";
  http.setContentLength(CONTENT_LENGTH_UNKNOWN);
  http.sendHeader("Access-Control-Allow-Origin", "*");
  http.send(200, "application/json", "");
  http.sendContent("[");
  File f = fsOk ? LittleFS.open(SESSIONS_FILE, "r") : File();
  bool first = true;
  char line[256];
  while (f && f.available()) {
    size_t n = f.readBytesUntil('\n', line, sizeof line - 1);
    line[n] = 0;
    if (!n || (lineSynced(line) && !all)) continue;
    if (!first) http.sendContent(",");   // never send "": an empty chunk ends the response
    http.sendContent(line);
    first = false;
  }
  http.sendContent("]");
  http.sendContent("");               // ends the chunked response
}

// Shared by /ack and /unack: `synced` is the flag to set.
void handleSync(bool synced) {
  if (http.method() != HTTP_POST) { http.send(405, "text/plain", "POST only\n"); return; }
  String ids = http.arg("id");
  if (!ids.length()) { http.send(400, "text/plain", "missing id\n"); return; }
  int acked = 0;
  const char *p = ids.c_str();
  while (*p) {
    char *end;
    unsigned long id = strtoul(p, &end, 10);
    if (end == p) break;
    if (setSynced(id, synced)) acked++;
    p = (*end == ',') ? end + 1 : end;
    if (end == p && *p) break;
  }
  char out[40];
  snprintf(out, sizeof out, "{\"acked\":%d}", acked);
  http.send(200, "application/json", out);
}

// Reset from the page. `session` drops the running session without saving it (the id is
// not reused). `all` also erases the stored history; the id counter is kept so ids stay unique.
void handleReset() {
  if (http.method() != HTTP_POST) { http.send(405, "text/plain", "POST only\n"); return; }
  String what = http.arg("what");
  if (what != "session" && what != "all") { http.send(400, "text/plain", "what=session|all\n"); return; }
  open_ = false;
  if (fsOk) LittleFS.remove(CURRENT_FILE);
  if (what == "all" && fsOk) { LittleFS.remove(SESSIONS_FILE); todayDirty = true; }
  http.sendHeader("Access-Control-Allow-Origin", "*");
  http.send(200, "application/json", "{\"ok\":true}");
}

void webBegin() {
  http.on("/", HTTP_GET, [] { http.send(200, "text/html", pageStart); });
  http.on("/status", HTTP_GET, handleStatus);
  http.on("/sessions", HTTP_GET, handleSessions);
  http.on("/ack", [] { handleSync(true); });
  http.on("/unack", [] { handleSync(false); });
  http.on("/reset", handleReset);
  http.begin();
}
