// =====================================================================
//  SPARK Smart Farm — مزرعة سبارك الذكية: ري آلي + تسميد آلي + مناخ + مراقبة
//  ESP32 DevKit (WROOM-32) · Arduino core 3.x
//  التحكم: تطبيق الجوال (MQTT عبر الإنترنت أو HTTP محلي) + لوحة ويب مدمجة + شاشة LCD
//
//  المكتبات المطلوبة (Library Manager):
//    WiFiManager (tzapu) · PubSubClient (Nick O'Leary) · ArduinoJson 7.x (Benoit Blanchon)
//    DHT sensor library + Adafruit Unified Sensor · OneWire · DallasTemperature
//    LiquidCrystal I2C (Frank de Brabander)
//  Partition Scheme: "Minimal SPIFFS (1.9MB APP with OTA)" أو "Default 4MB with spiffs"
// =====================================================================
#include <Wire.h>
#include <LittleFS.h>
#include "pins.h"
#include "config.h"
#include "alerts.h"
#include "actuators.h"
#include "sensors.h"
#include "fertigation.h"
#include "irrigation.h"
#include "automation.h"
#include "commands.h"
#include "web.h"
#include "net.h"
#include "display.h"

static void buttonLoop() {
  static uint32_t downAt = 0;
  static bool wasDown = false;
  bool down = digitalRead(PIN_BUTTON) == LOW;
  if (down && !wasDown) downAt = millis();
  if (!down && wasDown) {
    uint32_t held = millis() - downAt;
    if (held > 50 && held < 2000) displayNextPage();
  }
  if (down && millis() - downAt > 8000) {
    if (lcdPresent) { lcd.clear(); lcd.print("WiFi reset..."); }
    allOff();
    wifiResetAndRestart();
  }
  wasDown = down;
}

// ليد الحالة: ثابت = متصل بالسحابة، وميض بطيء = WiFi فقط، وميض سريع = بدون شبكة
static void ledLoop() {
  uint32_t period = mqttUp() ? 0 : (wifiUp() ? 1000 : 200);
  digitalWrite(PIN_STATUS_LED, period == 0 ? HIGH : ((millis() / period) % 2));
}

void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.println("\n=== SPARK Smart Farm v" FW_VERSION " ===");
  pinMode(PIN_BUTTON, INPUT_PULLUP);
  pinMode(PIN_STATUS_LED, OUTPUT);

  Wire.begin(PIN_SDA, PIN_SCL);
  Wire.setClock(100000);
  actuatorsBegin();               // أولاً: كل المشغّلات في وضع الإيقاف

  if (!LittleFS.begin(true)) Serial.println("[FS] فشل تهيئة LittleFS");
  configLoad();
  alertsLoad();                   // سجل التنبيهات المحفوظ قبل إعادة التشغيل

  displayBegin();
  sensorsBegin();
  powerBegin();
  daylogBegin();
  fertigationBegin();
  netBegin();                     // قد ينتظر حتى دقيقتين في بوابة الإعداد عند أول تشغيل

  raiseAlert(SEV_INFO, "بدأ تشغيل النظام (الإصدار %s)", FW_VERSION);
  Serial.printf("[SYS] ID=%s  IP=%s  Heap=%u\n", cfg.net.deviceId, WiFi.localIP().toString().c_str(), ESP.getFreeHeap());
}

void loop() {
  sensorsLoop();
  irrigationLoop();
  fertigationLoop();
  automationLoop();
  netLoop();
  gsmLoop();
  weatherLoop();
  otaLoop();

  String ip = wifiUp() ? WiFi.localIP().toString() : (apFallback ? WiFi.softAPIP().toString() : String("-"));
  displayLoop(wifiUp(), mqttUp(), ip.c_str());
  buttonLoop();
  ledLoop();

  if (wifiResetRequested) { allOff(); delay(500); wifiResetAndRestart(); }
  if (rebootRequested)    { allOff(); delay(500); ESP.restart(); }
  delay(2);
}
