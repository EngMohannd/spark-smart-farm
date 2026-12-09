// =====================================================================
//  الإعدادات: تُحفظ في ذاكرة الفلاش (LittleFS) كملف JSON وتُعدّل من التطبيق
// =====================================================================
#pragma once
#include <Arduino.h>
#include <LittleFS.h>
#include <ArduinoJson.h>

#define FW_VERSION   "1.4.0"
#define NUM_ZONES    3
#define NUM_SCHED    4
#define CONFIG_PATH  "/config.json"

enum ZoneMode : uint8_t { MODE_MANUAL = 0, MODE_AUTO = 1, MODE_SCHEDULED = 2 };
// OFF: متوقف | AUTO: ضبط EC/pH داخل خزان المحلول | MANUAL: جرعات يدوية فقط | INJECT: حقن مباشر بالخط أثناء الري
enum FertMode : uint8_t { FERT_OFF = 0, FERT_AUTO = 1, FERT_MANUAL = 2, FERT_INJECT = 3 };

struct Schedule {
  bool     en   = false;
  uint8_t  h    = 6;
  uint8_t  m    = 0;
  uint16_t dur  = 10;     // دقائق
  uint8_t  days = 0x7F;   // bit0=الأحد ... bit6=السبت
};

struct ZoneCfg {
  char     name[24] = "";
  uint8_t  mode     = MODE_AUTO;
  uint8_t  minM     = 35;   // يبدأ الري تحت هذه النسبة
  uint8_t  maxM     = 60;   // يتوقف عند الوصول لها
  uint16_t defDur   = 10;   // مدة الري الافتراضية (دقيقة)
  uint16_t maxDur   = 30;   // أقصى مدة مسموحة لدورة واحدة (حماية)
  uint16_t minGap   = 30;   // أقل فاصل بين دورتين تلقائيتين (دقيقة)
  bool     fert     = true; // حقن السماد أثناء ري هذا القطاع (في وضع الحقن المباشر)
  uint16_t soilDry  = 3200; // قراءة ADC في هواء جاف (معايرة)
  uint16_t soilWet  = 1300; // قراءة ADC في ماء (معايرة)
  Schedule sch[NUM_SCHED];
  // الموسم: المحصول وتاريخ الزراعة؛ عند stageAuto تُضبط حدود رطوبة التربة حسب مرحلة النمو
  char     crop[16] = "";     // مفتاح المحصول (tomato, cucumber, ...) أو فارغ
  uint32_t planted  = 0;      // تاريخ الزراعة (يونكس)
  bool     stageAuto = false;
};

struct ClimateCfg {
  bool     fanAuto    = true;
  float    fanOn      = 32.0;  // °م
  float    fanHyst    = 2.0;
  bool     mistAuto   = false;
  float    mistHumMin = 45.0;  // %
  float    mistTempOn = 34.0;  // °م
  uint16_t mistOnSec  = 20;
  uint16_t mistOffSec = 180;
  bool     lightAuto  = false;
  uint8_t  lightOnH = 17, lightOnM = 0, lightOffH = 21, lightOffM = 0;
  uint16_t luxMin     = 2000;  // تعمل الإنارة ضمن الوقت فقط إذا كانت الإضاءة أقل
};

struct FertCfg {
  uint8_t  mode      = FERT_OFF;
  float    ecTarget  = 1.8;   // mS/cm
  float    ecHyst    = 0.15;
  float    phMin     = 5.8;
  float    phMax     = 6.5;
  float    ratioA    = 1.0;   // نسبة A:B
  float    ratioB    = 1.0;
  float    doseMl    = 5.0;   // حجم الدفعة الواحدة (مل)
  float    phDoseMl  = 2.0;
  float    injMlPerL = 2.0;   // وضع الحقن: مل سماد (A+B) لكل لتر ماء ري
  float    pumpMlMin[3] = {60, 60, 60}; // معايرة المضخات التمعجية (مل/دقيقة)
  uint16_t mixSec    = 60;    // تشغيل الخلاط بعد كل جرعة
  uint16_t settleSec = 120;   // انتظار الاستقرار قبل القياس التالي
  float    maxMlHour = 200;   // حد أمان لكل مضخة بالساعة
  // معايرة الحساسات
  float    ecK       = 1.0;   // ثابت الخلية (يُعاير بمحلول 1.413 mS/cm)
  float    ph7V      = 1.50;  // جهد الحساس عند pH 7
  float    ph4V      = 2.03;  // جهد الحساس عند pH 4
  uint8_t  stageZone = 0;     // 1..3: هدف EC/pH للخزان يتبع مرحلة نمو هذا القطاع، 0 = يدوي
};

// الطاقة الشمسية/البطارية عبر حساس INA219 على I2C (العنوان 0x40)
enum PowerMode : uint8_t { PM_NORMAL = 0, PM_SAVE = 1, PM_CRIT = 2 };
struct PowerCfg {
  bool    en       = false;  // فعّله بعد توصيل INA219
  float   vEmpty   = 11.8;   // جهد البطارية فارغة (رصاص-حمض 12V؛ ليثيوم LiFePO4: 12.0)
  float   vFull    = 12.7;   // جهد البطارية ممتلئة (LiFePO4: 13.4)
  uint8_t saveAt   = 40;     // % يبدأ وضع التوفير تحتها
  uint8_t critAt   = 20;     // % الوضع الحرج تحتها
  float   shuntOhm = 0.1;    // مقاومة الشنت في وحدة INA219 (R100 = 0.1 أوم)
};

struct TankCfg {
  bool     ultrasonic = true;
  uint16_t emptyCm    = 100;  // المسافة من الحساس لقاع الخزان
  uint16_t fullCm     = 20;   // المسافة عند الامتلاء
  bool     autoFill   = true;
  uint8_t  fillStart  = 25;   // %
  uint8_t  fillStop   = 90;   // %
  uint8_t  minForPump = 10;   // % أقل مستوى يُسمح فيه بتشغيل المضخة
  bool     useFloat   = true;
  float    flowPPL    = 450;  // نبضة لكل لتر (YF-S201 ≈ 450)
  bool     flowCheck  = true; // إيقاف المضخة إذا لم يُرصد تدفق
};

struct AlertCfg {
  float   tempHigh = 33;
  float   tempLow  = 8;
  float   humHigh  = 90;
  uint8_t soilCrit = 25;
  float   ecMaxDev = 0.6;
  bool    buzzer   = true;
};

// رسائل SMS عبر وحدة SIM800L (تعمل دون إنترنت)
struct GsmCfg {
  bool    en        = false;
  char    phones[3][16] = {"", "", ""};  // أرقام مصرّح لها بالتنبيهات والأوامر (+970...)
  char    pin[9]    = "1234";            // رمز سري يسبق كل أمر SMS
  uint8_t minSev    = 2;                 // أقل خطورة تُرسل بالرسائل: 1 تنبيه، 2 حرج فقط
  uint8_t maxPerHour = 10;               // حد الرسائل بالساعة (للتكلفة)
  bool    daily     = false;             // تقرير يومي
  uint8_t dailyH    = 19;                // ساعة التقرير اليومي
};

// الطقس: توقعات Open-Meteo المجانية (بدون مفتاح) لتعديل الري
struct WeatherCfg {
  bool    en        = false;
  float   lat       = 31.50;   // غزة افتراضياً
  float   lon       = 34.47;
  float   rainSkipMm = 4.0;    // تخطي ري القطاعات المكشوفة إذا كان المطر المتوقع اليوم أكثر من هذا
  uint8_t rainProb  = 60;      // ... وباحتمال لا يقل عن هذا %
  bool    etAdjust  = true;    // تعديل مدة الري حسب التبخر النتحي المتوقع ET0
  float   et0Ref    = 5.0;     // ET0 المرجعي (مم/يوم) الذي صُممت عليه المدد
  float   heatT     = 35.0;    // يوم حار: زيادة المدة
  uint8_t heatBoost = 20;      // % الزيادة في اليوم الحار
  uint8_t outdoor   = 0;       // بتات القطاعات المكشوفة للمطر (bit0 = القطاع 1)
};

struct NetCfg {
  char     farmName[32]  = "مزرعة سبارك";
  char     deviceId[32]  = "";        // يُولّد تلقائياً من MAC إن ترك فارغاً
  char     mqttHost[64]  = "";        // مثال: xxxx.s1.eu.hivemq.cloud
  uint16_t mqttPort      = 8883;
  char     mqttUser[40]  = "";
  char     mqttPass[64]  = "";
  bool     mqttTls       = true;
  char     apiToken[33]  = "spark1234"; // مفتاح واجهة التحكم المحلية — غيّره!
  char     tz[48]        = "EET-2EEST,M3.5.5/0,M10.5.5/1";
  char     ntfyTopic[48] = "";        // إشعارات الجوال عبر ntfy.sh (اختياري)
  char     otaUrl[128]   = "https://github.com/EngMohannd/spark-smart-farm/releases/latest/download/version.json";
};

// المستخدمون والصلاحيات: المالك يستخدم apiToken، والبقية برموز خاصة
enum Role : uint8_t { R_VIEWER = 0, R_WORKER = 1, R_ENGINEER = 2, R_OWNER = 3 };
#define MAX_USERS 6
struct UserCfg {
  char    name[24] = "";
  uint8_t role = R_VIEWER;
  char    tok[25] = "";
};

struct Config {
  ZoneCfg    zones[NUM_ZONES];
  ClimateCfg climate;
  FertCfg    fert;
  TankCfg    tank;
  AlertCfg   alerts;
  PowerCfg   power;
  GsmCfg     gsm;
  WeatherCfg wx;
  NetCfg     net;
  UserCfg    users[MAX_USERS];
};

Config cfg;

// ---------------- أدوات مساعدة للتحديث الجزئي ----------------
template <typename T>
static void upd(JsonVariantConst o, const char* k, T& v) {
  JsonVariantConst x = o[k];
  if (!x.isNull()) v = x.as<T>();
}
static void updStr(JsonVariantConst o, const char* k, char* dst, size_t n) {
  JsonVariantConst x = o[k];
  if (x.is<const char*>()) strlcpy(dst, x.as<const char*>(), n);
}

void configDefaults() {
  cfg = Config();
  const char* names[NUM_ZONES] = {"القطاع 1", "القطاع 2", "القطاع 3"};
  for (int i = 0; i < NUM_ZONES; i++) {
    strlcpy(cfg.zones[i].name, names[i], sizeof(cfg.zones[i].name));
    cfg.zones[i].sch[0].en = true;  cfg.zones[i].sch[0].h = 6;  cfg.zones[i].sch[0].m = 0;
    cfg.zones[i].sch[1].en = true;  cfg.zones[i].sch[1].h = 17; cfg.zones[i].sch[1].m = 0;
  }
}

// تصدير الإعدادات (secrets=false يُخفي كلمات المرور عند الإرسال للتطبيق)
void configToJson(JsonObject root, bool secrets) {
  JsonArray zs = root["zones"].to<JsonArray>();
  for (int i = 0; i < NUM_ZONES; i++) {
    ZoneCfg& z = cfg.zones[i];
    JsonObject o = zs.add<JsonObject>();
    o["name"] = z.name;   o["mode"] = z.mode;  o["minM"] = z.minM;  o["maxM"] = z.maxM;
    o["defDur"] = z.defDur; o["maxDur"] = z.maxDur; o["minGap"] = z.minGap; o["fert"] = z.fert;
    o["soilDry"] = z.soilDry; o["soilWet"] = z.soilWet;
    o["crop"] = z.crop; o["planted"] = z.planted; o["stageAuto"] = z.stageAuto;
    JsonArray ss = o["sch"].to<JsonArray>();
    for (int s = 0; s < NUM_SCHED; s++) {
      JsonObject so = ss.add<JsonObject>();
      so["en"] = z.sch[s].en; so["h"] = z.sch[s].h; so["m"] = z.sch[s].m;
      so["dur"] = z.sch[s].dur; so["days"] = z.sch[s].days;
    }
  }
  JsonObject c = root["climate"].to<JsonObject>();
  c["fanAuto"] = cfg.climate.fanAuto;   c["fanOn"] = cfg.climate.fanOn;     c["fanHyst"] = cfg.climate.fanHyst;
  c["mistAuto"] = cfg.climate.mistAuto; c["mistHumMin"] = cfg.climate.mistHumMin; c["mistTempOn"] = cfg.climate.mistTempOn;
  c["mistOnSec"] = cfg.climate.mistOnSec; c["mistOffSec"] = cfg.climate.mistOffSec;
  c["lightAuto"] = cfg.climate.lightAuto; c["lightOnH"] = cfg.climate.lightOnH; c["lightOnM"] = cfg.climate.lightOnM;
  c["lightOffH"] = cfg.climate.lightOffH; c["lightOffM"] = cfg.climate.lightOffM; c["luxMin"] = cfg.climate.luxMin;

  JsonObject f = root["fert"].to<JsonObject>();
  f["mode"] = cfg.fert.mode; f["ecTarget"] = cfg.fert.ecTarget; f["ecHyst"] = cfg.fert.ecHyst;
  f["phMin"] = cfg.fert.phMin; f["phMax"] = cfg.fert.phMax; f["ratioA"] = cfg.fert.ratioA; f["ratioB"] = cfg.fert.ratioB;
  f["doseMl"] = cfg.fert.doseMl; f["phDoseMl"] = cfg.fert.phDoseMl; f["injMlPerL"] = cfg.fert.injMlPerL;
  JsonArray pm = f["pumpMlMin"].to<JsonArray>();
  for (int i = 0; i < 3; i++) pm.add(cfg.fert.pumpMlMin[i]);
  f["mixSec"] = cfg.fert.mixSec; f["settleSec"] = cfg.fert.settleSec; f["maxMlHour"] = cfg.fert.maxMlHour;
  f["ecK"] = cfg.fert.ecK; f["ph7V"] = cfg.fert.ph7V; f["ph4V"] = cfg.fert.ph4V;
  f["stageZone"] = cfg.fert.stageZone;

  JsonObject t = root["tank"].to<JsonObject>();
  t["ultrasonic"] = cfg.tank.ultrasonic; t["emptyCm"] = cfg.tank.emptyCm; t["fullCm"] = cfg.tank.fullCm;
  t["autoFill"] = cfg.tank.autoFill; t["fillStart"] = cfg.tank.fillStart; t["fillStop"] = cfg.tank.fillStop;
  t["minForPump"] = cfg.tank.minForPump; t["useFloat"] = cfg.tank.useFloat; t["flowPPL"] = cfg.tank.flowPPL;
  t["flowCheck"] = cfg.tank.flowCheck;

  JsonObject a = root["alerts"].to<JsonObject>();
  a["tempHigh"] = cfg.alerts.tempHigh; a["tempLow"] = cfg.alerts.tempLow; a["humHigh"] = cfg.alerts.humHigh;
  a["soilCrit"] = cfg.alerts.soilCrit; a["ecMaxDev"] = cfg.alerts.ecMaxDev; a["buzzer"] = cfg.alerts.buzzer;

  JsonObject pw = root["power"].to<JsonObject>();
  pw["en"] = cfg.power.en; pw["vEmpty"] = cfg.power.vEmpty; pw["vFull"] = cfg.power.vFull;
  pw["saveAt"] = cfg.power.saveAt; pw["critAt"] = cfg.power.critAt; pw["shuntOhm"] = cfg.power.shuntOhm;

  JsonObject g = root["gsm"].to<JsonObject>();
  g["en"] = cfg.gsm.en; g["minSev"] = cfg.gsm.minSev; g["maxPerHour"] = cfg.gsm.maxPerHour;
  g["daily"] = cfg.gsm.daily; g["dailyH"] = cfg.gsm.dailyH;
  JsonArray ph = g["phones"].to<JsonArray>();
  for (int i = 0; i < 3; i++) ph.add(cfg.gsm.phones[i]);
  if (secrets) g["pin"] = cfg.gsm.pin;
  else g["pinSet"] = cfg.gsm.pin[0] != 0;

  JsonObject w = root["wx"].to<JsonObject>();
  w["en"] = cfg.wx.en; w["lat"] = cfg.wx.lat; w["lon"] = cfg.wx.lon; w["rainSkipMm"] = cfg.wx.rainSkipMm;
  w["rainProb"] = cfg.wx.rainProb; w["etAdjust"] = cfg.wx.etAdjust; w["et0Ref"] = cfg.wx.et0Ref;
  w["heatT"] = cfg.wx.heatT; w["heatBoost"] = cfg.wx.heatBoost; w["outdoor"] = cfg.wx.outdoor;

  JsonObject n = root["net"].to<JsonObject>();
  n["farmName"] = cfg.net.farmName; n["deviceId"] = cfg.net.deviceId; n["mqttHost"] = cfg.net.mqttHost;
  n["mqttPort"] = cfg.net.mqttPort; n["mqttUser"] = cfg.net.mqttUser; n["mqttTls"] = cfg.net.mqttTls;
  n["tz"] = cfg.net.tz; n["ntfyTopic"] = cfg.net.ntfyTopic; n["otaUrl"] = cfg.net.otaUrl;
  if (secrets) { n["mqttPass"] = cfg.net.mqttPass; n["apiToken"] = cfg.net.apiToken; }

  // المستخدمون: الأسماء والأدوار فقط (الرموز لا تُرسل أبداً خارج ملف الحفظ)
  JsonArray us = root["users"].to<JsonArray>();
  for (int i = 0; i < MAX_USERS; i++) {
    if (!cfg.users[i].name[0]) continue;
    JsonObject u = us.add<JsonObject>();
    u["name"] = cfg.users[i].name; u["role"] = cfg.users[i].role;
    if (secrets) u["tok"] = cfg.users[i].tok;
  }
}

// تحديث جزئي: أي مفتاح غير موجود يبقى كما هو
void configFromJson(JsonVariantConst root) {
  JsonArrayConst zs = root["zones"];
  for (int i = 0; i < NUM_ZONES && i < (int)zs.size(); i++) {
    JsonVariantConst o = zs[i];
    if (o.isNull()) continue;
    ZoneCfg& z = cfg.zones[i];
    updStr(o, "name", z.name, sizeof(z.name));
    upd(o, "mode", z.mode); upd(o, "minM", z.minM); upd(o, "maxM", z.maxM);
    upd(o, "defDur", z.defDur); upd(o, "maxDur", z.maxDur); upd(o, "minGap", z.minGap); upd(o, "fert", z.fert);
    upd(o, "soilDry", z.soilDry); upd(o, "soilWet", z.soilWet);
    updStr(o, "crop", z.crop, sizeof(z.crop)); upd(o, "planted", z.planted); upd(o, "stageAuto", z.stageAuto);
    JsonArrayConst ss = o["sch"];
    for (int s = 0; s < NUM_SCHED && s < (int)ss.size(); s++) {
      JsonVariantConst so = ss[s];
      upd(so, "en", z.sch[s].en); upd(so, "h", z.sch[s].h); upd(so, "m", z.sch[s].m);
      upd(so, "dur", z.sch[s].dur); upd(so, "days", z.sch[s].days);
    }
  }
  JsonVariantConst c = root["climate"];
  if (!c.isNull()) {
    upd(c, "fanAuto", cfg.climate.fanAuto); upd(c, "fanOn", cfg.climate.fanOn); upd(c, "fanHyst", cfg.climate.fanHyst);
    upd(c, "mistAuto", cfg.climate.mistAuto); upd(c, "mistHumMin", cfg.climate.mistHumMin);
    upd(c, "mistTempOn", cfg.climate.mistTempOn); upd(c, "mistOnSec", cfg.climate.mistOnSec);
    upd(c, "mistOffSec", cfg.climate.mistOffSec); upd(c, "lightAuto", cfg.climate.lightAuto);
    upd(c, "lightOnH", cfg.climate.lightOnH); upd(c, "lightOnM", cfg.climate.lightOnM);
    upd(c, "lightOffH", cfg.climate.lightOffH); upd(c, "lightOffM", cfg.climate.lightOffM);
    upd(c, "luxMin", cfg.climate.luxMin);
  }
  JsonVariantConst f = root["fert"];
  if (!f.isNull()) {
    upd(f, "mode", cfg.fert.mode); upd(f, "ecTarget", cfg.fert.ecTarget); upd(f, "ecHyst", cfg.fert.ecHyst);
    upd(f, "phMin", cfg.fert.phMin); upd(f, "phMax", cfg.fert.phMax); upd(f, "ratioA", cfg.fert.ratioA);
    upd(f, "ratioB", cfg.fert.ratioB); upd(f, "doseMl", cfg.fert.doseMl); upd(f, "phDoseMl", cfg.fert.phDoseMl); upd(f, "injMlPerL", cfg.fert.injMlPerL);
    JsonArrayConst pm = f["pumpMlMin"];
    for (int i = 0; i < 3 && i < (int)pm.size(); i++) cfg.fert.pumpMlMin[i] = pm[i].as<float>();
    upd(f, "mixSec", cfg.fert.mixSec); upd(f, "settleSec", cfg.fert.settleSec); upd(f, "maxMlHour", cfg.fert.maxMlHour);
    upd(f, "ecK", cfg.fert.ecK); upd(f, "ph7V", cfg.fert.ph7V); upd(f, "ph4V", cfg.fert.ph4V);
    upd(f, "stageZone", cfg.fert.stageZone);
  }
  JsonVariantConst pw = root["power"];
  if (!pw.isNull()) {
    upd(pw, "en", cfg.power.en); upd(pw, "vEmpty", cfg.power.vEmpty); upd(pw, "vFull", cfg.power.vFull);
    upd(pw, "saveAt", cfg.power.saveAt); upd(pw, "critAt", cfg.power.critAt); upd(pw, "shuntOhm", cfg.power.shuntOhm);
  }
  JsonVariantConst t = root["tank"];
  if (!t.isNull()) {
    upd(t, "ultrasonic", cfg.tank.ultrasonic); upd(t, "emptyCm", cfg.tank.emptyCm); upd(t, "fullCm", cfg.tank.fullCm);
    upd(t, "autoFill", cfg.tank.autoFill); upd(t, "fillStart", cfg.tank.fillStart); upd(t, "fillStop", cfg.tank.fillStop);
    upd(t, "minForPump", cfg.tank.minForPump); upd(t, "useFloat", cfg.tank.useFloat); upd(t, "flowPPL", cfg.tank.flowPPL);
    upd(t, "flowCheck", cfg.tank.flowCheck);
  }
  JsonVariantConst a = root["alerts"];
  if (!a.isNull()) {
    upd(a, "tempHigh", cfg.alerts.tempHigh); upd(a, "tempLow", cfg.alerts.tempLow); upd(a, "humHigh", cfg.alerts.humHigh);
    upd(a, "soilCrit", cfg.alerts.soilCrit); upd(a, "ecMaxDev", cfg.alerts.ecMaxDev); upd(a, "buzzer", cfg.alerts.buzzer);
  }
  JsonVariantConst g = root["gsm"];
  if (!g.isNull()) {
    upd(g, "en", cfg.gsm.en); upd(g, "minSev", cfg.gsm.minSev); upd(g, "maxPerHour", cfg.gsm.maxPerHour);
    upd(g, "daily", cfg.gsm.daily); upd(g, "dailyH", cfg.gsm.dailyH);
    updStr(g, "pin", cfg.gsm.pin, sizeof(cfg.gsm.pin));
    JsonArrayConst ph = g["phones"];
    for (int i = 0; i < 3 && i < (int)ph.size(); i++)
      if (ph[i].is<const char*>()) strlcpy(cfg.gsm.phones[i], ph[i].as<const char*>(), sizeof(cfg.gsm.phones[i]));
  }
  JsonVariantConst w = root["wx"];
  if (!w.isNull()) {
    upd(w, "en", cfg.wx.en); upd(w, "lat", cfg.wx.lat); upd(w, "lon", cfg.wx.lon);
    upd(w, "rainSkipMm", cfg.wx.rainSkipMm); upd(w, "rainProb", cfg.wx.rainProb); upd(w, "etAdjust", cfg.wx.etAdjust);
    upd(w, "et0Ref", cfg.wx.et0Ref); upd(w, "heatT", cfg.wx.heatT); upd(w, "heatBoost", cfg.wx.heatBoost);
    upd(w, "outdoor", cfg.wx.outdoor);
  }
  JsonVariantConst n = root["net"];
  if (!n.isNull()) {
    updStr(n, "farmName", cfg.net.farmName, sizeof(cfg.net.farmName));
    updStr(n, "deviceId", cfg.net.deviceId, sizeof(cfg.net.deviceId));
    updStr(n, "mqttHost", cfg.net.mqttHost, sizeof(cfg.net.mqttHost));
    upd(n, "mqttPort", cfg.net.mqttPort);
    updStr(n, "mqttUser", cfg.net.mqttUser, sizeof(cfg.net.mqttUser));
    updStr(n, "mqttPass", cfg.net.mqttPass, sizeof(cfg.net.mqttPass));
    upd(n, "mqttTls", cfg.net.mqttTls);
    updStr(n, "apiToken", cfg.net.apiToken, sizeof(cfg.net.apiToken));
    updStr(n, "tz", cfg.net.tz, sizeof(cfg.net.tz));
    updStr(n, "ntfyTopic", cfg.net.ntfyTopic, sizeof(cfg.net.ntfyTopic));
    updStr(n, "otaUrl", cfg.net.otaUrl, sizeof(cfg.net.otaUrl));
  }
  // تصحيح القيم غير المنطقية
  if (cfg.fert.stageZone > NUM_ZONES) cfg.fert.stageZone = 0;
  if (cfg.gsm.minSev < 1 || cfg.gsm.minSev > 2) cfg.gsm.minSev = 2;
  if (cfg.gsm.dailyH > 23) cfg.gsm.dailyH = 19;
  if (cfg.wx.et0Ref < 1) cfg.wx.et0Ref = 5;
  cfg.wx.lat = constrain(cfg.wx.lat, -90.0f, 90.0f); cfg.wx.lon = constrain(cfg.wx.lon, -180.0f, 180.0f);
  if (cfg.power.vFull <= cfg.power.vEmpty + 0.2f) cfg.power.vFull = cfg.power.vEmpty + 0.9f;
  if (cfg.power.critAt >= cfg.power.saveAt) cfg.power.critAt = cfg.power.saveAt / 2;
  if (cfg.power.shuntOhm < 0.001f) cfg.power.shuntOhm = 0.1f;
  for (int i = 0; i < NUM_ZONES; i++) {
    ZoneCfg& z = cfg.zones[i];
    if (z.mode > MODE_SCHEDULED) z.mode = MODE_MANUAL;
    if (z.maxM <= z.minM) z.maxM = min(100, z.minM + 10);
    if (z.maxDur < 1) z.maxDur = 1;
    if (z.defDur > z.maxDur) z.defDur = z.maxDur;
  }
  if (cfg.fert.mode > FERT_INJECT) cfg.fert.mode = FERT_OFF;
  if (cfg.fert.phMax <= cfg.fert.phMin) cfg.fert.phMax = cfg.fert.phMin + 0.3;
  if (cfg.tank.emptyCm <= cfg.tank.fullCm) cfg.tank.emptyCm = cfg.tank.fullCm + 10;
}

bool configSave() {
  File f = LittleFS.open(CONFIG_PATH, "w");
  if (!f) return false;
  JsonDocument doc;
  configToJson(doc.to<JsonObject>(), true);
  size_t n = serializeJson(doc, f);
  f.close();
  return n > 0;
}

void configLoad() {
  configDefaults();
  if (!LittleFS.exists(CONFIG_PATH)) { configSave(); return; }
  File f = LittleFS.open(CONFIG_PATH, "r");
  if (!f) return;
  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, f);
  f.close();
  if (err) { Serial.printf("[CFG] تالف: %s — استعادة الافتراضي\n", err.c_str()); configSave(); return; }
  configFromJson(doc.as<JsonVariantConst>());
  // المستخدمون يُقرأون من ملف الحفظ فقط (لا يمكن تعديلهم عبر set_config)
  JsonArrayConst us = doc["users"];
  int k = 0;
  for (JsonVariantConst u : us) {
    if (k >= MAX_USERS) break;
    strlcpy(cfg.users[k].name, u["name"] | "", sizeof(cfg.users[k].name));
    cfg.users[k].role = min<int>(u["role"] | 0, R_ENGINEER);
    strlcpy(cfg.users[k].tok, u["tok"] | "", sizeof(cfg.users[k].tok));
    if (cfg.users[k].name[0] && strlen(cfg.users[k].tok) >= 8) k++;
    else cfg.users[k] = UserCfg();
  }
}

// ---------------- الصلاحيات ----------------
bool usersDefined() {
  for (int i = 0; i < MAX_USERS; i++) if (cfg.users[i].name[0]) return true;
  return false;
}

// دور صاحب الرمز. trusted = قناة MQTT (محمية بكلمة مرور الخادم): بلا مستخدمين معرّفين تُعامل كمالك كما في الإصدارات السابقة
// يعيد -1 إذا كان الرمز مرفوضاً
int roleForToken(const char* tok, bool trusted, const char** nameOut = nullptr) {
  if (nameOut) *nameOut = "المالك";
  if (tok && tok[0] && strcmp(tok, cfg.net.apiToken) == 0) return R_OWNER;
  if (tok && tok[0]) {
    for (int i = 0; i < MAX_USERS; i++) {
      if (cfg.users[i].name[0] && strcmp(tok, cfg.users[i].tok) == 0) {
        if (nameOut) *nameOut = cfg.users[i].name;
        return cfg.users[i].role;
      }
    }
  }
  if (trusted) {
    if (!usersDefined()) return R_OWNER;
    if (nameOut) *nameOut = "مشاهد";
    return R_VIEWER;
  }
  return -1;
}
