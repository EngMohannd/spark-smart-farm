// =====================================================================
//  الري حسب الطقس: توقعات Open-Meteo (مجانية بدون مفتاح) كل 3 ساعات
//  - تخطي ري القطاعات المكشوفة عند مطر متوقع اليوم
//  - معامل مدة الري من التبخر النتحي ET0 ودرجة الحرارة العظمى
//  إذا تعذر جلب التوقعات أو كانت أقدم من 12 ساعة يعمل الري كالمعتاد (معامل 1، بلا تخطٍ)
// =====================================================================
#pragma once
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include "config.h"
#include "alerts.h"
#include "trust_bundle.h"

struct WeatherState {
  bool     ok = false;
  uint32_t ts = 0;            // وقت آخر جلب ناجح (يونكس)
  uint32_t tsMs = 0;          // millis عند الجلب
  float    rain[2] = {NAN, NAN};   // مم اليوم وغداً
  float    prob[2] = {NAN, NAN};   // %
  float    tmax[2] = {NAN, NAN};
  float    et0[2]  = {NAN, NAN};
  char     err[48] = "";
};
WeatherState wx;
bool wxRefreshRequested = false;

static bool wxFresh() { return cfg.wx.en && wx.ok && millis() - wx.tsMs < 12UL * 3600000UL; }

// معامل مدة الري لليوم (1 = بلا تغيير)
float wxFactor() {
  if (!wxFresh()) return 1.0f;
  float f = 1.0f;
  if (cfg.wx.etAdjust && !isnan(wx.et0[0]) && cfg.wx.et0Ref > 0)
    f = constrain(wx.et0[0] / cfg.wx.et0Ref, 0.6f, 1.4f);
  if (!isnan(wx.tmax[0]) && wx.tmax[0] >= cfg.wx.heatT) f *= 1.0f + cfg.wx.heatBoost / 100.0f;
  return constrain(f, 0.5f, 1.6f);
}

// هل يُتخطى ري القطاع z اليوم بسبب المطر؟ (للقطاعات المكشوفة فقط)
bool wxSkipZone(int z) {
  if (!wxFresh() || !(cfg.wx.outdoor & (1 << z))) return false;
  return !isnan(wx.rain[0]) && wx.rain[0] >= cfg.wx.rainSkipMm && !isnan(wx.prob[0]) && wx.prob[0] >= cfg.wx.rainProb;
}

static void wxFetch() {
  WiFiClientSecure c;
  c.setCACert(TRUST_BUNDLE);
  HTTPClient h;
  h.setTimeout(8000);
  char url[256];
  snprintf(url, sizeof(url),
           "https://api.open-meteo.com/v1/forecast?latitude=%.3f&longitude=%.3f"
           "&daily=precipitation_sum,precipitation_probability_max,temperature_2m_max,et0_fao_evapotranspiration"
           "&timezone=auto&forecast_days=2",
           cfg.wx.lat, cfg.wx.lon);
  if (!h.begin(c, url)) { strlcpy(wx.err, "begin", sizeof(wx.err)); return; }
  int code = h.GET();
  if (code != 200) {
    snprintf(wx.err, sizeof(wx.err), "HTTP %d", code);
    h.end();
    return;
  }
  JsonDocument filter;
  JsonObject fd = filter["daily"].to<JsonObject>();
  fd["precipitation_sum"] = true; fd["precipitation_probability_max"] = true;
  fd["temperature_2m_max"] = true; fd["et0_fao_evapotranspiration"] = true;
  JsonDocument doc;
  DeserializationError e = deserializeJson(doc, h.getStream(), DeserializationOption::Filter(filter));
  h.end();
  if (e) { snprintf(wx.err, sizeof(wx.err), "JSON %s", e.c_str()); return; }
  JsonObject d = doc["daily"];
  for (int i = 0; i < 2; i++) {
    wx.rain[i] = d["precipitation_sum"][i] | NAN;
    wx.prob[i] = d["precipitation_probability_max"][i] | NAN;
    wx.tmax[i] = d["temperature_2m_max"][i] | NAN;
    wx.et0[i]  = d["et0_fao_evapotranspiration"][i] | NAN;
  }
  bool wasOk = wx.ok;
  wx.ok = true; wx.ts = nowUnix(); wx.tsMs = millis(); wx.err[0] = 0;
  Serial.printf("[WX] rain %.1fmm (%.0f%%) tmax %.1f et0 %.1f factor %.2f\n", wx.rain[0], wx.prob[0], wx.tmax[0], wx.et0[0], wxFactor());
  if (!wasOk) raiseAlert(SEV_INFO, "تم جلب توقعات الطقس: مطر %.1f مم، عظمى %.0f°م", wx.rain[0], wx.tmax[0]);
}

void weatherLoop() {
  static uint32_t t = 0;
  if (!cfg.wx.en || WiFi.status() != WL_CONNECTED) return;
  uint32_t period = wx.ok ? 3UL * 3600000UL : 600000UL;   // كل 3 ساعات، أو كل 10 دقائق حتى أول نجاح
  if (!wxRefreshRequested && t && millis() - t < period) return;
  wxRefreshRequested = false;
  t = millis();
  wxFetch();
}

void weatherToJson(JsonObject o) {
  o["en"] = cfg.wx.en; o["ok"] = wxFresh(); o["ts"] = wx.ts;
  if (wx.err[0]) o["err"] = wx.err;
  if (!wx.ok) return;
  JsonArray r = o["rain"].to<JsonArray>(), p = o["prob"].to<JsonArray>(), t = o["tmax"].to<JsonArray>(), e = o["et0"].to<JsonArray>();
  for (int i = 0; i < 2; i++) {
    r.add(isnan(wx.rain[i]) ? 0 : roundf(wx.rain[i] * 10) / 10.0);
    p.add(isnan(wx.prob[i]) ? 0 : roundf(wx.prob[i]));
    t.add(isnan(wx.tmax[i]) ? 0 : roundf(wx.tmax[i] * 10) / 10.0);
    e.add(isnan(wx.et0[i]) ? 0 : roundf(wx.et0[i] * 10) / 10.0);
  }
  o["factor"] = roundf(wxFactor() * 100) / 100.0;
  JsonArray sk = o["skip"].to<JsonArray>();
  for (int z = 0; z < NUM_ZONES; z++) sk.add(wxSkipZone(z));
}
