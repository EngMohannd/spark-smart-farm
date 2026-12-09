// =====================================================================
//  الري: 3 قطاعات، أوضاع (يدوي / تلقائي حسب رطوبة التربة / مجدول)،
//  تسلسل آمن (فتح المحبس ثم المضخة)، حماية من التشغيل الجاف وانعدام التدفق
// =====================================================================
#pragma once
#include "power.h"
#include "weather.h"
#include "config.h"
#include "sensors.h"
#include "actuators.h"
#include "alerts.h"
#include "fertigation.h"

enum IrrSource : uint8_t { SRC_MANUAL = 0, SRC_AUTO = 1, SRC_SCHED = 2 };
const char* SRC_NAMES[] = {"يدوي", "تلقائي", "مجدول"};

enum IrrPhase : uint8_t { P_IDLE, P_OPENING, P_RUNNING, P_STOPPING };

struct ZoneRun {
  bool     queued = false;
  uint16_t qMinutes = 0;
  uint8_t  qSource = SRC_MANUAL;
  uint32_t lastEndMs = 0;
  bool     everRan = false;
  float    lastLiters = 0;
  uint32_t lastEndUnix = 0;
  int16_t  lastSchedKey = -1;   // لمنع تكرار نفس الموعد في الدقيقة ذاتها
};

ZoneRun zr[NUM_ZONES];

int      activeZone = -1;
IrrPhase phase = P_IDLE;
uint32_t phaseAt = 0;
uint32_t runStartMs = 0;
uint32_t runDurSec = 0;
uint8_t  runSource = SRC_MANUAL;
float    runLitersStart = 0;
uint32_t noFlowSince = 0;

CondAlert caDry, caNoFlow;

static void setPhase(IrrPhase p) { phase = p; phaseAt = millis(); actsDirty = true; }

// طلب ري (يدخل الطابور إن كان قطاع آخر يعمل)
bool irrigationRequest(int zone, uint16_t minutes, uint8_t source) {
  if (zone < 0 || zone >= NUM_ZONES) return false;
  if (minutes == 0) minutes = cfg.zones[zone].defDur;
  minutes = min<uint16_t>(minutes, cfg.zones[zone].maxDur);
  if (activeZone == zone) return true;
  zr[zone].queued = true;
  zr[zone].qMinutes = minutes;
  zr[zone].qSource = source;
  actsDirty = true;
  return true;
}

void irrigationStop(int zone, const char* reason) {
  if (zone >= 0 && zone < NUM_ZONES) zr[zone].queued = false;
  if (zone == activeZone && phase != P_IDLE && phase != P_STOPPING) {
    actSet(A_PUMP, false);
    fertInjectEnd();
    setPhase(P_STOPPING);
    if (reason && *reason)
      raiseAlert(SEV_INFO, "إيقاف ري %s: %s", cfg.zones[zone].name, reason);
  }
}

void irrigationStopAll(const char* reason) {
  for (int z = 0; z < NUM_ZONES; z++) zr[z].queued = false;
  if (activeZone >= 0) irrigationStop(activeZone, reason);
}

uint32_t zoneSecondsLeft(int zone) {
  if (zone != activeZone || phase != P_RUNNING) return 0;
  uint32_t el = (millis() - runStartMs) / 1000;
  return el >= runDurSec ? 0 : runDurSec - el;
}

static void startNextQueued() {
  for (int z = 0; z < NUM_ZONES; z++) {
    if (!zr[z].queued) continue;
    zr[z].queued = false;
    if (!waterOkForPump()) {
      condAlert(caDry, true, SEV_CRIT, 30, "مستوى الماء في الخزان منخفض — تم منع تشغيل المضخة");
      return;
    }
    activeZone = z;
    runDurSec = (uint32_t)zr[z].qMinutes * 60;
    runSource = zr[z].qSource;
    // إغلاق أي محبس آخر وفتح محبس القطاع
    for (int k = 0; k < NUM_ZONES; k++) if (k != z) actSet(valveFor(k), false);
    actSet(valveFor(z), true);
    setPhase(P_OPENING);
    raiseAlert(SEV_INFO, "بدأ الري %s لـ%s لمدة %u دقائق",
               SRC_NAMES[runSource], cfg.zones[z].name, zr[z].qMinutes);
    return;
  }
}

// المدة النهائية بعد الطقس والطاقة (0 = لا ري)
static uint16_t effectiveDur(uint16_t base, uint8_t pm, bool critDry) {
  if (pm == PM_CRIT) return critDry ? min<uint16_t>(5, base) : 0;
  float d = base * wxFactor();
  if (pm == PM_SAVE) d *= 0.6f;
  return (uint16_t)max(1.0f, roundf(d));
}

// فحص المواعيد والأتمتة مرة كل ثانية
static void irrigationAutomation() {
  struct tm ti;
  bool timeOk = nowUnix() != 0 && getLocalTime(&ti, 0);
  for (int z = 0; z < NUM_ZONES; z++) {
    ZoneCfg& c = cfg.zones[z];
    ZoneRun& r = zr[z];
    bool busy = (activeZone == z && phase != P_IDLE) || r.queued;

    // الطاقة: التوفير يقلل المدة إلى 60%، والحرج يسمح بري إنقاذ قصير فقط عند جفاف حرج
    uint8_t pm = powerMode();
    bool critDry = !isnan(rd.soil[z]) && rd.soil[z] < cfg.alerts.soilCrit;

    if (c.mode == MODE_AUTO && !busy) {
      bool gapOk = !r.everRan || (millis() - r.lastEndMs) >= c.minGap * 60000UL;
      // قطاع مكشوف ومطر متوقع اليوم: ننتظر المطر إلا عند الجفاف الحرج
      if (!isnan(rd.soil[z]) && rd.soil[z] < c.minM && gapOk && (!wxSkipZone(z) || critDry)) {
        uint16_t d = effectiveDur(c.defDur, pm, critDry);
        if (d) irrigationRequest(z, d, SRC_AUTO);
      }
    }

    if (c.mode == MODE_SCHEDULED && timeOk) {
      int16_t key = ti.tm_hour * 60 + ti.tm_min;
      for (int s = 0; s < NUM_SCHED; s++) {
        Schedule& sc = c.sch[s];
        if (!sc.en || sc.h != ti.tm_hour || sc.m != ti.tm_min) continue;
        if (!(sc.days & (1 << ti.tm_wday))) continue;
        if (r.lastSchedKey == key) continue;
        r.lastSchedKey = key;
        // ري ذكي: تخطّ الموعد إذا كانت التربة مشبعة أصلاً
        if (!isnan(rd.soil[z]) && rd.soil[z] >= c.maxM) {
          raiseAlert(SEV_INFO, "تخطي موعد %02d:%02d لـ%s لأن التربة رطبة (%.0f%%)",
                     sc.h, sc.m, c.name, rd.soil[z]);
          continue;
        }
        if (pm == PM_CRIT && !critDry) {
          raiseAlert(SEV_INFO, "تأجيل موعد %02d:%02d لـ%s لأن البطارية حرجة", sc.h, sc.m, c.name);
          continue;
        }
        if (wxSkipZone(z) && !critDry) {
          raiseAlert(SEV_INFO, "تخطي موعد %02d:%02d لـ%s: مطر متوقع %.0f مم", sc.h, sc.m, c.name, wx.rain[0]);
          continue;
        }
        irrigationRequest(z, effectiveDur(sc.dur, pm, critDry), SRC_SCHED);
      }
    }
  }
}

void irrigationLoop() {
  static uint32_t tAuto = 0;
  uint32_t now = millis();
  if (now - tAuto >= 1000) { tAuto = now; irrigationAutomation(); }

  switch (phase) {
    case P_IDLE:
      startNextQueued();
      break;

    case P_OPENING:   // ننتظر فتح المحبس قبل تشغيل المضخة لحماية الأنابيب
      if (now - phaseAt >= 2000) {
        actSet(A_PUMP, true);
        runStartMs = now;
        runLitersStart = rd.litersToday;
        noFlowSince = 0;
        if (cfg.fert.mode == FERT_INJECT && cfg.zones[activeZone].fert) fertInjectBegin();
        setPhase(P_RUNNING);
      }
      break;

    case P_RUNNING: {
      ZoneCfg& c = cfg.zones[activeZone];
      uint32_t el = (now - runStartMs) / 1000;
      fertInjectTick(el);
      if (el >= runDurSec) { irrigationStop(activeZone, ""); break; }
      if (!waterOkForPump()) {
        condAlert(caDry, true, SEV_CRIT, 30, "انخفض مستوى الماء أثناء الري — أوقفت المضخة");
        irrigationStop(activeZone, "نقص الماء");
        break;
      }
      if (runSource == SRC_AUTO && !isnan(rd.soil[activeZone]) && rd.soil[activeZone] >= c.maxM) {
        irrigationStop(activeZone, "وصلت التربة للرطوبة المستهدفة");
        break;
      }
      // حماية انعدام التدفق (انسداد / مضخة لا تسحب / محبس عالق)
      if (cfg.tank.flowCheck && el > 20) {
        if (rd.flowLpm < 0.3f) {
          if (!noFlowSince) noFlowSince = now;
          if (now - noFlowSince > 15000) {
            condAlert(caNoFlow, true, SEV_CRIT, 30, "لا يوجد تدفق ماء أثناء الري — تحقق من المضخة والمحابس");
            irrigationStop(activeZone, "لا يوجد تدفق");
          }
        } else noFlowSince = 0;
      }
      break;
    }

    case P_STOPPING:  // المضخة أُطفئت؛ ننتظر انخفاض الضغط ثم نغلق المحبس
      if (now - phaseAt >= 1500) {
        actSet(valveFor(activeZone), false);
        ZoneRun& r = zr[activeZone];
        r.lastEndMs = now; r.everRan = true;
        r.lastLiters = rd.litersToday - runLitersStart;
        r.lastEndUnix = nowUnix();
        raiseAlert(SEV_INFO, "انتهى ري %s (%.0f لتر)", cfg.zones[activeZone].name, r.lastLiters);
        activeZone = -1;
        caDry.active = false; caNoFlow.active = false;
        setPhase(P_IDLE);
      }
      break;
  }
}

const char* phaseName() {
  switch (phase) { case P_OPENING: return "opening"; case P_RUNNING: return "running";
                   case P_STOPPING: return "stopping"; default: return "idle"; }
}
