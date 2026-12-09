import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/crops.dart';
import '../models/farm_state.dart';
import 'crop_doctor_ai.dart';
import 'diagnosis_service.dart';
import 'farm_controller.dart';
import 'insights.dart';

class ChatMsg {
  final String role; // user | assistant
  final String text;
  final List<AssistantAction> actions;
  final DateTime at;
  ChatMsg(this.role, this.text, {this.actions = const [], DateTime? at}) : at = at ?? DateTime.now();

  Map<String, dynamic> toJson() => {'r': role, 't': text, 'a': actions.map((e) => e.raw).toList(), 'at': at.millisecondsSinceEpoch};
  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(
        j['r'] as String,
        j['t'] as String,
        actions: (j['a'] as List? ?? const []).whereType<Map>().map((m) => AssistantAction(m.cast<String, dynamic>())).toList(),
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
      );
}

/// إجراء يقترحه المساعد ويُنفذ بعد تأكيد المستخدم
class AssistantAction {
  final Map<String, dynamic> raw;
  AssistantAction(this.raw);

  String get type => '${raw['type']}';
  int get zone => (raw['zone'] as num?)?.toInt() ?? 1;
  int get minutes => ((raw['minutes'] as num?)?.toInt() ?? 10).clamp(1, 60);
  bool get on => raw['on'] == true;
  double? get value => (raw['value'] as num?)?.toDouble();

  bool get valid => switch (type) {
        'irrigate' => zone >= 1 && zone <= 3,
        'stop' || 'fan' || 'mist' || 'light' => true,
        'set_ec' => value != null && value! >= 0.5 && value! <= 4.0,
        'zone_auto' => zone >= 1 && zone <= 3,
        _ => false,
      };

  String label(String Function(int) zoneName) => switch (type) {
        'irrigate' => 'ري ${zoneName(zone - 1)} لمدة $minutes دقيقة',
        'stop' => 'إيقاف كل الري',
        'fan' => on ? 'تشغيل المروحة ساعتين' : 'إيقاف المروحة ساعتين',
        'mist' => on ? 'تشغيل الضباب ساعة' : 'إيقاف الضباب 4 ساعات',
        'light' => on ? 'تشغيل الإنارة ساعتين' : 'إيقاف الإنارة',
        'set_ec' => 'تغيير هدف EC إلى ${value!.toStringAsFixed(1)}',
        'zone_auto' => 'جعل ${zoneName(zone - 1)} على الري التلقائي',
        _ => type,
      };

  /// الدور الأدنى المطلوب (يطابق صلاحيات الجهاز)
  int get minRole => type == 'set_ec' || type == 'zone_auto' ? 2 : 1;

  Future<Map<String, dynamic>> run(FarmController c) => switch (type) {
        'irrigate' => c.irrigate(zone, minutes),
        'stop' => c.stop(),
        'fan' => c.setActuator('fan', on, hold: 120),
        'mist' => c.setActuator('mist', on, hold: on ? 60 : 240),
        'light' => c.setActuator('light', on, hold: 120),
        'set_ec' => c.saveConfig({
            'fert': {'ecTarget': value}
          }),
        'zone_auto' => c.setZoneMode(zone, 1),
        _ => Future.value({'ok': false, 'msg': 'إجراء غير معروف'}),
      };
}

class AssistantService {
  AssistantService._();
  static final instance = AssistantService._();

  static String _k(String farmId) => 'assistant_chat_$farmId';

  Future<List<ChatMsg>> load(String farmId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_k(farmId));
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => ChatMsg.fromJson((e as Map).cast<String, dynamic>())).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(String farmId, List<ChatMsg> msgs) async {
    final keep = msgs.length > 40 ? msgs.sublist(msgs.length - 40) : msgs;
    await (await SharedPreferences.getInstance()).setString(_k(farmId), jsonEncode(keep.map((e) => e.toJson()).toList()));
  }

  Future<void> clear(String farmId) async => (await SharedPreferences.getInstance()).remove(_k(farmId));

  /// وصف نصي شامل لحالة المزرعة يُرسل مع كل سؤال
  Future<String> farmContext(FarmController c) async {
    final st = c.state;
    final b = StringBuffer();
    final now = DateTime.now();
    b.writeln('Time now: ${now.toIso8601String().substring(0, 16)} (Palestine).');
    b.writeln('Farm: ${st?.name.isNotEmpty == true ? st!.name : c.current?.name ?? '-'}');
    if (st == null) {
      b.writeln('No live data (device offline).');
      return b.toString();
    }
    if (c.fromCache) b.writeln('NOTE: data is cached from ${st.receivedAt.toIso8601String().substring(0, 16)}, device not connected now.');
    String f(double? v, [int d = 1]) => v == null ? '-' : v.toStringAsFixed(d);
    b.writeln('Air: ${f(st.temp)}°C, RH ${f(st.hum, 0)}%, VPD ${f(st.vpd, 2)} kPa, light ${f(st.lux, 0)} lux, fungal-favourable hours ${f(numOrNull(st.s['risk']))}');
    b.writeln('Tank: level ${f(st.level, 0)}%, low-water switch ${st.lowWater}, EC ${f(st.ec, 2)} mS/cm (target ${f(st.ecTarget)}), pH ${f(st.ph, 2)} (range ${f(st.phMin)}-${f(st.phMax)}), water temp ${f(st.waterTemp)}°C');
    b.writeln('Fertigation mode: ${fertModeNames[st.fertMode.clamp(0, 3)]}; today dosed A/B/pH ml: ${st.doseToday.map((e) => e.round()).join('/')}');
    b.writeln('Water used today: ${f(st.litersToday, 0)} L. Active irrigation zone: ${st.activeZone == 0 ? 'none' : st.activeZone}');
    final on = actuatorOrder.where(st.isOn).map((e) => actuatorNames[e]).join(', ');
    b.writeln('Devices ON: ${on.isEmpty ? 'none' : on}');
    for (var z = 0; z < 3; z++) {
      final zc = c.zoneCfg(z);
      final se = st.seasonOf(z);
      final crop = cropByKey(se?.crop ?? zc['crop'] as String?);
      b.writeln('Zone ${z + 1} "${c.zoneName(z)}": soil ${f(st.soilOf(z), 0)}%, mode ${zoneModeNames[st.zoneMode(z).clamp(0, 2)]}, '
          'thresholds ${zc['minM']}-${zc['maxM']}%, default ${zc['defDur']} min'
          '${crop != null ? ', crop ${crop.nameAr}${se != null && se.active ? ' day ${se.day} stage ${se.stageName}' : ''}' : ''}');
    }
    if (st.powerEnabled) {
      b.writeln('Battery: ${f(st.battPct, 0)}% ${f(st.battV)}V ${f(st.battA)}A, power mode ${st.powerModeLabel}, today in/out ${f(st.whIn, 0)}/${f(st.whOut, 0)} Wh');
    }
    final w = st.weather;
    if (w.ok) {
      b.writeln('Weather today/tomorrow: rain ${w.rain.join('/')} mm (prob ${w.prob.join('/')}%), tmax ${w.tmax.join('/')}°C, ET0 ${w.et0.join('/')} mm; irrigation factor ${w.factor}');
    }
    final al = c.alerts.take(8).map((a) => '- [${a.severityLabel}] ${a.msg} (${agoLabel(a.ageSeconds(st))})').join('\n');
    if (al.isNotEmpty) b.writeln('Recent alerts:\n$al');
    try {
      final preds = await loadPredictions(c);
      if (preds.isNotEmpty) b.writeln('Computed predictions:\n${preds.map((p) => '- $p').join('\n')}');
      final days = await c.daylog(7);
      if (days.isNotEmpty) {
        b.writeln('Last days (date: liters, fertilizer ml A+B, pump min, Tmin-Tmax):');
        for (final d in days) {
          b.writeln('  ${d.date.month}/${d.date.day}: ${d.liters.round()} L, ${(d.ml[0] + d.ml[1]).round()} ml, ${(d.pumpS / 60).round()} min, '
              '${d.tMin?.round() ?? '-'}-${d.tMax?.round() ?? '-'}°C');
        }
      }
    } catch (_) {}
    final scans = await DiagnosisService.instance.history();
    if (scans.isNotEmpty) {
      b.writeln('Recent plant-doctor diagnoses:');
      for (final s in scans.take(5)) {
        b.writeln('  ${s.at.month}/${s.at.day} ${s.crop}${s.zone != null ? ' zone ${s.zone}' : ''}: ${s.name} (${(s.confidence * 100).round()}%)');
      }
    }
    return b.toString();
  }

  static const _system = '''You are "المساعد الزراعي" for SPARK Smart Farm, an expert agronomist and irrigation/fertigation engineer
helping a farmer in Gaza/Palestine who runs an ESP32-controlled greenhouse. Always answer in clear Arabic (Palestinian-friendly MSA),
short and practical: lead with the answer, then 2-5 concrete steps. Base every claim on the farm data provided; if data is missing say so.
Never invent sensor values. For pesticides give active ingredient and pre-harvest interval and advise following the label.
If an immediate action on the farm would help, add at the very end ONE line exactly in this form (JSON array, max 3 items):
ACTIONS: [{"type":"irrigate","zone":2,"minutes":10}]
Allowed types: irrigate(zone 1-3, minutes 1-60), stop, fan(on true/false), mist(on), light(on), set_ec(value 0.5-4.0), zone_auto(zone).
Only suggest actions justified by the data. Do not mention the ACTIONS line in your text.''';

  Future<ChatMsg> ask(FarmController c, List<ChatMsg> history, String question) async {
    final s = await DoctorSettings.load();
    if (!s.cloudReady) throw Exception('أضف مفتاح الذكاء الاصطناعي من الإعدادات ← طبيب النبات');
    final ctx = await farmContext(c);
    final msgs = <Map<String, dynamic>>[
      {'role': 'system', 'content': _system},
      {'role': 'system', 'content': 'LIVE FARM DATA:\n$ctx'},
      for (final m in history.length > 12 ? history.sublist(history.length - 12) : history)
        {'role': m.role, 'content': m.text},
      {'role': 'user', 'content': question},
    ];
    final res = await http
        .post(
          Uri.parse('${s.baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions'),
          headers: {
            'Authorization': 'Bearer ${s.apiKey.trim()}',
            'Content-Type': 'application/json',
            'HTTP-Referer': 'https://spark-farm.local',
            'X-Title': 'Spark Smart Farm - Assistant',
          },
          body: jsonEncode({'model': s.model, 'temperature': 0.3, 'max_tokens': 900, 'messages': msgs}),
        )
        .timeout(const Duration(seconds: 60));
    final txt = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) {
      var msg = 'HTTP ${res.statusCode}';
      try {
        msg = '${(jsonDecode(txt) as Map)['error']?['message'] ?? msg}';
      } catch (_) {}
      throw Exception(msg);
    }
    final content = '${(jsonDecode(txt) as Map)['choices']?[0]?['message']?['content'] ?? ''}'.trim();
    return parseReply(content);
  }

  /// يفصل سطر ACTIONS عن النص
  static ChatMsg parseReply(String content) {
    final lines = content.split('\n');
    final actions = <AssistantAction>[];
    final kept = <String>[];
    for (final l in lines) {
      final t = l.trim();
      if (t.startsWith('ACTIONS:')) {
        try {
          final arr = jsonDecode(t.substring(8).trim());
          if (arr is List) {
            actions.addAll(arr.whereType<Map>().map((m) => AssistantAction(m.cast<String, dynamic>())).where((a) => a.valid).take(3));
          }
        } catch (_) {}
      } else {
        kept.add(l);
      }
    }
    return ChatMsg('assistant', kept.join('\n').trim(), actions: actions);
  }
}
