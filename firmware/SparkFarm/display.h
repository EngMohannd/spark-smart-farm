// =====================================================================
//  شاشة LCD 20x4 (I2C) في لوحة التحكم — 4 صفحات تتبدل تلقائياً أو بزر BOOT
//  (شاشات HD44780 لا تدعم العربية، لذلك تُعرض بالإنجليزية المختصرة)
// =====================================================================
#pragma once
#include <LiquidCrystal_I2C.h>
#include "pins.h"
#include "sensors.h"
#include "irrigation.h"
#include "fertigation.h"
#include "power.h"

LiquidCrystal_I2C lcd(I2C_LCD_ADDR, 20, 4);
bool    lcdPresent = false;
uint8_t lcdPage = 0;
uint32_t lcdPageAt = 0;
#define LCD_PAGES 4
static const char* const FERT_MODE_SHORT[] = {"OFF", "AUTO", "MAN", "INJ"};
static const char* const HEALTH_SHORT[] = {"OK", "WARN", "CRIT"};

void displayBegin() {
  Wire.beginTransmission(I2C_LCD_ADDR);
  lcdPresent = (Wire.endTransmission() == 0);
  if (!lcdPresent) { Serial.println("[LCD] غير موجودة"); return; }
  lcd.init();
  lcd.backlight();
  lcd.setCursor(0, 0); lcd.print("  SPARK SMART FARM  ");
  lcd.setCursor(0, 1); lcd.print(" Fertigation v" FW_VERSION);
  lcd.setCursor(0, 2); lcd.print("   Starting WiFi... ");
  lcd.setCursor(0, 3); lcd.print("AP: SPARK-FARM-xxxx ");
}

static void lcdLine(uint8_t row, const char* fmt, ...) {
  char buf[32];
  va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof(buf), fmt, ap); va_end(ap);
  size_t n = strlen(buf);
  while (n < 20) buf[n++] = ' ';
  buf[20] = 0;
  lcd.setCursor(0, row); lcd.print(buf);
}

static String fmtF(float v, int dec) { return isnan(v) ? String("--") : String(v, dec); }

void displayNextPage() { lcdPage = (lcdPage + 1) % LCD_PAGES; lcdPageAt = millis(); }

void displayLoop(bool wifiOk, bool mqttOk, const char* ip) {
  static uint32_t t = 0;
  if (!lcdPresent || millis() - t < 1000) return;
  t = millis();
  if (millis() - lcdPageAt > 6000) displayNextPage();

  struct tm ti; char clock[6] = "--:--";
  if (nowUnix() && getLocalTime(&ti, 0)) strftime(clock, sizeof(clock), "%H:%M", &ti);

  switch (lcdPage) {
    case 0:
      lcdLine(0, "SPARK FARM    %s", clock);
      lcdLine(1, "T:%sC H:%s%% V:%s", fmtF(rd.airT, 1).c_str(), fmtF(rd.airH, 0).c_str(), fmtF(rd.vpd, 1).c_str());
      lcdLine(2, "Soil %s %s %s %%", fmtF(rd.soil[0], 0).c_str(), fmtF(rd.soil[1], 0).c_str(), fmtF(rd.soil[2], 0).c_str());
      if (activeZone >= 0) lcdLine(3, "Z%d %-8s %3lum", activeZone + 1, phaseName(), (unsigned long)(zoneSecondsLeft(activeZone) / 60));
      else lcdLine(3, "Irrigation: idle");
      break;
    case 1:
      lcdLine(0, "Tank %s%% %s", fmtF(rd.level, 0).c_str(), rd.lowWater ? "LOW!" : "");
      lcdLine(1, "EC %s/%s pH %s", fmtF(rd.ec, 2).c_str(), fmtF(cfg.fert.ecTarget, 1).c_str(), fmtF(rd.ph, 1).c_str());
      lcdLine(2, "Wt %sC F %sL/m", fmtF(rd.waterT, 1).c_str(), fmtF(rd.flowLpm, 1).c_str());
      lcdLine(3, "Fert:%s %s", FERT_MODE_SHORT[cfg.fert.mode % 4], FERT_STATE_NAMES[fertState]);
      break;
    case 2:
      lcdLine(0, "Pump:%s Fan:%s", acts[A_PUMP].on ? "ON " : "OFF", acts[A_FAN].on ? "ON" : "OFF");
      lcdLine(1, "Light:%s Mist:%s", acts[A_LIGHT].on ? "ON " : "OFF", acts[A_MIST].on ? "ON" : "OFF");
      lcdLine(2, "Fill:%s Mix:%s", acts[A_FILL].on ? "ON " : "OFF", acts[A_MIXER].on ? "ON" : "OFF");
      if (cfg.power.en && pw.ok) {
        static const char* PM_SHORT[3] = {"OK", "SAVE", "CRIT"};
        lcdLine(3, "Bat %s%% %sV %s", fmtF(pw.pct, 0).c_str(), fmtF(pw.v, 1).c_str(), PM_SHORT[powerMode() % 3]);
      } else {
        lcdLine(3, "Lux:%s Water:%sL", fmtF(rd.lux, 0).c_str(), fmtF(rd.litersToday, 0).c_str());
      }
      break;
    case 3:
      lcdLine(0, "WiFi:%s %ddBm", wifiOk ? "OK" : "--", wifiOk ? (int)WiFi.RSSI() : 0);
      lcdLine(1, "IP:%s", ip);
      lcdLine(2, "Cloud:%s Hlth:%s", mqttOk ? "OK" : "--", HEALTH_SHORT[farmHealth() % 3]);
      lcdLine(3, "ID:%s", cfg.net.deviceId);
      break;
  }
}
