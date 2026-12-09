// =====================================================================
//  الأتمتة العامة: المناخ (مروحة/ضباب/إنارة)، تعبئة الخزان، الإنذارات، الأمان
// =====================================================================
#pragma once
#include "config.h"
#include "sensors.h"
#include "actuators.h"
#include "alerts.h"
#include "irrigation.h"
#include "fertigation.h"
#include "power.h"
#include "crops.h"
#include "daylog.h"

CondAlert caTempHigh, caTempLow, caHumHigh, caSoil[NUM_ZONES], caDht, caSoilSensor[NUM_ZONES],
          caLevel, caEcSensor, caPhSensor, caTankLow, caFungal;

// مؤشر خطر الأمراض الفطرية: ساعات متراكمة من رطوبة عالية (≥85%) مع حرارة معتدلة (15–27°م)
// يزيد بالزمن الفعلي عند تحقق الظروف، وينقص بنصف السرعة عند زوالها. يرسله الجهاز للتطبيق كـ s.risk
float fungalRiskH = 0;
static uint32_t fungalAt = 0;
static void fungalRiskLoop() {
  uint32_t now = millis();
  float dtH = fungalAt ? (now - fungalAt) / 3600000.0f : 0;
  fungalAt = now;
  if (isnan(rd.airT) || isnan(rd.airH)) return;
  bool fav = rd.airH >= 85 && rd.airT >= 15 && rd.airT <= 27;
  fungalRiskH += fav ? dtH : -dtH * 0.5f;
  fungalRiskH = constrain(fungalRiskH, 0.0f, 48.0f);
}

static uint32_t mistPhaseAt = 0;
static bool     mistPhaseOn = false;

static bool inTimeWindow(int nowMin, int onMin, int offMin) {
  if (onMin == offMin) return false;
  if (onMin < offMin) return nowMin >= onMin && nowMin < offMin;
  return nowMin >= onMin || nowMin < offMin;   // نافذة تعبر منتصف الليل
}

static void climateLoop() {
  ClimateCfg& c = cfg.climate;
  uint32_t now = millis();

  uint8_t pm = powerMode();

  // ---- المروحة: تشغيل فوق الحد، إيقاف تحت (الحد - الهامش) ----
  // وضع التوفير يرفع حد التشغيل 3 درجات، والوضع الحرج يوقفها
  if (c.fanAuto && !actManualActive(A_FAN) && !isnan(rd.airT)) {
    float on = c.fanOn + (pm == PM_SAVE ? 3.0f : 0.0f);
    if (pm == PM_CRIT) actSet(A_FAN, false);
    else if (rd.airT >= on) actSet(A_FAN, true);
    else if (rd.airT <= on - c.fanHyst) actSet(A_FAN, false);
  }

  // ---- الضباب: نبضات تشغيل/إيقاف عند الجفاف أو الحرارة العالية ----
  if (c.mistAuto && !actManualActive(A_MIST)) {
    bool need = (!isnan(rd.airH) && rd.airH < c.mistHumMin) || (!isnan(rd.airT) && rd.airT >= c.mistTempOn);
    if (!isnan(rd.airH) && rd.airH > 85) need = false;   // لا ضباب في رطوبة عالية (أمراض فطرية)
    if (pm != PM_NORMAL) need = false;                    // توفير الطاقة
    if (!need) { actSet(A_MIST, false); mistPhaseOn = false; }
    else {
      uint32_t lim = (mistPhaseOn ? c.mistOnSec : c.mistOffSec) * 1000UL;
      if (now - mistPhaseAt >= lim) {
        mistPhaseOn = !mistPhaseOn; mistPhaseAt = now;
        actSet(A_MIST, mistPhaseOn);
      }
    }
  }

  // ---- الإنارة التكميلية حسب الوقت وشدة الضوء ----
  if (c.lightAuto && !actManualActive(A_LIGHT)) {
    struct tm ti;
    if (nowUnix() && getLocalTime(&ti, 0)) {
      int nm = ti.tm_hour * 60 + ti.tm_min;
      bool win = inTimeWindow(nm, c.lightOnH * 60 + c.lightOnM, c.lightOffH * 60 + c.lightOffM);
      bool dark = isnan(rd.lux) || rd.lux < c.luxMin;
      // هامش لمنع الوميض: إذا كانت تعمل لا نطفئها إلا إذا زاد الضوء كثيراً
      if (acts[A_LIGHT].on && !isnan(rd.lux) && rd.lux < c.luxMin * 3) dark = true;
      actSet(A_LIGHT, win && dark && pm == PM_NORMAL);
    }
  }
}

static void tankLoop() {
  if (!cfg.tank.autoFill || actManualActive(A_FILL)) return;
  if (cfg.tank.ultrasonic && rd.levelOk) {
    if (rd.level <= cfg.tank.fillStart) actSet(A_FILL, true);
    else if (rd.level >= cfg.tank.fillStop) actSet(A_FILL, false);
  } else if (cfg.tank.useFloat) {
    // بدون حساس مستوى: نعبّئ عند انخفاض العوامة لمدة أقصاها 20 دقيقة
    if (rd.lowWater) actSet(A_FILL, true);
    else if (acts[A_FILL].on && actOnSeconds(A_FILL) > 120) actSet(A_FILL, false);
  }
  if (acts[A_FILL].on && actOnSeconds(A_FILL) > 1200) {
    actSet(A_FILL, false);
    raiseAlert(SEV_CRIT, "التعبئة استمرت 20 دقيقة دون امتلاء — تحقق من مصدر الماء أو التسريب");
    acts[A_FILL].manualUntil = millis() + 3600000UL;   // إيقاف التعبئة التلقائية ساعة
  }
}

static void alertsLoop() {
  AlertCfg& a = cfg.alerts;
  char buf[120];
  if (!isnan(rd.airT)) {
    snprintf(buf, sizeof(buf), "الحرارة مرتفعة في البيت المحمي (%.1f°م)", rd.airT);
    condAlert(caTempHigh, rd.airT >= a.tempHigh, SEV_WARN, 60, buf);
    snprintf(buf, sizeof(buf), "الحرارة منخفضة في البيت المحمي (%.1f°م)", rd.airT);
    condAlert(caTempLow, rd.airT <= a.tempLow, SEV_WARN, 60, buf);
  }
  if (!isnan(rd.airH)) {
    snprintf(buf, sizeof(buf), "رطوبة الهواء مرتفعة (%.0f%%) — خطر أمراض فطرية", rd.airH);
    condAlert(caHumHigh, rd.airH >= a.humHigh, SEV_WARN, 120, buf);
  }
  for (int z = 0; z < NUM_ZONES; z++) {
    if (!isnan(rd.soil[z])) {
      snprintf(buf, sizeof(buf), "رطوبة التربة منخفضة في %s (%.0f%%)", cfg.zones[z].name, rd.soil[z]);
      condAlert(caSoil[z], rd.soil[z] < a.soilCrit, SEV_CRIT, 60, buf);
    }
    snprintf(buf, sizeof(buf), "انقطع اتصال حساس رطوبة التربة في %s", cfg.zones[z].name);
    condAlert(caSoilSensor[z], isnan(rd.soil[z]) && millis() > 30000, SEV_WARN, 240, buf);
  }
  fungalRiskLoop();
  snprintf(buf, sizeof(buf), "ظروف مواتية للفطريات منذ %.0f ساعات — افحص النباتات", fungalRiskH);
  condAlert(caFungal, fungalRiskH >= 6, SEV_WARN, 360, buf);
  condAlert(caDht, !rd.dhtOk && millis() > 30000, SEV_WARN, 240, "انقطع اتصال حساس الحرارة والرطوبة DHT22");
  condAlert(caLevel, cfg.tank.ultrasonic && !rd.levelOk && millis() > 30000, SEV_WARN, 240,
            "تعذر قراءة حساس مستوى الخزان");
  condAlert(caTankLow, rd.lowWater || (rd.levelOk && rd.level < cfg.tank.minForPump), SEV_CRIT, 60,
            "مستوى الماء في الخزان منخفض جداً");
  if (cfg.fert.mode == FERT_AUTO) {
    condAlert(caEcSensor, isnan(rd.ec) || rd.ec <= 0.01f, SEV_WARN, 240, "قراءة حساس EC غير صالحة — تحقق من الحساس");
    condAlert(caPhSensor, isnan(rd.ph), SEV_WARN, 240, "قراءة حساس pH غير صالحة — تحقق من الحساس أو المعايرة");
  }
}

// قواعد أمان مستقلة عن أي منطق آخر
static void safetyLoop() {
  // المضخة لا تعمل بدون محبس مفتوح
  bool anyValve = acts[A_V1].on || acts[A_V2].on || acts[A_V3].on;
  if (acts[A_PUMP].on && !anyValve) { actSet(A_PUMP, false); raiseAlert(SEV_WARN, "أُطفئت المضخة: لا يوجد محبس مفتوح"); }
  // حد أقصى مطلق لتشغيل المضخة: 90 دقيقة
  if (actOnSeconds(A_PUMP) > 5400) { irrigationStopAll("تجاوز الحد الأقصى للتشغيل"); }
  // مضخات الجرعات لا تتجاوز 3 دقائق متواصلة
  for (int i = A_DOSE_A; i <= A_DOSE_PH; i++)
    if (actOnSeconds((ActId)i) > 185) actSet((ActId)i, false);
}

static void buzzerLoop() {
  bool want = cfg.alerts.buzzer && (int32_t)(buzzerUntil - millis()) > 0;
  if (actManualActive(A_BUZZER)) return;
  // نمط متقطع
  actSet(A_BUZZER, want && ((millis() / 400) % 2 == 0));
}

static void dailyResetLoop() {
  static int lastDay = -1;
  struct tm ti;
  if (!nowUnix() || !getLocalTime(&ti, 0)) return;
  if (lastDay != -1 && ti.tm_yday != lastDay) {
    rd.litersToday = 0;
    fertResetDaily();
    powerResetDaily();
  }
  lastDay = ti.tm_yday;
}

void automationLoop() {
  static uint32_t t = 0;
  if (millis() - t < 500) return;
  t = millis();
  powerLoop();
  climateLoop();
  tankLoop();
  seasonLoop();
  daylogLoop();
  safetyLoop();
  buzzerLoop();
  static uint32_t tA = 0;
  if (millis() - tA >= 5000) { tA = millis(); alertsLoop(); dailyResetLoop(); }
}

// الصحة العامة للعرض: 0 جيد، 1 تنبيه، 2 حرج
uint8_t farmHealth() {
  uint8_t h = 0;
  for (int z = 0; z < NUM_ZONES; z++) if (caSoil[z].active) h = 2;
  if (caTankLow.active || caDry.active || caNoFlow.active) h = 2;
  if (h < 2 && (caTempHigh.active || caTempLow.active || caHumHigh.active || caFungal.active || caDht.active || caEcHigh.active))
    h = 1;
  return h;
}
