// =====================================================================
//  المجسات: حرارة/رطوبة الهواء، رطوبة التربة ×3، EC، pH، حرارة المحلول،
//  مستوى الخزان، عوامة الحد الأدنى، التدفق، شدة الإضاءة + السجل التاريخي
// =====================================================================
#pragma once
#include <DHT.h>
#include <OneWire.h>
#include <DallasTemperature.h>
#include <Wire.h>
#include "pins.h"
#include "config.h"
#include "actuators.h"

struct Readings {
  float    airT    = NAN;   // °م
  float    airH    = NAN;   // %
  float    vpd     = NAN;   // kPa
  float    lux     = NAN;
  float    soil[NUM_ZONES] = {NAN, NAN, NAN};   // %
  uint16_t soilRaw[NUM_ZONES] = {0, 0, 0};
  float    ec      = NAN;   // mS/cm (معوّض حرارياً)
  float    ecRaw   = NAN;   // قبل ثابت المعايرة
  float    ph      = NAN;
  float    phV     = NAN;   // جهد حساس pH
  float    waterT  = NAN;   // حرارة المحلول
  float    level   = NAN;   // % مستوى الخزان
  float    levelCm = NAN;
  bool     lowWater = false;  // العوامة تشير لنقص الماء
  float    flowLpm = 0;     // لتر/دقيقة
  float    litersToday = 0;
  bool     dhtOk = false, luxOk = false, waterTOk = false, levelOk = false;
};

Readings rd;

static DHT               dht(PIN_DHT, DHT22);
static OneWire           oneWire(PIN_ONEWIRE);
static DallasTemperature ds18(&oneWire);
static bool              bhPresent = false;
static volatile uint32_t flowPulses = 0;

void IRAM_ATTR onFlowPulse() { flowPulses++; }

// --------------------------- السجل التاريخي ---------------------------
#define HIST_DAY_N   288   // كل 5 دقائق × 24 ساعة
#define HIST_WEEK_N  336   // كل 30 دقيقة × 7 أيام
#define H_NA         INT16_MIN

enum HistMetric : uint8_t { HM_T, HM_H, HM_S1, HM_S2, HM_S3, HM_EC, HM_PH, HM_LVL, HM_VPD, HM_LUX, HM_COUNT };
const char* HIST_KEYS[HM_COUNT] = {"t", "h", "s1", "s2", "s3", "ec", "ph", "lvl", "vpd", "lux"};
const float HIST_SCALE[HM_COUNT] = {10, 10, 10, 10, 10, 100, 100, 10, 100, 0.1};

struct HistRing {
  int16_t  v[HM_COUNT][HIST_WEEK_N];
  uint16_t size, head, count;
  uint32_t periodSec;
  uint32_t lastPush;
};
HistRing histDay, histWeek;

static int16_t packMetric(float x, float scale) {
  if (isnan(x)) return H_NA;
  float s = x * scale;
  if (s > 32000) s = 32000;
  if (s < -32000) s = -32000;
  return (int16_t)lroundf(s);
}

static void histInit(HistRing& r, uint16_t size, uint32_t periodSec) {
  r.size = size; r.head = 0; r.count = 0; r.periodSec = periodSec; r.lastPush = 0;
}

static void histPush(HistRing& r) {
  float vals[HM_COUNT] = {rd.airT, rd.airH, rd.soil[0], rd.soil[1], rd.soil[2], rd.ec, rd.ph, rd.level, rd.vpd, rd.lux};
  for (int m = 0; m < HM_COUNT; m++) r.v[m][r.head] = packMetric(vals[m], HIST_SCALE[m]);
  r.head = (r.head + 1) % r.size;
  if (r.count < r.size) r.count++;
}

int histMetricIndex(const char* key) {
  for (int i = 0; i < HM_COUNT; i++) if (strcmp(HIST_KEYS[i], key) == 0) return i;
  return -1;
}

// يكتب القيم من الأقدم للأحدث داخل مصفوفة JSON (null للقيم المفقودة)
void histToJson(const HistRing& r, int metric, JsonArray out) {
  uint16_t start = (r.head + r.size - r.count) % r.size;
  for (uint16_t i = 0; i < r.count; i++) {
    int16_t x = r.v[metric][(start + i) % r.size];
    if (x == H_NA) out.add(nullptr);
    else out.add(roundf((x / HIST_SCALE[metric]) * 100) / 100.0);
  }
}

// ----------------------------- أدوات قراءة -----------------------------
static uint32_t adcAvgMv(uint8_t pin, int n = 16) {
  uint32_t s = 0;
  for (int i = 0; i < n; i++) { s += analogReadMilliVolts(pin); delayMicroseconds(200); }
  return s / n;
}
static uint16_t adcAvgRaw(uint8_t pin, int n = 16) {
  uint32_t s = 0;
  for (int i = 0; i < n; i++) { s += analogRead(pin); delayMicroseconds(200); }
  return s / n;
}

static float readUltrasonicCm() {
  float best[3]; int ok = 0;
  for (int i = 0; i < 3; i++) {
    digitalWrite(PIN_US_TRIG, LOW);  delayMicroseconds(4);
    digitalWrite(PIN_US_TRIG, HIGH); delayMicroseconds(20);
    digitalWrite(PIN_US_TRIG, LOW);
    unsigned long us = pulseIn(PIN_US_ECHO, HIGH, 30000UL);
    if (us > 0) best[ok++] = us / 58.0f;
    delay(30);
  }
  if (ok == 0) return NAN;
  // الوسيط لتقليل القراءات الشاذة
  if (ok == 3) {
    float a = best[0], b = best[1], c = best[2];
    return max(min(a, b), min(max(a, b), c));
  }
  return best[0];
}

static void bhBegin() {
  Wire.beginTransmission(I2C_BH1750_ADDR);
  if (Wire.endTransmission() != 0) { bhPresent = false; return; }
  Wire.beginTransmission(I2C_BH1750_ADDR); Wire.write(0x01); Wire.endTransmission(); // Power on
  Wire.beginTransmission(I2C_BH1750_ADDR); Wire.write(0x10); Wire.endTransmission(); // Continuous H-res
  bhPresent = true;
}

static float bhRead() {
  if (!bhPresent) return NAN;
  if (Wire.requestFrom((uint8_t)I2C_BH1750_ADDR, (uint8_t)2) != 2) return NAN;
  uint16_t raw = (Wire.read() << 8) | Wire.read();
  return raw / 1.2f;
}

float calcVPD(float t, float h) {
  if (isnan(t) || isnan(h)) return NAN;
  float svp = 0.6108f * expf(17.27f * t / (t + 237.3f));
  return svp * (1.0f - h / 100.0f);
}

// --------------------------- التهيئة والتحديث ---------------------------
void sensorsBegin() {
  analogReadResolution(12);
  analogSetAttenuation(ADC_11db);
  pinMode(PIN_US_TRIG, OUTPUT);
  pinMode(PIN_US_ECHO, INPUT);
  pinMode(PIN_FLOW, INPUT_PULLUP);
  attachInterrupt(digitalPinToInterrupt(PIN_FLOW), onFlowPulse, FALLING);
  dht.begin();
  ds18.begin();
  ds18.setWaitForConversion(false);
  ds18.requestTemperatures();
  bhBegin();
  histInit(histDay, HIST_DAY_N, 300);
  histInit(histWeek, HIST_WEEK_N, 1800);
}

// يُستدعى من الحلقة الرئيسية: يقسّم القراءات على فترات حتى لا يتعطل النظام
void sensorsLoop() {
  static uint32_t tFast = 0, tSlow = 0, tFlow = 0, tDs = 0;
  uint32_t now = millis();

  // التدفق كل ثانية
  if (now - tFlow >= 1000) {
    uint32_t dt = now - tFlow; tFlow = now;
    noInterrupts(); uint32_t p = flowPulses; flowPulses = 0; interrupts();
    float liters = p / max(1.0f, cfg.tank.flowPPL);
    rd.flowLpm = liters * 60000.0f / dt;
    rd.litersToday += liters;
  }

  // التربة + EC + pH + العوامة كل ثانيتين
  if (now - tFast >= 2000) {
    tFast = now;
    const uint8_t soilPins[NUM_ZONES] = {PIN_SOIL_1, PIN_SOIL_2, PIN_SOIL_3};
    for (int z = 0; z < NUM_ZONES; z++) {
      uint16_t raw = adcAvgRaw(soilPins[z]);
      rd.soilRaw[z] = raw;
      ZoneCfg& zc = cfg.zones[z];
      if (raw < 50 || raw > 4050) { rd.soil[z] = NAN; continue; }   // حساس مفصول/قصر
      float pct = 100.0f * ((float)zc.soilDry - raw) / ((float)zc.soilDry - zc.soilWet);
      rd.soil[z] = constrain(pct, 0.0f, 100.0f);
    }
    // EC (DFRobot DFR0300)
    float ecMv = adcAvgMv(PIN_EC);
    float tComp = rd.waterTOk ? rd.waterT : (isnan(rd.airT) ? 25.0f : rd.airT);
    if (ecMv < 5) { rd.ec = 0; rd.ecRaw = 0; }
    else {
      rd.ecRaw = ecMv / 164.0f;                       // 1000*mV/820/200
      rd.ec = rd.ecRaw * cfg.fert.ecK / (1.0f + 0.0185f * (tComp - 25.0f));
    }
    // pH (معايرة نقطتين 7 و 4)
    float phV = adcAvgMv(PIN_PH) / 1000.0f;
    rd.phV = phV;
    float denom = cfg.fert.ph7V - cfg.fert.ph4V;
    if (phV < 0.05f || fabsf(denom) < 0.05f) rd.ph = NAN;
    else rd.ph = constrain(7.0f + (phV - cfg.fert.ph7V) * (3.0f / denom), 0.0f, 14.0f);

    // العوامة على PCF8574: مفتوحة (1) = لا ماء. إذا تعذرت القراءة نعتبرها ناقصة للأمان
    if (cfg.tank.useFloat) {
      int fb = pcfReadBit(PCF_FLOAT);
      rd.lowWater = (fb != 0);
    } else {
      rd.lowWater = false;
    }
  }

  // DS18B20 غير حاجب
  if (now - tDs >= 1000) {
    tDs = now;
    float w = ds18.getTempCByIndex(0);
    rd.waterTOk = (w > -50 && w < 85);
    rd.waterT = rd.waterTOk ? w : NAN;
    ds18.requestTemperatures();
  }

  // الهواء + الإضاءة + الخزان كل 3 ثوانٍ
  if (now - tSlow >= 3000) {
    tSlow = now;
    float t = dht.readTemperature(), h = dht.readHumidity();
    rd.dhtOk = !(isnan(t) || isnan(h));
    if (rd.dhtOk) { rd.airT = t; rd.airH = h; }
    else { rd.airT = NAN; rd.airH = NAN; }
    rd.vpd = calcVPD(rd.airT, rd.airH);

    rd.lux = bhRead();
    rd.luxOk = !isnan(rd.lux);

    if (cfg.tank.ultrasonic) {
      float cm = readUltrasonicCm();
      rd.levelOk = !isnan(cm) && cm > 15;   // JSN-SR04T لا يقيس أقل من ~20سم
      rd.levelCm = cm;
      if (rd.levelOk) {
        float pct = 100.0f * (cfg.tank.emptyCm - cm) / (float)(cfg.tank.emptyCm - cfg.tank.fullCm);
        rd.level = constrain(pct, 0.0f, 100.0f);
      } else rd.level = NAN;
    } else { rd.level = NAN; rd.levelOk = false; }
  }

  // السجل التاريخي
  uint32_t sec = now / 1000;
  if (histDay.lastPush == 0 || sec - histDay.lastPush >= histDay.periodSec) {
    if (now > 15000) { histPush(histDay); histDay.lastPush = sec; }
  }
  if (histWeek.lastPush == 0 || sec - histWeek.lastPush >= histWeek.periodSec) {
    if (now > 15000) { histPush(histWeek); histWeek.lastPush = sec; }
  }
}

// هل مستوى الماء كافٍ لتشغيل المضخة؟
bool waterOkForPump() {
  if (rd.lowWater) return false;
  if (cfg.tank.ultrasonic && rd.levelOk && rd.level < cfg.tank.minForPump) return false;
  return true;
}
