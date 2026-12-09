// =====================================================================
//  السجل اليومي: استهلاك الماء والسماد وتشغيل الأجهزة والطاقة لآخر 31 يوماً
//  يُحفظ في LittleFS كل ساعة وعند نهاية اليوم، ويُستخدم لتقارير التكلفة في التطبيق
// =====================================================================
#pragma once
#include <LittleFS.h>
#include <time.h>
#include "config.h"
#include "sensors.h"
#include "actuators.h"
#include "irrigation.h"
#include "fertigation.h"
#include "power.h"

#define DAYLOG_N    31
#define DAYLOG_PATH "/daylog.bin"
#define DAYLOG_VER  1

struct DayRec {
  uint32_t day = 0;                 // YYYYMMDD
  float    liters = 0;
  float    zl[NUM_ZONES] = {0, 0, 0};  // لترات كل قطاع
  float    ml[3] = {0, 0, 0};       // سماد A، B، خافض pH
  uint32_t pumpS = 0, fanS = 0, lightS = 0, mistS = 0;   // ثواني التشغيل
  float    whIn = 0, whOut = 0;
  float    tMin = NAN, tMax = NAN;
  uint16_t runs = 0;                // عدد دورات الري
};

struct DayLogFile {
  uint8_t ver = DAYLOG_VER;
  uint8_t head = 0, count = 0;
  DayRec  rec[DAYLOG_N];
  DayRec  today;
};

static DayLogFile dl;
static float dlPrevLit = 0, dlPrevMl[3] = {0, 0, 0}, dlPrevWhIn = 0, dlPrevWhOut = 0;
static int   dlPrevZone = -1;

static uint32_t dayKey() {
  struct tm ti;
  if (!nowUnix() || !getLocalTime(&ti, 0)) return 0;
  return (ti.tm_year + 1900) * 10000 + (ti.tm_mon + 1) * 100 + ti.tm_mday;
}

static void daylogSave() {
  File f = LittleFS.open(DAYLOG_PATH, "w");
  if (!f) return;
  f.write((const uint8_t*)&dl, sizeof(dl));
  f.close();
}

void daylogBegin() {
  File f = LittleFS.open(DAYLOG_PATH, "r");
  if (f && f.size() == sizeof(dl)) {
    f.read((uint8_t*)&dl, sizeof(dl));
    if (dl.ver != DAYLOG_VER || dl.head >= DAYLOG_N || dl.count > DAYLOG_N) dl = DayLogFile();
  }
  if (f) f.close();
}

// تُستدعى عند تغير اليوم وقبل تصفير العدادات اليومية
void daylogRollover() {
  if (dl.today.day) {
    dl.rec[dl.head] = dl.today;
    dl.head = (dl.head + 1) % DAYLOG_N;
    if (dl.count < DAYLOG_N) dl.count++;
  }
  dl.today = DayRec();
  dl.today.day = dayKey();
  // نبدأ من القيم الحالية: العدادات اليومية قد لا تكون صُفّرت بعد، فلا ننقل استهلاك أمس لليوم الجديد
  dlPrevLit = rd.litersToday; dlPrevWhIn = pw.whIn; dlPrevWhOut = pw.whOut;
  for (int i = 0; i < 3; i++) dlPrevMl[i] = dose[i].mlToday;
  daylogSave();
}

void daylogLoop() {
  static uint32_t t = 0, tSave = 0;
  static uint32_t msAcc[4] = {0, 0, 0, 0};   // بقايا الملي ثانية لكل جهاز
  uint32_t now = millis();
  if (now - t < 1000) return;
  uint32_t dtMs = t ? now - t : 0;
  t = now;
  uint32_t key = dayKey();
  if (!key) return;
  if (dl.today.day == 0) dl.today.day = key;
  if (dl.today.day != key) {
    // يوم جديد بعد إعادة تشغيل طويلة: احفظ اليوم السابق
    if (dl.today.day < key) {
      daylogRollover();
    } else {   // الساعة رجعت للخلف: نبدأ يوماً جديداً
      dl.today = DayRec();
      dl.today.day = key;
    }
  }
  DayRec& d = dl.today;

  // الماء: فرق عدّاد اليوم (يتصفر عند إعادة التشغيل أو منتصف الليل)
  float lit = rd.litersToday;
  if (lit < dlPrevLit) dlPrevLit = 0;
  float dL = lit - dlPrevLit; dlPrevLit = lit;
  d.liters += dL;
  if (activeZone >= 0 && activeZone < NUM_ZONES) d.zl[activeZone] += dL;
  if (activeZone >= 0 && activeZone != dlPrevZone) d.runs++;
  dlPrevZone = activeZone;

  for (int i = 0; i < 3; i++) {
    float m = dose[i].mlToday;
    if (m < dlPrevMl[i]) dlPrevMl[i] = 0;
    d.ml[i] += m - dlPrevMl[i]; dlPrevMl[i] = m;
  }
  if (pw.whIn < dlPrevWhIn) dlPrevWhIn = 0;
  if (pw.whOut < dlPrevWhOut) dlPrevWhOut = 0;
  d.whIn += pw.whIn - dlPrevWhIn; dlPrevWhIn = pw.whIn;
  d.whOut += pw.whOut - dlPrevWhOut; dlPrevWhOut = pw.whOut;

  const ActId ids[4] = {A_PUMP, A_FAN, A_LIGHT, A_MIST};
  uint32_t* secs[4] = {&d.pumpS, &d.fanS, &d.lightS, &d.mistS};
  for (int i = 0; i < 4; i++) {
    if (!acts[ids[i]].on) continue;
    msAcc[i] += dtMs;
    *secs[i] += msAcc[i] / 1000;
    msAcc[i] %= 1000;
  }
  if (!isnan(rd.airT)) {
    if (isnan(d.tMin) || rd.airT < d.tMin) d.tMin = rd.airT;
    if (isnan(d.tMax) || rd.airT > d.tMax) d.tMax = rd.airT;
  }
  if (now - tSave >= 3600000UL) { tSave = now; daylogSave(); }
}

static void dayToJson(const DayRec& d, JsonObject o) {
  o["d"] = d.day;
  o["l"] = roundf(d.liters * 10) / 10.0;
  JsonArray z = o["z"].to<JsonArray>();
  for (int i = 0; i < NUM_ZONES; i++) z.add(roundf(d.zl[i] * 10) / 10.0);
  JsonArray m = o["ml"].to<JsonArray>();
  for (int i = 0; i < 3; i++) m.add(roundf(d.ml[i] * 10) / 10.0);
  o["pump"] = d.pumpS; o["fan"] = d.fanS; o["light"] = d.lightS; o["mist"] = d.mistS;
  o["whIn"] = roundf(d.whIn); o["whOut"] = roundf(d.whOut);
  if (!isnan(d.tMin)) { o["tMin"] = roundf(d.tMin * 10) / 10.0; o["tMax"] = roundf(d.tMax * 10) / 10.0; }
  o["runs"] = d.runs;
}

// الأقدم أولاً، واليوم الحالي في النهاية
void daylogToJson(JsonArray arr, int days) {
  int n = min<int>(days, dl.count);
  for (int i = n - 1; i >= 0; i--) {
    const DayRec& d = dl.rec[(dl.head + DAYLOG_N - 1 - i) % DAYLOG_N];
    dayToJson(d, arr.add<JsonObject>());
  }
  if (dl.today.day) dayToJson(dl.today, arr.add<JsonObject>());
}
