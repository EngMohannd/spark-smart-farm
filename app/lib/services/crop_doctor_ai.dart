// طبيب النبات السحابي — منقول من مشروع smart-crop-doctor (Flask /api/diagnose)
// نفس الفكرة: نموذج رؤية (GPT-4o-mini عبر OpenRouter) + قاعدة بروتوكولات العلاج المحلية
// + تقرير منظم. الفرق: يعمل مباشرة من التطبيق دون خادم، ويضيف قراءات المزرعة وقت التصوير.
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/disease_kb.dart';
import '../models/farm_state.dart';

/// محرك التشخيص
enum DoctorEngine { auto, cloud, offline }

const doctorEngineNames = ['تلقائي', 'سحابي فقط', 'دون إنترنت فقط'];

class DoctorSettings {
  String apiKey;
  String model;
  String baseUrl;
  DoctorEngine engine;
  DoctorSettings({this.apiKey = '', this.model = 'openai/gpt-4o-mini', this.baseUrl = 'https://openrouter.ai/api/v1', this.engine = DoctorEngine.auto});

  bool get cloudReady => apiKey.trim().isNotEmpty;

  static const _k = 'crop_doctor_settings';

  static Future<DoctorSettings> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_k);
    if (raw == null) return DoctorSettings();
    try {
      final j = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final e = (j['engine'] as num?)?.toInt() ?? 0;
      return DoctorSettings(
        apiKey: (j['key'] ?? '') as String,
        model: (j['model'] ?? 'openai/gpt-4o-mini') as String,
        baseUrl: (j['base'] ?? 'https://openrouter.ai/api/v1') as String,
        engine: DoctorEngine.values[e.clamp(0, DoctorEngine.values.length - 1)],
      );
    } catch (_) {
      return DoctorSettings();
    }
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_k, jsonEncode({'key': apiKey.trim(), 'model': model.trim(), 'base': baseUrl.trim(), 'engine': engine.index}));
  }
}

/// قراءات المزرعة لحظة التصوير — تُرسل مع الصورة وتُحفظ مع التشخيص
class FarmSnapshot {
  final double? temp, hum, vpd, soil, ec, ph, risk;
  final int? zone; // 1..3
  const FarmSnapshot({this.temp, this.hum, this.vpd, this.soil, this.ec, this.ph, this.risk, this.zone});

  factory FarmSnapshot.from(FarmState s, int? zone) => FarmSnapshot(
        temp: s.temp,
        hum: s.hum,
        vpd: s.vpd,
        soil: zone == null ? s.soilAvg : s.soilOf(zone - 1),
        ec: s.ec,
        ph: s.ph,
        risk: numOrNull(s.s['risk']),
        zone: zone,
      );

  /// تقييم محلي بسيط لخطر الفطريات من القراءات (مستقل عن الذكاء الاصطناعي)
  int get fungalLevel {
    if ((risk ?? 0) >= 6) return 2;
    final t = temp, h = hum;
    if (t == null || h == null) return 0;
    if (h >= 85 && t >= 15 && t <= 27) return 2;
    if (h >= 75 && t >= 12 && t <= 30) return 1;
    return 0;
  }

  String _f(double? v, [int d = 1]) => v == null ? 'unknown' : v.toStringAsFixed(d);

  String toPrompt() => 'air temp ${_f(temp)}°C, air humidity ${_f(hum, 0)}%, VPD ${_f(vpd, 2)} kPa, '
      'soil moisture ${_f(soil, 0)}%${zone != null ? ' (zone $zone)' : ''}, nutrient EC ${_f(ec, 2)} mS/cm, pH ${_f(ph, 1)}, '
      'hours of fungal-favourable conditions ${_f(risk)}';

  Map<String, dynamic> toJson() => {'t': temp, 'h': hum, 'vpd': vpd, 'soil': soil, 'ec': ec, 'ph': ph, 'risk': risk, 'z': zone};
  factory FarmSnapshot.fromJson(Map<String, dynamic> j) => FarmSnapshot(
        temp: numOrNull(j['t']),
        hum: numOrNull(j['h']),
        vpd: numOrNull(j['vpd']),
        soil: numOrNull(j['soil']),
        ec: numOrNull(j['ec']),
        ph: numOrNull(j['ph']),
        risk: numOrNull(j['risk']),
        zone: (j['z'] as num?)?.toInt(),
      );
}

/// إجراءات يمكن للتطبيق تنفيذها على المزرعة مباشرة
const farmActionNames = {
  'fan_on': 'تشغيل مروحة التهوية لساعتين لخفض الرطوبة',
  'mist_off': 'إيقاف الضباب 4 ساعات',
  'pause_irrigation': 'إيقاف ري القطاع الحالي',
  'irrigate_now': 'ري القطاع الآن 10 دقائق',
};

class AiAlt {
  final String nameAr;
  final double p;
  AiAlt(this.nameAr, this.p);
}

/// تقرير التشخيص السحابي (JSON منظم بالعربية)
class AiReport {
  final String diseaseKey; // مفتاح من قاعدة المعرفة أو other
  final String nameAr, nameEn, scientific, pathogen;
  final int severity; // 0..3
  final double confidence; // 0..1
  final double affected; // 0..1
  final List<String> symptoms;
  final List<AiAlt> alternatives;
  final String environment; // تحليل دور ظروف المزرعة
  final List<String> farmActions;
  final List<String> immediate;
  final Protocol? chemical;
  final Protocol? organic;
  final String frequency;
  final List<String> prevention;
  final String model;

  AiReport({
    required this.diseaseKey,
    required this.nameAr,
    required this.nameEn,
    required this.scientific,
    required this.pathogen,
    required this.severity,
    required this.confidence,
    required this.affected,
    required this.symptoms,
    required this.alternatives,
    required this.environment,
    required this.farmActions,
    required this.immediate,
    required this.chemical,
    required this.organic,
    required this.frequency,
    required this.prevention,
    required this.model,
  });

  static List<String> _sl(dynamic v) => v is List ? v.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList() : const [];
  static double _d(dynamic v, double def) => v is num ? v.toDouble() : (double.tryParse('$v') ?? def);

  static Protocol? _proto(dynamic v, String type) {
    if (v is! Map) return null;
    final active = '${v['active_ingredient'] ?? ''}'.trim();
    if (active.isEmpty) return null;
    final phi = v['phi_days'];
    return Protocol(
      type: type,
      active: active,
      trade: '${v['trade_name'] ?? ''}'.trim(),
      dosage: '${v['dosage'] ?? '—'}'.trim(),
      phiDays: phi is num ? phi.toInt() : int.tryParse('$phi'),
      instructions: '${v['instructions'] ?? ''}'.trim(),
    );
  }

  factory AiReport.fromJson(Map<String, dynamic> j, String model) {
    var conf = _d(j['confidence'], 0.5);
    if (conf > 1) conf /= 100;
    final area = _d(j['affected_percent'], 0) / 100;
    final key = '${j['disease_key'] ?? 'other'}'.trim();
    final t = (j['treatment'] is Map) ? (j['treatment'] as Map) : const {};
    return AiReport(
      diseaseKey: key,
      nameAr: '${j['name_ar'] ?? diseaseByKey(key)?.nameAr ?? 'غير محدد'}',
      nameEn: '${j['name_en'] ?? ''}',
      scientific: '${j['scientific_name'] ?? '—'}',
      pathogen: '${j['pathogen_type'] ?? ''}',
      severity: _d(j['severity'], 1).round().clamp(0, 3),
      confidence: conf.clamp(0.0, 1.0),
      affected: area.clamp(0.0, 1.0),
      symptoms: _sl(j['symptoms']),
      alternatives: (j['alternatives'] is List)
          ? (j['alternatives'] as List)
              .whereType<Map>()
              .map((a) {
                var p = _d(a['confidence'], 0);
                if (p > 1) p /= 100;
                return AiAlt('${a['name_ar'] ?? a['name'] ?? ''}', p.clamp(0.0, 1.0));
              })
              .where((a) => a.nameAr.isNotEmpty)
              .toList()
          : const [],
      environment: '${j['environment_analysis'] ?? ''}'.trim(),
      farmActions: _sl(j['farm_actions']).where(farmActionNames.containsKey).toList(),
      immediate: _sl(t['immediate_steps']),
      chemical: _proto(t['chemical'], 'كيميائي'),
      organic: _proto(t['organic'], 'عضوي / حيوي'),
      frequency: '${t['frequency'] ?? ''}'.trim(),
      prevention: _sl(j['prevention']),
      model: model,
    );
  }

  /// يدمج التقرير مع قاعدة المعرفة: البروتوكول الموثق في القاعدة يتقدم على اقتراح النموذج
  Disease toDisease() {
    final kb = diseaseByKey(diseaseKey);
    final protos = <Protocol>[...?kb?.protocols];
    for (final p in [chemical, organic].whereType<Protocol>()) {
      if (!protos.any((k) => k.active.toLowerCase().contains(p.active.toLowerCase().split(' ').first))) protos.add(p);
    }
    final plan = <TreatmentPhase>[
      if (immediate.isNotEmpty) TreatmentPhase('إجراءات فورية', 'اليوم', immediate),
      ...?kb?.plan.where((p) => immediate.isEmpty || p.title != 'إجراءات فورية'),
      if (kb == null && frequency.isNotEmpty) TreatmentPhase('المتابعة', frequency, const ['كرّر حسب الملصق وصوّر النبات للمقارنة']),
    ];
    return Disease(
      key: kb?.key ?? 'ai_$diseaseKey',
      nameAr: nameAr,
      nameEn: nameEn.isNotEmpty ? nameEn : (kb?.nameEn ?? ''),
      scientific: scientific != '—' ? scientific : (kb?.scientific ?? '—'),
      severity: severity,
      recovery: kb?.recovery ?? '—',
      overview: symptoms.isNotEmpty ? symptoms : (kb?.overview ?? const []),
      plan: plan,
      prevention: {...prevention, ...?kb?.prevention}.toList(),
      protocols: protos,
    );
  }
}

class CropDoctorAi {
  CropDoctorAi._();
  static final instance = CropDoctorAi._();

  static const _system = 'You are the Smart Crop Doctor AI agent, an expert agronomist and plant pathologist '
      'providing safe, calibrated crop prescriptions for greenhouse farms in Palestine. '
      'You answer ONLY with one valid JSON object. All human-readable text values must be in Arabic.';

  String _prompt(String crop, String part, FarmSnapshot? snap) => '''
Diagnose the plant in the image. Crop selected by the farmer: "$crop" (Arabic). Photographed part: "$part" (Arabic).

Live farm sensor readings at capture time (from the ESP32 controller):
${snap?.toPrompt() ?? 'not available'}

Local verified knowledge base (use the exact key when it matches; if a protocol is listed for the matched disease,
adopt its exact active ingredient, dosage and PHI):
${kbForPrompt()}
Return this JSON (no markdown):
{
 "disease_key": "<key from the knowledge base, or 'healthy', or 'other'>",
 "name_ar": "<Arabic name>", "name_en": "<English name>", "scientific_name": "<pathogen or cause>",
 "pathogen_type": "<فطر/بكتيريا/فيروس/حشرة/نقص عناصر/فسيولوجي/سليم>",
 "severity": <0 healthy,1 mild,2 moderate,3 severe>,
 "confidence": <0..1>, "affected_percent": <0..100 visible affected tissue>,
 "symptoms": ["<observed symptoms in the image>"],
 "alternatives": [{"name_ar": "...", "confidence": <0..1>}],
 "environment_analysis": "<2-3 Arabic sentences linking the sensor readings to this problem; say if readings favour it>",
 "farm_actions": [<zero or more of: "fan_on","mist_off","pause_irrigation","irrigate_now">],
 "treatment": {
   "immediate_steps": ["..."],
   "chemical": {"active_ingredient": "...", "trade_name": "...", "dosage": "<per liter>", "phi_days": <int>, "instructions": "..."},
   "organic": {"active_ingredient": "...", "trade_name": "...", "dosage": "<per liter>", "phi_days": <int>, "instructions": "..."},
   "frequency": "<interval between applications>"
 },
 "prevention": ["..."]
}
Rules: never output placeholders; if the image is not a plant, set disease_key "other", confidence 0 and explain in symptoms;
for healthy plants leave treatment steps empty; for viral diseases say there is no cure and focus on removal and vector control;
only suggest farm_actions justified by the readings (e.g. fan_on when humidity is high).''';

  Uint8List _shrink(Uint8List bytes) {
    final d = img.decodeImage(bytes);
    if (d == null) return bytes;
    final o = img.bakeOrientation(d);
    final r = (o.width > 1024 || o.height > 1024)
        ? img.copyResize(o, width: o.width >= o.height ? 1024 : null, height: o.height > o.width ? 1024 : null)
        : o;
    return Uint8List.fromList(img.encodeJpg(r, quality: 85));
  }

  Map<String, dynamic> _parse(String content) {
    var c = content.trim();
    if (c.startsWith('```')) {
      c = c.replaceFirst(RegExp(r'^```(json)?'), '').replaceFirst(RegExp(r'```$'), '').trim();
    }
    final a = c.indexOf('{'), b = c.lastIndexOf('}');
    if (a < 0 || b <= a) throw const FormatException('رد غير مفهوم من الخدمة');
    return (jsonDecode(c.substring(a, b + 1)) as Map).cast<String, dynamic>();
  }

  Future<AiReport> diagnose(Uint8List bytes, {required String crop, required String part, FarmSnapshot? snap, DoctorSettings? settings}) async {
    final s = settings ?? await DoctorSettings.load();
    if (!s.cloudReady) throw Exception('لم يُضبط مفتاح خدمة الذكاء الاصطناعي');
    final b64 = base64Encode(_shrink(bytes));
    final body = {
      'model': s.model,
      'temperature': 0.2,
      'max_tokens': 1400,
      'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': _system},
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': _prompt(crop, part, snap)},
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/jpeg;base64,$b64'}
            },
          ],
        },
      ],
    };
    final res = await http
        .post(
          Uri.parse('${s.baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions'),
          headers: {
            'Authorization': 'Bearer ${s.apiKey.trim()}',
            'Content-Type': 'application/json',
            'HTTP-Referer': 'https://spark-farm.local',
            'X-Title': 'Spark Smart Farm - Crop Doctor',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 75));
    final txt = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) {
      String msg = 'HTTP ${res.statusCode}';
      try {
        msg = '${(jsonDecode(txt) as Map)['error']?['message'] ?? msg}';
      } catch (_) {}
      if (res.statusCode == 401) msg = 'المفتاح غير صالح ($msg)';
      if (res.statusCode == 402) msg = 'لا يوجد رصيد كافٍ في حساب الخدمة ($msg)';
      throw Exception(msg);
    }
    final j = jsonDecode(txt) as Map;
    final content = '${j['choices']?[0]?['message']?['content'] ?? ''}';
    return AiReport.fromJson(_parse(content), s.model);
  }

  /// فحص المفتاح والاتصال (نص فقط، رخيص)
  Future<String> test(DoctorSettings s) async {
    final res = await http
        .post(
          Uri.parse('${s.baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions'),
          headers: {'Authorization': 'Bearer ${s.apiKey.trim()}', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'model': s.model,
            'max_tokens': 5,
            'messages': [
              {'role': 'user', 'content': 'Reply with OK'}
            ],
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode == 200) return 'ok';
    String msg = 'HTTP ${res.statusCode}';
    try {
      msg = '${(jsonDecode(utf8.decode(res.bodyBytes)) as Map)['error']?['message'] ?? msg}';
    } catch (_) {}
    throw Exception(msg);
  }
}
