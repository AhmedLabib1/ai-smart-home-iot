/*
  ATRIUM AI SMART HOME - FIREBASE ALL FIVE MODULES PHASE 6.1
  Target: NodeMCU-32S / ESP32-D0WD-V3, Arduino-ESP32 core 4.0.0
  Uses the tested M1..M5 local scripts plus the requested 5-second security alarm.

  IMPORTANT:
   - Phase 6: One Firebase hub controls Lighting, Garage, Climate, Door, and Security.
   - Physical door state cannot be verified from servo target angle.
   - Use a suitable driver and external supply for the fan/servo as needed.
   - HC-SR04 5V ECHO must be level-shifted to <= 3.3V for the ESP32.
   - Before changing any wires, disconnect power.

  Serial Monitor: 115200 baud, New Line.
  Each command is prefixed with its module name to avoid collisions:
    lighting on 1
    garage turn_on
    climate turn_on
    security arm
    door unlock
    status            (all modules)
    cloud             (Wi-Fi and Firebase bridge status)
    help
*/

#include <Arduino.h>
#include <DHT.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <freertos/task.h>
#include <time.h>
#include "secrets.h"
#include <ESP32Servo.h>
#include <ctype.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

// --------------------------- Shared parsing ---------------------------
static bool equals(const char *left, const char *right) {
  return left && right && strcmp(left, right) == 0;
}

static bool readInteger(const char *s, int minValue, int maxValue, int &out) {
  if (!s || !*s) return false;
  char *end = nullptr;
  long value = strtol(s, &end, 10);
  if (end == s || *end != '\0' || value < minValue || value > maxValue) return false;
  out = static_cast<int>(value);
  return true;
}

static bool readFloat(const char *s, float minValue, float maxValue, float &out) {
  if (!s || !*s) return false;
  char *end = nullptr;
  float value = strtof(s, &end);
  if (end == s || *end != '\0' || !isfinite(value) ||
      value < minValue || value > maxValue) return false;
  out = value;
  return true;
}

static void badUsage(const char *example) {
  Serial.print("[ERROR] Usage: ");
  Serial.println(example);
}

// ------------------------ M3: Smart Lighting --------------------------
namespace Lighting {
  constexpr uint8_t COUNT = 5;
  const uint8_t ledPins[COUNT] = {23, 22, 21, 13, 14};
  const char *const rooms[COUNT] = {
    "Living Room", "Bedroom", "Kitchen", "Bathroom", "Outdoor"
  };
  constexpr uint8_t INDOOR_LDR = 36;
  constexpr uint8_t OUTDOOR_LDR = 39;
  constexpr uint8_t ADC_SAMPLES = 16;
  constexpr uint32_t READ_INTERVAL_MS = 1000;

  // Matches M3_V2: higher raw ADC means darker, for the tested wiring.
  int indoorOn = 4000, indoorOff = 3900;
  int outdoorOn = 3800, outdoorOff = 3600;
  int indoorRaw = 0, outdoorRaw = 0;
  bool sampled = false;
  bool ledOn[COUNT] = {false, false, false, false, false};
  bool autoMode[COUNT] = {true, false, false, false, true};
  uint32_t lastRead = 0;

  void setLight(uint8_t room, bool on) {
    if (room >= COUNT) return;
    bool changed = ledOn[room] != on;
    ledOn[room] = on;
    digitalWrite(ledPins[room], on ? HIGH : LOW);
    if (changed) {
      Serial.print("[LIGHTING] ");
      Serial.print(rooms[room]);
      Serial.println(on ? " ON" : " OFF");
    }
  }

  void setAll(bool on) {
    for (uint8_t i = 0; i < COUNT; ++i) {
      autoMode[i] = false;
      setLight(i, on);
    }
  }

  int sampleLdr(uint8_t pin) {
    analogRead(pin);  // discard settling read
    uint32_t sum = 0;
    for (uint8_t i = 0; i < ADC_SAMPLES; ++i) sum += analogRead(pin);
    return static_cast<int>(sum / ADC_SAMPLES);
  }

  void applyAuto() {
    if (!sampled) return;
    if (autoMode[0]) {
      if (indoorRaw >= indoorOn) setLight(0, true);
      else if (indoorRaw <= indoorOff) setLight(0, false);
    }
    if (autoMode[4]) {
      if (outdoorRaw >= outdoorOn) setLight(4, true);
      else if (outdoorRaw <= outdoorOff) setLight(4, false);
    }
  }

  void sampleSensors() {
    indoorRaw = sampleLdr(INDOOR_LDR);
    outdoorRaw = sampleLdr(OUTDOOR_LDR);
    sampled = true;
    applyAuto();
  }

  void begin() {
    for (uint8_t i = 0; i < COUNT; ++i) {
      digitalWrite(ledPins[i], LOW);
      pinMode(ledPins[i], OUTPUT);
    }
    pinMode(INDOOR_LDR, INPUT);
    pinMode(OUTDOOR_LDR, INPUT);
    analogReadResolution(12);
    analogSetPinAttenuation(INDOOR_LDR, ADC_11db);
    analogSetPinAttenuation(OUTDOOR_LDR, ADC_11db);
    sampleSensors();
    lastRead = millis();
    Serial.println("[LIGHTING] Ready: 5 LEDs + 2 LDRs");
  }

  void tick(uint32_t now) {
    if (now - lastRead >= READ_INTERVAL_MS) {
      lastRead = now;
      sampleSensors();
    }
  }

  void status() {
    Serial.println("\n[LIGHTING STATUS]");
    Serial.print(" indoor_raw="); Serial.print(indoorRaw);
    Serial.print(" thresholds_on/off="); Serial.print(indoorOn);
    Serial.print("/"); Serial.println(indoorOff);
    Serial.print(" outdoor_raw="); Serial.print(outdoorRaw);
    Serial.print(" thresholds_on/off="); Serial.print(outdoorOn);
    Serial.print("/"); Serial.println(outdoorOff);
    for (uint8_t i = 0; i < COUNT; ++i) {
      Serial.print(" "); Serial.print(i + 1); Serial.print(". ");
      Serial.print(rooms[i]); Serial.print(" = ");
      Serial.print(ledOn[i] ? "ON" : "OFF");
      Serial.print(" | "); Serial.println(autoMode[i] ? "AUTO" : "MANUAL");
    }
  }

  void command(int count, char **args) {
    if (count == 2 && (equals(args[0], "on") || equals(args[0], "off"))) {
      int room;
      if (!readInteger(args[1], 1, 5, room)) {
        badUsage("lighting on 1   (room 1..5)"); return;
      }
      autoMode[room - 1] = false;
      setLight(room - 1, equals(args[0], "on"));
      Serial.println("[OK] Lighting manual action accepted");
    } else if (count == 1 && (equals(args[0], "turn_on") || equals(args[0], "turn_off"))) {
      setAll(equals(args[0], "turn_on"));
      Serial.println("[OK] All lighting LEDs now MANUAL");
    } else if ((count == 1 || count == 2) && equals(args[0], "manual")) {
      if (count == 1) {
        for (uint8_t i = 0; i < COUNT; ++i) autoMode[i] = false;
      } else {
        int room;
        if (!readInteger(args[1], 1, 5, room)) {
          badUsage("lighting manual 1"); return;
        }
        autoMode[room - 1] = false;
      }
      Serial.println("[OK] Lighting manual mode enabled");
    } else if ((count == 1 || count == 2) && equals(args[0], "auto")) {
      if (count == 1) {
        autoMode[0] = true;
        autoMode[4] = true;
      } else {
        int room;
        if (!readInteger(args[1], 1, 5, room) || (room != 1 && room != 5)) {
          Serial.println("[ERROR] Only room 1 and 5 support LDR AUTO"); return;
        }
        autoMode[room - 1] = true;
      }
      applyAuto();
      Serial.println("[OK] Lighting AUTO enabled");
    } else if (count == 4 && equals(args[0], "set_threshold")) {
      int onValue, offValue;
      if (!readInteger(args[2], 0, 4095, onValue) ||
          !readInteger(args[3], 0, 4095, offValue) || onValue <= offValue) {
        Serial.println("[ERROR] ADC thresholds must be 0..4095 with ON > OFF"); return;
      }
      if (equals(args[1], "indoor")) {
        indoorOn = onValue; indoorOff = offValue;
      } else if (equals(args[1], "outdoor")) {
        outdoorOn = onValue; outdoorOff = offValue;
      } else {
        badUsage("lighting set_threshold indoor 4000 3900"); return;
      }
      applyAuto();
      Serial.println("[OK] Lighting threshold updated");
    } else if (count == 1 && equals(args[0], "status")) {
      status(); return;
    } else {
      Serial.println("[ERROR] Invalid lighting command. Type help."); return;
    }
    status();
  }
}

// ------------------------- M2: Smart Garage ---------------------------
namespace Garage {
  constexpr uint8_t TRIG = 18, ECHO = 19, LED = 25;
  constexpr uint32_t READ_INTERVAL_MS = 500;
  // Hysteresis plus consecutive confirmations prevent noisy ultrasonic echoes
  // from making the garage indicator flicker around the threshold.
  constexpr float HYSTERESIS_CM = 3.0f;
  constexpr uint8_t TRANSITION_READINGS = 3;
  constexpr uint8_t MAX_CONSECUTIVE_MISSES = 3;
  float thresholdCm = 15.0f;
  float distanceCm = NAN;
  bool sensorOk = false, occupied = false, indicatorOn = false, autoMode = true;
  bool candidateOccupied = false;
  uint8_t candidateReadings = 0, consecutiveMisses = 0;
  uint32_t lastRead = 0;

  float measureDistance() {
    digitalWrite(TRIG, LOW);
    delayMicroseconds(2);
    digitalWrite(TRIG, HIGH);
    delayMicroseconds(10);
    digitalWrite(TRIG, LOW);
    // Original M2 sensor timeout. Worst-case wait: 30 ms, not seconds.
    unsigned long duration = pulseIn(ECHO, HIGH, 30000UL);
    if (duration == 0) return NAN;
    float distance = duration * 0.0343f / 2.0f;
    return (distance >= 2.0f && distance <= 400.0f) ? distance : NAN;
  }

  void setIndicator(bool on) {
    bool changed = (indicatorOn != on);
    indicatorOn = on;
    digitalWrite(LED, on ? HIGH : LOW);
    if (changed) {
      Serial.print("[GARAGE] Indicator "); Serial.println(on ? "ON" : "OFF");
    }
  }

  void updateOccupancy(bool resetCandidate) {
    if (resetCandidate) candidateReadings = 0;
    if (!sensorOk) return;
    // Within the hysteresis band, keep the last confirmed state.
    bool nextOccupied = occupied;
    if (distanceCm <= thresholdCm) nextOccupied = true;
    else if (distanceCm >= thresholdCm + HYSTERESIS_CM) nextOccupied = false;
    if (nextOccupied == occupied) {
      candidateReadings = 0;
      return;
    }
    if (candidateReadings == 0 || candidateOccupied != nextOccupied) {
      candidateOccupied = nextOccupied;
      candidateReadings = 1;
    } else if (candidateReadings < TRANSITION_READINGS) {
      ++candidateReadings;
    }
    if (candidateReadings >= TRANSITION_READINGS) {
      occupied = nextOccupied;
      candidateReadings = 0;
      Serial.print("[GARAGE] "); Serial.println(occupied ? "OCCUPIED" : "AVAILABLE");
    }
  }

  void applyAuto() {
    // When there is no valid echo, HOLD the last confirmed LED state. Turning
    // it OFF would misleadingly claim that an unmeasurable bay is clear.
    if (autoMode && sensorOk) setIndicator(occupied);
  }

  void updateSensor() {
    const float measured = measureDistance();
    if (!isfinite(measured)) {
      candidateReadings = 0;
      if (consecutiveMisses < MAX_CONSECUTIVE_MISSES) ++consecutiveMisses;
      if (sensorOk && consecutiveMisses >= MAX_CONSECUTIVE_MISSES) {
        sensorOk = false;
        distanceCm = NAN;
        Serial.println("[GARAGE] WARNING: ultrasonic echo unavailable; occupancy UNKNOWN");
      }
      return;
    }
    const bool wasValid = sensorOk;
    consecutiveMisses = 0;
    sensorOk = true;
    distanceCm = measured;
    if (!wasValid) {
      candidateReadings = 0;
      Serial.println("[GARAGE] Sensor reading restored");
    }
    updateOccupancy(false);
    applyAuto();
  }

  void begin() {
    pinMode(TRIG, OUTPUT); digitalWrite(TRIG, LOW);
    pinMode(ECHO, INPUT);
    digitalWrite(LED, LOW); pinMode(LED, OUTPUT);
    updateSensor();
    lastRead = millis();
    Serial.println("[GARAGE] Ready: ultrasonic + indicator LED");
  }

  void tick(uint32_t now) {
    if (now - lastRead >= READ_INTERVAL_MS) {
      lastRead = now;
      updateSensor();
    }
  }

  void status() {
    Serial.println("\n[GARAGE STATUS]");
    Serial.print(" mode="); Serial.println(autoMode ? "AUTO" : "MANUAL");
    Serial.print(" sensor_ok="); Serial.println(sensorOk ? "true" : "false");
    Serial.print(" distance_cm=");
    if (sensorOk) Serial.println(distanceCm, 2);
    else Serial.println("N/A");
    Serial.print(" occupied=");
    if (sensorOk) Serial.println(occupied ? "true" : "false");
    else Serial.println("UNKNOWN");
    Serial.print(" indicator_on="); Serial.println(indicatorOn ? "true" : "false");
    Serial.print(" threshold_cm="); Serial.println(thresholdCm, 2);
    Serial.print(" consecutive_missed_echoes="); Serial.println(consecutiveMisses);
  }

  void command(int count, char **args) {
    if (count == 1 && equals(args[0], "turn_on")) {
      autoMode = false; setIndicator(true);
      Serial.println("[OK] Garage manual indicator ON");
    } else if (count == 1 && equals(args[0], "turn_off")) {
      autoMode = false; setIndicator(false);
      Serial.println("[OK] Garage manual indicator OFF");
    } else if (count == 1 && equals(args[0], "auto")) {
      autoMode = true; applyAuto();
      Serial.println("[OK] Garage AUTO enabled");
    } else if (count == 1 && equals(args[0], "manual")) {
      autoMode = false;
      Serial.println("[OK] Garage MANUAL enabled");
    } else if (count == 2 && equals(args[0], "set_threshold")) {
      float threshold;
      if (!readFloat(args[1], 2.0f, 398.0f, threshold)) {
        badUsage("garage set_threshold 15"); return;
      }
      thresholdCm = threshold;
      updateOccupancy(true);
      applyAuto();
      Serial.println("[OK] Garage threshold updated");
    } else if (count == 1 && equals(args[0], "status")) {
      status(); return;
    } else {
      Serial.println("[ERROR] Invalid garage command. Type help."); return;
    }
    status();
  }
}

// ------------------------- M4: Smart Climate --------------------------
namespace Climate {
  constexpr uint8_t DHT_PIN = 32, FAN_PIN = 33;
  constexpr uint32_t READ_INTERVAL_MS = 2000;
  DHT dht(DHT_PIN, DHT11);
  float onC = 28.0f, offC = 27.0f;
  float temperatureC = NAN, humidityPct = NAN;
  bool fanOn = false, sensorOk = false, sampled = false, autoMode = true;
  uint32_t lastRead = 0;

  void setFan(bool on) {
    bool changed = fanOn != on;
    fanOn = on;
    digitalWrite(FAN_PIN, on ? HIGH : LOW);
    if (changed) {
      Serial.print("[CLIMATE] Fan "); Serial.println(on ? "ON" : "OFF");
    }
  }

  void applyAuto() {
    if (!autoMode) return;
    if (!sensorOk) { setFan(false); return; }
    if (temperatureC >= onC) setFan(true);
    else if (temperatureC <= offC) setFan(false);
  }

  void sampleSensor() {
    float temperature = dht.readTemperature();
    float humidity = dht.readHumidity();
    bool wasValid = sensorOk;
    sampled = true;
    if (!isfinite(temperature) || !isfinite(humidity)) {
      temperatureC = NAN;
      humidityPct = NAN;
      sensorOk = false;
      if (wasValid) Serial.println("[CLIMATE] WARNING: DHT11 reading failed");
    } else {
      temperatureC = temperature;
      humidityPct = humidity;
      sensorOk = true;
      if (!wasValid) Serial.println("[CLIMATE] DHT11 reading OK");
    }
    applyAuto();
  }

  void begin() {
    digitalWrite(FAN_PIN, LOW);
    pinMode(FAN_PIN, OUTPUT);
    setFan(false);
    dht.begin();
    lastRead = millis(); // first reading after DHT11 startup interval
    Serial.println("[CLIMATE] Ready: DHT11 + fan (AUTO)");
  }

  void tick(uint32_t now) {
    if (now - lastRead >= READ_INTERVAL_MS) {
      lastRead = now;
      sampleSensor();
    }
  }

  void status() {
    Serial.println("\n[CLIMATE STATUS]");
    Serial.print(" mode="); Serial.println(autoMode ? "AUTO" : "MANUAL");
    Serial.print(" sensor="); Serial.println(!sampled ? "WAITING" : (sensorOk ? "OK" : "ERROR"));
    Serial.print(" temperature_c=");
    if (sensorOk) Serial.println(temperatureC, 2);
    else Serial.println("N/A");
    Serial.print(" humidity_pct=");
    if (sensorOk) Serial.println(humidityPct, 2);
    else Serial.println("N/A");
    Serial.print(" fan_on="); Serial.println(fanOn ? "true" : "false");
    Serial.print(" thresholds_on/off_c="); Serial.print(onC, 2);
    Serial.print("/"); Serial.println(offC, 2);
  }

  void command(int count, char **args) {
    if (count == 1 && equals(args[0], "turn_on")) {
      autoMode = false; setFan(true);
      Serial.println("[OK] Climate manual fan ON");
    } else if (count == 1 && equals(args[0], "turn_off")) {
      autoMode = false; setFan(false);
      Serial.println("[OK] Climate manual fan OFF");
    } else if (count == 1 && equals(args[0], "auto")) {
      autoMode = true; applyAuto();
      Serial.println("[OK] Climate AUTO enabled");
    } else if (count == 1 && equals(args[0], "manual")) {
      autoMode = false;
      Serial.println("[OK] Climate MANUAL enabled");
    } else if (count == 2 && equals(args[0], "set_on")) {
      float value;
      if (!readFloat(args[1], 0.0f, 50.0f, value) || value <= offC) {
        Serial.println("[ERROR] ON threshold must exceed OFF threshold"); return;
      }
      onC = value; applyAuto();
      Serial.println("[OK] Climate ON threshold updated");
    } else if (count == 2 && equals(args[0], "set_off")) {
      float value;
      if (!readFloat(args[1], 0.0f, 50.0f, value) || value >= onC) {
        Serial.println("[ERROR] OFF threshold must be below ON threshold"); return;
      }
      offC = value; applyAuto();
      Serial.println("[OK] Climate OFF threshold updated");
    } else if (count == 1 && equals(args[0], "status")) {
      status(); return;
    } else {
      Serial.println("[ERROR] Invalid climate command. Type help."); return;
    }
    status();
  }
}

// ------------------------- M5: Smart Security -------------------------
namespace Security {
  constexpr uint8_t PIR_PIN = 27, BUZZER_PIN = 26;
  constexpr uint32_t WARMUP_MS = 60000;
  constexpr uint32_t SAMPLE_INTERVAL_MS = 50;
  constexpr uint32_t ALARM_DURATION_MS = 5000;
  constexpr uint16_t BUZZER_FREQUENCY = 2500;
  uint32_t startedAt = 0, lastSample = 0, alarmStartedAt = 0;
  bool sensorReady = false, motion = false, previousMotion = false;
  bool armed = false, alarmOn = false;
  uint32_t eventCount = 0;

  void setAlarm(bool on) {
    if (alarmOn == on) return;
    alarmOn = on;
    if (on) {
      alarmStartedAt = millis();
      tone(BUZZER_PIN, BUZZER_FREQUENCY);
      Serial.println("[SECURITY] ALARM ON (auto-off after 5 seconds)");
    } else {
      noTone(BUZZER_PIN);
      digitalWrite(BUZZER_PIN, LOW);
      Serial.println("[SECURITY] ALARM OFF");
    }
  }

  void event() {
    ++eventCount;
    Serial.print("[SECURITY] Motion event #"); Serial.println(eventCount);
  }

  void begin() {
    pinMode(PIR_PIN, INPUT);
    digitalWrite(BUZZER_PIN, LOW);
    pinMode(BUZZER_PIN, OUTPUT);
    startedAt = millis();
    Serial.println("[SECURITY] Starting DISARMED; PIR warming up for 60 seconds");
  }

  void tick(uint32_t now) {
    if (!sensorReady && now - startedAt >= WARMUP_MS) {
      sensorReady = true;
      motion = digitalRead(PIR_PIN) == HIGH;
      previousMotion = motion;
      Serial.println("[SECURITY] PIR calibration complete; ready to arm");
    }
    if (sensorReady && now - lastSample >= SAMPLE_INTERVAL_MS) {
      lastSample = now;
      motion = digitalRead(PIR_PIN) == HIGH;
      if (motion && !previousMotion) {
        Serial.println("[SECURITY] PIR motion detected");
        if (armed) { setAlarm(true); event(); }
        else Serial.println("[SECURITY] Disarmed; no alarm");
      } else if (!motion && previousMotion) {
        Serial.println("[SECURITY] PIR motion ended");
      }
      previousMotion = motion;
    }
    if (alarmOn && now - alarmStartedAt >= ALARM_DURATION_MS) {
      setAlarm(false);
      Serial.println("[SECURITY] Alarm stopped automatically; system remains ARMED");
    }
  }

  void status() {
    Serial.println("\n[SECURITY STATUS]");
    Serial.print(" sensor_ready="); Serial.println(sensorReady ? "true" : "false");
    Serial.print(" motion_detected=");
    if (sensorReady) Serial.println(motion ? "true" : "false");
    else Serial.println("UNKNOWN");
    Serial.print(" armed="); Serial.println(armed ? "true" : "false");
    Serial.print(" alarm_on="); Serial.println(alarmOn ? "true" : "false");
    Serial.print(" event_count="); Serial.println(eventCount);
  }

  void command(int count, char **args) {
    if (count != 1) { Serial.println("[ERROR] Invalid security command. Type help."); return; }
    if (equals(args[0], "arm")) {
      if (!sensorReady) { Serial.println("[ERROR] PIR still calibrating"); return; }
      if (armed) { Serial.println("[INFO] Security already armed"); return; }
      armed = true;
      motion = digitalRead(PIR_PIN) == HIGH;
      previousMotion = motion;
      Serial.println("[OK] Security ARMED");
      if (motion) { setAlarm(true); event(); }
    } else if (equals(args[0], "disarm")) {
      armed = false;
      setAlarm(false);
      Serial.println("[OK] Security DISARMED");
    } else if (equals(args[0], "silence_alarm")) {
      setAlarm(false);
      Serial.println("[OK] Buzzer silent; ARMED state unchanged");
    } else if (equals(args[0], "status")) {
      status(); return;
    } else {
      Serial.println("[ERROR] Invalid security command. Type help."); return;
    }
    status();
  }
}

// --------------------------- M1: Smart Door ---------------------------
namespace Door {
  constexpr uint8_t SERVO_PIN = 17;
  constexpr int MIN_PULSE_US = 600, MAX_PULSE_US = 2400;
  constexpr uint32_t MOVE_TIME_MS = 1000;
  constexpr int MIN_ANGLE = 0, MAX_ANGLE = 135, MIN_DIFFERENCE = 15;
  enum Position { UNKNOWN, LOCKED, UNLOCKED };
  Servo servo;
  int lockAngle = 90, unlockAngle = 0, targetAngle = -1;
  Position current = UNKNOWN, target = UNKNOWN;
  bool moving = false;
  uint32_t moveStartedAt = 0;
  // Local timer survives a mobile disconnect after settings have synced.
  bool autoLockEnabled = false; // Fail safe: do not actuate until cloud settings arrive.
  uint16_t autoLockSeconds = 15;
  bool autoLockArmed = false;
  uint32_t autoLockStartedAt = 0;

  const char *name(Position position) {
    if (position == LOCKED) return "locked";
    if (position == UNLOCKED) return "unlocked";
    return "unknown";
  }

  bool ensureServo() {
    if (servo.attached()) return true;
    servo.setPeriodHertz(50);
    servo.attach(SERVO_PIN, MIN_PULSE_US, MAX_PULSE_US);
    if (!servo.attached()) {
      Serial.println("[DOOR] ERROR: servo attach failed"); return false;
    }
    return true;
  }

  void request(Position requested) {
    if (moving) { Serial.println("[DOOR] ERROR: servo busy"); return; }
    if (requested == current && servo.attached()) {
      Serial.println("[DOOR] Already commanded to this position"); return;
    }
    if (!ensureServo()) return;
    autoLockArmed = false; // Any accepted new movement cancels the old timer.
    target = requested;
    targetAngle = requested == LOCKED ? lockAngle : unlockAngle;
    current = UNKNOWN;
    servo.write(targetAngle);
    moveStartedAt = millis();
    moving = true;
    Serial.print("[DOOR] Moving to "); Serial.print(name(target));
    Serial.print(" (target angle "); Serial.print(targetAngle); Serial.println(" degrees)");
  }

  void begin() {
    digitalWrite(SERVO_PIN, LOW);
    pinMode(SERVO_PIN, OUTPUT);
    Serial.println("[DOOR] Ready; servo supports manual Lock/Unlock and local Auto-Lock");
    Serial.println("[DOOR] No door sensor; position is an estimate, not verified");
  }

  void applyAutoLockSettings(bool enabled, uint16_t seconds, uint32_t now) {
    // Called on the Arduino main loop, never from the Wi-Fi/HTTPS task.
    if (seconds < 5 || seconds > 300) return;
    const bool changed = autoLockEnabled != enabled || autoLockSeconds != seconds;
    autoLockEnabled = enabled;
    autoLockSeconds = seconds;
    if (!enabled || moving || current != UNLOCKED) {
      autoLockArmed = false;
    } else if (changed || !autoLockArmed) {
      // Enabling/changing settings on an already-unlocked servo starts a fresh timer.
      autoLockStartedAt = now;
      autoLockArmed = true;
    }
    if (changed) {
      Serial.print("[DOOR] Auto-lock "); Serial.print(enabled ? "ON after " : "OFF; delay ");
      Serial.print(seconds); Serial.println(" seconds");
    }
  }

  void tick(uint32_t now) {
    if (moving && (uint32_t)(now - moveStartedAt) >= MOVE_TIME_MS) {
      moving = false;
      current = target;
      Serial.print("[DOOR] Estimated lock position: "); Serial.println(name(current));
      if (current == UNLOCKED && autoLockEnabled) {
        // Count from completion, not from the mobile button press.
        autoLockStartedAt = now;
        autoLockArmed = true;
      }
    }
    if (!moving && autoLockEnabled && autoLockArmed && current == UNLOCKED &&
        (uint32_t)(now - autoLockStartedAt) >= (uint32_t)autoLockSeconds * 1000UL) {
      autoLockArmed = false;
      Serial.println("[DOOR] Auto-lock timeout; commanding servo to locked");
      request(LOCKED);
    }
  }

  void status() {
    Serial.println("\n[DOOR STATUS]");
    Serial.print(" lock_position_estimate="); Serial.println(name(current));
    Serial.print(" target_position="); Serial.println(name(target));
    Serial.println(" position_verified=false");
    Serial.println(" door_state=servo_lock_estimate_only");
    Serial.print(" moving="); Serial.println(moving ? "true" : "false");
    Serial.print(" servo_attached="); Serial.println(servo.attached() ? "true" : "false");
    Serial.print(" target_angle=");
    if (targetAngle < 0) Serial.println("N/A");
    else Serial.println(targetAngle);
    Serial.print(" lock/unlock_angles="); Serial.print(lockAngle);
    Serial.print("/"); Serial.println(unlockAngle);
    Serial.print(" auto_lock_enabled="); Serial.println(autoLockEnabled ? "true" : "false");
    Serial.print(" auto_lock_seconds="); Serial.println(autoLockSeconds);
    Serial.print(" auto_lock_countdown_active="); Serial.println(autoLockArmed ? "true" : "false");
    if (autoLockArmed) {
      const uint32_t elapsed = (uint32_t)(millis() - autoLockStartedAt);
      const uint32_t duration = (uint32_t)autoLockSeconds * 1000UL;
      Serial.print(" auto_lock_remaining_ms="); Serial.println(elapsed >= duration ? 0 : duration - elapsed);
    }
  }

  void changeAngle(bool isLock, const char *value) {
    if (moving) { Serial.println("[DOOR] ERROR: servo busy"); return; }
    int angle;
    if (!readInteger(value, MIN_ANGLE, MAX_ANGLE, angle)) {
      Serial.println("[DOOR] ERROR: angle must be between 0 and 135"); return;
    }
    int otherAngle = isLock ? unlockAngle : lockAngle;
    if (abs(angle - otherAngle) < MIN_DIFFERENCE) {
      Serial.println("[DOOR] ERROR: angles must differ by >= 15 degrees"); return;
    }
    if (isLock) {
      if (current == LOCKED && lockAngle != angle) current = UNKNOWN;
      lockAngle = angle;
    } else {
      if (current == UNLOCKED && unlockAngle != angle) current = UNKNOWN;
      unlockAngle = angle;
    }
    Serial.println("[DOOR] Angle updated (servo not moved yet)");
  }

  void command(int count, char **args) {
    if (count == 1 && equals(args[0], "lock")) request(LOCKED);
    else if (count == 1 && equals(args[0], "unlock")) request(UNLOCKED);
    else if (count == 2 && equals(args[0], "set_lock_angle")) changeAngle(true, args[1]);
    else if (count == 2 && equals(args[0], "set_unlock_angle")) changeAngle(false, args[1]);
    else if (count == 1 && equals(args[0], "status")) { status(); return; }
    else { Serial.println("[ERROR] Invalid door command. Type help."); return; }
    status();
  }
}

// Cloud bridge is isolated from the main hardware loop with FreeRTOS queues.
// Only the Arduino main loop touches device pins; the network task does HTTPS.
namespace Cloud {
  void begin();
  void tickMain();
  void status();
}

// ----------------------- System & Serial commands ---------------------
static void printHelp() {
  Serial.println("\n========== ATRIUM UNIFIED LOCAL COMMANDS ==========");
  Serial.println("GENERAL: help | status | status lighting | status garage | status climate");
  Serial.println("         status security | status door | health | cloud");
  Serial.println("LIGHTING: lighting on 1       | lighting off 1        (rooms 1..5)");
  Serial.println("          lighting turn_on    | lighting turn_off     (all LEDs)");
  Serial.println("          lighting auto      | lighting auto 1       (only 1 & 5 auto)");
  Serial.println("          lighting manual    | lighting manual 1");
  Serial.println("          lighting set_threshold indoor 4000 3900");
  Serial.println("          lighting set_threshold outdoor 3800 3600");
  Serial.println("GARAGE:   garage turn_on     | garage turn_off");
  Serial.println("          garage auto        | garage manual");
  Serial.println("          garage set_threshold 15");
  Serial.println("CLIMATE:  climate turn_on    | climate turn_off");
  Serial.println("          climate auto       | climate manual");
  Serial.println("          climate set_on 28  | climate set_off 27");
  Serial.println("SECURITY: security arm       | security disarm | security silence_alarm");
  Serial.println("DOOR:     door lock          | door unlock");
  Serial.println("          door set_lock_angle 90 | door set_unlock_angle 0");
  Serial.println("===================================================\n");
}

static void printHealth() {
  Serial.println("\n[SYSTEM HEALTH]");
  Serial.print(" uptime_s="); Serial.println(millis() / 1000UL);
  Serial.print(" free_heap_bytes="); Serial.println(ESP.getFreeHeap());
  Serial.print(" minimum_free_heap_bytes="); Serial.println(ESP.getMinFreeHeap());
  Serial.print(" wifi="); Serial.println(WiFi.status() == WL_CONNECTED ? "CONNECTED" : "DISCONNECTED");
}

static void statusAll() {
  printHealth();
  Lighting::status();
  Garage::status();
  Climate::status();
  Security::status();
  Door::status();
}

static void dispatch(char *line) {
  char *args[6] = {};
  int count = 0;
  char *context = nullptr;
  for (char *tok = strtok_r(line, " \t", &context); tok;
       tok = strtok_r(nullptr, " \t", &context)) {
    if (count >= 6) {
      Serial.println("[ERROR] Too many arguments"); return;
    }
    args[count++] = tok;
  }
  if (count == 0) return;
  if (equals(args[0], "help") && count == 1) { printHelp(); return; }
  if (equals(args[0], "health") && count == 1) { printHealth(); return; }
  if (equals(args[0], "cloud") && count == 1) { Cloud::status(); return; }
  if (equals(args[0], "status") && count == 1) { statusAll(); return; }
  if (equals(args[0], "status") && count == 2) {
    if (equals(args[1], "lighting")) Lighting::status();
    else if (equals(args[1], "garage")) Garage::status();
    else if (equals(args[1], "climate")) Climate::status();
    else if (equals(args[1], "security")) Security::status();
    else if (equals(args[1], "door")) Door::status();
    else Serial.println("[ERROR] Unknown module");
    return;
  }
  if (count < 2) { Serial.println("[ERROR] Specify a module. Type help."); return; }
  if (equals(args[0], "lighting")) Lighting::command(count - 1, args + 1);
  else if (equals(args[0], "garage")) Garage::command(count - 1, args + 1);
  else if (equals(args[0], "climate")) Climate::command(count - 1, args + 1);
  else if (equals(args[0], "security")) Security::command(count - 1, args + 1);
  else if (equals(args[0], "door")) Door::command(count - 1, args + 1);
  else Serial.println("[ERROR] Unknown module. Type help.");
}

static char serialLine[128] = {};
static size_t serialLength = 0;
static bool serialOverflow = false;

static void handleSerial() {
  // A bounded read keeps the hardware polling regularly responsive.
  uint8_t processed = 0;
  while (Serial.available() && processed++ < 64) {
    char c = static_cast<char>(Serial.read());
    if (c == '\r') continue;
    if (c == '\n') {
      if (serialOverflow) {
        Serial.println("[ERROR] Command too long");
      } else if (serialLength) {
        serialLine[serialLength] = '\0';
        for (size_t i = 0; i < serialLength; ++i)
          serialLine[i] = static_cast<char>(tolower(static_cast<unsigned char>(serialLine[i])));
        dispatch(serialLine);
      }
      serialLength = 0;
      serialOverflow = false;
    } else if (!serialOverflow) {
      if (serialLength + 1 < sizeof(serialLine)) {
        serialLine[serialLength++] = c;
      } else {
        serialOverflow = true;
        serialLength = 0;
      }
    }
  }
}

static uint32_t lastHealthAt = 0;

void setup() {
  Serial.begin(115200);
  Serial.println("\n============================================");
  Serial.println("ATRIUM - 5 modules + Firebase Phase 6.1");
  Serial.println("Lighting Living+Outdoor, Garage, Climate, Door and Security cloud-connected");
  Serial.println("============================================");
  Lighting::begin();
  Garage::begin();
  Climate::begin();
  Security::begin();
  Door::begin();
  Cloud::begin();
  printHelp();
  printHealth();
  lastHealthAt = millis();
}

void loop() {
  handleSerial();
  uint32_t now = millis();
  // Short tasks, interleaved. Ultrasonic can wait up to 30ms for timeout.
  Security::tick(now);
  Door::tick(now);
  Lighting::tick(now);
  Climate::tick(now);
  Garage::tick(now);
  Cloud::tickMain();
  if (now - lastHealthAt >= 30000UL) {
    lastHealthAt = now;
    printHealth();
  }
}

// ==================== FIREBASE BRIDGE / PHASE 6.1 ====================
// Transport: HTTPS + built-in CA bundle, NTP clock, Firebase Auth device identity.
// Cloud commands control Living (GPIO 23), Outdoor (GPIO 14), Garage LED (GPIO 25),
// Climate fan (GPIO 33), Door servo (GPIO 17), Security PIR/buzzer (27/26).
// Door is a commanded-position estimate, and Security alarm auto-stops at 5 seconds.
// Never place service-account/admin secrets here.
namespace Cloud {
  static constexpr uint32_t TELEMETRY_MS = 4000;
  // Target gap between successive command checks. Actual pace is bounded by
  // HTTPS round-trip time. Commands are checked in a five-device rotation.
  static constexpr uint32_t COMMAND_POLL_MS = 300;
  static constexpr uint8_t COMMAND_POLLS_PER_BACKGROUND = 3;
  static constexpr uint32_t ACK_RETRY_MS = 1500;
  static constexpr uint8_t CLOUD_DEVICE_COUNT = 5;
  static constexpr uint32_t SETTINGS_POLL_MS = 8000;
  static constexpr uint32_t WIFI_RETRY_MS = 20000;
  static constexpr uint32_t AUTH_RETRY_MS = 10000;
  static constexpr int MAX_HTTP_BODY = 16000;

  enum EventType : uint8_t { SETTINGS, COMMAND };
  struct CloudEvent {
    EventType type;
    bool autoEnabled;
    int thresholdRaw;
    bool outdoorAutoEnabled;
    int outdoorThresholdRaw;
    bool turnOn;
    uint8_t device; // 0=lighting, 1=garage, 2=climate, 3=door, 4=security
    bool garageAutoEnabled;
    float garageThresholdCm;
    bool climateAutoEnabled;
    float climateOnC;
    float climateOffC;
    bool doorAutoLockEnabled;
    uint16_t doorAutoLockSeconds;
    uint8_t roomIndex;
    uint8_t securityAction; // 0=arm, 1=disarm, 2=silence_alarm
    int64_t expiresAtMs;
    char id[65];
  };
  struct AckMessage {
    uint8_t device; // 0=lighting, 1=garage, 2=climate, 3=door, 4=security
    char id[65];
    char status[12];
    char errorCode[40];
    int64_t recordedAtMs;
  };
  struct Snapshot {
    int indoorRaw; int outdoorRaw; bool livingOn; bool outdoorOn;
    bool garageSensorOk; float garageDistanceCm; bool garageOccupied; bool garageIndicatorOn;
    bool climateSensorOk; float climateTemperatureC; float climateHumidityPct; bool climateFanOn;
    Door::Position doorPosition; bool doorMoving;
    bool securityReady; bool securityMotion; bool securityArmed; bool securityAlarm;
  };
  struct SecurityEvent {
    uint32_t sequence;
    int64_t createdAtMs;
  };

  static QueueHandle_t eventQueue = nullptr;
  static QueueHandle_t ackQueue = nullptr;
  static QueueHandle_t snapshotQueue = nullptr;
  static QueueHandle_t securityEventQueue = nullptr;
  static TaskHandle_t networkHandle = nullptr;
  static volatile bool authenticated = false;
  static volatile bool telemetryHealthy = false;
  static volatile bool garageTelemetryHealthy = false;
  static volatile bool climateTelemetryHealthy = false;
  static volatile bool doorTelemetryHealthy = false;
  static volatile bool securityTelemetryHealthy = false;
  static volatile uint32_t successfulTelemetry = 0;
  static volatile uint32_t successfulGarageTelemetry = 0;
  static volatile uint32_t successfulClimateTelemetry = 0;
  static volatile uint32_t successfulDoorTelemetry = 0;
  static volatile uint32_t successfulSecurityTelemetry = 0;
  static volatile uint32_t successfulSecurityEvents = 0;
  static uint32_t eventBootNonce = 0;
  static volatile uint32_t successfulAcks = 0;
  static volatile uint32_t commandPollCount = 0;
  static volatile uint32_t lastCommandHttpMs = 0;
  static volatile uint32_t maxCommandHttpMs = 0;
  static uint32_t lastSnapshot = 0;

  static String idToken;
  static String refreshToken;
  static uint32_t tokenUntilMs = 0;

  static int64_t nowMs() { return (int64_t)time(nullptr) * 1000LL; }
  static bool hasClock() { return time(nullptr) > 1730000000; }

  // Never print request URLs: Firebase REST uses a credential in ?auth=.
  // A persistent HTTPClient lets repeated RTDB calls reuse one verified TLS
  // connection when Firebase permits keep-alive. Auth endpoints use a separate
  // short-lived client, so switching hosts never reuses the wrong socket.
  // Only Cloud::networkTask calls this routine; no concurrent use of dbHttp.
  static HTTPClient dbHttp;
  static int request(const String &method, const String &url,
                     const String &payload, String &response,
                     const char *contentType = "application/json") {
    response = "";
    const bool toDatabase = url.startsWith(String(FIREBASE_DATABASE_URL) + "/");
    HTTPClient authHttp;
    HTTPClient &http = toDatabase ? dbHttp : authHttp;
    http.useBuiltinCACertBundle();  // Never disable TLS verification.
    http.setReuse(toDatabase);
    http.setConnectTimeout(3000);
    http.setTimeout(4000);
    if (!http.begin(url)) {
      // Drop a stale socket before the next request; let the caller retry.
      http.setReuse(false);
      http.end();
      return -1;
    }
    http.addHeader("Accept", "application/json");
    int code = -1;
    if (method == "GET") code = http.GET();
    else {
      http.addHeader("Content-Type", contentType);
      if (method == "POST") code = http.POST(payload);
      else if (method == "PUT") code = http.PUT(payload);
    }
    if (code > 0) {
      int size = http.getSize();
      if (size > MAX_HTTP_BODY) code = -2;
      else response = http.getString();
    }
    if (code < 0) http.setReuse(false);  // Do not reuse after a transport error.
    http.end();
    return code;
  }

  static String urlEncode(const String &s) {
    static const char *hex = "0123456789ABCDEF";
    String out;
    out.reserve(s.length() * 3);
    for (size_t i = 0; i < s.length(); ++i) {
      uint8_t c = (uint8_t)s[i];
      if (isalnum(c) || c == '-' || c == '_' || c == '.' || c == '~') out += (char)c;
      else { out += '%'; out += hex[c >> 4]; out += hex[c & 15]; }
    }
    return out;
  }

  static bool readTokens(const String &response, bool isRefresh) {
    JsonDocument doc;
    if (deserializeJson(doc, response)) return false;
    const char *jwt = doc[isRefresh ? "id_token" : "idToken"] | "";
    const char *refresh = doc[isRefresh ? "refresh_token" : "refreshToken"] | "";
    const char *expires = doc[isRefresh ? "expires_in" : "expiresIn"] | "3600";
    if (!jwt[0] || !refresh[0]) return false;
    idToken = jwt;
    refreshToken = refresh;
    uint32_t seconds = (uint32_t)atoi(expires);
    if (seconds < 180) seconds = 3600;
    tokenUntilMs = millis() + (seconds - 120U) * 1000UL;
    authenticated = true;
    Serial.println("[FIREBASE] Device sign-in/refresh OK (lighting + hub_garage + hub_climate + hub_door + hub_security claims required)");
    return true;
  }

  static bool signin() {
    JsonDocument body;
    body["email"] = DEVICE_EMAIL;
    body["password"] = DEVICE_PASSWORD;
    body["returnSecureToken"] = true;
    String json; serializeJson(body, json);
    String response;
    String url = String("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=") + FIREBASE_WEB_API_KEY;
    int code = request("POST", url, json, response);
    if (code != 200 || !readTokens(response, false)) {
      Serial.print("[FIREBASE] Sign-in failed, HTTP="); Serial.println(code);
      authenticated = false;
      return false;
    }
    return true;
  }

  static bool refreshAuth() {
    if (refreshToken.isEmpty()) return signin();
    String response;
    String url = String("https://securetoken.googleapis.com/v1/token?key=") + FIREBASE_WEB_API_KEY;
    String form = "grant_type=refresh_token&refresh_token=" + urlEncode(refreshToken);
    int code = request("POST", url, form, response, "application/x-www-form-urlencoded");
    if (code == 200 && readTokens(response, true)) return true;
    // Refresh token could have been revoked. Re-sign-in with device credentials.
    idToken = "";
    refreshToken = "";
    authenticated = false;
    return signin();
  }

  static String dbUrl(const String &path, const char *device = "lighting") {
    return String(FIREBASE_DATABASE_URL) + "/devices/" + device + "/" + path + ".json?auth=" + idToken;
  }

  static bool get(const String &path, String &response, const char *device = "lighting") {
    int code = request("GET", dbUrl(path, device), "", response);
    if (code == 401) { authenticated = false; idToken = ""; }
    if (code != 200) {
      Serial.print("[FIREBASE] GET "); Serial.print(path);
      Serial.print(" HTTP="); Serial.println(code);
    }
    return code == 200;
  }

  static bool put(const String &path, const String &payload, const char *device = "lighting") {
    String response;
    int code = request("PUT", dbUrl(path, device), payload, response);
    if (code == 401) { authenticated = false; idToken = ""; }
    if (code != 200) {
      Serial.print("[FIREBASE] PUT "); Serial.print(path);
      Serial.print(" HTTP="); Serial.println(code);
    }
    return code == 200;
  }

  static bool publishTelemetry() {
    Snapshot s{};
    if (xQueuePeek(snapshotQueue, &s, 0) != pdTRUE) return false;
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["device_id"] = "lighting";
    doc["last_seen_ms"] = nowMs();
    doc["firmware_version"] = "atrium-hub-phase6.1";
    doc["sensors"]["light_raw"] = s.indoorRaw;
    doc["sensors"]["outdoor_light_raw"] = s.outdoorRaw;
    doc["reported"]["led_on"] = s.livingOn;
    doc["reported"]["outdoor_led_on"] = s.outdoorOn;
    String body; serializeJson(doc, body);
    bool ok = put("telemetry", body);
    telemetryHealthy = ok;
    if (ok) ++successfulTelemetry;
    return ok;
  }

  // Heartbeat even with a failed sensor. Never fabricate distance/occupancy:
  // 'sensor_ok=false' means missing measurement, NOT an available garage.
  static bool publishGarageTelemetry() {
    Snapshot s{};
    if (xQueuePeek(snapshotQueue, &s, 0) != pdTRUE) return false;
    const bool hasMeasurement = s.garageSensorOk &&
        isfinite(s.garageDistanceCm) && s.garageDistanceCm >= 2.0f &&
        s.garageDistanceCm <= 400.0f;
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["device_id"] = "garage";
    doc["last_seen_ms"] = nowMs();
    doc["firmware_version"] = "atrium-hub-phase6.1";
    doc["sensors"]["sensor_ok"] = hasMeasurement;
    if (hasMeasurement) {
      doc["sensors"]["distance_cm"] = s.garageDistanceCm;
      doc["sensors"]["occupied"] = s.garageOccupied;
    }
    doc["reported"]["indicator_on"] = s.garageIndicatorOn;
    String body; serializeJson(doc, body);
    bool ok = put("telemetry", body, "garage");
    garageTelemetryHealthy = ok;
    if (ok) ++successfulGarageTelemetry;
    return ok;
  }

  // Do not claim a fresh temperature when the DHT11 read has failed.
  // Auto fan remains fail-safe OFF on invalid sensor data (Climate::applyAuto).
  static bool publishClimateTelemetry() {
    Snapshot s{};
    if (xQueuePeek(snapshotQueue, &s, 0) != pdTRUE || !s.climateSensorOk ||
        !isfinite(s.climateTemperatureC) || !isfinite(s.climateHumidityPct) ||
        s.climateTemperatureC < -10 || s.climateTemperatureC > 80 ||
        s.climateHumidityPct < 0 || s.climateHumidityPct > 100) {
      climateTelemetryHealthy = false;
      return false;
    }
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["device_id"] = "climate";
    doc["last_seen_ms"] = nowMs();
    doc["firmware_version"] = "atrium-hub-phase6.1";
    doc["sensors"]["temperature_c"] = s.climateTemperatureC;
    doc["sensors"]["humidity_pct"] = s.climateHumidityPct;
    doc["reported"]["fan_on"] = s.climateFanOn;
    String body; serializeJson(doc, body);
    bool ok = put("telemetry", body, "climate");
    climateTelemetryHealthy = ok;
    if (ok) ++successfulClimateTelemetry;
    return ok;
  }

  // Servo-only Door: do not invent a reed-switch reading or verified closure.
  // 'position_verified=false' documents that lock_position is an estimate.
  static bool publishDoorTelemetry() {
    Snapshot s{};
    if (xQueuePeek(snapshotQueue, &s, 0) != pdTRUE) return false;
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["device_id"] = "door";
    doc["last_seen_ms"] = nowMs();
    doc["firmware_version"] = "atrium-hub-phase6.1";
    doc["sensors"]["position_verified"] = false;
    doc["reported"]["lock_position"] = s.doorMoving ? "unknown" :
        (s.doorPosition == Door::LOCKED ? "locked" :
         (s.doorPosition == Door::UNLOCKED ? "unlocked" : "unknown"));
    String body; serializeJson(doc, body);
    bool ok = put("telemetry", body, "door");
    doorTelemetryHealthy = ok;
    if (ok) ++successfulDoorTelemetry;
    return ok;
  }

  // Security status is independent of the network task. The PIR is not
  // calibrated during its first 60 seconds, so publish sensor_ready separately.
  static bool publishSecurityTelemetry() {
    Snapshot s{};
    if (xQueuePeek(snapshotQueue, &s, 0) != pdTRUE) return false;
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["device_id"] = "security";
    doc["last_seen_ms"] = nowMs();
    doc["firmware_version"] = "atrium-hub-phase6.1";
    doc["sensors"]["motion_detected"] = s.securityReady && s.securityMotion;
    doc["sensors"]["sensor_ready"] = s.securityReady;
    doc["reported"]["armed"] = s.securityArmed;
    doc["reported"]["alarm_on"] = s.securityAlarm;
    String body; serializeJson(doc, body);
    const bool ok = put("telemetry", body, "security");
    securityTelemetryHealthy = ok;
    if (ok) ++successfulSecurityTelemetry;
    return ok;
  }

  // Event IDs remain stable across HTTP retries. RTDB denies duplicate writes;
  // the per-event read checks whether a lost response already persisted it.
  static bool publishSecurityEvent(const SecurityEvent &event) {
    const String id = String("evt_sec_") + String(eventBootNonce, HEX) + "_" + String(event.sequence);
    const String url = String(FIREBASE_DATABASE_URL) + "/events/" + id + ".json?auth=" + idToken;
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["event_id"] = id;
    doc["device_id"] = "security";
    doc["type"] = "motion_while_armed";
    doc["severity"] = "critical";
    doc["created_at_ms"] = event.createdAtMs;
    doc["message_code"] = "MOTION_WHILE_ARMED";
    String body; serializeJson(doc, body);
    String response;
    const int code = request("PUT", url, body, response);
    if (code == 200) {
      ++successfulSecurityEvents;
      Serial.println("[SECURITY] Motion event published to Firebase");
      return true;
    }
    if (code == 401) { authenticated = false; idToken = ""; }
    // A timeout may mean the PUT succeeded and only its response was lost.
    response = "";
    if (request("GET", url, "", response) == 200) {
      JsonDocument stored;
      if (!deserializeJson(stored, response) &&
          String(stored["event_id"] | "") == id &&
          String(stored["type"] | "") == "motion_while_armed") {
        ++successfulSecurityEvents;
        return true;
      }
    }
    Serial.print("[FIREBASE] Security event retry needed, HTTP="); Serial.println(code);
    return false;
  }

  static bool readSettings() {
    String response;
    if (!get("settings", response)) return false;
    if (response == "null") {
      Serial.println("[FIREBASE] Lighting settings missing. Add settings in console.");
      return false;
    }
    JsonDocument doc;
    if (deserializeJson(doc, response)) return false;
    if (String(doc["version"] | "") != "1.0" ||
        String(doc["device_id"] | "") != "lighting" ||
        !doc["auto_enabled"].is<bool>() ||
        !doc["light_threshold_raw"].is<int>()) {
      Serial.println("[FIREBASE] Settings record invalid");
      return false;
    }
    int raw = doc["light_threshold_raw"].as<int>();
    if (raw < 0 || raw > 4095) return false;
    CloudEvent event{};
    event.type = SETTINGS;
    event.autoEnabled = doc["auto_enabled"].as<bool>();
    event.thresholdRaw = raw;
    // Optional for migration from the existing single-zone settings record.
    if (!doc["outdoor_auto_enabled"].isNull() &&
        !doc["outdoor_auto_enabled"].is<bool>()) return false;
    if (!doc["outdoor_light_threshold_raw"].isNull() &&
        !doc["outdoor_light_threshold_raw"].is<int>()) return false;
    event.outdoorAutoEnabled = doc["outdoor_auto_enabled"] | false;
    event.outdoorThresholdRaw = doc["outdoor_light_threshold_raw"] | 3800;
    if (event.outdoorThresholdRaw < 0 || event.outdoorThresholdRaw > 4095)
      return false;
    return xQueueSend(eventQueue, &event, 0) == pdTRUE;
  }

  static bool readGarageSettings() {
    String response;
    if (!get("settings", response, "garage")) return false;
    if (response == "null") {
      Serial.println("[FIREBASE] Garage settings missing; add devices/garage/settings");
      return false;
    }
    JsonDocument doc;
    if (deserializeJson(doc, response)) return false;
    if (String(doc["version"] | "") != "1.0" ||
        String(doc["device_id"] | "") != "garage" ||
        !doc["auto_enabled"].is<bool>() ||
        !(doc["garage_distance_threshold_cm"].is<int>() ||
          doc["garage_distance_threshold_cm"].is<float>())) {
      Serial.println("[FIREBASE] Invalid garage settings");
      return false;
    }
    float threshold = doc["garage_distance_threshold_cm"].as<float>();
    if (threshold <= 0 || threshold > 400 || !isfinite(threshold)) return false;
    CloudEvent event{};
    event.type = SETTINGS;
    event.device = 1;
    event.garageAutoEnabled = doc["auto_enabled"].as<bool>();
    event.garageThresholdCm = threshold;
    return xQueueSend(eventQueue, &event, 0) == pdTRUE;
  }

  static bool readClimateSettings() {
    String response;
    if (!get("settings", response, "climate")) return false;
    if (response == "null") {
      Serial.println("[FIREBASE] Climate settings missing; add devices/climate/settings");
      return false;
    }
    JsonDocument doc;
    if (deserializeJson(doc, response)) return false;
    if (String(doc["version"] | "") != "1.0" ||
        String(doc["device_id"] | "") != "climate" ||
        !doc["auto_enabled"].is<bool>() ||
        !(doc["temperature_on_c"].is<int>() || doc["temperature_on_c"].is<float>()) ||
        !(doc["temperature_off_c"].is<int>() || doc["temperature_off_c"].is<float>())) {
      Serial.println("[FIREBASE] Invalid climate settings");
      return false;
    }
    float on = doc["temperature_on_c"].as<float>();
    float off = doc["temperature_off_c"].as<float>();
    if (!isfinite(on) || !isfinite(off) || on < 5 || on > 50 ||
        off < 0 || off > 49 || off >= on) {
      Serial.println("[FIREBASE] Climate thresholds invalid");
      return false;
    }
    CloudEvent event{};
    event.type = SETTINGS;
    event.device = 2;
    event.climateAutoEnabled = doc["auto_enabled"].as<bool>();
    event.climateOnC = on;
    event.climateOffC = off;
    return xQueueSend(eventQueue, &event, 0) == pdTRUE;
  }

  static bool readDoorSettings() {
    String response;
    if (!get("settings", response, "door")) return false;
    if (response == "null") {
      Serial.println("[FIREBASE] Door settings missing; add devices/door/settings");
      return false;
    }
    JsonDocument doc;
    if (deserializeJson(doc, response) ||
        String(doc["version"] | "") != "1.0" ||
        String(doc["device_id"] | "") != "door" ||
        !doc["auto_enabled"].is<bool>() ||
        !doc["auto_lock_seconds"].is<int>()) {
      Serial.println("[FIREBASE] Invalid Door auto-lock settings");
      return false;
    }
    int seconds = doc["auto_lock_seconds"].as<int>();
    if (seconds < 5 || seconds > 300) {
      Serial.println("[FIREBASE] Door auto-lock delay must be 5..300 seconds");
      return false;
    }
    CloudEvent event{};
    event.type = SETTINGS;
    event.device = 3;
    event.doorAutoLockEnabled = doc["auto_enabled"].as<bool>();
    event.doorAutoLockSeconds = static_cast<uint16_t>(seconds);
    return xQueueSend(eventQueue, &event, 0) == pdTRUE;
  }

  static bool ackExists(const char *id, bool &exists, const char *device = "lighting") {
    String response;
    if (!get(String("acks/") + id, response, device)) return false;
    exists = response != "null";
    return true;
  }

  static bool validateCloudCommand(JsonVariantConst cmd, const char *id, const char *target,
                                   bool &on, uint8_t &roomIndex, int64_t &expiry) {
    const char *version = cmd["version"] | "";
    const char *device = cmd["device_id"] | "";
    const char *recordId = cmd["command_id"] | "";
    const char *action = cmd["action"] | "";
    const char *status = cmd["status"] | "";
    const char *source = cmd["source"] | "";
    const char *requestedBy = cmd["requested_by"] | "";
    int64_t created = cmd["created_at_ms"].as<int64_t>();
    expiry = cmd["expires_at_ms"].as<int64_t>();
    int64_t now = nowMs();
    bool allowedAction = equals(target, "security") ?
        (equals(action, "arm") || equals(action, "disarm") ||
         equals(action, "silence_alarm")) :
        (equals(target, "door") ?
        (equals(action, "lock") || equals(action, "unlock")) :
        ((equals(target, "garage") || equals(target, "climate")) ?
          (equals(action, "turn_on") || equals(action, "turn_off")) :
          (equals(action, "turn_on") || equals(action, "turn_off") ||
           equals(action, "turn_on_outdoor") || equals(action, "turn_off_outdoor"))));
    if (!equals(version, "1.0") || !equals(device, target) ||
        !equals(recordId, id) || !equals(status, "pending") ||
        !equals(source, "manual") || !requestedBy[0] || !allowedAction ||
        created <= 0 || expiry <= created || expiry > created + 10000 ||
        created > now + 5000 || now >= expiry) return false;
    on = equals(action, "lock") || equals(action, "turn_on") ||
         equals(action, "turn_on_outdoor");
    roomIndex = equals(target, "security") ?
        (equals(action, "arm") ? 0 : (equals(action, "disarm") ? 1 : 2)) :
        ((equals(action, "turn_on_outdoor") ||
          equals(action, "turn_off_outdoor")) ? 4 : 0);
    return true;
  }

  // Only recent, unacknowledged valid commands are queued, one at a time.
  static bool queueNextCommand(char *inFlightId, const char *device) {
    String response;
    // Firebase push IDs are ordered by key; bounded query for the first demo.
    String queryUrl = dbUrl("commands", device) + "&orderBy=%22%24key%22&limitToLast=20";
    int cmdCode = request("GET", queryUrl, "", response);
    if (cmdCode != 200) {
      Serial.print("[FIREBASE] GET commands HTTP="); Serial.println(cmdCode);
      if (cmdCode == 401) { authenticated = false; idToken = ""; }
      return false;
    }
    if (response == "null") return false;
    JsonDocument doc;
    if (deserializeJson(doc, response)) {
      Serial.println("[FIREBASE] Could not decode commands");
      return false;
    }
    JsonObjectConst records = doc.as<JsonObjectConst>();
    for (JsonPairConst entry : records) {
      const char *id = entry.key().c_str();
      if (!id || strlen(id) < 8 || strlen(id) > 64) continue;
      bool on = false;
      uint8_t roomIndex = 0;
      int64_t expires = 0;
      if (!validateCloudCommand(entry.value(), id, device, on, roomIndex, expires)) continue;
      bool exists = false;
      if (!ackExists(id, exists, device)) return false; // Never actuate on ambiguous replay state.
      if (exists) continue;
      CloudEvent event{};
      event.type = COMMAND;
      event.device = equals(device, "security") ? 4 : (equals(device, "door") ? 3 :
          (equals(device, "garage") ? 1 : (equals(device, "climate") ? 2 : 0)));
      event.turnOn = on;
      event.roomIndex = roomIndex;
      event.securityAction = roomIndex;
      event.expiresAtMs = expires;
      strncpy(event.id, id, sizeof(event.id) - 1);
      if (xQueueSend(eventQueue, &event, 0) == pdTRUE) {
        strncpy(inFlightId, id, 64);
        inFlightId[64] = '\0';
        Serial.print("[FIREBASE] Queued "); Serial.print(device);
        Serial.print(" command ID="); Serial.println(inFlightId);
        return true;
      }
      Serial.println("[FIREBASE] Device queue busy; command not executed");
      return false;
    }
    return false;
  }

  static bool sendAck(const AckMessage &ack) {
    JsonDocument doc;
    doc["version"] = "1.0";
    doc["command_id"] = ack.id;
    const char *device = ack.device == 4 ? "security" : (ack.device == 3 ? "door" :
                         (ack.device == 1 ? "garage" :
                         (ack.device == 2 ? "climate" : "lighting")));
    doc["device_id"] = device;
    doc["status"] = ack.status;
    doc["recorded_at_ms"] = ack.recordedAtMs;
    if (ack.errorCode[0]) doc["error_code"] = ack.errorCode;
    else doc["error_code"] = nullptr; // RTDB omits null on storage; Flutter treats missing as null.
    String body; serializeJson(doc, body);
    if (put(String("acks/") + ack.id, body, device)) {
      ++successfulAcks;
      Serial.print("[FIREBASE] ACK sent: "); Serial.println(ack.status);
      return true;
    }
    // An immutable ACK could already exist if a previous PUT succeeded but the
    // network response was lost. Check before retrying.
    bool exists = false;
    if (ackExists(ack.id, exists, device) && exists) return true;
    return false;
  }

  // Report one device per background slot, rather than six blocking HTTPS
  // calls back-to-back. This avoids multi-second stretches without polling.
  static const char *cloudDevice(uint8_t index) {
    return index == 4 ? "security" : (index == 3 ? "door" :
           (index == 1 ? "garage" : (index == 2 ? "climate" : "lighting")));
  }

  static bool publishFor(uint8_t index) {
    if (index == 1) return publishGarageTelemetry();
    if (index == 2) return publishClimateTelemetry();
    if (index == 3) return publishDoorTelemetry();
    if (index == 4) return publishSecurityTelemetry();
    return publishTelemetry();
  }

  static bool readSettingsFor(uint8_t index) {
    if (index == 1) return readGarageSettings();
    if (index == 2) return readClimateSettings();
    if (index == 3) return readDoorSettings();
    // Security has explicit Arm/Disarm; the legacy auto_enabled fixture does
    // not auto-arm a home. There is no operational settings poll for Security.
    if (index == 4) return true;
    return readSettings();
  }

  // First due device starting at 'next'. A zero timestamp forces an initial
  // sync. Unsigned subtraction handles millis() wrap-around.
  static int dueDevice(const uint32_t lastAt[CLOUD_DEVICE_COUNT], uint32_t interval,
                       uint8_t next) {
    const uint32_t now = millis();
    for (uint8_t n = 0; n < CLOUD_DEVICE_COUNT; ++n) {
      const uint8_t index = (next + n) % CLOUD_DEVICE_COUNT;
      if (lastAt[index] == 0 || now - lastAt[index] >= interval)
        return index;
    }
    return -1;
  }

  static void networkTask(void *) {
    WiFi.mode(WIFI_STA);
    WiFi.setAutoReconnect(true);
    uint32_t lastWiFiAttempt = 0, lastAuthAttempt = 0;
    uint32_t lastCommands = 0;
    uint32_t lastTelemetryAt[CLOUD_DEVICE_COUNT] = {};
    uint32_t lastSettingsAt[CLOUD_DEVICE_COUNT] = {};
    uint32_t lastAckAttemptAt[CLOUD_DEVICE_COUNT] = {};
    bool startedWiFi = false;
    char inFlightId[CLOUD_DEVICE_COUNT][65] = {};
    AckMessage pendingAck[CLOUD_DEVICE_COUNT]{};
    bool hasPendingAck[CLOUD_DEVICE_COUNT] = {};
    uint8_t nextDevicePoll = 0, nextTelemetry = 0, nextSettings = 0;
    uint8_t commandPollsSinceBackground = 0;
    SecurityEvent pendingSecurityEvent{};
    bool hasPendingSecurityEvent = false;
    uint32_t lastSecurityEventAttempt = 0;
    bool preferSettings = false;

    for (;;) {
      uint32_t now = millis();
      if (WiFi.status() != WL_CONNECTED) {
        authenticated = false;
        telemetryHealthy = false;
        garageTelemetryHealthy = false;
        climateTelemetryHealthy = false;
        doorTelemetryHealthy = false;
        securityTelemetryHealthy = false;
        // Discard a dead TLS socket on Wi-Fi loss before reconnecting.
        dbHttp.setReuse(false);
        dbHttp.end();
        if (!startedWiFi || now - lastWiFiAttempt >= WIFI_RETRY_MS) {
          lastWiFiAttempt = now;
          startedWiFi = true;
          Serial.println("[WIFI] Connecting to 2.4 GHz network...");
          WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
        }
        vTaskDelay(pdMS_TO_TICKS(500));
        continue;
      }
      if (!hasClock()) {
        configTime(0, 0, "pool.ntp.org", "time.google.com");
        for (int i = 0; i < 30 && !hasClock(); ++i) vTaskDelay(pdMS_TO_TICKS(500));
        if (!hasClock()) {
          Serial.println("[NTP] Time not ready; HTTPS paused");
          vTaskDelay(pdMS_TO_TICKS(2000));
          continue;
        }
        Serial.println("[NTP] UTC clock synchronized");
      }
      now = millis();  // Authentication/NTP/HTTPS can block for seconds.
      if (idToken.isEmpty() || ((int32_t)(now - tokenUntilMs) >= 0)) {
        if (now - lastAuthAttempt < AUTH_RETRY_MS && lastAuthAttempt != 0) {
          vTaskDelay(pdMS_TO_TICKS(250));
          continue;
        }
        lastAuthAttempt = now;
        if (!refreshAuth()) {
          vTaskDelay(pdMS_TO_TICKS(500));
          continue;
        }
        // Re-sync settings and heartbeats without a blocking batch.
        lastCommands = 0;
        for (uint8_t device = 0; device < CLOUD_DEVICE_COUNT; ++device) {
          lastSettingsAt[device] = 0;
          lastTelemetryAt[device] = 0;
        }
        commandPollsSinceBackground = 0;
      }

      // ACKs are higher priority than telemetry: once hardware executes a
      // command, its confirmation should not sit behind a telemetry batch.
      AckMessage ready{};
      if (xQueueReceive(ackQueue, &ready, 0) == pdTRUE && ready.device < CLOUD_DEVICE_COUNT) {
        const uint8_t device = ready.device;
        if (inFlightId[device][0] && strcmp(inFlightId[device], ready.id) == 0) {
          pendingAck[device] = ready;
          hasPendingAck[device] = true;
          lastAckAttemptAt[device] = 0;
        }
      }
      bool attemptedAck = false;
      for (uint8_t device = 0; device < CLOUD_DEVICE_COUNT; ++device) {
        if (!hasPendingAck[device]) continue;
        now = millis();
        if (lastAckAttemptAt[device] != 0 &&
            now - lastAckAttemptAt[device] < ACK_RETRY_MS) continue;
        lastAckAttemptAt[device] = now;
        attemptedAck = true;
        if (sendAck(pendingAck[device])) {
          hasPendingAck[device] = false;
          inFlightId[device][0] = '\0';
          lastTelemetryAt[device] = 0; // Publish the resulting state promptly.
        }
        break; // One ACK HTTP request per loop; other devices remain responsive.
      }
      if (attemptedAck) {
        vTaskDelay(pdMS_TO_TICKS(20));
        continue;
      }

      if (!hasPendingSecurityEvent &&
          xQueueReceive(securityEventQueue, &pendingSecurityEvent, 0) == pdTRUE) {
        hasPendingSecurityEvent = true;
        lastSecurityEventAttempt = 0;
      }

      // On startup/token refresh, load each mode once so a fresh Manual
      // command is not mistaken for Automatic while its settings are unknown.
      bool initialSettingsPending = false;
      for (uint8_t device = 0; device < CLOUD_DEVICE_COUNT; ++device) {
        if (lastSettingsAt[device] != 0) continue;
        lastSettingsAt[device] = millis();
        nextSettings = (device + 1) % CLOUD_DEVICE_COUNT;
        readSettingsFor(device);
        initialSettingsPending = true;
        break;
      }
      if (initialSettingsPending) {
        vTaskDelay(pdMS_TO_TICKS(20));
        continue;
      }

      // Events are low-volume background writes and never delay a completed
      // command ACK. A failed event is retried without losing its stable ID.
      if (hasPendingSecurityEvent &&
          commandPollsSinceBackground >= COMMAND_POLLS_PER_BACKGROUND &&
          (lastSecurityEventAttempt == 0 ||
           millis() - lastSecurityEventAttempt >= 2000)) {
        lastSecurityEventAttempt = millis();
        if (publishSecurityEvent(pendingSecurityEvent)) hasPendingSecurityEvent = false;
        commandPollsSinceBackground = 0;
        vTaskDelay(pdMS_TO_TICKS(20));
        continue;
      }

      // Find one due background operation. The alternating choice guarantees
      // settings updates do not starve if telemetry keeps changing.
      const int dueTelemetry = dueDevice(lastTelemetryAt, TELEMETRY_MS, nextTelemetry);
      const int dueSettings = dueDevice(lastSettingsAt, SETTINGS_POLL_MS, nextSettings);
      const bool backgroundDue = dueTelemetry >= 0 || dueSettings >= 0;
      // Prevent stale heartbeat in the UI even during a busy command stream.
      const bool urgentTelemetry = dueTelemetry >= 0 &&
          lastTelemetryAt[dueTelemetry] != 0 &&
          (uint32_t)(millis() - lastTelemetryAt[dueTelemetry]) >= 9000;
      if (backgroundDue &&
          (commandPollsSinceBackground >= COMMAND_POLLS_PER_BACKGROUND ||
           (urgentTelemetry && commandPollsSinceBackground >= 1))) {
        const bool doSettings = dueSettings >= 0 &&
            (dueTelemetry < 0 || preferSettings) && !urgentTelemetry;
        if (doSettings) {
          const uint8_t device = static_cast<uint8_t>(dueSettings);
          lastSettingsAt[device] = millis();
          nextSettings = (device + 1) % CLOUD_DEVICE_COUNT;
          readSettingsFor(device);
        } else {
          const uint8_t device = static_cast<uint8_t>(dueTelemetry);
          lastTelemetryAt[device] = millis();
          nextTelemetry = (device + 1) % CLOUD_DEVICE_COUNT;
          publishFor(device);
        }
        preferSettings = !doSettings;
        commandPollsSinceBackground = 0;
        vTaskDelay(pdMS_TO_TICKS(20));
        continue;
      }

      // Poll at most one available device on each pass, in round-robin order.
      // Once a command is queued, return to the top of the loop so its ACK can
      // be delivered before any telemetry/settings HTTPS work.
      now = millis();
      if (lastCommands == 0 || now - lastCommands >= COMMAND_POLL_MS) {
        lastCommands = now;
        for (uint8_t n = 0; n < CLOUD_DEVICE_COUNT; ++n) {
          const uint8_t device = nextDevicePoll;
          nextDevicePoll = (device + 1) % CLOUD_DEVICE_COUNT;
          if (inFlightId[device][0]) continue;
          const uint32_t startedAt = millis();
          const bool queued = queueNextCommand(inFlightId[device], cloudDevice(device));
          const uint32_t duration = millis() - startedAt;
          lastCommandHttpMs = duration;
          if (duration > maxCommandHttpMs) maxCommandHttpMs = duration;
          ++commandPollCount;
          if (commandPollsSinceBackground < 255) ++commandPollsSinceBackground;
          if (queued) Serial.println("[FIREBASE] Command prioritized for immediate ACK");
          break;
        }
        vTaskDelay(pdMS_TO_TICKS(20));
        continue;
      }

      // If there is no command poll due, use the free slot for maintenance.
      if (backgroundDue) {
        const bool doSettings = dueSettings >= 0 &&
            (dueTelemetry < 0 || preferSettings);
        if (doSettings) {
          const uint8_t device = static_cast<uint8_t>(dueSettings);
          lastSettingsAt[device] = millis();
          nextSettings = (device + 1) % CLOUD_DEVICE_COUNT;
          readSettingsFor(device);
        } else {
          const uint8_t device = static_cast<uint8_t>(dueTelemetry);
          lastTelemetryAt[device] = millis();
          nextTelemetry = (device + 1) % CLOUD_DEVICE_COUNT;
          publishFor(device);
        }
        preferSettings = !doSettings;
        commandPollsSinceBackground = 0;
      }
      vTaskDelay(pdMS_TO_TICKS(20));
    }
  }

  void begin() {
    eventQueue = xQueueCreate(6, sizeof(CloudEvent));
    ackQueue = xQueueCreate(6, sizeof(AckMessage));
    snapshotQueue = xQueueCreate(1, sizeof(Snapshot));
    securityEventQueue = xQueueCreate(8, sizeof(SecurityEvent));
    if (!eventQueue || !ackQueue || !snapshotQueue || !securityEventQueue) {
      Serial.println("[FIREBASE] Could not allocate queues; local modules still work");
      return;
    }
    if (String(WIFI_SSID).startsWith("REPLACE_") ||
        String(DEVICE_EMAIL).startsWith("REPLACE_") ||
        String(FIREBASE_WEB_API_KEY).startsWith("REPLACE_")) {
      Serial.println("[FIREBASE] Fill secrets.h before connecting (local modules still work)");
      return;
    }
    eventBootNonce = esp_random();
    BaseType_t rc = xTaskCreatePinnedToCore(networkTask, "atrium_firebase", 16384,
                                            nullptr, 1, &networkHandle, 0);
    if (rc != pdPASS) Serial.println("[FIREBASE] Could not start cloud task");
    else Serial.println("[FIREBASE] Cloud task started; all five modules");
  }

  void tickMain() {
    if (!eventQueue || !snapshotQueue) return;
    static bool doorAwaitingCompletion = false;
    static Door::Position doorExpected = Door::UNKNOWN;
    static AckMessage deferredDoorAck{};
    static uint32_t lastQueuedSecurityEvent = 0;
    // Local motion events are queued without waiting for HTTP. Never fabricate
    // a timestamp before NTP sync, and never drop an event on a full queue.
    if (securityEventQueue && hasClock() &&
        lastQueuedSecurityEvent < Security::eventCount) {
      SecurityEvent motionEvent{lastQueuedSecurityEvent + 1, nowMs()};
      if (xQueueSend(securityEventQueue, &motionEvent, 0) == pdTRUE)
        ++lastQueuedSecurityEvent;
    }
    if (doorAwaitingCompletion && !Door::moving) {
      deferredDoorAck.recordedAtMs = nowMs();
      if (Door::current == doorExpected) strcpy(deferredDoorAck.status, "completed");
      else {
        strcpy(deferredDoorAck.status, "failed");
        strcpy(deferredDoorAck.errorCode, "SERVO_NOT_READY");
      }
      if (xQueueSend(ackQueue, &deferredDoorAck, 0) == pdTRUE)
        doorAwaitingCompletion = false;
    }
    CloudEvent event{};
    int processed = 0;
    while (processed++ < 4 && xQueueReceive(eventQueue, &event, 0) == pdTRUE) {
      if (event.type == SETTINGS) {
        if (event.device == 1) {
          Garage::thresholdCm = event.garageThresholdCm;
          Garage::autoMode = event.garageAutoEnabled;
          if (Garage::sensorOk) Garage::updateOccupancy(true);
          Garage::applyAuto();
        } else if (event.device == 2) {
          Climate::onC = event.climateOnC;
          Climate::offC = event.climateOffC;
          Climate::autoMode = event.climateAutoEnabled;
          Climate::applyAuto();
        } else if (event.device == 3) {
          Door::applyAutoLockSettings(event.doorAutoLockEnabled,
                                      event.doorAutoLockSeconds, millis());
        } else if (event.device == 4) {
          // Security is armed only by an explicit command.
        } else {
          Lighting::indoorOn = event.thresholdRaw;
          Lighting::indoorOff = max(0, event.thresholdRaw - 100);
          Lighting::autoMode[0] = event.autoEnabled;
          Lighting::outdoorOn = event.outdoorThresholdRaw;
          Lighting::outdoorOff = max(0, event.outdoorThresholdRaw - 200);
          Lighting::autoMode[4] = event.outdoorAutoEnabled;
          Lighting::applyAuto();
        }
      } else if (event.type == COMMAND) {
        AckMessage ack{};
        ack.device = event.device;
        strncpy(ack.id, event.id, sizeof(ack.id) - 1);
        ack.recordedAtMs = nowMs();
        if (!hasClock() || ack.recordedAtMs >= event.expiresAtMs) {
          strcpy(ack.status, "rejected");
          strcpy(ack.errorCode, "COMMAND_EXPIRED");
          Serial.println("[FIREBASE] Rejected expired command");
        } else if (event.device == 1 && Garage::autoMode) {
          strcpy(ack.status, "rejected");
          strcpy(ack.errorCode, "AUTOMATIC_MODE");
          Serial.println("[FIREBASE] Garage manual action rejected: Automatic mode");
        } else if (event.device == 1) {
          Garage::setIndicator(event.turnOn);
          strcpy(ack.status, "completed");
          Serial.print("[FIREBASE] Garage LED -> ");
          Serial.println(event.turnOn ? "ON" : "OFF");
        } else if (event.device == 2 && Climate::autoMode) {
          strcpy(ack.status, "rejected");
          strcpy(ack.errorCode, "AUTO_MODE_ENABLED");
          Serial.println("[FIREBASE] Climate manual action rejected: Automatic mode");
        } else if (event.device == 2) {
          Climate::setFan(event.turnOn);
          strcpy(ack.status, "completed");
          Serial.print("[FIREBASE] Climate fan -> ");
          Serial.println(event.turnOn ? "ON" : "OFF");
        } else if (event.device == 4) {
          if (event.securityAction == 0) { // Arm
            if (!Security::sensorReady) {
              strcpy(ack.status, "rejected");
              strcpy(ack.errorCode, "PIR_WARMING_UP");
            } else {
              if (!Security::armed) {
                Security::armed = true;
                Security::motion = digitalRead(Security::PIR_PIN) == HIGH;
                Security::previousMotion = Security::motion;
                Serial.println("[SECURITY] ARMED via Firebase");
                if (Security::motion) {
                  Security::setAlarm(true);
                  Security::event();
                }
              }
              strcpy(ack.status, "completed");
            }
          } else if (event.securityAction == 1) { // Disarm
            Security::armed = false;
            Security::setAlarm(false);
            strcpy(ack.status, "completed");
            Serial.println("[SECURITY] DISARMED via Firebase");
          } else { // Silence, keep current armed state
            Security::setAlarm(false);
            strcpy(ack.status, "completed");
            Serial.println("[SECURITY] Alarm silenced via Firebase");
          }
        } else if (event.device == 3) {
          if (Door::moving || doorAwaitingCompletion) {
            strcpy(ack.status, "rejected");
            strcpy(ack.errorCode, "DOOR_BUSY");
          } else {
            Door::Position target = event.turnOn ? Door::LOCKED : Door::UNLOCKED;
            if (Door::current == target && Door::servo.attached()) {
              strcpy(ack.status, "completed");
            } else {
              Door::request(target); // Real servo action happens on the Arduino loop.
              if (Door::moving) {
                doorExpected = target;
                deferredDoorAck = ack;
                doorAwaitingCompletion = true;
              } else {
                strcpy(ack.status, "failed");
                strcpy(ack.errorCode, "SERVO_NOT_READY");
              }
            }
          }
        } else {
          Lighting::autoMode[event.roomIndex] = false;
          Lighting::setLight(event.roomIndex, event.turnOn);
          strcpy(ack.status, "completed");
          Serial.print(event.roomIndex == 4 ? "[FIREBASE] Outdoor -> " : "[FIREBASE] Living Room -> ");
          Serial.println(event.turnOn ? "ON" : "OFF");
        }
        // Door receives its completed ACK only after the estimated servo move.
        if (event.device != 3 || !doorAwaitingCompletion) {
          if (xQueueSend(ackQueue, &ack, pdMS_TO_TICKS(10)) != pdTRUE)
            Serial.println("[FIREBASE] ERROR: ACK queue full; command will timeout");
        }
      }
    }
    uint32_t now = millis();
    if (now - lastSnapshot >= 250 || lastSnapshot == 0) {
      lastSnapshot = now;
      Snapshot s{Lighting::indoorRaw, Lighting::outdoorRaw,
                 Lighting::ledOn[0], Lighting::ledOn[4],
                 Garage::sensorOk, Garage::distanceCm,
                 Garage::occupied, Garage::indicatorOn,
                 Climate::sensorOk, Climate::temperatureC,
                 Climate::humidityPct, Climate::fanOn,
                 Door::current, Door::moving,
                 Security::sensorReady, Security::motion,
                 Security::armed, Security::alarmOn};
      xQueueOverwrite(snapshotQueue, &s);
    }
  }

  void status() {
    Serial.println("\n[FIREBASE ALL FIVE MODULES PHASE 6.1]");
    Serial.print(" wifi="); Serial.println(WiFi.status() == WL_CONNECTED ? "CONNECTED" : "DISCONNECTED");
    Serial.print(" ntp="); Serial.println(hasClock() ? "SYNCED" : "NOT_READY");
    Serial.print(" device_authenticated="); Serial.println(authenticated ? "true" : "false");
    Serial.print(" telemetry_ok="); Serial.println(telemetryHealthy ? "true" : "false");
    Serial.print(" telemetry_success_count="); Serial.println(successfulTelemetry);
    Serial.print(" garage_telemetry_ok="); Serial.println(garageTelemetryHealthy ? "true" : "false");
    Serial.print(" garage_telemetry_success_count="); Serial.println(successfulGarageTelemetry);
    Serial.print(" climate_telemetry_ok="); Serial.println(climateTelemetryHealthy ? "true" : "false");
    Serial.print(" climate_telemetry_success_count="); Serial.println(successfulClimateTelemetry);
    Serial.print(" door_telemetry_ok="); Serial.println(doorTelemetryHealthy ? "true" : "false");
    Serial.print(" door_telemetry_success_count="); Serial.println(successfulDoorTelemetry);
    Serial.print(" security_telemetry_ok="); Serial.println(securityTelemetryHealthy ? "true" : "false");
    Serial.print(" security_telemetry_success_count="); Serial.println(successfulSecurityTelemetry);
    Serial.print(" security_event_success_count="); Serial.println(successfulSecurityEvents);
    Serial.print(" ack_success_count="); Serial.println(successfulAcks);
    Serial.print(" command_poll_count="); Serial.println(commandPollCount);
    Serial.print(" last_command_http_ms="); Serial.println(lastCommandHttpMs);
    Serial.print(" max_command_http_ms="); Serial.println(maxCommandHttpMs);
    Serial.println(" scope=Lighting Living+Outdoor + Garage + Climate + Door + Security");
  }
} // namespace Cloud
