// =====================================================================
//  الاتصال: WiFi (بوابة إعداد) + نقطة وصول احتياطية + MQTT/TLS للتحكم من أي مكان
//  + خادم HTTP محلي + mDNS + تحديث لاسلكي OTA + إشعارات الجوال (ntfy)
// =====================================================================
#pragma once
#include <WiFi.h>
#include <WiFiManager.h>        // tzapu/WiFiManager
#include <PubSubClient.h>       // knolleary/PubSubClient
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ESPmDNS.h>
#include <ArduinoOTA.h>
#include <WebServer.h>
#include "config.h"
#include "alerts.h"
#include "commands.h"
#include "ca_cert.h"
#include "web.h"

#define MQTT_TLS_INSECURE 0          // 1 = تشفير بدون التحقق من شهادة الخادم
#define AP_PASS          "spark1234"  // كلمة مرور نقطة الوصول وبوابة الإعداد
#define MDNS_NAME        "spark-farm"

WiFiClient       plainClient;
WiFiClientSecure tlsClient;
PubSubClient     mqtt;
WebServer        http(80);
WiFiManager      wm;

String   topicBase;
char     apName[32];
bool     apFallback = false;
uint32_t staLostAt = 0, staUpAt = 0, lastMqttTry = 0, lastStatePub = 0;
uint32_t lastAlertPub = 0;
uint8_t  mqttFails = 0;
bool     paramsSaved = false;

// حقول إضافية في بوابة الإعداد (تظهر مع اختيار شبكة WiFi)
char portBuf[6];
WiFiManagerParameter pFarm("farm", "اسم المزرعة", "", 31);
WiFiManagerParameter pHost("host", "خادم MQTT (مثال: xxxx.s1.eu.hivemq.cloud) — اتركه فارغاً للتحكم المحلي فقط", "", 63);
WiFiManagerParameter pPort("port", "منفذ MQTT", "8883", 5);
WiFiManagerParameter pUser("user", "اسم مستخدم MQTT", "", 39);
WiFiManagerParameter pPass("pass", "كلمة مرور MQTT", "", 63);
WiFiManagerParameter pToken("token", "مفتاح التحكم المحلي (API Token)", "", 32);

String lastNetSig;
String netSignature() {
  return String(cfg.net.deviceId) + "|" + cfg.net.mqttHost + "|" + cfg.net.mqttPort + "|" +
         cfg.net.mqttUser + "|" + cfg.net.mqttPass + "|" + (cfg.net.mqttTls ? "1" : "0");
}

bool wifiUp() { return WiFi.status() == WL_CONNECTED; }
bool mqttUp() { return mqtt.connected(); }

// ------------------------------ MQTT ------------------------------
void publishJson(const String& topic, JsonDocument& doc, bool retained) {
  if (!mqtt.connected()) return;
  size_t n = measureJson(doc);
  if (n + topic.length() + 16 > (size_t)mqtt.getBufferSize()) {
    Serial.printf("[MQTT] الرسالة كبيرة (%u بايت) على %s\n", n, topic.c_str());
    return;
  }
  mqtt.beginPublish(topic.c_str(), n, retained);
  serializeJson(doc, mqtt);
  mqtt.endPublish();
}

void publishState() {
  JsonDocument doc;
  stateToJson(doc.to<JsonObject>());
  publishJson(topicBase + "state", doc, true);
  lastStatePub = millis();
  actsDirty = false;
}

void publishConfig() {
  JsonDocument doc;
  configToJson(doc.to<JsonObject>(), false);
  publishJson(topicBase + "config", doc, true);
}

void publishAlertList() {
  JsonDocument doc;
  alertsToJson(doc.to<JsonArray>(), 20);
  publishJson(topicBase + "alerts", doc, true);
}

void onMqttMessage(char* topic, byte* payload, unsigned int len) {
  JsonDocument in;
  // التحويل إلى const char* يجبر المكتبة على النسخ (المخزن المؤقت سيُعاد استخدامه للرد)
  if (deserializeJson(in, (const char*)payload, len)) return;
  JsonDocument out;
  const char* who;
  int role = roleForToken(in["tok"] | "", true, &who);
  handleCommand(in.as<JsonVariantConst>(), out.to<JsonObject>(), role, who);
  publishJson(topicBase + "resp", out, false);
  if (configChanged) publishConfig();
  publishState();
}

void mqttSetup() {
  topicBase = String("spark/") + cfg.net.deviceId + "/";
  mqtt.setServer(cfg.net.mqttHost, cfg.net.mqttPort);
  if (cfg.net.mqttTls) {
#if MQTT_TLS_INSECURE
    tlsClient.setInsecure();
#else
    tlsClient.setCACert(ROOT_CA);
#endif
    mqtt.setClient(tlsClient);
  } else {
    mqtt.setClient(plainClient);
  }
  mqtt.setBufferSize(8192);
  mqtt.setKeepAlive(30);
  mqtt.setSocketTimeout(10);
  mqtt.setCallback(onMqttMessage);
}

void mqttConnect() {
  if (!cfg.net.mqttHost[0]) return;
  String cid = String(cfg.net.deviceId) + "-" + String((uint32_t)esp_random(), HEX);
  String will = topicBase + "status";
  const char* u = cfg.net.mqttUser[0] ? cfg.net.mqttUser : nullptr;
  const char* p = cfg.net.mqttPass[0] ? cfg.net.mqttPass : nullptr;
  Serial.printf("[MQTT] الاتصال بـ %s:%u ...\n", cfg.net.mqttHost, cfg.net.mqttPort);
  if (mqtt.connect(cid.c_str(), u, p, will.c_str(), 1, true, "offline")) {
    mqttFails = 0;
    mqtt.publish(will.c_str(), "online", true);
    mqtt.subscribe((topicBase + "cmd").c_str(), 1);
    publishConfig();
    publishAlertList();
    publishState();
    Serial.println("[MQTT] متصل");
  } else {
    mqttFails++;
    Serial.printf("[MQTT] فشل (rc=%d)\n", mqtt.state());
  }
}

// ------------------------- إشعارات الجوال ntfy -------------------------
bool ntfySend(const Alert& a) {
  if (!cfg.net.ntfyTopic[0]) return true;   // غير مفعّل = لا شيء معلق
  if (!wifiUp()) return false;
  WiFiClientSecure c;
  c.setCACert(ROOT_CA);
  HTTPClient h;
  h.setTimeout(5000);
  if (!h.begin(c, "https://ntfy.sh/")) return false;
  h.addHeader("Content-Type", "application/json");
  JsonDocument d;
  d["topic"] = cfg.net.ntfyTopic;
  d["title"] = String(cfg.net.farmName) + (a.sev == SEV_CRIT ? " — تنبيه حرج" : " — تنبيه");
  d["message"] = a.msg;
  d["priority"] = a.sev == SEV_CRIT ? 5 : 3;
  d["tags"].to<JsonArray>().add(a.sev == SEV_CRIT ? "rotating_light" : "warning");
  String body; serializeJson(d, body);
  int code = h.POST(body);
  h.end();
  Serial.printf("[NTFY] %d\n", code);
  return code >= 200 && code < 300;
}

// مزامنة الإشعارات: ما فشل إرساله أثناء انقطاع الإنترنت يُرسل عند عودته (من سجل آخر 30 تنبيهاً)
uint32_t ntfyDoneId = 0;
void ntfySyncLoop() {
  static uint32_t t = 0;
  if (ntfyDoneId >= alertSeq || !wifiUp() || millis() - t < 30000) return;
  t = millis();
  uint8_t sent = 0;
  for (uint32_t id = ntfyDoneId + 1; id <= alertSeq && sent < 3; id++) {
    const Alert* a = alertById(id);
    if (!a || a->sev < SEV_WARN) { ntfyDoneId = id; continue; }
    if (!ntfySend(*a)) return;          // ما زال الإنترنت غير متاح: نحاول لاحقاً
    ntfyDoneId = id; sent++;
  }
}

// ------------------------ خادم HTTP المحلي ------------------------
static int httpRole(const char** who = nullptr) {
  String t = http.hasHeader("X-Token") ? http.header("X-Token") : http.arg("token");
  return roleForToken(t.c_str(), false, who);
}
static bool httpAuthorized() { return httpRole() >= 0; }

static void httpCors() {
  http.sendHeader("Access-Control-Allow-Origin", "*");
  http.sendHeader("Access-Control-Allow-Headers", "Content-Type, X-Token");
  http.sendHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
}

static void httpSendJson(JsonDocument& doc, int code = 200) {
  String s; serializeJson(doc, s);
  httpCors();
  http.send(code, "application/json; charset=utf-8", s);
}

void httpBegin() {
  const char* hk[] = {"X-Token"};
  http.collectHeaders(hk, 1);

  http.on("/", HTTP_GET, []() { http.send_P(200, "text/html; charset=utf-8", DASHBOARD_HTML); });

  http.on("/api/state", HTTP_GET, []() {
    JsonDocument d;
    if (!httpAuthorized()) { d["ok"] = false; d["msg"] = "مفتاح غير صحيح"; httpSendJson(d, 401); return; }
    stateToJson(d.to<JsonObject>());
    httpSendJson(d);
  });

  http.on("/api/cmd", HTTP_OPTIONS, []() { httpCors(); http.send(204); });
  http.on("/api/cmd", HTTP_POST, []() {
    JsonDocument out;
    const char* who;
    int role = httpRole(&who);
    if (role < 0) { out["ok"] = false; out["msg"] = "مفتاح غير صحيح"; httpSendJson(out, 401); return; }
    JsonDocument in;
    if (deserializeJson(in, http.arg("plain"))) { out["ok"] = false; out["msg"] = "JSON غير صالح"; httpSendJson(out, 400); return; }
    handleCommand(in.as<JsonVariantConst>(), out.to<JsonObject>(), role, who);
    httpSendJson(out);
    if (mqtt.connected()) { if (configChanged) publishConfig(); publishState(); }
  });

  http.onNotFound([]() { httpCors(); http.send(404, "text/plain", "not found"); });
  http.begin();
}

// ------------------------------ WiFi ------------------------------
void startApFallback() {
  if (apFallback) return;
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAP(apName, AP_PASS);
  apFallback = true;
  Serial.printf("[WiFi] نقطة وصول احتياطية %s — IP %s\n", apName, WiFi.softAPIP().toString().c_str());
}

void netBegin() {
  // التنبيهات المحمّلة من الفلاش أُرسلت سابقاً: لا نعيد نشرها
  lastAlertPub = alertSeq;
  ntfyDoneId = alertSeq;
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  uint8_t mac[6]; WiFi.macAddress(mac);
  if (!cfg.net.deviceId[0]) {
    snprintf(cfg.net.deviceId, sizeof(cfg.net.deviceId), "farm-%02x%02x%02x", mac[3], mac[4], mac[5]);
    configSave();
  }
  snprintf(apName, sizeof(apName), "SPARK-FARM-%02X%02X", mac[4], mac[5]);

  // تعبئة البوابة بالقيم الحالية
  snprintf(portBuf, sizeof(portBuf), "%u", cfg.net.mqttPort);
  pFarm.setValue(cfg.net.farmName, 31);
  pHost.setValue(cfg.net.mqttHost, 63);
  pPort.setValue(portBuf, 5);
  pUser.setValue(cfg.net.mqttUser, 39);
  pPass.setValue(cfg.net.mqttPass, 63);
  pToken.setValue(cfg.net.apiToken, 32);
  wm.addParameter(&pFarm); wm.addParameter(&pHost); wm.addParameter(&pPort);
  wm.addParameter(&pUser); wm.addParameter(&pPass); wm.addParameter(&pToken);
  wm.setSaveConfigCallback([]() { paramsSaved = true; });
  wm.setSaveParamsCallback([]() { paramsSaved = true; });
  wm.setTitle("SPARK Smart Farm");
  wm.setConnectTimeout(20);
  wm.setConfigPortalTimeout(120);     // دقيقتان ثم يعمل النظام دون إنترنت
  wm.setHostname(MDNS_NAME);

  bool ok = wm.autoConnect(apName, AP_PASS);

  if (paramsSaved) {
    strlcpy(cfg.net.farmName, pFarm.getValue(), sizeof(cfg.net.farmName));
    strlcpy(cfg.net.mqttHost, pHost.getValue(), sizeof(cfg.net.mqttHost));
    int port = atoi(pPort.getValue());
    if (port > 0 && port < 65536) cfg.net.mqttPort = port;
    strlcpy(cfg.net.mqttUser, pUser.getValue(), sizeof(cfg.net.mqttUser));
    strlcpy(cfg.net.mqttPass, pPass.getValue(), sizeof(cfg.net.mqttPass));
    if (strlen(pToken.getValue()) >= 4) strlcpy(cfg.net.apiToken, pToken.getValue(), sizeof(cfg.net.apiToken));
    cfg.net.mqttTls = (cfg.net.mqttPort != 1883);
    configSave();
  }

  if (!ok) startApFallback();     // يسمح بالتحكم المحلي المباشر عبر 192.168.4.1
  else staUpAt = millis();

  configTzTime(cfg.net.tz, "pool.ntp.org", "time.google.com");
  MDNS.begin(MDNS_NAME);
  MDNS.addService("http", "tcp", 80);
  ArduinoOTA.setHostname(MDNS_NAME);
  ArduinoOTA.setPassword(cfg.net.apiToken);
  ArduinoOTA.onStart([]() { allOff(); });
  ArduinoOTA.begin();
  httpBegin();
  mqttSetup();
  lastNetSig = netSignature();
}

void netLoop() {
  uint32_t now = millis();
  http.handleClient();
  ArduinoOTA.handle();

  if (configChanged) {
    configChanged = false;
    setenv("TZ", cfg.net.tz, 1); tzset();
    String sig = netSignature();
    if (sig != lastNetSig) {          // أعد الاتصال فقط إذا تغيرت بيانات الخادم
      lastNetSig = sig;
      mqtt.disconnect();
      mqttSetup();
      lastMqttTry = 0; mqttFails = 0;
    }
  }

  if (wifiUp()) {
    if (!staUpAt) staUpAt = now;
    staLostAt = 0;
    // إطفاء نقطة الوصول الاحتياطية بعد استقرار الاتصال بالراوتر
    if (apFallback && now - staUpAt > 60000) {
      WiFi.softAPdisconnect(true);
      WiFi.mode(WIFI_STA);
      apFallback = false;
    }
    if (!mqtt.connected()) {
      uint32_t backoff = min<uint32_t>(5000UL * (1 + mqttFails), 60000UL);
      if (now - lastMqttTry > backoff) { lastMqttTry = now; mqttConnect(); }
    } else {
      mqtt.loop();
      if ((actsDirty && now - lastStatePub > 1000) || now - lastStatePub > 5000) publishState();
    }
  } else {
    staUpAt = 0;
    if (!staLostAt) staLostAt = now;
    if (now - staLostAt > 300000) startApFallback();   // 5 دقائق بلا راوتر
  }

  ntfySyncLoop();
  alertsPersistLoop();

  // نشر التنبيهات الجديدة
  if (alertSeq != lastAlertPub) {
    for (uint32_t id = lastAlertPub + 1; id <= alertSeq; id++) {
      const Alert* a = alertById(id);
      if (!a) continue;
      if (mqtt.connected()) {
        JsonDocument d; alertToJson(*a, d.to<JsonObject>());
        publishJson(topicBase + "alert", d, false);
      }
      if (ntfyDoneId == id - 1) {           // لا يوجد معلق قبله: أرسل فوراً
        if (a->sev < SEV_WARN || ntfySend(*a)) ntfyDoneId = id;
      }
    }
    lastAlertPub = alertSeq;
    if (mqtt.connected()) publishAlertList();
  }
}

void wifiResetAndRestart() {
  wm.resetSettings();
  delay(300);
  ESP.restart();
}
