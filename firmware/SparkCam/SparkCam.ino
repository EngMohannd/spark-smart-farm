// =====================================================================
//  SPARK Cam — كاميرا مراقبة النباتات لمزرعة سبارك (ESP32-CAM من AI-Thinker)
//  - تصوّر النباتات في مواعيد يومية وعند الطلب، وتنشر آخر صورة عبر MQTT (للتطبيق من أي مكان) ومحلياً عبر HTTP
//  - تفحص الصورة تلقائياً بطبيب النبات (OpenRouter، نفس منطق smart-crop-doctor) وترسل إشعاراً عند الإصابة
//
//  اللوحة في Arduino: "AI Thinker ESP32-CAM" — PSRAM مفعّل — Partition: "Huge APP (3MB No OTA)"
//  المكتبات: WiFiManager (tzapu) · PubSubClient · ArduinoJson 7
//  الإعداد الأول: شبكة SPARK-CAM-xxxx (كلمة المرور spark1234) ← اختر WiFi واكتب معرّف المزرعة وبيانات MQTT
//
//  المواضيع (spark/{farmId}/cam/{camId}/...):
//    status (محتفظ) online/offline · meta (محتفظ) JSON · img (محتفظ) صورة JPEG · dx (محتفظ) تقرير التشخيص
//    cmd ← {"cmd":"capture"} | {"cmd":"diagnose"} | {"cmd":"config", ...}
// =====================================================================
#include <WiFi.h>
#include <WiFiManager.h>
#include <WiFiClientSecure.h>
#include <PubSubClient.h>
#include <HTTPClient.h>
#include <WebServer.h>
#include <Preferences.h>
#include <ArduinoJson.h>
#include <time.h>
#include "esp_camera.h"
#include "mbedtls/base64.h"
#include "trust_bundle.h"

#define CAM_FW "1.0.0"
#define AP_PASS "spark1234"
#define FLASH_LED 4

// ---------- أطراف كاميرا AI-Thinker ----------
#define PWDN_GPIO_NUM 32
#define RESET_GPIO_NUM -1
#define XCLK_GPIO_NUM 0
#define SIOD_GPIO_NUM 26
#define SIOC_GPIO_NUM 27
#define Y9_GPIO_NUM 35
#define Y8_GPIO_NUM 34
#define Y7_GPIO_NUM 39
#define Y6_GPIO_NUM 36
#define Y5_GPIO_NUM 21
#define Y4_GPIO_NUM 19
#define Y3_GPIO_NUM 18
#define Y2_GPIO_NUM 5
#define VSYNC_GPIO_NUM 25
#define HREF_GPIO_NUM 23
#define PCLK_GPIO_NUM 22

// ---------- الإعدادات (تُحفظ في NVS) ----------
struct CamCfg {
  String farmId = "", camId = "cam1", name = "كاميرا 1";
  String host = "", user = "", pass = "";
  uint16_t port = 8883;
  String apiKey = "", model = "openai/gpt-4o-mini", ntfy = "";
  String crop = "طماطم";
  uint8_t zone = 1;
  uint8_t times[2] = {9, 15};   // ساعات التصوير اليومية (255 = معطل)
  bool autoDx = false;          // فحص تلقائي بعد كل تصوير مجدول
  bool flash = false;
  uint8_t maxDxDay = 4;         // حد الفحوصات اليومية (للتكلفة)
  String tz = "EET-2EEST,M3.5.5/0,M10.5.5/1";
} cfg;

Preferences prefs;
WiFiManager wm;
WiFiClientSecure tls;
PubSubClient mqtt(tls);
WebServer http(80);

uint8_t* lastJpg = nullptr;   // آخر صورة (في PSRAM)
size_t lastLen = 0;
uint32_t lastShotTs = 0;
String lastDx = "";           // آخر تقرير JSON
uint32_t lastDxTs = 0;
uint8_t dxToday = 0;
int lastSchedKey = -1, dxDay = -1;
bool captureReq = false, dxReq = false, metaDirty = true;

String base() { return "spark/" + cfg.farmId + "/cam/" + cfg.camId + "/"; }
uint32_t nowUnix() { time_t t = time(nullptr); return t > 1700000000 ? (uint32_t)t : 0; }

void cfgLoad() {
  prefs.begin("cam", true);
  cfg.farmId = prefs.getString("farm", ""); cfg.camId = prefs.getString("cam", "cam1"); cfg.name = prefs.getString("name", "كاميرا 1");
  cfg.host = prefs.getString("host", ""); cfg.user = prefs.getString("user", ""); cfg.pass = prefs.getString("pass", "");
  cfg.port = prefs.getUShort("port", 8883);
  cfg.apiKey = prefs.getString("key", ""); cfg.model = prefs.getString("model", "openai/gpt-4o-mini"); cfg.ntfy = prefs.getString("ntfy", "");
  cfg.crop = prefs.getString("crop", "طماطم"); cfg.zone = prefs.getUChar("zone", 1);
  cfg.times[0] = prefs.getUChar("t0", 9); cfg.times[1] = prefs.getUChar("t1", 15);
  cfg.autoDx = prefs.getBool("auto", false); cfg.flash = prefs.getBool("flash", false); cfg.maxDxDay = prefs.getUChar("maxdx", 4);
  prefs.end();
}

void cfgSave() {
  prefs.begin("cam", false);
  prefs.putString("farm", cfg.farmId); prefs.putString("cam", cfg.camId); prefs.putString("name", cfg.name);
  prefs.putString("host", cfg.host); prefs.putString("user", cfg.user); prefs.putString("pass", cfg.pass);
  prefs.putUShort("port", cfg.port);
  prefs.putString("key", cfg.apiKey); prefs.putString("model", cfg.model); prefs.putString("ntfy", cfg.ntfy);
  prefs.putString("crop", cfg.crop); prefs.putUChar("zone", cfg.zone);
  prefs.putUChar("t0", cfg.times[0]); prefs.putUChar("t1", cfg.times[1]);
  prefs.putBool("auto", cfg.autoDx); prefs.putBool("flash", cfg.flash); prefs.putUChar("maxdx", cfg.maxDxDay);
  prefs.end();
}

// ------------------------------ الكاميرا ------------------------------
bool cameraBegin() {
  camera_config_t c = {};
  c.ledc_channel = LEDC_CHANNEL_0; c.ledc_timer = LEDC_TIMER_0;
  c.pin_d0 = Y2_GPIO_NUM; c.pin_d1 = Y3_GPIO_NUM; c.pin_d2 = Y4_GPIO_NUM; c.pin_d3 = Y5_GPIO_NUM;
  c.pin_d4 = Y6_GPIO_NUM; c.pin_d5 = Y7_GPIO_NUM; c.pin_d6 = Y8_GPIO_NUM; c.pin_d7 = Y9_GPIO_NUM;
  c.pin_xclk = XCLK_GPIO_NUM; c.pin_pclk = PCLK_GPIO_NUM; c.pin_vsync = VSYNC_GPIO_NUM; c.pin_href = HREF_GPIO_NUM;
  c.pin_sccb_sda = SIOD_GPIO_NUM; c.pin_sccb_scl = SIOC_GPIO_NUM; c.pin_pwdn = PWDN_GPIO_NUM; c.pin_reset = RESET_GPIO_NUM;
  c.xclk_freq_hz = 20000000;
  c.pixel_format = PIXFORMAT_JPEG;
  c.frame_size = FRAMESIZE_VGA;     // 640x480: واضح للتشخيص وصغير للإرسال (~30-60KB)
  c.jpeg_quality = 12;
  c.fb_count = 1;
  c.fb_location = CAMERA_FB_IN_PSRAM;
  c.grab_mode = CAMERA_GRAB_LATEST;
  return esp_camera_init(&c) == ESP_OK;
}

// نشر الصورة بالبث المباشر (بدون مخزن مؤقت بحجمها، فلا يحدّها حد 64KB في PubSubClient)
bool publishImage() {
  if (!mqtt.connected() || !lastLen) return false;
  if (!mqtt.beginPublish((base() + "img").c_str(), lastLen, true)) return false;
  size_t sent = 0;
  while (sent < lastLen) {
    size_t n = min<size_t>(4096, lastLen - sent);
    if (mqtt.write(lastJpg + sent, n) != n) break;
    sent += n;
  }
  bool ok = mqtt.endPublish() && sent == lastLen;
  if (!ok) Serial.println("[MQTT] تعذر نشر الصورة");
  return ok;
}

bool capture() {
  if (cfg.flash) { digitalWrite(FLASH_LED, HIGH); delay(150); }
  // نتخلص من إطار قديم ليتكيف التعريض
  camera_fb_t* fb = esp_camera_fb_get();
  if (fb) esp_camera_fb_return(fb);
  delay(100);
  fb = esp_camera_fb_get();
  if (cfg.flash) digitalWrite(FLASH_LED, LOW);
  if (!fb) { Serial.println("[CAM] فشل التصوير"); return false; }
  if (lastJpg) free(lastJpg);
  lastJpg = (uint8_t*)ps_malloc(fb->len);
  if (!lastJpg) { esp_camera_fb_return(fb); lastLen = 0; return false; }
  memcpy(lastJpg, fb->buf, fb->len);
  lastLen = fb->len;
  esp_camera_fb_return(fb);
  lastShotTs = nowUnix();
  Serial.printf("[CAM] صورة %u بايت\n", (unsigned)lastLen);
  publishImage();
  metaDirty = true;
  return true;
}

// ------------------------------ طبيب النبات ------------------------------
static const char* DX_PROMPT =
  "Diagnose the plant in the image. Crop: \"%s\" (Arabic). Fixed greenhouse camera, zone %d. "
  "Return ONLY one JSON object, Arabic text values: {\"disease_key\":\"<early_blight|late_blight|septoria|bacterial_spot|leaf_mold|"
  "target_spot|spider_mite|yellow_leaf_curl|mosaic|powdery_mildew|downy_mildew|blossom_end_rot|black_spot|healthy|other>\","
  "\"name_ar\":\"\",\"name_en\":\"\",\"scientific_name\":\"\",\"pathogen_type\":\"\",\"severity\":<0-3>,\"confidence\":<0-1>,"
  "\"affected_percent\":<0-100>,\"symptoms\":[\"\"],\"alternatives\":[{\"name_ar\":\"\",\"confidence\":0}],"
  "\"environment_analysis\":\"\",\"farm_actions\":[],\"treatment\":{\"immediate_steps\":[\"\"],"
  "\"chemical\":{\"active_ingredient\":\"\",\"trade_name\":\"\",\"dosage\":\"\",\"phi_days\":0,\"instructions\":\"\"},"
  "\"organic\":{\"active_ingredient\":\"\",\"trade_name\":\"\",\"dosage\":\"\",\"phi_days\":0,\"instructions\":\"\"},\"frequency\":\"\"},"
  "\"prevention\":[\"\"]}. If no plant is visible or the image is too dark, use disease_key other and confidence 0.";

void ntfy(const String& title, const String& msg) {
  if (!cfg.ntfy.length()) return;
  WiFiClientSecure c; c.setCACert(TRUST_BUNDLE);
  HTTPClient h; h.setTimeout(8000);
  if (!h.begin(c, "https://ntfy.sh/")) return;
  h.addHeader("Content-Type", "application/json");
  JsonDocument d;
  d["topic"] = cfg.ntfy; d["title"] = title; d["message"] = msg; d["priority"] = 4;
  d["tags"].to<JsonArray>().add("seedling");
  String b; serializeJson(d, b);
  h.POST(b); h.end();
}

bool diagnose() {
  if (!lastLen) return false;
  if (!cfg.apiKey.length()) { Serial.println("[DX] لا يوجد مفتاح"); return false; }
  struct tm ti;
  if (nowUnix() && getLocalTime(&ti, 0)) {
    if (ti.tm_yday != dxDay) { dxDay = ti.tm_yday; dxToday = 0; }
  }
  if (dxToday >= cfg.maxDxDay) { Serial.println("[DX] بلغ حد اليوم"); return false; }

  // بناء الطلب في PSRAM: النص + الصورة base64
  size_t b64len = 0;
  mbedtls_base64_encode(nullptr, 0, &b64len, lastJpg, lastLen);
  char prompt[1400];
  snprintf(prompt, sizeof(prompt), DX_PROMPT, cfg.crop.c_str(), cfg.zone);
  JsonDocument pj; pj.set(prompt);
  String promptJson; serializeJson(pj, promptJson);   // نص مُهرّب للـ JSON
  String head = "{\"model\":\"" + cfg.model + "\",\"temperature\":0.2,\"max_tokens\":1200,\"response_format\":{\"type\":\"json_object\"},"
                "\"messages\":[{\"role\":\"system\",\"content\":\"You are an expert plant pathologist. Answer only with JSON, Arabic values.\"},"
                "{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":" + promptJson + "},"
                "{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:image/jpeg;base64,";
  const char* tail = "\"}}]}]}";
  size_t total = head.length() + b64len + strlen(tail);
  uint8_t* body = (uint8_t*)ps_malloc(total + 1);
  if (!body) return false;
  memcpy(body, head.c_str(), head.length());
  size_t w = 0;
  mbedtls_base64_encode(body + head.length(), b64len + 1, &w, lastJpg, lastLen);
  memcpy(body + head.length() + w, tail, strlen(tail));
  total = head.length() + w + strlen(tail);

  WiFiClientSecure c; c.setCACert(TRUST_BUNDLE);
  HTTPClient h; h.setTimeout(60000);
  bool ok = false;
  if (h.begin(c, "https://openrouter.ai/api/v1/chat/completions")) {
    h.addHeader("Content-Type", "application/json");
    h.addHeader("Authorization", "Bearer " + cfg.apiKey);
    h.addHeader("X-Title", "Spark Smart Farm - Cam");
    int code = h.POST(body, total);
    if (code == 200) {
      JsonDocument filter; filter["choices"][0]["message"]["content"] = true;
      JsonDocument resp;
      if (!deserializeJson(resp, h.getStream(), DeserializationOption::Filter(filter))) {
        String content = resp["choices"][0]["message"]["content"] | "";
        int a = content.indexOf('{'), b = content.lastIndexOf('}');
        JsonDocument dx;
        if (a >= 0 && b > a && !deserializeJson(dx, content.substring(a, b + 1))) {
          dx["ts"] = nowUnix(); dx["cam"] = cfg.camId; dx["zone"] = cfg.zone; dx["crop"] = cfg.crop; dx["model"] = cfg.model;
          lastDx = ""; serializeJson(dx, lastDx);
          lastDxTs = nowUnix();
          dxToday++;
          ok = true;
          if (mqtt.connected()) mqtt.publish((base() + "dx").c_str(), lastDx.c_str(), true);
          int sev = dx["severity"] | 0;
          String key = dx["disease_key"] | "other";
          float conf = dx["confidence"] | 0.0f;
          if (sev >= 2 && key != "healthy" && conf >= 0.5f) {
            String m = cfg.name + ": " + String(dx["name_ar"] | "إصابة") + " (" + String((int)(conf * 100)) + "%) — افتح التطبيق للعلاج";
            ntfy("طبيب النبات — " + cfg.name, m);
            if (mqtt.connected()) mqtt.publish((base() + "alert").c_str(), m.c_str(), false);
          }
        }
      }
    } else {
      Serial.printf("[DX] HTTP %d\n", code);
    }
    h.end();
  }
  free(body);
  metaDirty = true;
  return ok;
}

// ------------------------------ MQTT ------------------------------
void publishMeta() {
  if (!mqtt.connected()) return;
  JsonDocument d;
  d["cam"] = cfg.camId; d["name"] = cfg.name; d["fw"] = CAM_FW; d["ip"] = WiFi.localIP().toString(); d["rssi"] = WiFi.RSSI();
  d["ts"] = lastShotTs; d["size"] = lastLen; d["zone"] = cfg.zone; d["crop"] = cfg.crop;
  d["auto"] = cfg.autoDx; d["flash"] = cfg.flash; d["key"] = cfg.apiKey.length() > 0; d["model"] = cfg.model;
  d["dxTs"] = lastDxTs; d["dxToday"] = dxToday; d["maxDx"] = cfg.maxDxDay;
  JsonArray t = d["times"].to<JsonArray>(); t.add(cfg.times[0]); t.add(cfg.times[1]);
  String s; serializeJson(d, s);
  mqtt.publish((base() + "meta").c_str(), s.c_str(), true);
  metaDirty = false;
}

void onMsg(char* topic, byte* payload, unsigned int len) {
  JsonDocument in;
  if (deserializeJson(in, (const char*)payload, len)) return;
  String c = in["cmd"] | "";
  if (c == "capture") captureReq = true;
  else if (c == "diagnose") { if (!lastLen) captureReq = true; dxReq = true; }
  else if (c == "config") {
    if (in["name"].is<const char*>()) cfg.name = in["name"].as<const char*>();
    if (in["crop"].is<const char*>()) cfg.crop = in["crop"].as<const char*>();
    if (in["zone"].is<int>()) cfg.zone = constrain(in["zone"].as<int>(), 1, 3);
    if (in["times"].is<JsonArray>()) for (int i = 0; i < 2; i++) cfg.times[i] = in["times"][i] | 255;
    if (in["auto"].is<bool>()) cfg.autoDx = in["auto"];
    if (in["flash"].is<bool>()) cfg.flash = in["flash"];
    if (in["maxDx"].is<int>()) cfg.maxDxDay = constrain(in["maxDx"].as<int>(), 0, 12);
    if (in["key"].is<const char*>()) cfg.apiKey = in["key"].as<const char*>();
    if (in["model"].is<const char*>()) cfg.model = in["model"].as<const char*>();
    if (in["ntfy"].is<const char*>()) cfg.ntfy = in["ntfy"].as<const char*>();
    cfgSave();
    metaDirty = true;
  }
}

void mqttLoop() {
  static uint32_t lastTry = 0;
  if (!cfg.host.length() || !cfg.farmId.length() || WiFi.status() != WL_CONNECTED) return;
  if (!mqtt.connected()) {
    if (millis() - lastTry < 10000) return;
    lastTry = millis();
    String cid = "cam-" + cfg.farmId + "-" + cfg.camId + "-" + String((uint32_t)esp_random(), HEX);
    String will = base() + "status";
    if (mqtt.connect(cid.c_str(), cfg.user.c_str(), cfg.pass.c_str(), will.c_str(), 1, true, "offline")) {
      mqtt.publish(will.c_str(), "online", true);
      mqtt.subscribe((base() + "cmd").c_str());
      metaDirty = true;
      publishImage();
      Serial.println("[MQTT] متصل");
    }
    return;
  }
  mqtt.loop();
  if (metaDirty) publishMeta();
}

// ------------------------------ HTTP المحلي ------------------------------
void httpBegin() {
  http.on("/", []() {
    String p = "<!doctype html><html dir=rtl><meta name=viewport content='width=device-width'><meta charset=utf-8>"
               "<title>SPARK Cam</title><body style='font-family:sans-serif;text-align:center;background:#f4f7f5'>"
               "<h2>" + cfg.name + "</h2><img id=i src='/latest.jpg' style='max-width:100%;border-radius:12px'>"
               "<p><button onclick=\"fetch('/capture').then(()=>{i.src='/latest.jpg?'+Date.now()})\">التقاط صورة</button></p>"
               "<p>المزرعة: " + cfg.farmId + " · المعرّف: " + cfg.camId + "</p></body></html>";
    http.send(200, "text/html; charset=utf-8", p);
  });
  http.on("/latest.jpg", []() {
    if (!lastLen) { http.send(404, "text/plain", "no image"); return; }
    http.setContentLength(lastLen);
    http.send(200, "image/jpeg", "");
    http.client().write(lastJpg, lastLen);
  });
  http.on("/capture", []() { bool ok = capture(); http.send(ok ? 200 : 500, "text/plain", ok ? "ok" : "fail"); });
  http.on("/diagnose", []() {   // يبدأ الفحص في الحلقة الرئيسية (يستغرق 10-30 ثانية)
    if (!lastLen) captureReq = true;
    dxReq = true;
    http.sendHeader("Access-Control-Allow-Origin", "*");
    http.send(200, "text/plain", cfg.apiKey.length() ? "started" : "no key");
  });
  http.on("/meta", []() {
    JsonDocument d;
    d["cam"] = cfg.camId; d["name"] = cfg.name; d["ts"] = lastShotTs; d["zone"] = cfg.zone; d["crop"] = cfg.crop; d["dxTs"] = lastDxTs;
    String s; serializeJson(d, s);
    http.sendHeader("Access-Control-Allow-Origin", "*");
    http.send(200, "application/json", s);
  });
  http.on("/dx", []() {
    http.sendHeader("Access-Control-Allow-Origin", "*");
    http.send(lastDx.length() ? 200 : 404, "application/json", lastDx.length() ? lastDx : String("{}"));
  });
  http.begin();
}

// ------------------------------ الإعداد والحلقة ------------------------------
void setup() {
  Serial.begin(115200);
  pinMode(FLASH_LED, OUTPUT); digitalWrite(FLASH_LED, LOW);
  cfgLoad();
  if (!psramFound()) Serial.println("[CAM] تحذير: لا يوجد PSRAM");
  if (!cameraBegin()) { Serial.println("[CAM] فشل تشغيل الكاميرا — إعادة التشغيل"); delay(3000); ESP.restart(); }

  // بوابة الإعداد: معرّف المزرعة واسم الكاميرا وبيانات MQTT
  WiFiManagerParameter pFarm("farm", "معرّف المزرعة (Device ID لوحدة التحكم)", cfg.farmId.c_str(), 31);
  WiFiManagerParameter pCam("cam", "معرّف الكاميرا (cam1, cam2...)", cfg.camId.c_str(), 15);
  WiFiManagerParameter pName("name", "اسم الكاميرا", cfg.name.c_str(), 31);
  WiFiManagerParameter pHost("host", "خادم MQTT", cfg.host.c_str(), 63);
  char portS[6]; snprintf(portS, sizeof(portS), "%u", cfg.port);
  WiFiManagerParameter pPort("port", "منفذ MQTT", portS, 5);
  WiFiManagerParameter pUser("user", "اسم مستخدم MQTT", cfg.user.c_str(), 39);
  WiFiManagerParameter pPass("pass", "كلمة مرور MQTT", cfg.pass.c_str(), 63);
  for (auto* p : {&pFarm, &pCam, &pName, &pHost, &pPort, &pUser, &pPass}) wm.addParameter(p);
  wm.setConfigPortalTimeout(180);
  uint8_t mac[6]; WiFi.macAddress(mac);
  char ap[24]; snprintf(ap, sizeof(ap), "SPARK-CAM-%02X%02X", mac[4], mac[5]);
  bool ok = wm.autoConnect(ap, AP_PASS);
  if (strlen(pFarm.getValue())) {
    cfg.farmId = pFarm.getValue(); cfg.camId = pCam.getValue(); cfg.name = pName.getValue();
    cfg.host = pHost.getValue(); cfg.port = atoi(pPort.getValue()); cfg.user = pUser.getValue(); cfg.pass = pPass.getValue();
    if (!cfg.port) cfg.port = 8883;
    cfgSave();
  }
  if (!ok) Serial.println("[WiFi] لم يتصل — تعمل الكاميرا محلياً فقط");

  configTzTime(cfg.tz.c_str(), "pool.ntp.org", "time.google.com");
  tls.setCACert(TRUST_BUNDLE);
  mqtt.setServer(cfg.host.c_str(), cfg.port);
  mqtt.setBufferSize(8192);         // للأوامر وتقرير التشخيص؛ الصورة تُبث مباشرة
  mqtt.setCallback(onMsg);
  httpBegin();
  captureReq = true;   // صورة أولى عند التشغيل
  Serial.printf("[CAM] جاهزة: %s/%s  IP=%s\n", cfg.farmId.c_str(), cfg.camId.c_str(), WiFi.localIP().toString().c_str());
}

void loop() {
  http.handleClient();
  mqttLoop();

  // المواعيد اليومية
  struct tm ti;
  if (nowUnix() && getLocalTime(&ti, 0) && ti.tm_min == 0) {
    int key = ti.tm_yday * 24 + ti.tm_hour;
    for (int i = 0; i < 2; i++) {
      if (cfg.times[i] == ti.tm_hour && key != lastSchedKey) {
        lastSchedKey = key;
        captureReq = true;
        if (cfg.autoDx) dxReq = true;
      }
    }
  }
  if (captureReq) { captureReq = false; capture(); }
  if (dxReq) { dxReq = false; diagnose(); }

  // إعادة الاتصال بالشبكة إذا انقطعت طويلاً
  static uint32_t lostAt = 0;
  if (WiFi.status() != WL_CONNECTED) {
    if (!lostAt) lostAt = millis();
    if (millis() - lostAt > 600000) ESP.restart();
  } else lostAt = 0;
  delay(5);
}
