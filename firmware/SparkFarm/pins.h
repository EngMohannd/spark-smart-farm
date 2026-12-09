// =====================================================================
//  SPARK Smart Farm — خريطة الأطراف (ESP32 DevKit V1 / WROOM-32, 38 pin)
// =====================================================================
#pragma once
#include <Arduino.h>

// ---------- I2C (شاشة LCD 20x4 + حساس الإضاءة BH1750 + موسّع PCF8574) ----------
#define PIN_SDA            21
#define PIN_SCL            22
#define I2C_LCD_ADDR       0x27   // جرّب 0x3F إذا لم تظهر الكتابة
#define I2C_BH1750_ADDR    0x23
#define I2C_PCF8574_ADDR   0x20

// ---------- مدخلات تماثلية (ADC1 فقط لأنها تعمل مع WiFi) ----------
#define PIN_SOIL_1         36   // VP  - حساس رطوبة تربة سعوي القطاع 1
#define PIN_SOIL_2         39   // VN  - القطاع 2
#define PIN_SOIL_3         34   //     - القطاع 3
#define PIN_EC             35   //     - حساس الموصلية EC (DFRobot Gravity)
#define PIN_PH             32   //     - حساس الحموضة pH (Gravity / PH-4502C عبر مقسم جهد)

// ---------- مدخلات رقمية ----------
#define PIN_DHT            4    // DHT22 حرارة ورطوبة الهواء
#define PIN_ONEWIRE        15   // DS18B20 حرارة محلول السماد (لتعويض EC)
#define PIN_US_TRIG        5    // JSN-SR04T مستوى خزان المحلول
#define PIN_US_ECHO        18   // (عبر مقسم جهد 5V→3.3V)
#define PIN_FLOW           23   // حساس التدفق YF-S201
// العوامة انتقلت إلى PCF8574 P5 (انظر PCF_FLOAT) لتحرير GPIO19 لوحدة GSM
#define PIN_GSM_RX         19   // ← TX وحدة SIM800L
#define PIN_GSM_TX         12   // → RX وحدة SIM800L عبر مقسم جهد 1k/2k إلى GND
                                //   (المقسم يُبقي GPIO12 منخفضاً عند الإقلاع — ضروري لأنه طرف إقلاع)
#define PIN_BUTTON         0    // زر BOOT: ضغطة = صفحة الشاشة التالية، 8 ثوانٍ = إعادة ضبط WiFi
#define PIN_STATUS_LED     2    // ليد اللوحة

// ---------- مخارج مباشرة (وحدة ريليه 8 قنوات + MOSFET للمضخات التمعجية) ----------
#define PIN_PUMP           13   // المضخة الرئيسية (ريليه/كونتاكتور)
#define PIN_VALVE_1        14   // محبس كهربائي القطاع 1
#define PIN_VALVE_2        27   // القطاع 2
#define PIN_VALVE_3        26   // القطاع 3
#define PIN_FAN            25   // مروحة التهوية
#define PIN_DOSE_A         16   // مضخة تمعجية سماد A   (MOSFET IRLZ44N)
#define PIN_DOSE_B         17   // مضخة تمعجية سماد B
#define PIN_DOSE_PH        33   // مضخة تمعجية خافض pH

// ---------- مخارج عبر موسّع PCF8574 (رقم البت) ----------
#define PCF_LIGHT          0    // الإنارة التكميلية
#define PCF_MIST           1    // الضباب / التبريد
#define PCF_MIXER          2    // خلاط خزان السماد
#define PCF_FILL           3    // محبس تعبئة الخزان
#define PCF_BUZZER         4    // صفارة إنذار
#define PCF_FLOAT          5    // مدخل: عوامة الحد الأدنى إلى GND (تُغلق عند وجود الماء)
// 6..7 احتياط

// وحدات الريليه الشائعة تعمل بالمنطق المنخفض (LOW = تشغيل)
#define RELAY_ACTIVE_LOW   true
#define PCF_ACTIVE_LOW     true
// مخارج MOSFET تعمل بالمنطق العالي
