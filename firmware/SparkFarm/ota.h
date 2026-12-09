// =====================================================================
//  تحديث البرنامج عن بعد (OTA عبر الإنترنت) من إصدارات GitHub
//  version.json: {"version":"1.3.0","url":"https://.../SparkFarm.ino.bin","md5":"...","notes":"..."}
//  - التحقق من هوية الخادم بجذور الشهادات (trust_bundle.h) ومن سلامة الملف بـ MD5
//  - يوقف الري وكل المشغّلات قبل التحديث، ثم يعيد التشغيل بالإصدار الجديد
// =====================================================================
#pragma once
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <Update.h>
#include <ArduinoJson.h>
#include "config.h"
#include "alerts.h"
#include "actuators.h"
#include "irrigation.h"
#include "trust_bundle.h"

enum OtaPhase : uint8_t { SOTA_IDLE, SOTA_CHECKING, SOTA_DOWNLOADING, SOTA_FAILED, SOTA_DONE };
const char* OTA_PHASE_NAMES[] = {"idle", "checking", "downloading", "failed", "done"};

struct OtaState {
  uint8_t phase = SOTA_IDLE;
  char    latest[16] = "";
  char    url[200] = "";
  char    md5[33] = "";
  char    notes[120] = "";
  uint8_t pct = 0;
  char    err[64] = "";
  bool    checkReq = false;
  bool    installReq = false;
};
OtaState ota;

// مقارنة الإصدارات x.y.z (موجب إذا a أحدث)
int versionCmp(const char* a, const char* b) {
  int x[3] = {0, 0, 0}, y[3] = {0, 0, 0};
  sscanf(a, "%d.%d.%d", &x[0], &x[1], &x[2]);
  sscanf(b, "%d.%d.%d", &y[0], &y[1], &y[2]);
  for (int i = 0; i < 3; i++) if (x[i] != y[i]) return x[i] - y[i];
  return 0;
}

bool otaUpdateAvailable() { return ota.latest[0] && versionCmp(ota.latest, FW_VERSION) > 0; }

static void otaFail(const char* why) {
  strlcpy(ota.err, why, sizeof(ota.err));
  ota.phase = SOTA_FAILED;
  raiseAlert(SEV_WARN, "فشل تحديث البرنامج: %s", why);
}

static void otaCheck() {
  ota.phase = SOTA_CHECKING; ota.err[0] = 0;
  WiFiClientSecure c; c.setCACert(TRUST_BUNDLE);
  HTTPClient h;
  h.setTimeout(10000);
  h.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  if (!h.begin(c, cfg.net.otaUrl)) { otaFail("رابط التحقق غير صالح"); return; }
  int code = h.GET();
  if (code != 200) { char b[32]; snprintf(b, sizeof(b), "التحقق HTTP %d", code); h.end(); otaFail(b); return; }
  JsonDocument d;
  DeserializationError e = deserializeJson(d, h.getStream());
  h.end();
  if (e) { otaFail("ملف الإصدار غير صالح"); return; }
  strlcpy(ota.latest, d["version"] | "", sizeof(ota.latest));
  strlcpy(ota.url, d["url"] | "", sizeof(ota.url));
  strlcpy(ota.md5, d["md5"] | "", sizeof(ota.md5));
  strlcpy(ota.notes, d["notes"] | "", sizeof(ota.notes));
  ota.phase = SOTA_IDLE;
  Serial.printf("[OTA] latest %s (current %s)\n", ota.latest, FW_VERSION);
}

static void otaInstall() {
  if (strncmp(ota.url, "https://", 8) != 0) { otaFail("الرابط يجب أن يبدأ بـ https"); return; }
  if (strlen(ota.md5) != 32) { otaFail("بصمة MD5 مفقودة"); return; }
  raiseAlert(SEV_INFO, "بدأ تحديث البرنامج إلى %s — إيقاف الأجهزة مؤقتاً", ota.latest[0] ? ota.latest : "?");
  irrigationStopAll("تحديث البرنامج");
  delay(2500);                    // وقت لإغلاق المحابس بعد المضخة
  allOff();
  ota.phase = SOTA_DOWNLOADING; ota.pct = 0;

  WiFiClientSecure c; c.setCACert(TRUST_BUNDLE);
  HTTPClient h;
  h.setTimeout(20000);
  h.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  if (!h.begin(c, ota.url)) { otaFail("تعذر فتح الرابط"); return; }
  int code = h.GET();
  if (code != 200) { char b[32]; snprintf(b, sizeof(b), "HTTP %d", code); h.end(); otaFail(b); return; }
  int len = h.getSize();
  if (len <= 0) { h.end(); otaFail("حجم الملف غير معروف"); return; }
  if (!Update.begin(len)) { h.end(); otaFail("لا توجد مساحة للتحديث"); return; }
  Update.setMD5(ota.md5);

  WiFiClient* s = h.getStreamPtr();
  uint8_t buf[1024];
  int done = 0;
  uint32_t lastData = millis();
  while (done < len) {
    size_t av = s->available();
    if (av) {
      int n = s->readBytes(buf, min(av, sizeof(buf)));
      if (n > 0) {
        if (Update.write(buf, n) != (size_t)n) { Update.abort(); h.end(); otaFail("خطأ كتابة"); return; }
        done += n; lastData = millis();
        ota.pct = (uint8_t)(100LL * done / len);
      }
    } else {
      if (!h.connected() || millis() - lastData > 20000) { Update.abort(); h.end(); otaFail("انقطع التنزيل"); return; }
      delay(5);
    }
  }
  h.end();
  if (!Update.end(true)) { otaFail(Update.hasError() ? "فشل التحقق من سلامة الملف (MD5)" : "فشل الإنهاء"); return; }
  ota.phase = SOTA_DONE; ota.pct = 100;
  raiseAlert(SEV_INFO, "اكتمل تحديث البرنامج — إعادة التشغيل");
  alertsSaveNow();
  delay(500);
  ESP.restart();
}

void otaLoop() {
  if (WiFi.status() != WL_CONNECTED) return;
  static uint32_t tAuto = 0;
  // فحص تلقائي مرة كل 24 ساعة (دون تثبيت)
  if (cfg.net.otaUrl[0] && (tAuto == 0 || millis() - tAuto > 86400000UL) && millis() > 60000) { tAuto = millis(); ota.checkReq = true; }
  if (ota.checkReq) { ota.checkReq = false; if (cfg.net.otaUrl[0]) otaCheck(); }
  if (ota.installReq) { ota.installReq = false; otaInstall(); }
}

void otaToJson(JsonObject o) {
  o["cur"] = FW_VERSION; o["latest"] = ota.latest; o["avail"] = otaUpdateAvailable();
  o["phase"] = OTA_PHASE_NAMES[ota.phase]; o["pct"] = ota.pct;
  if (ota.notes[0]) o["notes"] = ota.notes;
  if (ota.err[0]) o["err"] = ota.err;
}
