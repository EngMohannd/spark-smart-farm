import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/disease_kb.dart';
import 'crop_doctor_ai.dart';

/// مسار النموذج: ضع ملف نموذج مشروع smart-crop-doctor (TFLite) بهذا الاسم
const kModelAsset = 'assets/models/plant_disease.tflite';
const kLabelsAsset = 'assets/models/labels.txt';

/// MobileNetV3 المدرّب بـ Keras (include_preprocessing) يتوقع قيماً 0..255
/// غيّرها إلى true إذا كان نموذجك يتوقع 0..1
const kNormalizeTo01 = false;

class Candidate {
  final String label;
  final double p;
  Candidate(this.label, this.p);
  Disease? get disease => diseaseForLabel(label);
}

class DiagnosisOutput {
  final List<Candidate> ranked;
  final double affectedArea; // تقدير نسبة المساحة المصابة 0..1
  final bool simulated; // true إذا لم يتوفر النموذج
  final AiReport? ai; // تقرير طبيب النبات السحابي (إن استُخدم)
  final String? cloudError; // سبب الرجوع للتشخيص دون إنترنت
  final FarmSnapshot? snap; // قراءات المزرعة وقت التصوير
  DiagnosisOutput(this.ranked, this.affectedArea, this.simulated, {this.ai, this.cloudError, this.snap});

  Candidate get top => ranked.first;
  bool get isCloud => ai != null;
  double get confidence => ai?.confidence ?? top.p;
  double get area => ai != null && ai!.affected > 0 ? ai!.affected : affectedArea;
  String get engineLabel => ai != null ? 'سحابي · ${ai!.model.split('/').last}' : (simulated ? 'تجريبي' : 'دون إنترنت · TFLite');
}

class ScanRecord {
  final String diseaseKey;
  final String name;
  final String crop;
  final double confidence;
  final DateTime at;
  final int severity;
  final bool cloud;
  final FarmSnapshot? snap;
  ScanRecord(this.diseaseKey, this.name, this.crop, this.confidence, this.at, {this.severity = 0, this.cloud = false, this.snap});

  int? get zone => snap?.zone;

  Map<String, dynamic> toJson() => {
        'k': diseaseKey,
        'n': name,
        'c': crop,
        'p': confidence,
        't': at.millisecondsSinceEpoch,
        'sev': severity,
        'cl': cloud,
        if (snap != null) 'snap': snap!.toJson(),
      };
  factory ScanRecord.fromJson(Map<String, dynamic> j) => ScanRecord(
        j['k'] as String,
        j['n'] as String,
        j['c'] as String,
        (j['p'] as num).toDouble(),
        DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
        severity: (j['sev'] as num?)?.toInt() ?? 0,
        cloud: j['cl'] == true,
        snap: j['snap'] is Map ? FarmSnapshot.fromJson((j['snap'] as Map).cast<String, dynamic>()) : null,
      );
}

class DiagnosisService {
  DiagnosisService._();
  static final instance = DiagnosisService._();

  List<String> _labels = [];
  bool _tried = false;
  String? loadError;

  bool get modelAvailable => false; // النموذج المحلي معطّل في هذا الإصدار

  Future<bool> ensureLoaded() async {
    loadError = 'النموذج المحلي غير مفعّل في هذا الإصدار';
    return false;
  }

  /// التشخيص: السحابي أولاً (حسب الإعداد) ثم النموذج المحلي احتياطياً
  Future<DiagnosisOutput> analyze(Uint8List bytes, {String crop = 'طماطم', String part = 'ورقة', FarmSnapshot? snap}) async {
    final settings = await DoctorSettings.load();
    String? cloudError;
    final wantCloud = settings.engine != DoctorEngine.offline;
    if (wantCloud && settings.cloudReady) {
      try {
        final r = await CropDoctorAi.instance.diagnose(bytes, crop: crop, part: part, snap: snap, settings: settings);
        final ranked = [Candidate(r.diseaseKey, r.confidence), ...r.alternatives.map((a) => Candidate(a.nameAr, a.p))];
        return DiagnosisOutput(ranked, r.affected, false, ai: r, snap: snap);
      } catch (e) {
        if (settings.engine == DoctorEngine.cloud) rethrow;
        cloudError = '$e'.replaceFirst('Exception: ', '');
      }
    } else if (settings.engine == DoctorEngine.cloud) {
      throw Exception('أضف مفتاح خدمة الذكاء الاصطناعي من إعدادات طبيب النبات');
    }
    final off = await _analyzeOffline(bytes);
    return DiagnosisOutput(off.ranked, off.affectedArea, off.simulated, cloudError: cloudError, snap: snap);
  }

  Future<DiagnosisOutput> _analyzeOffline(Uint8List bytes) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw Exception('تعذر قراءة الصورة');
    final image = img.bakeOrientation(decoded);
    final area = _estimateAffectedArea(image);

    final ok = await ensureLoaded();
    if (!ok) {
      // نتيجة تجريبية واضحة الوسم عند غياب النموذج
      await Future.delayed(const Duration(milliseconds: 600));
      return DiagnosisOutput([
        Candidate('Tomato___Early_blight', 0.92),
        Candidate('Tomato___Septoria_leaf_spot', 0.05),
        Candidate('Tomato___Late_blight', 0.02),
      ], area, true);
    }

    throw StateError('unreachable');
  }

  List<double> _softmax(List<double> x) {
    final m = x.reduce(max);
    final e = x.map((v) => exp(v - m)).toList();
    final s = e.fold<double>(0, (a, b) => a + b);
    return e.map((v) => v / s).toList();
  }

  /// تقدير بسيط: نسبة البكسلات البنية/الصفراء إلى مجموع بكسلات الورقة في منتصف الصورة
  double _estimateAffectedArea(img.Image im) {
    final small = img.copyResizeCropSquare(im, size: 96);
    var green = 0, lesion = 0;
    for (var y = 8; y < 88; y++) {
      for (var x = 8; x < 88; x++) {
        final p = small.getPixel(x, y);
        final r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
        final mx = max(r, max(g, b)), mn = min(r, min(g, b));
        final sat = mx == 0 ? 0 : (mx - mn) / mx;
        if (mx < 30 || sat < 0.15) continue; // خلفية رمادية/داكنة جداً
        if (g >= r && g > b) {
          green++;
        } else if (r >= g && r > b + 15) {
          lesion++;
        }
      }
    }
    final total = green + lesion;
    if (total < 200) return 0;
    return lesion / total;
  }

  // ------------------------------ سجل الفحوصات ------------------------------
  static const _kHistory = 'scan_history';
  static const _kReminder = 'rescan_reminder';

  Future<List<ScanRecord>> history() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kHistory);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => ScanRecord.fromJson((e as Map).cast<String, dynamic>())).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> addHistory(ScanRecord r) async {
    final list = await history();
    list.insert(0, r);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kHistory, jsonEncode(list.take(40).map((e) => e.toJson()).toList()));
  }

  Future<void> setReminder(DateTime? at) async {
    final sp = await SharedPreferences.getInstance();
    if (at == null) {
      await sp.remove(_kReminder);
    } else {
      await sp.setInt(_kReminder, at.millisecondsSinceEpoch);
    }
  }

  Future<DateTime?> reminder() async {
    final v = (await SharedPreferences.getInstance()).getInt(_kReminder);
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }
}
