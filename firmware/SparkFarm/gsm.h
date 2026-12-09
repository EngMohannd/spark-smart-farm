// =====================================================================
//  رسائل SMS عبر SIM800L: تنبيهات وتقرير يومي وأوامر تحكم — تعمل دون إنترنت
//  التوصيل: SIM800L TX → GPIO19 ، GPIO12 → مقسم 1k/2k → SIM800L RX
//  التغذية: 4.0V ومحوّل قادر على 2A (نبضات الإرسال) + مكثف 1000µF قرب الوحدة، أرضي مشترك
//  الرسائل بترميز UCS2 لدعم العربية (حتى 70 حرفاً للرسالة)
//  صيغة الأوامر من رقم مصرّح: "<الرمز> <الأمر>" مثال: 1234 حالة | 1234 ري 2 10 | 1234 ايقاف
// =====================================================================
#pragma once
#include <HardwareSerial.h>
#include <WiFi.h>
#include "automation.h"

HardwareSerial gsmSerial(2);

struct GsmState {
  bool     up = false;          // الوحدة تستجيب
  bool     reg = false;         // مسجلة على الشبكة
  int8_t   csq = -1;            // قوة الإشارة 0..31
  uint16_t sentToday = 0;
  uint16_t sentHour = 0;
  uint32_t hourStart = 0;
  char     lastFrom[16] = "";
};
GsmState gsm;

// ------------------------- ترميز UCS2 -------------------------
// UTF-8 → سلسلة HEX بترميز UCS2 (حتى maxChars حرفاً)
static String utf8ToUcs2Hex(const char* s, int maxChars = 70) {
  String out;
  int n = 0;
  const uint8_t* p = (const uint8_t*)s;
  while (*p && n < maxChars) {
    uint32_t cp;
    if (*p < 0x80) cp = *p++;
    else if ((*p & 0xE0) == 0xC0 && p[1]) { cp = ((p[0] & 0x1F) << 6) | (p[1] & 0x3F); p += 2; }
    else if ((*p & 0xF0) == 0xE0 && p[1] && p[2]) { cp = ((p[0] & 0x0F) << 12) | ((p[1] & 0x3F) << 6) | (p[2] & 0x3F); p += 3; }
    else { p++; while ((*p & 0xC0) == 0x80) p++; cp = '?'; }   // خارج BMP
    char b[5]; snprintf(b, sizeof(b), "%04X", (unsigned)(cp & 0xFFFF));
    out += b; n++;
  }
  return out;
}

static bool isHexStr(const String& s) {
  if (s.length() == 0 || s.length() % 4) return false;
  for (size_t i = 0; i < s.length(); i++) if (!isxdigit((unsigned char)s[i])) return false;
  return true;
}

// HEX UCS2 → UTF-8
static String ucs2HexToUtf8(const String& h) {
  String out;
  for (size_t i = 0; i + 3 < h.length(); i += 4) {
    uint16_t cp = strtol(h.substring(i, i + 4).c_str(), nullptr, 16);
    if (cp < 0x80) out += (char)cp;
    else if (cp < 0x800) { out += (char)(0xC0 | (cp >> 6)); out += (char)(0x80 | (cp & 0x3F)); }
    else { out += (char)(0xE0 | (cp >> 12)); out += (char)(0x80 | ((cp >> 6) & 0x3F)); out += (char)(0x80 | (cp & 0x3F)); }
  }
  return out;
}

// ------------------------- طابور الإرسال -------------------------
#define SMSQ_N 10
struct SmsOut { char to[16]; char text[200]; };
static SmsOut smsQ[SMSQ_N];
static uint8_t smsQHead = 0, smsQCount = 0;

static bool smsQueueOne(const char* to, const char* text) {
  if (smsQCount >= SMSQ_N) return false;
  SmsOut& m = smsQ[(smsQHead + smsQCount) % SMSQ_N];
  strlcpy(m.to, to, sizeof(m.to));
  strlcpy(m.text, text, sizeof(m.text));
  smsQCount++;
  return true;
}

// النص الطويل يُقسّم إلى رسائل من 70 حرفاً (حد رسالة UCS2 الواحدة)، حتى 3 أجزاء
bool smsQueue(const char* to, const char* text) {
  if (!cfg.gsm.en || !to || !to[0]) return false;
  const char* p = text;
  for (int part = 0; *p && part < 3; part++) {
    const char* q = p;
    int chars = 0;
    while (*q && chars < 70) {
      q++;
      while ((*q & 0xC0) == 0x80) q++;   // تخطي بايتات تكملة UTF-8
      chars++;
    }
    char buf[200];
    size_t n = min<size_t>(q - p, sizeof(buf) - 1);
    memcpy(buf, p, n); buf[n] = 0;
    if (!smsQueueOne(to, buf)) return false;
    p = q;
  }
  return true;
}

void smsToAll(const char* text) {
  for (int i = 0; i < 3; i++) if (cfg.gsm.phones[i][0]) smsQueue(cfg.gsm.phones[i], text);
}

// ------------------------- آلة الحالات -------------------------
enum GsmPhase : uint8_t { G_OFF, G_INIT, G_IDLE, G_WAIT_PROMPT, G_WAIT_SENT, G_WAIT_REPLY };
static GsmPhase gph = G_OFF;
static uint8_t  initStep = 0;
static uint32_t gphAt = 0;
static String   gLine;
static bool     gExpectBody = false;
static char     gBodyFrom[16] = "";
static bool     gOk = false, gErr = false;

static const char* const INIT_CMDS[] = {
  "AT", "ATE0", "AT+CMGF=1", "AT+CMGDA=\"DEL ALL\"", "AT+CNMI=2,2,0,0,0", "AT+CSMP=17,167,0,8", "AT+CSCS=\"UCS2\"",
};
static const uint8_t INIT_N = sizeof(INIT_CMDS) / sizeof(INIT_CMDS[0]);

static void gsmCmd(const char* c) {
  gOk = gErr = false;
  gsmSerial.print(c); gsmSerial.print("\r");
  gphAt = millis();
}

static bool phoneAllowed(const char* from) {
  // مقارنة آخر 9 أرقام (تتجاهل +970 أو 0 في البداية)
  size_t lf = strlen(from);
  if (lf < 7) return false;
  for (int i = 0; i < 3; i++) {
    const char* p = cfg.gsm.phones[i];
    size_t lp = strlen(p);
    if (lp < 7) continue;
    size_t k = min<size_t>(9, min(lf, lp));
    if (strcmp(from + lf - k, p + lp - k) == 0) return true;
  }
  return false;
}

String gsmStatusText() {
  char b[200];
  auto f = [](float v, int d) { return isnan(v) ? String("-") : String(v, d); };
  snprintf(b, sizeof(b), "%s: %sC %s%% تربة %s/%s/%s خزان %s%% EC%s pH%s%s%s",
           cfg.net.farmName, f(rd.airT, 1).c_str(), f(rd.airH, 0).c_str(),
           f(rd.soil[0], 0).c_str(), f(rd.soil[1], 0).c_str(), f(rd.soil[2], 0).c_str(),
           f(rd.level, 0).c_str(), f(rd.ec, 1).c_str(), f(rd.ph, 1).c_str(),
           activeZone >= 0 ? " ري ق" : "", activeZone >= 0 ? String(activeZone + 1).c_str() : "");
  String s = b;
  if (cfg.power.en && pw.ok) { s += " بطارية "; s += f(pw.pct, 0); s += "%"; }
  s += WiFi.status() == WL_CONNECTED ? " نت✓" : " نت✗";
  return s;
}

// تنفيذ أمر SMS — يعيد نص الرد
static String gsmHandle(String body) {
  body.trim();
  String pin = cfg.gsm.pin;
  if (pin.length() && !body.startsWith(pin + " ")) return "";   // تجاهل صامت لما لا يبدأ بالرمز
  if (pin.length()) body = body.substring(pin.length() + 1);
  body.trim();
  String lc = body; lc.toLowerCase();

  auto arg = [&](int idx) -> int {   // الرقم رقم idx في النص (1 = الأول)
    int n = 0;
    for (size_t i = 0; i < body.length();) {
      if (isdigit((unsigned char)body[i])) {
        int v = 0;
        while (i < body.length() && isdigit((unsigned char)body[i])) v = v * 10 + (body[i++] - '0');
        if (++n == idx) return v;
      } else i++;
    }
    return -1;
  };

  if (lc.startsWith("status") || body.startsWith("حالة") || body.startsWith("الحالة")) return gsmStatusText();
  if (lc.startsWith("irr") || body.startsWith("ري")) {
    int z = arg(1), m = arg(2);
    if (z < 1 || z > NUM_ZONES) return "اكتب: ري <القطاع 1-3> <الدقائق>";
    if (m <= 0) m = cfg.zones[z - 1].defDur;
    irrigationRequest(z - 1, m, SRC_MANUAL);
    raiseAlert(SEV_INFO, "ري %s %d دقيقة بأمر SMS", cfg.zones[z - 1].name, m);
    return String("بدأ ري القطاع ") + z + " لمدة " + m + " د";
  }
  if (lc.startsWith("stop") || body.startsWith("ايقاف") || body.startsWith("إيقاف") || body.startsWith("قف")) {
    irrigationStopAll("أمر SMS");
    return "أُوقف الري";
  }
  if (lc.startsWith("fan") || body.startsWith("مروحة")) {
    bool on = lc.indexOf("on") >= 0 || body.indexOf("تشغيل") >= 0;
    actManual(A_FAN, on, 60);
    return on ? "المروحة تعمل ساعة" : "المروحة متوقفة ساعة";
  }
  if (lc.startsWith("auto") || body.startsWith("تلقائي")) {
    for (int i = 0; i < A_COUNT; i++) acts[i].manualUntil = 0;
    return "عادت كل الأجهزة للأتمتة";
  }
  return "الأوامر: حالة | ري 1 10 | ايقاف | مروحة تشغيل/ايقاف | تلقائي";
}

static void gsmOnLine(const String& line) {
  if (line.length() == 0) return;
  if (gExpectBody) {
    gExpectBody = false;
    String body = isHexStr(line) ? ucs2HexToUtf8(line) : line;
    Serial.printf("[GSM] SMS from %s: %s\n", gBodyFrom, body.c_str());
    if (!phoneAllowed(gBodyFrom)) return;
    strlcpy(gsm.lastFrom, gBodyFrom, sizeof(gsm.lastFrom));
    String reply = gsmHandle(body);
    if (reply.length()) smsQueue(gBodyFrom, reply.c_str());
    return;
  }
  if (line.startsWith("+CMT:")) {
    int a = line.indexOf('"'), b = line.indexOf('"', a + 1);
    String num = (a >= 0 && b > a) ? line.substring(a + 1, b) : "";
    if (isHexStr(num)) num = ucs2HexToUtf8(num);
    strlcpy(gBodyFrom, num.c_str(), sizeof(gBodyFrom));
    gExpectBody = true;
    return;
  }
  if (line.startsWith("+CSQ:")) { int v = line.substring(5).toInt(); gsm.csq = (v == 99) ? -1 : v; return; }
  if (line.startsWith("+CREG:")) {
    int c = line.indexOf(',');
    int st = c > 0 ? line.substring(c + 1).toInt() : 0;
    gsm.reg = (st == 1 || st == 5);
    return;
  }
  if (line == "OK" || line.startsWith("+CMGS")) gOk = true;
  else if (line.indexOf("ERROR") >= 0) gErr = true;
}

void gsmBegin() {
  if (!cfg.gsm.en) return;
  gsmSerial.begin(9600, SERIAL_8N1, PIN_GSM_RX, PIN_GSM_TX);
  gph = G_INIT; initStep = 0; gphAt = 0;
}

static uint32_t gsmDoneId = 0;   // آخر تنبيه عولج للإرسال بالرسائل

void gsmLoop() {
  if (!cfg.gsm.en) { if (gph != G_OFF) { gsmSerial.end(); gph = G_OFF; gsm.up = false; } return; }
  if (gph == G_OFF) { gsmBegin(); gsmDoneId = alertSeq; }
  uint32_t now = millis();

  // قراءة الأسطر
  while (gsmSerial.available()) {
    char c = gsmSerial.read();
    if (c == '>' && gph == G_WAIT_PROMPT) { gOk = true; continue; }
    if (c == '\r') continue;
    if (c == '\n') { String l = gLine; gLine = ""; l.trim(); gsmOnLine(l); continue; }
    if (gLine.length() < 400) gLine += c;
  }

  if (now - gsm.hourStart >= 3600000UL) { gsm.hourStart = now; gsm.sentHour = 0; }

  switch (gph) {
    case G_OFF: break;
    case G_INIT:
      if (gphAt == 0 || gOk || gErr) {      // بعض الوحدات ترفض أمراً اختيارياً: نكمل
        if (gphAt && (gOk || gErr)) initStep++;
        if (initStep >= INIT_N) { gph = G_IDLE; gsm.up = true; gphAt = now; Serial.println("[GSM] جاهز"); break; }
        gsmCmd(INIT_CMDS[initStep]);
      } else if (now - gphAt > 3000) {   // لا رد: أعد من البداية بعد 10 ثوانٍ
        gsm.up = false;
        if (now - gphAt > 10000) { initStep = 0; gphAt = 0; }
      }
      break;
    case G_IDLE: {
      static uint32_t tPoll = 0;
      if (smsQCount && gsm.reg && gsm.sentHour < cfg.gsm.maxPerHour) {
        SmsOut& m = smsQ[smsQHead];
        String cmd = String("AT+CMGS=\"") + utf8ToUcs2Hex(m.to, 16) + "\"";
        gsmCmd(cmd.c_str());
        gph = G_WAIT_PROMPT;
      } else if (now - tPoll > 30000) {   // فحص الشبكة والإشارة كل 30 ثانية
        tPoll = now;
        static bool alt = false;
        alt = !alt;
        gsmCmd(alt ? "AT+CREG?" : "AT+CSQ");
        gph = G_WAIT_REPLY;
      }
      break;
    }
    case G_WAIT_REPLY:
      if (gOk || gErr || now - gphAt > 3000) { if (!gOk && !gErr) gsm.up = false; else gsm.up = true; gph = G_IDLE; }
      break;
    case G_WAIT_PROMPT:
      if (gOk) {
        SmsOut& m = smsQ[smsQHead];
        gsmSerial.print(utf8ToUcs2Hex(m.text, 70));
        gsmSerial.write(0x1A);
        gOk = gErr = false; gphAt = now;
        gph = G_WAIT_SENT;
      } else if (gErr || now - gphAt > 5000) {
        gsmSerial.write(0x1B);   // إلغاء
        gph = G_IDLE;
        smsQHead = (smsQHead + 1) % SMSQ_N; smsQCount--;   // نتخلى عن الرسالة بعد الفشل
      }
      break;
    case G_WAIT_SENT:
      if (gOk || gErr || now - gphAt > 30000) {
        if (gOk) { gsm.sentToday++; gsm.sentHour++; }
        Serial.printf("[GSM] إرسال %s\n", gOk ? "تم" : "فشل");
        smsQHead = (smsQHead + 1) % SMSQ_N; smsQCount--;
        gph = G_IDLE;
      }
      break;
  }

  // تنبيهات بالرسائل (مع حد الساعة)
  while (gsmDoneId < alertSeq && smsQCount < SMSQ_N - 2) {
    gsmDoneId++;
    const Alert* a = alertById(gsmDoneId);
    if (a && a->sev >= cfg.gsm.minSev) {
      String t = String(a->sev == SEV_CRIT ? "⚠ " : "") + a->msg;
      smsToAll(t.c_str());
    }
  }

  // تقرير يومي + تصفير عداد اليوم
  static int lastDailyDay = -1, lastCountDay = -1;
  struct tm ti;
  bool tOk = nowUnix() && getLocalTime(&ti, 0);
  if (tOk && ti.tm_yday != lastCountDay) { if (lastCountDay >= 0) gsm.sentToday = 0; lastCountDay = ti.tm_yday; }
  if (cfg.gsm.daily && tOk && ti.tm_hour == cfg.gsm.dailyH && ti.tm_yday != lastDailyDay) {
    lastDailyDay = ti.tm_yday;
    char b[200];
    snprintf(b, sizeof(b), "تقرير اليوم: ماء %.0f لتر، سماد %.0f مل. ", dl.today.liters, dl.today.ml[0] + dl.today.ml[1]);
    String t = String(b) + gsmStatusText();
    smsToAll(t.c_str());
  }
}

void gsmToJson(JsonObject o) {
  o["en"] = cfg.gsm.en; o["up"] = gsm.up; o["reg"] = gsm.reg; o["csq"] = gsm.csq;
  o["sent"] = gsm.sentToday; o["q"] = smsQCount;
}
