// =====================================================================
//  الموسم ومراحل النمو: جداول المحاصيل تضبط EC/pH وحدود رطوبة التربة تلقائياً
//  القيم إرشادية للري بالتنقيط في البيوت المحمية — عدّلها حسب تجربتك
// =====================================================================
#pragma once
#include <time.h>
#include "config.h"
#include "alerts.h"

struct Stage {
  uint16_t until;   // آخر يوم في المرحلة (من تاريخ الزراعة)
  float    ec;      // mS/cm
  float    phMin, phMax;
  uint8_t  minM, maxM;  // حدود رطوبة التربة %
  const char* name;
};

struct Crop {
  const char* key;
  uint8_t n;
  Stage st[4];
};

const Crop CROPS[] = {
  {"tomato", 4, {{14, 1.2, 5.8, 6.5, 45, 65, "شتل"}, {40, 1.8, 5.8, 6.5, 40, 60, "نمو خضري"},
                 {70, 2.2, 5.8, 6.5, 40, 60, "إزهار"}, {240, 2.5, 5.8, 6.5, 38, 58, "إثمار"}}},
  {"cucumber", 4, {{10, 1.1, 5.8, 6.3, 50, 70, "شتل"}, {30, 1.6, 5.8, 6.3, 45, 68, "نمو خضري"},
                   {45, 1.9, 5.8, 6.3, 45, 68, "إزهار"}, {150, 2.0, 5.8, 6.3, 45, 68, "إثمار"}}},
  {"pepper", 4, {{14, 1.2, 5.8, 6.5, 45, 65, "شتل"}, {45, 1.8, 5.8, 6.5, 40, 62, "نمو خضري"},
                 {75, 2.0, 5.8, 6.5, 40, 62, "إزهار"}, {240, 2.2, 5.8, 6.5, 40, 60, "إثمار"}}},
  {"eggplant", 4, {{14, 1.2, 5.8, 6.5, 45, 65, "شتل"}, {45, 2.0, 5.8, 6.5, 40, 62, "نمو خضري"},
                   {80, 2.3, 5.8, 6.5, 40, 62, "إزهار"}, {240, 2.5, 5.8, 6.5, 40, 60, "إثمار"}}},
  {"strawberry", 4, {{20, 0.9, 5.5, 6.2, 50, 70, "تجذير"}, {50, 1.2, 5.5, 6.2, 45, 65, "نمو خضري"},
                     {90, 1.4, 5.5, 6.2, 45, 65, "إزهار"}, {300, 1.6, 5.5, 6.2, 45, 65, "إثمار"}}},
  {"lettuce", 3, {{10, 0.8, 5.6, 6.2, 55, 75, "شتل"}, {30, 1.2, 5.6, 6.2, 50, 72, "نمو"},
                  {70, 1.4, 5.6, 6.2, 50, 72, "اكتمال"}, {0, 0, 0, 0, 0, 0, ""}}},
};
const int NUM_CROPS = sizeof(CROPS) / sizeof(CROPS[0]);

const Crop* cropByKey(const char* k) {
  if (!k || !k[0]) return nullptr;
  for (int i = 0; i < NUM_CROPS; i++) if (strcmp(CROPS[i].key, k) == 0) return &CROPS[i];
  return nullptr;
}

// عمر النبات بالأيام (-1 إذا لم يُحدد أو الوقت غير مضبوط)
int zoneDay(int z) {
  uint32_t now = nowUnix();
  uint32_t p = cfg.zones[z].planted;
  if (!now || !p || p > now) return -1;
  return (now - p) / 86400;
}

// رقم المرحلة الحالية أو -1. بعد آخر مرحلة تبقى الأخيرة
int zoneStage(int z, const Crop** out = nullptr) {
  const Crop* c = cropByKey(cfg.zones[z].crop);
  if (out) *out = c;
  int d = zoneDay(z);
  if (!c || d < 0) return -1;
  for (int i = 0; i < c->n; i++) if (d <= c->st[i].until) return i;
  return c->n - 1;
}

// يطبق قيم المرحلة على الإعدادات في الذاكرة (لا يكتب على الفلاش). يُستدعى كل ساعة وبعد كل تعديل
void seasonApply() {
  static int lastStage[NUM_ZONES] = {-2, -2, -2};
  for (int z = 0; z < NUM_ZONES; z++) {
    const Crop* c;
    int s = zoneStage(z, &c);
    if (s < 0) { lastStage[z] = s; continue; }
    const Stage& st = c->st[s];
    if (cfg.zones[z].stageAuto) { cfg.zones[z].minM = st.minM; cfg.zones[z].maxM = st.maxM; }
    if (cfg.fert.stageZone == z + 1) { cfg.fert.ecTarget = st.ec; cfg.fert.phMin = st.phMin; cfg.fert.phMax = st.phMax; }
    if (lastStage[z] >= 0 && lastStage[z] != s)
      raiseAlert(SEV_INFO, "%s دخل مرحلة %s (اليوم %d)", cfg.zones[z].name, st.name, zoneDay(z));
    lastStage[z] = s;
  }
}

void seasonLoop() {
  static uint32_t t = 0;
  if (t && millis() - t < 3600000UL) return;
  if (!nowUnix()) return;   // ننتظر ضبط الوقت
  t = millis();
  seasonApply();
}
