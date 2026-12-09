// =====================================================================
//  التسميد الآلي: ضبط EC و pH في خزان المحلول، أو الحقن المباشر أثناء الري
// =====================================================================
#pragma once
#include "power.h"
#include "config.h"
#include "sensors.h"
#include "actuators.h"
#include "alerts.h"

enum FertState : uint8_t { F_IDLE, F_DOSING, F_MIXING, F_SETTLING };
const char* FERT_STATE_NAMES[] = {"idle", "dosing", "mixing", "settling"};

struct DosePump {
  ActId    act;
  uint32_t stopAt;      // millis() لإيقاف المضخة
  float    mlToday;
  float    mlHour;
  float    mlRunning;   // كمية الجرعة الجارية
};

DosePump dose[3] = {
  {A_DOSE_A, 0, 0, 0, 0},
  {A_DOSE_B, 0, 0, 0, 0},
  {A_DOSE_PH, 0, 0, 0, 0},
};

FertState fertState = F_IDLE;
uint32_t  fertStateAt = 0;
uint32_t  fertLastCheck = 0;
uint32_t  hourWindowStart = 0;
char      fertLastAction[64] = "—";

// وضع الحقن المباشر
float injDelivered[2] = {0, 0};
float injLitersStart = 0;
bool  injActive = false;

CondAlert caEcHigh, caPhLow, caDoseLimit, caInjNoFlow;

static void fertSetState(FertState s) { fertState = s; fertStateAt = millis(); actsDirty = true; }

// تشغيل مضخة جرعات لكمية محددة بالمل (يحترم حد الأمان بالساعة)
bool doseStart(int p, float ml, bool force = false) {
  if (p < 0 || p > 2 || ml <= 0) return false;
  DosePump& d = dose[p];
  if (!force && d.mlHour + ml > cfg.fert.maxMlHour) {
    condAlert(caDoseLimit, true, SEV_WARN, 60, "تم بلوغ الحد الأقصى للتسميد بالساعة — أوقفت الجرعات مؤقتاً");
    return false;
  }
  float rate = max(1.0f, cfg.fert.pumpMlMin[p]);       // مل/دقيقة
  uint32_t ms = (uint32_t)(ml / rate * 60000.0f);
  ms = min<uint32_t>(ms, 180000UL);                     // حد 3 دقائق للدفعة
  d.stopAt = millis() + ms;
  d.mlRunning = ml;
  d.mlToday += ml;
  d.mlHour += ml;
  actSet(d.act, true);
  return true;
}

bool anyDoseRunning() {
  for (int i = 0; i < 3; i++) if (acts[dose[i].act].on) return true;
  return false;
}

void doseStopAll() {
  for (int i = 0; i < 3; i++) { actSet(dose[i].act, false); dose[i].stopAt = 0; }
}

// حقن مباشر: يُستدعى أثناء تشغيل مضخة الري لقطاع مفعّل له التسميد
void fertInjectBegin() {
  injDelivered[0] = injDelivered[1] = 0;
  injLitersStart = rd.litersToday;
  injActive = true;
}

void fertInjectEnd() {
  injActive = false;
  actSet(A_DOSE_A, false); actSet(A_DOSE_B, false);
}

void fertInjectTick(uint32_t pumpOnSec) {
  if (!injActive || cfg.fert.mode != FERT_INJECT) return;
  float liters = rd.litersToday - injLitersStart;
  condAlert(caInjNoFlow, pumpOnSec > 30 && liters < 0.05f, SEV_WARN, 30,
            "الحقن المباشر يحتاج حساس تدفق: لم يُرصد ماء فلم يُحقن سماد");
  float sum = max(0.01f, cfg.fert.ratioA + cfg.fert.ratioB);
  float need[2] = {liters * cfg.fert.injMlPerL * cfg.fert.ratioA / sum,
                   liters * cfg.fert.injMlPerL * cfg.fert.ratioB / sum};
  for (int p = 0; p < 2; p++) {
    float deficit = need[p] - injDelivered[p];
    if (deficit >= 1.0f && !acts[dose[p].act].on) {
      float ml = min(deficit, 10.0f);
      if (doseStart(p, ml)) injDelivered[p] += ml;
    }
  }
}

void fertigationBegin() {
  hourWindowStart = millis();
}

void fertigationLoop() {
  uint32_t now = millis();

  // إيقاف المضخات التي انتهت جرعتها
  for (int i = 0; i < 3; i++) {
    if (dose[i].stopAt && (int32_t)(now - dose[i].stopAt) >= 0) {
      actSet(dose[i].act, false);
      dose[i].stopAt = 0;
    }
  }
  // نافذة الساعة لحد الأمان
  if (now - hourWindowStart >= 3600000UL) {
    hourWindowStart = now;
    for (int i = 0; i < 3; i++) dose[i].mlHour = 0;
    caDoseLimit.active = false;
  }

  if (cfg.fert.mode == FERT_OFF) {
    if (fertState != F_IDLE) { doseStopAll(); if (!actManualActive(A_MIXER)) actSet(A_MIXER, false); fertSetState(F_IDLE); }
    return;
  }
  if (cfg.fert.mode != FERT_AUTO) {
    if (fertState == F_DOSING && !anyDoseRunning()) fertSetState(F_IDLE);
    return;
  }

  // البطارية حرجة: لا نبدأ جرعات أو خلطاً جديداً
  if (powerMode() == PM_CRIT && fertState == F_IDLE) return;

  // ---------------- الوضع التلقائي: آلة حالات ----------------
  switch (fertState) {
    case F_IDLE: {
      if (now - fertLastCheck < 15000) break;
      fertLastCheck = now;
      if (!waterOkForPump()) break;               // لا تسميد في خزان شبه فارغ
      if (isnan(rd.ec) && isnan(rd.ph)) break;

      condAlert(caEcHigh, !isnan(rd.ec) && rd.ec > cfg.fert.ecTarget + cfg.alerts.ecMaxDev, SEV_WARN, 120,
                "الموصلية EC أعلى من الهدف — خفّف المحلول بالماء");
      condAlert(caPhLow, !isnan(rd.ph) && rd.ph < cfg.fert.phMin - 0.3f, SEV_WARN, 120,
                "pH المحلول منخفض — يحتاج رافع pH يدوياً");

      if (!isnan(rd.ec) && rd.ec < cfg.fert.ecTarget - cfg.fert.ecHyst) {
        float mx = max(cfg.fert.ratioA, cfg.fert.ratioB);
        if (mx <= 0) mx = 1;
        bool a = doseStart(0, cfg.fert.doseMl * cfg.fert.ratioA / mx);
        bool b = doseStart(1, cfg.fert.doseMl * cfg.fert.ratioB / mx);
        if (a || b) {
          snprintf(fertLastAction, sizeof(fertLastAction), "جرعة A+B عند EC %.2f", rd.ec);
          actSet(A_MIXER, true);
          fertSetState(F_DOSING);
        }
      } else if (!isnan(rd.ph) && rd.ph > cfg.fert.phMax) {
        if (doseStart(2, cfg.fert.phDoseMl)) {
          snprintf(fertLastAction, sizeof(fertLastAction), "جرعة خافض pH عند %.2f", rd.ph);
          actSet(A_MIXER, true);
          fertSetState(F_DOSING);
        }
      }
      break;
    }
    case F_DOSING:
      if (!anyDoseRunning()) { actSet(A_MIXER, true); fertSetState(F_MIXING); }
      break;
    case F_MIXING:
      if (now - fertStateAt >= cfg.fert.mixSec * 1000UL) {
        if (!actManualActive(A_MIXER)) actSet(A_MIXER, false);
        fertSetState(F_SETTLING);
      }
      break;
    case F_SETTLING:
      if (now - fertStateAt >= cfg.fert.settleSec * 1000UL) { fertLastCheck = 0; fertSetState(F_IDLE); }
      break;
  }
}

void fertResetDaily() { for (int i = 0; i < 3; i++) dose[i].mlToday = 0; }
