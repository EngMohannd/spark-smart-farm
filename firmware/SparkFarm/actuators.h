// =====================================================================
//  المشغّلات: مضخة، محابس، مروحة، إنارة، ضباب، خلاط، تعبئة، مضخات تسميد، صفارة
// =====================================================================
#pragma once
#include <Wire.h>
#include "pins.h"

enum ActType : uint8_t { ACT_RELAY, ACT_MOSFET, ACT_PCF };

enum ActId : uint8_t {
  A_PUMP, A_V1, A_V2, A_V3, A_FAN, A_LIGHT, A_MIST, A_MIXER, A_FILL,
  A_DOSE_A, A_DOSE_B, A_DOSE_PH, A_BUZZER, A_COUNT
};

struct Actuator {
  const char* id;
  const char* name;
  ActType     type;
  uint8_t     pin;
  bool        on;
  uint32_t    since;        // millis() لحظة آخر تغيير
  uint32_t    manualUntil;  // تجاوز يدوي للأتمتة حتى هذا الوقت (0 = لا يوجد)
};

Actuator acts[A_COUNT] = {
  {"pump",   "المضخة",          ACT_RELAY,  PIN_PUMP,    false, 0, 0},
  {"v1",     "محبس القطاع 1",   ACT_RELAY,  PIN_VALVE_1, false, 0, 0},
  {"v2",     "محبس القطاع 2",   ACT_RELAY,  PIN_VALVE_2, false, 0, 0},
  {"v3",     "محبس القطاع 3",   ACT_RELAY,  PIN_VALVE_3, false, 0, 0},
  {"fan",    "مروحة التهوية",   ACT_RELAY,  PIN_FAN,     false, 0, 0},
  {"light",  "الإنارة التكميلية", ACT_PCF,  PCF_LIGHT,   false, 0, 0},
  {"mist",   "الضباب/التبريد",  ACT_PCF,    PCF_MIST,    false, 0, 0},
  {"mixer",  "خلاط السماد",     ACT_PCF,    PCF_MIXER,   false, 0, 0},
  {"fill",   "تعبئة الخزان",    ACT_PCF,    PCF_FILL,    false, 0, 0},
  {"doseA",  "مضخة سماد A",     ACT_MOSFET, PIN_DOSE_A,  false, 0, 0},
  {"doseB",  "مضخة سماد B",     ACT_MOSFET, PIN_DOSE_B,  false, 0, 0},
  {"dosePH", "مضخة خافض pH",    ACT_MOSFET, PIN_DOSE_PH, false, 0, 0},
  {"buzzer", "الصفارة",         ACT_PCF,    PCF_BUZZER,  false, 0, 0},
};

static uint8_t pcfState   = 0xFF;
bool           pcfPresent = false;
volatile bool  actsDirty  = true;   // يُستخدم لنشر الحالة فوراً عند التغيير

static void pcfWrite() {
  if (!pcfPresent) return;
  Wire.beginTransmission(I2C_PCF8574_ADDR);
  Wire.write(pcfState | (1 << PCF_FLOAT));   // بت المدخل يبقى 1 (سحب ضعيف للأعلى) ليمكن قراءته
  Wire.endTransmission();
}

// قراءة بت مدخل من PCF8574 (-1 عند الفشل)
int pcfReadBit(uint8_t bit) {
  if (!pcfPresent) return -1;
  if (Wire.requestFrom((uint8_t)I2C_PCF8574_ADDR, (uint8_t)1) != 1) return -1;
  return (Wire.read() >> bit) & 1;
}

static void hwWrite(Actuator& a, bool on) {
  switch (a.type) {
    case ACT_RELAY:
      digitalWrite(a.pin, (on ^ RELAY_ACTIVE_LOW) ? HIGH : LOW);
      break;
    case ACT_MOSFET:
      digitalWrite(a.pin, on ? HIGH : LOW);
      break;
    case ACT_PCF: {
      bool level = on ^ PCF_ACTIVE_LOW;
      if (level) pcfState |= (1 << a.pin); else pcfState &= ~(1 << a.pin);
      pcfWrite();
      break;
    }
  }
}

void actuatorsBegin() {
  // نضع المخارج في حالة "إيقاف" قبل تفعيلها كمخارج لتجنب نبضة تشغيل عند الإقلاع
  for (int i = 0; i < A_COUNT; i++) {
    Actuator& a = acts[i];
    if (a.type == ACT_PCF) continue;
    hwWrite(a, false);
    pinMode(a.pin, OUTPUT);
    hwWrite(a, false);
  }
  Wire.beginTransmission(I2C_PCF8574_ADDR);
  pcfPresent = (Wire.endTransmission() == 0);
  pcfState = PCF_ACTIVE_LOW ? 0xFF : 0x00;
  pcfWrite();
  Serial.printf("[ACT] PCF8574 %s\n", pcfPresent ? "موجود" : "غير موجود (الإنارة/الضباب/الخلاط/التعبئة معطلة)");
  uint32_t now = millis();
  for (int i = 0; i < A_COUNT; i++) acts[i].since = now;
}

int actuatorIndex(const char* id) {
  for (int i = 0; i < A_COUNT; i++) if (strcmp(acts[i].id, id) == 0) return i;
  return -1;
}

bool actIsOn(ActId i) { return acts[i].on; }

void actSet(ActId i, bool on) {
  Actuator& a = acts[i];
  if (a.on == on) return;
  a.on = on;
  a.since = millis();
  hwWrite(a, on);
  actsDirty = true;
  Serial.printf("[ACT] %s => %s\n", a.id, on ? "ON" : "OFF");
}

// تجاوز يدوي: الأتمتة لن تغيّر هذا المشغّل حتى انتهاء المدة
void actManual(ActId i, bool on, uint32_t holdMinutes) {
  acts[i].manualUntil = holdMinutes ? millis() + holdMinutes * 60000UL : 0;
  if (acts[i].manualUntil == 0 && holdMinutes) acts[i].manualUntil = 1;
  actSet(i, on);
}

bool actManualActive(ActId i) {
  uint32_t mu = acts[i].manualUntil;
  if (mu == 0) return false;
  if ((int32_t)(millis() - mu) >= 0) { acts[i].manualUntil = 0; return false; }
  return true;
}

uint32_t actOnSeconds(ActId i) {
  return acts[i].on ? (millis() - acts[i].since) / 1000 : 0;
}

void allOff() {
  for (int i = 0; i < A_COUNT; i++) actSet((ActId)i, false);
}

ActId valveFor(int zone) { return (ActId)(A_V1 + zone); }
