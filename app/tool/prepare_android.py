#!/usr/bin/env python3
"""يجهّز مجلد android بعد `flutter create` : صلاحية الإنترنت، السماح بـ HTTP المحلي، الاسم، minSdk.
الاستخدام (من مجلد app):
    flutter create --platforms=android --org com.spark --project-name spark_smart_farm .
    python3 tool/prepare_android.py
"""
import pathlib
import re

root = pathlib.Path(__file__).resolve().parent.parent
manifest = root / "android/app/src/main/AndroidManifest.xml"
m = manifest.read_text(encoding="utf-8")

if "android.permission.INTERNET" not in m:
    m = m.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
if "usesCleartextTraffic" not in m:
    # مطلوب للتحكم المحلي عبر http://192.168.x.x
    m = m.replace("<application", '<application\n        android:usesCleartextTraffic="true"', 1)
m = re.sub(r'android:label="[^"]*"', 'android:label="مزرعة سبارك"', m, count=1)
manifest.write_text(m, encoding="utf-8")

for name in ("build.gradle.kts", "build.gradle"):
    g = root / "android/app" / name
    if not g.exists():
        continue
    s = g.read_text(encoding="utf-8")
    s = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 26", s)
    s = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 26", s)
    g.write_text(s, encoding="utf-8")
    print("patched", g.name)

print("AndroidManifest جاهز")

# بعض الإضافات (مثل tflite_flutter) تستخدم Java 1.8 مع Kotlin 17؛ نحوّل الخطأ إلى تحذير
gp = root / "android/gradle.properties"
t = gp.read_text(encoding="utf-8") if gp.exists() else ""
if "kotlin.jvm.target.validation.mode" not in t:
    t = t.rstrip("\n") + "\nkotlin.jvm.target.validation.mode=warning\n"
    gp.write_text(t, encoding="utf-8")
    print("gradle.properties جاهز")

# تعطيل lintVital (يتعطل داخل بعض الإضافات في CI ولا يؤثر على الناتج)
for name, snippet in (
    ("build.gradle.kts", '\nsubprojects {\n    tasks.configureEach {\n        if (name.startsWith("lintVital") || name.startsWith("lint")) { enabled = false }\n    }\n}\n'),
    ("build.gradle", '\nsubprojects {\n    tasks.configureEach { t ->\n        if (t.name.startsWith("lintVital") || t.name.startsWith("lint")) { t.enabled = false }\n    }\n}\n'),
):
    g = root / "android" / name
    if g.exists():
        s = g.read_text(encoding="utf-8")
        if "lintVital" not in s:
            g.write_text(s + snippet, encoding="utf-8")
            print("lint disabled in", name)

# توقيع ثابت اختياري: إن وُجد مفتاح في أسرار المستودع تُثبَّت التحديثات فوق النسخة السابقة
import os
kts = root / "android/app/build.gradle.kts"
if os.environ.get("SPARK_KS_PATH") and kts.exists():
    s = kts.read_text(encoding="utf-8")
    if 'create("spark")' not in s:
        block = (
            "    signingConfigs {\n"
            '        create("spark") {\n'
            '            storeFile = file(System.getenv("SPARK_KS_PATH"))\n'
            '            storePassword = System.getenv("SPARK_KS_PASS")\n'
            '            keyAlias = "spark"\n'
            '            keyPassword = System.getenv("SPARK_KS_PASS")\n'
            "        }\n    }\n    "
        )
        s = s.replace("buildTypes {", block + "buildTypes {", 1)
        s = s.replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("spark")')
        kts.write_text(s, encoding="utf-8")
        print("signing configured")
