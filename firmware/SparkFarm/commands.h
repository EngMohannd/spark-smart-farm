// =====================================================================
//  الأوامر وحالة النظام بصيغة JSON — مشتركة بين MQTT (الإنترنت) و HTTP (محلي)
// =====================================================================
#pragma once
#include <WiFi.h>
#include "config.h"
#include "sensors.h"
#include "actuators.h"
#include "alerts.h"
#include "irrigation.h"
#include "fertigation.h"
#include "automation.h"
#include "gsm.h"
#include "ota.h"

volatile bool rebootRequested = false;
volatile bool wifiResetRequested = false;
volatile bool configChanged = false;   // ليعيد net.h الاتصال إذا تغيّر الخادم

static void putNum(JsonObject o, const char* k, float v, int dec = 1) {
  if (isnan(v) || isinf(v)) { o[k] = nullptr; return; }
  float p = powf(10, dec);
  o[k] = roundf(v * p) / p;
}

void stateToJson(JsonObject o) {
  o["fw"] = FW_VERSION;
  o["name"] = cfg.net.farmName;
  o["id"] = cfg.net.deviceId;
  o["up"] = millis() / 1000;
  o["ts"] = nowUnix();
  o["rssi"] = WiFi.RSSI();
  o["ip"] = WiFi.localIP().toString();
  o["health"] = farmHealth();
  o["alertSeq"] = alertSeq;

  JsonObject s = o["s"].to<JsonObject>();
  putNum(s, "t", rd.airT); putNum(s, "h", rd.airH, 0); putNum(s, "vpd", rd.vpd, 2);
  putNum(s, "lux", rd.lux, 0);
  putNum(s, "risk", fungalRiskH, 1);
  JsonArray soil = s["soil"].to<JsonArray>();
  for (int z = 0; z < NUM_ZONES; z++) {
    if (isnan(rd.soil[z])) soil.add(nullptr); else soil.add(roundf(rd.soil[z]));
  }
  putNum(s, "ec", rd.ec, 2); putNum(s, "ph", rd.ph, 2); putNum(s, "wt", rd.waterT);
  putNum(s, "lvl", rd.level, 0); putNum(s, "lvlCm", rd.levelCm, 0);
  s["low"] = rd.lowWater;
  putNum(s, "flow", rd.flowLpm, 2); putNum(s, "lit", rd.litersToday, 1);

  JsonObject a = o["a"].to<JsonObject>();
  JsonArray ov = o["ov"].to<JsonArray>();
  for (int i = 0; i < A_COUNT; i++) {
    a[acts[i].id] = acts[i].on;
    if (actManualActive((ActId)i)) ov.add(acts[i].id);
  }
  JsonArray since = o["on"].to<JsonArray>();   // ثواني التشغيل لكل مشغل بنفس الترتيب
  for (int i = 0; i < A_COUNT; i++) since.add(actOnSeconds((ActId)i));

  JsonObject irr = o["irr"].to<JsonObject>();
  irr["zone"] = activeZone + 1;      // 0 = لا يوجد
  irr["phase"] = phaseName();
  irr["left"] = activeZone >= 0 ? zoneSecondsLeft(activeZone) : 0;
  irr["dur"] = activeZone >= 0 ? runDurSec : 0;
  irr["src"] = runSource;
  JsonArray q = irr["q"].to<JsonArray>();
  JsonArray last = irr["last"].to<JsonArray>();
  JsonArray modes = irr["modes"].to<JsonArray>();
  for (int z = 0; z < NUM_ZONES; z++) {
    q.add(zr[z].queued);
    JsonObject l = last.add<JsonObject>();
    putNum(l, "l", zr[z].lastLiters, 1);
    l["ts"] = zr[z].lastEndUnix;
    modes.add(cfg.zones[z].mode);
  }

  JsonObject f = o["fert"].to<JsonObject>();
  f["mode"] = cfg.fert.mode;
  f["state"] = FERT_STATE_NAMES[fertState];
  f["last"] = fertLastAction;
  JsonArray td = f["today"].to<JsonArray>();
  for (int i = 0; i < 3; i++) td.add(roundf(dose[i].mlToday * 10) / 10.0);
  putNum(f, "target", cfg.fert.ecTarget, 2);
  putNum(f, "phMin", cfg.fert.phMin, 2);
  putNum(f, "phMax", cfg.fert.phMax, 2);
  f["stageZone"] = cfg.fert.stageZone;

  // الطاقة
  JsonObject p = o["pwr"].to<JsonObject>();
  p["en"] = cfg.power.en; p["ok"] = pw.ok; p["mode"] = powerMode();
  putNum(p, "v", pw.v, 2); putNum(p, "a", pw.a, 2); putNum(p, "w", pw.w, 0); putNum(p, "pct", pw.pct, 0);
  putNum(p, "whIn", pw.whIn, 0); putNum(p, "whOut", pw.whOut, 0);

  gsmToJson(o["gsm"].to<JsonObject>());
  weatherToJson(o["wx"].to<JsonObject>());
  otaToJson(o["ota"].to<JsonObject>());

  // الموسم لكل قطاع
  JsonArray se = o["season"].to<JsonArray>();
  for (int z = 0; z < NUM_ZONES; z++) {
    JsonObject so = se.add<JsonObject>();
    const Crop* cr;
    int st = zoneStage(z, &cr);
    so["crop"] = cfg.zones[z].crop;
    so["day"] = zoneDay(z);
    so["stage"] = st;
    so["auto"] = cfg.zones[z].stageAuto;
    if (st >= 0) { so["name"] = cr->st[st].name; putNum(so, "ec", cr->st[st].ec, 1); }
  }
}

// ----------------------------- تنفيذ الأوامر -----------------------------
static int doseIndex(const char* p) {
  if (!p) return -1;
  if (!strcasecmp(p, "A")) return 0;
  if (!strcasecmp(p, "B")) return 1;
  if (!strcasecmp(p, "PH")) return 2;
  return -1;
}

// أقل دور يسمح بالأمر
static int cmdMinRole(const char* c, JsonVariantConst cmd) {
  static const char* const VIEW[] = {"ping", "get_state", "get_config", "history", "alerts", "daylog", "crops", "whoami"};
  static const char* const WORK[] = {"actuator", "auto", "irrigate", "stop"};
  static const char* const ENG[]  = {"zone_mode", "fert_mode", "dose", "calibrate", "wx_refresh", "ota_check", "sms_test"};
  for (const char* x : VIEW) if (!strcmp(c, x)) return R_VIEWER;
  for (const char* x : WORK) if (!strcmp(c, x)) return R_WORKER;
  for (const char* x : ENG)  if (!strcmp(c, x)) return R_ENGINEER;
  if (!strcmp(c, "set_config")) {
    JsonVariantConst k = cmd["config"];
    // الشبكة والرسائل (الأرقام والرمز) للمالك فقط
    return (!k["net"].isNull() || !k["gsm"].isNull()) ? R_OWNER : R_ENGINEER;
  }
  return R_OWNER;   // reboot, wifi_reset, ota_install, user_add, user_del وأي أمر جديد
}

static const char* const ROLE_NAMES[] = {"مشاهد", "عامل", "مهندس", "مالك"};

// يعيد true عند النجاح، ويملأ out بالنتيجة. role = دور المرسل (من الرمز)
bool handleCommand(JsonVariantConst cmd, JsonObject out, int role = R_OWNER, const char* who = "المالك") {
  const char* c = cmd["cmd"] | "";
  out["cmd"] = c;
  if (!cmd["rid"].isNull()) out["rid"] = cmd["rid"];   // معرّف الطلب لربط الرد
  bool ok = true;
  String msg = "تم";

  int need = cmdMinRole(c, cmd);
  if (role < need) {
    out["ok"] = false;
    out["denied"] = true;
    out["msg"] = String("لا تملك صلاحية هذا الأمر (دورك: ") + ROLE_NAMES[constrain(role, 0, 3)] + ")";
    return false;
  }
  // تسجيل أوامر التحكم من غير المالك في التنبيهات لمعرفة من فعل ماذا
  if (role < R_OWNER && need >= R_WORKER) raiseAlert(SEV_INFO, "%s (%s) نفّذ: %s", who, ROLE_NAMES[role], c);

  if (!strcmp(c, "ping")) {
    msg = "pong";
  }
  else if (!strcmp(c, "get_state")) {
    stateToJson(out["data"].to<JsonObject>());
  }
  else if (!strcmp(c, "get_config")) {
    configToJson(out["data"].to<JsonObject>(), false);
  }
  else if (!strcmp(c, "set_config")) {
    configFromJson(cmd["config"]);
    seasonApply();                 // تطبيق مرحلة النمو فوراً قبل الحفظ
    ok = configSave();
    configChanged = true;
    configToJson(out["data"].to<JsonObject>(), false);
    msg = ok ? "حُفظت الإعدادات" : "تعذر الحفظ";
  }
  else if (!strcmp(c, "actuator")) {
    const char* id = cmd["id"] | "";
    bool on = cmd["on"] | false;
    uint32_t hold = cmd["hold"] | 30;
    int i = actuatorIndex(id);
    if (i < 0) { ok = false; msg = "مشغّل غير معروف"; }
    else if (i == A_PUMP) {
      if (on) {
        int z = cmd["zone"] | 1;
        ok = irrigationRequest(z - 1, cmd["minutes"] | 0, SRC_MANUAL);
        msg = "بدأ الري";
      } else { irrigationStopAll("إيقاف يدوي"); msg = "أُوقف الري"; }
    }
    else if (i >= A_V1 && i <= A_V3) {
      int z = i - A_V1;
      if (on) ok = irrigationRequest(z, cmd["minutes"] | 0, SRC_MANUAL);
      else irrigationStop(z, "إيقاف يدوي");
    }
    else if (i >= A_DOSE_A && i <= A_DOSE_PH) {
      int p = i - A_DOSE_A;
      if (on) ok = doseStart(p, cmd["ml"] | cfg.fert.doseMl, true);
      else { actSet((ActId)i, false); dose[p].stopAt = 0; }
    }
    else {
      actManual((ActId)i, on, hold);
      msg = String(acts[i].name) + (on ? " تعمل" : " متوقفة");
    }
  }
  else if (!strcmp(c, "auto")) {          // إلغاء التجاوز اليدوي والعودة للأتمتة
    int i = actuatorIndex(cmd["id"] | "");
    if (i >= 0) acts[i].manualUntil = 0; else ok = false;
  }
  else if (!strcmp(c, "irrigate")) {
    int z = (cmd["zone"] | 1) - 1;
    ok = irrigationRequest(z, cmd["minutes"] | 0, SRC_MANUAL);
    msg = ok ? "أُضيف القطاع لدور الري" : "قطاع غير صالح";
  }
  else if (!strcmp(c, "stop")) {
    if (cmd["zone"].isNull()) irrigationStopAll("إيقاف يدوي");
    else irrigationStop((cmd["zone"] | 1) - 1, "إيقاف يدوي");
  }
  else if (!strcmp(c, "zone_mode")) {
    int z = (cmd["zone"] | 1) - 1;
    uint8_t m = cmd["mode"] | 0;
    if (z < 0 || z >= NUM_ZONES || m > MODE_SCHEDULED) { ok = false; msg = "قيمة غير صالحة"; }
    else { cfg.zones[z].mode = m; configSave(); }
  }
  else if (!strcmp(c, "fert_mode")) {
    uint8_t m = cmd["mode"] | 0;
    if (m > FERT_INJECT) ok = false; else { cfg.fert.mode = m; configSave(); }
  }
  else if (!strcmp(c, "dose")) {
    int p = doseIndex(cmd["pump"] | "");
    float ml = cmd["ml"] | 0.0f;
    if (p < 0 || ml <= 0 || ml > 500) { ok = false; msg = "قيمة غير صالحة"; }
    else { ok = doseStart(p, ml, true); msg = ok ? "بدأت الجرعة" : "تعذرت الجرعة"; }
  }
  else if (!strcmp(c, "history")) {
    int m = histMetricIndex(cmd["metric"] | "t");
    const char* range = cmd["range"] | "day";
    if (m < 0) { ok = false; msg = "مؤشر غير معروف"; }
    else {
      const HistRing& r = strcmp(range, "week") == 0 ? histWeek : histDay;
      JsonObject d = out["data"].to<JsonObject>();
      d["metric"] = HIST_KEYS[m]; d["range"] = range; d["period"] = r.periodSec;
      d["end"] = nowUnix();
      histToJson(r, m, d["v"].to<JsonArray>());
    }
  }
  else if (!strcmp(c, "whoami")) {
    JsonObject d = out["data"].to<JsonObject>();
    d["role"] = role; d["name"] = who; d["users"] = usersDefined();
    // هل يحمل المرسل مفتاح المالك فعلاً؟ (قبل إضافة أول مستخدم، حتى لا يفقد المالك صلاحياته)
    d["ownerTok"] = strcmp(cmd["tok"] | "", cfg.net.apiToken) == 0;
  }
  else if (!strcmp(c, "user_add")) {
    // التطبيق يولّد الرمز ويرسله (لا يُعاد في الرد حتى لا يظهر لمشتركي موضوع الردود)
    const char* name = cmd["name"] | "";
    const char* tok = cmd["utok"] | "";   // رمز المستخدم الجديد (tok هو رمز المرسل)
    int r = cmd["role"] | 0;
    int slot = -1;
    for (int i = 0; i < MAX_USERS; i++) {
      if (cfg.users[i].name[0] && !strcmp(cfg.users[i].name, name)) { slot = i; break; }
      if (slot < 0 && !cfg.users[i].name[0]) slot = i;
    }
    if (strcmp(cmd["tok"] | "", cfg.net.apiToken) != 0) { ok = false; msg = "إدارة المستخدمين تتطلب مفتاح المالك (API Token) في إعدادات المزرعة بالتطبيق"; }
    else if (!name[0] || strlen(cmd["utok"] | "") < 12 || r < R_VIEWER || r > R_ENGINEER) { ok = false; msg = "بيانات المستخدم غير صالحة"; }
    else if (!strcmp(tok, cfg.net.apiToken)) { ok = false; msg = "لا يمكن استخدام رمز المالك"; }
    else if (slot < 0) { ok = false; msg = "الحد الأقصى 6 مستخدمين"; }
    else {
      strlcpy(cfg.users[slot].name, name, sizeof(cfg.users[slot].name));
      strlcpy(cfg.users[slot].tok, tok, sizeof(cfg.users[slot].tok));
      cfg.users[slot].role = r;
      ok = configSave(); configChanged = true;
      msg = String("أُضيف ") + name + " بدور " + ROLE_NAMES[r];
    }
  }
  else if (!strcmp(c, "user_del")) {
    const char* name = cmd["name"] | "";
    ok = false;
    for (int i = 0; i < MAX_USERS; i++) {
      if (cfg.users[i].name[0] && !strcmp(cfg.users[i].name, name)) { cfg.users[i] = UserCfg(); ok = true; }
    }
    if (ok) { configSave(); configChanged = true; msg = "حُذف المستخدم وأُلغي رمزه"; } else msg = "مستخدم غير موجود";
  }
  else if (!strcmp(c, "wx_refresh")) { wxRefreshRequested = true; msg = "جارٍ تحديث الطقس"; }
  else if (!strcmp(c, "ota_check")) { ota.checkReq = true; msg = "جارٍ البحث عن تحديث"; }
  else if (!strcmp(c, "ota_install")) {
    // يمكن تمرير رابط وبصمة مباشرة، وإلا يُستخدم آخر إصدار من version.json
    const char* u = cmd["url"] | "";
    const char* m = cmd["md5"] | "";
    if (u[0]) { strlcpy(ota.url, u, sizeof(ota.url)); strlcpy(ota.md5, m, sizeof(ota.md5)); ota.latest[0] = 0; }
    if (!ota.url[0]) { ok = false; msg = "ابحث عن تحديث أولاً"; }
    else if (ota.phase == SOTA_DOWNLOADING) { ok = false; msg = "التحديث جارٍ بالفعل"; }
    else { ota.installReq = true; msg = "سيبدأ التحديث — ستتوقف الأجهزة لدقيقة تقريباً"; }
  }
  else if (!strcmp(c, "sms_test")) {
    if (!cfg.gsm.en) { ok = false; msg = "وحدة الرسائل غير مفعّلة"; }
    else { String t = String("رسالة تجربة من ") + cfg.net.farmName; smsToAll(t.c_str()); msg = "أُضيفت رسالة التجربة للإرسال"; }
  }
  else if (!strcmp(c, "daylog")) {
    daylogToJson(out["data"].to<JsonArray>(), cmd["days"] | DAYLOG_N);
  }
  else if (!strcmp(c, "crops")) {    // جداول المحاصيل للتطبيق
    JsonArray arr = out["data"].to<JsonArray>();
    for (int i = 0; i < NUM_CROPS; i++) {
      JsonObject co = arr.add<JsonObject>();
      co["key"] = CROPS[i].key;
      JsonArray sa = co["stages"].to<JsonArray>();
      for (int j = 0; j < CROPS[i].n; j++) {
        const Stage& s2 = CROPS[i].st[j];
        JsonObject so = sa.add<JsonObject>();
        so["until"] = s2.until; so["ec"] = s2.ec; so["phMin"] = s2.phMin; so["phMax"] = s2.phMax;
        so["minM"] = s2.minM; so["maxM"] = s2.maxM; so["name"] = s2.name;
      }
    }
  }
  else if (!strcmp(c, "alerts")) {
    alertsToJson(out["data"].to<JsonArray>(), cmd["n"] | ALERT_N);
  }
  else if (!strcmp(c, "calibrate")) {
    const char* sensor = cmd["sensor"] | "";
    const char* point = cmd["point"] | "";
    if (!strcmp(sensor, "soil")) {
      int z = (cmd["zone"] | 1) - 1;
      if (z < 0 || z >= NUM_ZONES) ok = false;
      else if (!strcmp(point, "dry")) cfg.zones[z].soilDry = rd.soilRaw[z];
      else if (!strcmp(point, "wet")) cfg.zones[z].soilWet = rd.soilRaw[z];
      else ok = false;
    } else if (!strcmp(sensor, "ph")) {
      int pt = cmd["point"] | 7;
      if (isnan(rd.phV)) ok = false;
      else if (pt == 7) cfg.fert.ph7V = rd.phV;
      else if (pt == 4) cfg.fert.ph4V = rd.phV;
      else ok = false;
    } else if (!strcmp(sensor, "ec")) {
      float ref = cmd["value"] | 1.413f;
      float t = rd.waterTOk ? rd.waterT : 25.0f;
      if (isnan(rd.ecRaw) || rd.ecRaw < 0.01f) ok = false;
      else cfg.fert.ecK = constrain(ref * (1.0f + 0.0185f * (t - 25.0f)) / rd.ecRaw, 0.3f, 3.0f);
    } else if (!strcmp(sensor, "tank")) {
      if (!rd.levelOk) ok = false;
      else if (!strcmp(point, "empty")) cfg.tank.emptyCm = (uint16_t)rd.levelCm;
      else if (!strcmp(point, "full")) cfg.tank.fullCm = (uint16_t)rd.levelCm;
      else ok = false;
    } else ok = false;
    if (ok) { configFromJson(JsonVariantConst()); configSave(); msg = "تمت المعايرة"; }
    else msg = "تعذرت المعايرة — تحقق من الحساس";
  }
  else if (!strcmp(c, "reboot")) { rebootRequested = true; msg = "سيُعاد التشغيل"; }
  else if (!strcmp(c, "wifi_reset")) { wifiResetRequested = true; msg = "سيتم مسح إعدادات WiFi"; }
  else { ok = false; msg = "أمر غير معروف"; }

  out["ok"] = ok;
  out["msg"] = msg;
  actsDirty = true;
  return ok;
}
