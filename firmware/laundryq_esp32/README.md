/*
  LaundryQ — ESP32 machine controller (Normally-Closed / fail-open design)

  Matches the report: the relay sits in the machine's START button circuit
  using the COM + NC terminals.
    - Relay OFF (de-energised) -> START circuit complete -> machine works
      normally. This is the default and the fail-open state: if the ESP32
      loses power, Wi-Fi or Firebase, the machine is usable manually.
    - Relay ON (energised)     -> START circuit broken -> machine LOCKED.

  Firebase Realtime Database nodes
    /restrict/{ID}              (app -> ESP32) true while anyone is queued
                                for this machine. Only then is START blocked.
    /unlock/{ID}                (app -> ESP32) written after a valid QR scan.
                                Releases the relay so the user can press START.
    /lock/{ID}                  (app -> ESP32) app-timer "cycle over" signal.
                                Only used while DataService.simulateHardware
                                is true.
    /machines/{ID}/sensorOn     (ESP32 -> app) true while current is detected.
    /machines/{ID}/unlockTimedOut (ESP32 -> app) true if the user scanned but
                                never started the machine in time.

  Flow
    queue active -> LOCKED -> QR scan -> /unlock (incl. cycleMinutes) ->
    relay released -> user flips the switch -> ACS712 sees current ->
    sensorOn=true and the cycle timer starts.

  Cycle rules (prototype: motor is powered THROUGH the relay's COM/NC path,
  so energising the relay really cuts the motor)
    - TIMER EXPIRES while running: relay energised -> motor cut, cycle ends
      immediately (sensorOn=false). The cut is held CUTOFF_HOLD_MS so the
      motor can't restart if the switch is still on.
    - SWITCH OFF / pause while time remains: after STOP_DEBOUNCE_MS the cycle
      is "paused" but the machine stays In Use. Switch back on within
      PAUSE_TIMEOUT_MS (1 min) and it resumes. No resume -> cycle ends.
    - Timer counts wall-clock from first current, pauses included (same as the
      app's countdown).

  Library: "Firebase ESP32 Client" by Mobizt.
  Board package: arduino-esp32 2.x or newer (uses analogReadMilliVolts).
  Credentials live in secrets.h (copy secrets.h.example).
*/

#include <WiFi.h>
#include <Firebase_ESP_Client.h>
#include "secrets.h"

// ---------------- Pins ----------------
#define RELAY_PIN      26   // relay module IN
#define ACS712_PIN     34   // ADC1 pin (ADC2 is unusable while Wi-Fi is on)

// ---------------- Relay ----------------
// Many relay boards are ACTIVE-LOW (IN = LOW energises the coil). Test with
// a multimeter: set false if HIGH energises your relay, true if LOW does.
const bool RELAY_ACTIVE_LOW = false;

// ---------------- Current sensor ----------------
const float SENSITIVITY_MV_PER_AMP = 185.0; // ACS712-05B. (20A=100, 30A=66)
const float SENSOR_SUPPLY_V        = 5.0;   // voltage powering the ACS712
// Voltage divider between ACS712 OUT and the ESP32 pin.
// 1.0 = NO divider (OUT wired straight to GPIO34), e.g. 0.667 for 10k/20k.
const float DIVIDER_RATIO = 1.0;
// If true, the ratio is derived from the zero measured at boot instead. Leave
// false: a bad reading at boot would then corrupt every current value.
const bool  AUTO_DIVIDER_RATIO = false;
// Zero point is measured at boot (load OFF) but must land within this many mV
// of the expected SUPPLY/2*ratio, otherwise the expected value is used.
const float ZERO_TOLERANCE_MV = 400.0;
// A 5A sensor can never really read this much. If the idle reading is higher,
// the zero point is stale/wrong, so it is re-measured automatically.
const float INSANE_AMPS = 12.0;
const float CURRENT_THRESHOLD_AMPS = 0.18;  // above = machine running
const unsigned long SENSE_WINDOW_US   = 40000; // 40 ms = 2 mains cycles @50Hz
const unsigned long SENSE_INTERVAL_MS = 500;
const unsigned long STOP_DEBOUNCE_MS  = 5000;  // low current this long = stopped/paused
const int START_CONFIRM_READS = 2;             // consecutive high reads = started

// ---------------- Behaviour ----------------
// true : re-lock the START circuit as soon as current is detected (the
//        report's step 15). Correct for a real washer where START is a
//        momentary signal. For a prototype where your load is wired THROUGH
//        the START circuit, keep this false or you'll cut the load.
const bool RELOCK_AFTER_START = false;
// true : when the selected time runs out the relay cuts the motor and the cycle
//        ends (prototype demo: the motor is powered through the relay).
// false: the timer never cuts power. Like a real washer, the machine finishes
//        its own program and the cycle ends only when the current stops.
const bool CUT_MOTOR_AT_TIMER = true;
// true : if the current stops while time remains, wait PAUSE_TIMEOUT_MS for it
//        to come back (someone paused to add clothes) before ending.
// false: current stopping ends the cycle after STOP_DEBOUNCE_MS.
const bool ENABLE_PAUSE = false;
// Paused (current gone) while cycle time remains: wait this long for a resume.
const unsigned long PAUSE_TIMEOUT_MS = 30000;    // 30 seconds
// After the timer cuts the motor, keep the relay energised this long so a
// switch left ON can't restart it. (Not needed if a queue is waiting: the
// normal queue lock holds anyway.)
const unsigned long CUTOFF_HOLD_MS   = 30000;
// true : the machine is locked whenever the ESP32 is online, even with an empty
//        queue. Everyone must use the app (joining an empty queue gives instant
//        access), so every cycle has a known time and the app status is honest.
// false: with no queue the machine is free to use manually (walk-up use). The
//        app then cannot know the cycle length of that run.
const bool REQUIRE_APP_ALWAYS = true;
// User scanned but never pressed START within this time -> re-lock and tell app.
const unsigned long UNLOCK_TIMEOUT_MS    = 180000;
// Wi-Fi / Firebase down this long (90 s, so short blips do not drop the queue lock) -> force the relay OFF (fail-open).
const unsigned long OFFLINE_FAILOPEN_MS  = 90000;

// ---------------- State ----------------
FirebaseData fbdoUnlock, fbdoLock, fbdoRestrict, fbdoWrite;
FirebaseAuth auth;
FirebaseConfig config;

// Set from stream callbacks (other task) — loop() does the real work.
volatile bool restrictOn     = false;
volatile bool pendingUnlock  = false;
volatile bool pendingLockCmd = false;

bool unlocked     = false;  // QR verified, START allowed
bool cycleRunning = false;  // cycle active (running OR paused)
bool paused       = false;  // current gone but cycle time remains
bool forceCut     = false;  // timer expired: hold relay energised (motor cut)
unsigned long cycleLimitMs = 0;   // allowed cycle length (0 = unknown)
unsigned long cycleStartMs = 0, cutAt = 0;
bool relayLocked  = false;  // current relay state (true = energised = locked)
int  highCount    = 0;
unsigned long unlockedAt = 0, lowSince = 0, lastOnline = 0;
unsigned long lastSense = 0, lastPrint = 0;
float lastAmps = 0;
float zeroMv = 2500.0, effSensMvPerAmp = SENSITIVITY_MV_PER_AMP;
// Energising the relay coil pulls ~70-90 mA from the 5V rail, which sags a
// little and shifts the ACS712 output (it is ratiometric to its supply). So a
// separate zero is kept for "relay energised" and measured whenever the relay
// locks (the circuit is open then, so true current is zero).
float zeroLockedMv = 2500.0;
bool  zeroLockedValid = false;
bool  pendingLockZero = false;
unsigned long settleUntil = 0;   // ignore the sensor briefly after a relay change

// ---------------- Relay ----------------
void writeRelay(bool lock) {
  // lock=true energises the coil.
  bool level = RELAY_ACTIVE_LOW ? !lock : lock;
  digitalWrite(RELAY_PIN, level ? HIGH : LOW);
}

void applyRelay(bool lock) {
  if (lock == relayLocked) return;
  relayLocked = lock;
  writeRelay(lock);
  settleUntil = millis() + 800;                  // let the 5V rail settle
  pendingLockZero = (lock && !cycleRunning);     // re-zero once settled
  Serial.println(lock ? ">>> START circuit LOCKED (relay energised)"
                      : ">>> START circuit RELEASED (relay off)");
}

// ---------------- ACS712 ----------------
// RMS of (reading - zero) over whole mains cycles. Works for AC and DC loads.
float readCurrentAmps() {
  float z = (relayLocked && zeroLockedValid) ? zeroLockedMv : zeroMv;
  double sumSq = 0;
  uint32_t n = 0;
  uint32_t t0 = micros();
  while (micros() - t0 < SENSE_WINDOW_US) {
    float d = (float)analogReadMilliVolts(ACS712_PIN) - z;
    sumSq += (double)d * d;
    n++;
  }
  if (n == 0) return 0;
  return sqrt(sumSq / n) / effSensMvPerAmp;
}

float measureMeanMv(unsigned long us) {
  double sum = 0;
  uint32_t n = 0, t0 = micros();
  while (micros() - t0 < us) { sum += analogReadMilliVolts(ACS712_PIN); n++; }
  return n ? (float)(sum / n) : 0.0f;
}

void calibrateSensor() {
  // Load must be OFF here. 10 mains cycles of samples averaged.
  double sum = 0;
  uint32_t n = 0, t0 = micros();
  while (micros() - t0 < 200000) { sum += analogReadMilliVolts(ACS712_PIN); n++; }
  float measured = (n ? sum / n : 0.0);

  float ratio = AUTO_DIVIDER_RATIO ? measured / (SENSOR_SUPPLY_V * 500.0) : DIVIDER_RATIO;
  float expected = SENSOR_SUPPLY_V * 500.0 * ratio;   // 2500 mV for 5V, no divider
  zeroMv = measured;
  if (fabs(measured - expected) > ZERO_TOLERANCE_MV) {
    Serial.printf("WARNING: measured zero %.0f mV is far from expected %.0f mV.\n",
                  measured, expected);
    Serial.println("         Check ACS712 VCC=5V(VIN), GND, OUT->GPIO34. Using expected zero.");
    zeroMv = expected;
  }
  effSensMvPerAmp = SENSITIVITY_MV_PER_AMP * ratio;
  Serial.printf("Zero point: %.0f mV (measured %.0f) | ratio %.3f | %.1f mV/A\n",
                zeroMv, measured, ratio, effSensMvPerAmp);
  float noise = readCurrentAmps();
  Serial.printf("Idle noise: %.3f A (threshold %.2f A)\n", noise, CURRENT_THRESHOLD_AMPS);
  if (noise >= CURRENT_THRESHOLD_AMPS * 0.5) {
    Serial.println("WARNING: noise is high vs threshold — load off? sensor wiring?");
  }
}

// ---------------- Stream callbacks (flags only) ----------------
void unlockCb(FirebaseStream data) {
  String t = data.dataType();
  if (t == "json" || t == "string" || (t == "boolean" && data.boolData())) {
    pendingUnlock = true;
  }
}
void lockCb(FirebaseStream data) {
  if (data.dataType() == "boolean" && data.boolData()) pendingLockCmd = true;
}
void restrictCb(FirebaseStream data) {
  String t = data.dataType();
  if (t == "boolean") restrictOn = data.boolData();
  else if (t == "null") restrictOn = false;
}
void streamTimeoutCb(bool timeout) {
  if (timeout) Serial.println("Stream timeout, resuming...");
}

// ---------------- Cycle helpers ----------------
// ---- Deferred Firebase writes ----
// Writes are queued as flags and retried from loop() until they succeed, so a
// dropped TLS connection ("BR_SSL_SENDAPP" errors) can't lose or delay the
// "machine finished" update, and the cycle timers never wait on the network.
bool sensorOnWanted = false, sensorOnSent = false;
bool needDeleteUnlock = false, needClearLock = false, needTimedOutFlag = false;
unsigned long lastSyncTry = 0;

void syncRemote(unsigned long now) {
  bool pending = (sensorOnSent != sensorOnWanted) || needDeleteUnlock ||
                 needClearLock || needTimedOutFlag;
  if (!pending || !Firebase.ready() || now - lastSyncTry < 1000) return;
  lastSyncTry = now;

  if (sensorOnSent != sensorOnWanted) {
    if (Firebase.RTDB.setBool(&fbdoWrite, "/machines/" MACHINE_ID "/sensorOn", sensorOnWanted)) {
      sensorOnSent = sensorOnWanted;
      Serial.printf("sensorOn -> %s (sent)\n", sensorOnWanted ? "true" : "false");
    } else {
      Serial.println("sensorOn write failed, retrying: " + fbdoWrite.errorReason());
      return;
    }
  }
  if (needDeleteUnlock) {
    if (unlocked) needDeleteUnlock = false;   // a newer unlock supersedes it
    else if (Firebase.RTDB.deleteNode(&fbdoWrite, "/unlock/" MACHINE_ID)) needDeleteUnlock = false;
    else { Serial.println("unlock delete failed, retrying: " + fbdoWrite.errorReason()); return; }
  }
  if (needClearLock) {
    if (Firebase.RTDB.setBool(&fbdoWrite, "/lock/" MACHINE_ID, false)) needClearLock = false;
    else { Serial.println("lock clear failed, retrying: " + fbdoWrite.errorReason()); return; }
  }
  if (needTimedOutFlag) {
    if (Firebase.RTDB.setBool(&fbdoWrite, "/machines/" MACHINE_ID "/unlockTimedOut", true)) needTimedOutFlag = false;
    else { Serial.println("timeout flag failed, retrying: " + fbdoWrite.errorReason()); return; }
  }
}

void endCycle(const char* reason, bool clearLockNode) {
  Serial.printf(">>> Cycle ended (%s). Re-arming lock logic.\n", reason);
  unlocked = false;
  cycleRunning = false;
  paused = false;
  cycleLimitMs = 0;
  highCount = 0;
  lowSince = 0;
  sensorOnWanted = false;
  needDeleteUnlock = true;
  if (clearLockNode) needClearLock = true;
}

void handleCurrent(float amps, unsigned long now) {
  if (amps >= CURRENT_THRESHOLD_AMPS) {
    lowSince = 0;
    if (!cycleRunning) {
      if (++highCount >= START_CONFIRM_READS) {
        cycleRunning = true;
        paused = false;
        highCount = 0;
        cycleStartMs = now;
        Serial.println("Current detected -> cycle STARTED");
        sensorOnWanted = true;
        if (RELOCK_AFTER_START) unlocked = false;
      }
    } else if (paused) {
      paused = false;
      Serial.println("Current back -> cycle RESUMED");
    }
  } else {
    highCount = 0;
    if (cycleRunning && lowSince == 0) lowSince = now;
  }
}

// Decides when a cycle ends. Called every loop.
void checkCycleTimers(unsigned long now) {
  if (!cycleRunning) return;
  bool timed = cycleLimitMs > 0;
  bool timeUp = timed && (now - cycleStartMs >= cycleLimitMs);

  // Allowed time is up.
  if (timeUp && CUT_MOTOR_AT_TIMER) {
    // Prototype: the motor is powered through the relay, so cut it and end.
    Serial.println(">>> Cycle time is up: cutting motor.");
    forceCut = true;
    cutAt = now;
    endCycle("timer expired", false);
    return;
  }
  // (CUT_MOTOR_AT_TIMER false: the timer never touches the motor. The machine
  //  finishes on its own and the cycle ends when the current stops, below.)

  if (lowSince != 0) {
    unsigned long low = now - lowSince;
    if (!ENABLE_PAUSE || !timed || timeUp) {
      // Current stopped (and no pause allowed / no time left): cycle is over.
      if (low >= STOP_DEBOUNCE_MS) endCycle("current dropped", false);
    } else {
      // Pause allowed and time remains: wait for the machine to come back.
      if (low >= STOP_DEBOUNCE_MS && !paused) {
        paused = true;
        Serial.println(">>> Cycle PAUSED (waiting for resume).");
      }
      if (low >= PAUSE_TIMEOUT_MS) endCycle("pause timeout", false);
    }
  }
}

// ---------------- Setup / loop ----------------
void setup() {
  // Release the START circuit immediately (fail-open) before anything else.
  digitalWrite(RELAY_PIN, (RELAY_ACTIVE_LOW ? HIGH : LOW));
  pinMode(RELAY_PIN, OUTPUT);
  writeRelay(false);
  relayLocked = false;

  Serial.begin(115200);
  Serial.println("\nLaundryQ controller (NC / fail-open)");

  analogSetPinAttenuation(ACS712_PIN, ADC_11db);
  delay(1500);               // let the ACS712 output settle after power-up
  calibrateSensor();

  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("Connecting to WiFi");
  unsigned long t0 = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - t0 < 30000) {
    delay(300);
    Serial.print(".");
  }
  Serial.println();
  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("IP: "); Serial.println(WiFi.localIP());
  } else {
    Serial.println("Wi-Fi not connected yet — staying fail-open, will keep retrying.");
  }

  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;
  auth.user.email = USER_EMAIL;
  auth.user.password = USER_PASSWORD;
  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);

  t0 = millis();
  while (!Firebase.ready() && millis() - t0 < 30000) delay(200);

  if (Firebase.ready()) {
    // Clear stale signals from before this boot so nobody inherits an unlock.
    Firebase.RTDB.deleteNode(&fbdoWrite, "/unlock/" MACHINE_ID);
    Firebase.RTDB.setBool(&fbdoWrite, "/lock/" MACHINE_ID, false);
    Firebase.RTDB.setBool(&fbdoWrite, "/machines/" MACHINE_ID "/sensorOn", false);
    Firebase.RTDB.setBool(&fbdoWrite, "/machines/" MACHINE_ID "/unlockTimedOut", false);
  }

  if (!Firebase.RTDB.beginStream(&fbdoUnlock, "/unlock/" MACHINE_ID))
    Serial.println("Unlock stream error: " + fbdoUnlock.errorReason());
  Firebase.RTDB.setStreamCallback(&fbdoUnlock, unlockCb, streamTimeoutCb);

  if (!Firebase.RTDB.beginStream(&fbdoLock, "/lock/" MACHINE_ID))
    Serial.println("Lock stream error: " + fbdoLock.errorReason());
  Firebase.RTDB.setStreamCallback(&fbdoLock, lockCb, streamTimeoutCb);

  if (!Firebase.RTDB.beginStream(&fbdoRestrict, "/restrict/" MACHINE_ID))
    Serial.println("Restrict stream error: " + fbdoRestrict.errorReason());
  Firebase.RTDB.setStreamCallback(&fbdoRestrict, restrictCb, streamTimeoutCb);

  lastOnline = millis();
  Serial.println("Setup complete.");
}

void loop() {
  unsigned long now = millis();

  bool online = (WiFi.status() == WL_CONNECTED) && Firebase.ready();
  if (online) lastOnline = now;
  bool failOpen = (now - lastOnline) > OFFLINE_FAILOPEN_MS;

  // ---- Signals from the app ----
  if (pendingUnlock) {
    pendingUnlock = false;
    unlocked = true;
    unlockedAt = now;
    cycleLimitMs = 0;
    for (int attempt = 0; attempt < 3; attempt++) {
      // Newer app sends cycleSeconds (supports 20/30/40 s); fall back to the
      // older cycleMinutes field if it is missing.
      if (Firebase.RTDB.getInt(&fbdoWrite, "/unlock/" MACHINE_ID "/cycleSeconds")) {
        cycleLimitMs = (unsigned long)fbdoWrite.intData() * 1000UL;
        break;
      }
      if (Firebase.RTDB.getInt(&fbdoWrite, "/unlock/" MACHINE_ID "/cycleMinutes")) {
        cycleLimitMs = (unsigned long)fbdoWrite.intData() * 60000UL;
        break;
      }
      Serial.println("cycle length read failed, retrying: " + fbdoWrite.errorReason());
      delay(300);
    }
    Serial.printf(">>> Unlock received: START enabled, cycle limit %lu s.\n",
                  cycleLimitMs / 1000UL);
  }
  if (pendingLockCmd) {
    pendingLockCmd = false;
    Serial.println(">>> App timer finished.");
    endCycle("app timer", true);
  }

  // ---- Current sensor ----
  if (now - lastSense >= SENSE_INTERVAL_MS) {
    lastSense = now;
    if (now < settleUntil) {
      // relay just switched: the 5V rail is settling, ignore the sensor
    } else if (pendingLockZero) {
      zeroLockedMv = measureMeanMv(200000);
      zeroLockedValid = true;
      pendingLockZero = false;
      Serial.printf("Zero (relay energised): %.0f mV\n", zeroLockedMv);
    } else {
      lastAmps = readCurrentAmps();
      // Self-heal: an impossible idle reading means the zero point is stale.
      static int insaneCount = 0;
      if (!cycleRunning && lastAmps > INSANE_AMPS) {
        if (++insaneCount >= 3) {
          Serial.println("Impossible current reading -> re-measuring zero point.");
          calibrateSensor();
          lastAmps = 0;
          insaneCount = 0;
        }
      } else {
        insaneCount = 0;
      }
      handleCurrent(lastAmps, now);
    }
  }
  checkCycleTimers(now);
  syncRemote(now);
  if (forceCut && now - cutAt >= CUTOFF_HOLD_MS) {
    forceCut = false;
    Serial.println(">>> Cut-off hold released.");
  }

  // ---- Scanned but never started ----
  if (unlocked && !cycleRunning && now - unlockedAt > UNLOCK_TIMEOUT_MS) {
    Serial.println(">>> Unlock timed out: user did not start the machine.");
    unlocked = false;
    needDeleteUnlock = true;
    needTimedOutFlag = true;
  }

  // ---- Decide relay: lock only if online, a queue is active, and no unlock ----
  // Never lock while a cycle is running (e.g. a walk-up run that was already in
  // progress when someone joined the queue) unless RELOCK_AFTER_START is set.
  bool wantRestrict = REQUIRE_APP_ALWAYS || restrictOn;
  bool lockAllowed = !cycleRunning || RELOCK_AFTER_START;
  applyRelay(forceCut || (!failOpen && wantRestrict && !unlocked && lockAllowed));

  // ---- Status line ----
  if (now - lastPrint >= 3000) {
    lastPrint = now;
    Serial.printf("I=%.3fA | queue:%s | unlocked:%s | running:%s | relay:%s | online:%s%s\n",
      lastAmps, restrictOn ? "yes" : "no", unlocked ? "yes" : "no",
      cycleRunning ? (paused ? "PAUSED" : "yes") : "no", relayLocked ? "LOCKED" : "released",
      online ? "yes" : "no", failOpen ? " (FAIL-OPEN)" : "");
  }
  delay(20);
}
