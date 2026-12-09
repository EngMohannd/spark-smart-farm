// =====================================================================
//  الطاقة الشمسية والبطارية: قراءة INA219 عبر I2C + أوضاع التوفير
//  التوصيل: VIN+ ← طرف البطارية الموجب، VIN- ← إلى حمل/منظم الشحن (الشنت على الخط الموجب)
//  التيار الموجب = شحن (من الألواح)، السالب = تفريغ (تشغيل المزرعة)
// =====================================================================
#pragma once
#include <Wire.h>
#include "config.h"
#include "alerts.h"

#define I2C_INA219_ADDR 0x40

struct PowerState {
  bool    ok    = false;   // الحساس موجود ويقرأ
  float   v     = NAN;     // جهد البطارية
  float   a     = NAN;     // التيار (موجب = شحن)
  float   w     = NAN;     // القدرة
  float   pct   = NAN;     // نسبة الشحن التقديرية من الجهد
  uint8_t mode  = PM_NORMAL;
  float   whIn  = 0;       // طاقة الشحن اليوم
  float   whOut = 0;       // طاقة الاستهلاك اليوم
};
PowerState pw;

static bool inaRead16(uint8_t reg, int16_t& out) {
  Wire.beginTransmission(I2C_INA219_ADDR);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom((uint8_t)I2C_INA219_ADDR, (uint8_t)2) != 2) return false;
  out = (int16_t)((Wire.read() << 8) | Wire.read());
  return true;
}

static void inaBegin() {
  // الإعداد: 32V، ±320mV، متوسط 128 عينة للجهد والشنت، قياس مستمر
  Wire.beginTransmission(I2C_INA219_ADDR);
  Wire.write(0x00); Wire.write(0x3F); Wire.write(0xFF);
  Wire.endTransmission();
}

// وضع الطاقة الحالي (طبيعي إذا كانت الميزة معطلة أو الحساس غير موجود)
uint8_t powerMode() { return (cfg.power.en && pw.ok) ? pw.mode : (uint8_t)PM_NORMAL; }

void powerBegin() { if (cfg.power.en) inaBegin(); }

void powerLoop() {
  static uint32_t t = 0, lastInit = 0;
  uint32_t now = millis();
  if (now - t < 2000) return;
  float dtH = t ? (now - t) / 3600000.0f : 0;
  t = now;
  if (!cfg.power.en) { pw.ok = false; return; }

  int16_t busRaw, shuntRaw;
  if (!inaRead16(0x02, busRaw) || !inaRead16(0x01, shuntRaw)) {
    if (pw.ok) raiseAlert(SEV_WARN, "انقطع اتصال حساس الطاقة INA219");
    pw.ok = false;
    if (now - lastInit > 30000) { lastInit = now; inaBegin(); }
    return;
  }
  pw.ok = true;
  pw.v = ((uint16_t)busRaw >> 3) * 0.004f;               // LSB = 4mV
  float shuntV = shuntRaw * 0.00001f;                     // LSB = 10µV
  pw.a = shuntV / cfg.power.shuntOhm;
  pw.w = pw.v * pw.a;
  if (pw.w > 0) pw.whIn += pw.w * dtH; else pw.whOut += -pw.w * dtH;

  // نسبة تقديرية من الجهد. الجهد ينخفض تحت الحمل، لذلك نضيف تعويضاً صغيراً عند التفريغ
  float vComp = pw.v + (pw.a < 0 ? min(0.4f, -pw.a * 0.02f) : 0);
  float pct = 100.0f * (vComp - cfg.power.vEmpty) / (cfg.power.vFull - cfg.power.vEmpty);
  pct = constrain(pct, 0.0f, 100.0f);
  pw.pct = isnan(pw.pct) ? pct : pw.pct * 0.8f + pct * 0.2f;   // تنعيم

  // الأوضاع مع هامش 5% لمنع التذبذب
  uint8_t m = pw.mode;
  if (pw.pct < cfg.power.critAt) m = PM_CRIT;
  else if (pw.pct < cfg.power.saveAt) m = (m == PM_CRIT && pw.pct < cfg.power.critAt + 5) ? PM_CRIT : PM_SAVE;
  else if (pw.pct >= cfg.power.saveAt + 5) m = PM_NORMAL;
  if (m != pw.mode) {
    if (m == PM_CRIT)      raiseAlert(SEV_CRIT, "البطارية حرجة (%.0f%%) — أُوقفت الأتمتة غير الضرورية", pw.pct);
    else if (m == PM_SAVE) raiseAlert(SEV_WARN, "وضع توفير الطاقة: البطارية %.0f%%", pw.pct);
    else                   raiseAlert(SEV_INFO, "عادت الطاقة للوضع الطبيعي (%.0f%%)", pw.pct);
    pw.mode = m;
  }
}

void powerResetDaily() { pw.whIn = 0; pw.whOut = 0; }
