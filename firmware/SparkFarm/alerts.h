// =====================================================================
//  التنبيهات: سجل دائري لآخر 30 حدثاً + منع التكرار + إرسال للجوال
// =====================================================================
#pragma once
#include <time.h>
#include <ArduinoJson.h>
#include <LittleFS.h>

enum Severity : uint8_t { SEV_INFO = 0, SEV_WARN = 1, SEV_CRIT = 2 };

struct Alert {
  uint32_t id;
  uint8_t  sev;
  uint32_t ts;        // وقت يونكس (0 إذا لم يُضبط الوقت بعد)
  uint32_t upSec;     // زمن التشغيل عند الحدث
  char     msg[120];
};

#define ALERT_N 30
Alert    alertBuf[ALERT_N];
uint16_t alertHead = 0, alertCount = 0;
uint32_t alertSeq = 0;
uint32_t buzzerUntil = 0;
bool     alertsDirty = false;

uint32_t nowUnix() {
  time_t t = time(nullptr);
  return (t > 1700000000) ? (uint32_t)t : 0;
}

void raiseAlert(Severity sev, const char* fmt, ...) {
  Alert& a = alertBuf[alertHead];
  va_list ap; va_start(ap, fmt);
  vsnprintf(a.msg, sizeof(a.msg), fmt, ap);
  va_end(ap);
  a.id = ++alertSeq;
  a.sev = sev;
  a.ts = nowUnix();
  a.upSec = millis() / 1000;
  alertHead = (alertHead + 1) % ALERT_N;
  if (alertCount < ALERT_N) alertCount++;
  Serial.printf("[ALERT %d] %s\n", sev, a.msg);
  if (sev == SEV_CRIT) buzzerUntil = millis() + 10000;
  alertsDirty = true;
}

// ---------- حفظ السجل في الفلاش حتى لا يضيع عند انقطاع الكهرباء ----------
#define ALERTS_PATH "/alerts.bin"
struct AlertsFile { uint16_t head, count; uint32_t seq; Alert buf[ALERT_N]; };
static AlertsFile alertsFileBuf;   // مخزن واحد مشترك للتحميل والحفظ (يوفر الذاكرة)

void alertsLoad() {
  File f = LittleFS.open(ALERTS_PATH, "r");
  if (!f) return;
  AlertsFile& af = alertsFileBuf;
  if (f.size() == sizeof(af) && f.read((uint8_t*)&af, sizeof(af)) == sizeof(af) && af.head < ALERT_N && af.count <= ALERT_N) {
    memcpy(alertBuf, af.buf, sizeof(alertBuf));
    alertHead = af.head; alertCount = af.count; alertSeq = af.seq;
  }
  f.close();
}

// يحفظ مرة كل دقيقة على الأكثر إذا وُجدت تنبيهات جديدة (لتقليل تآكل الفلاش)
void alertsSaveNow() {
  alertsDirty = false;
  AlertsFile& af = alertsFileBuf;
  af.head = alertHead; af.count = alertCount; af.seq = alertSeq;
  memcpy(af.buf, alertBuf, sizeof(alertBuf));
  File f = LittleFS.open(ALERTS_PATH, "w");
  if (!f) return;
  f.write((const uint8_t*)&af, sizeof(af));
  f.close();
}

void alertsPersistLoop() {
  static uint32_t t = 0;
  if (!alertsDirty || millis() - t < 60000) return;
  t = millis();
  alertsSaveNow();
}

// تنبيه مرتبط بحالة: يُطلق عند بداية الحالة فقط، ويعاد كل 'repeatMin' دقيقة إن استمرت
struct CondAlert {
  bool     active = false;
  uint32_t lastRaise = 0;
};

void condAlert(CondAlert& c, bool cond, Severity sev, uint32_t repeatMin, const char* msg) {
  uint32_t now = millis();
  if (cond) {
    if (!c.active || (repeatMin && now - c.lastRaise > repeatMin * 60000UL)) {
      raiseAlert(sev, "%s", msg);
      c.lastRaise = now;
    }
    c.active = true;
  } else {
    c.active = false;
  }
}

void alertToJson(const Alert& a, JsonObject o) {
  o["id"] = a.id; o["sev"] = a.sev; o["ts"] = a.ts; o["up"] = a.upSec; o["msg"] = a.msg;
}

// الأحدث أولاً
void alertsToJson(JsonArray arr, uint8_t maxN = ALERT_N) {
  for (uint16_t i = 0; i < alertCount && i < maxN; i++) {
    const Alert& a = alertBuf[(alertHead + ALERT_N - 1 - i) % ALERT_N];
    alertToJson(a, arr.add<JsonObject>());
  }
}

const Alert* alertById(uint32_t id) {
  for (uint16_t i = 0; i < alertCount; i++) {
    const Alert& a = alertBuf[(alertHead + ALERT_N - 1 - i) % ALERT_N];
    if (a.id == id) return &a;
  }
  return nullptr;
}
