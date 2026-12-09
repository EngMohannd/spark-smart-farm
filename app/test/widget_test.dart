import 'package:flutter_test/flutter_test.dart';
import 'package:spark_smart_farm/models/farm_state.dart';
import 'package:spark_smart_farm/data/crops.dart';
import 'package:spark_smart_farm/models/farm_profile.dart';
import 'package:spark_smart_farm/services/assistant_service.dart';
import 'package:spark_smart_farm/services/prediction_service.dart';
import 'package:spark_smart_farm/services/share_code.dart';
import 'package:spark_smart_farm/services/crop_doctor_ai.dart';
import 'package:spark_smart_farm/services/report_service.dart';
import 'package:spark_smart_farm/services/season_store.dart';

void main() {
  test('FarmState يقرأ الحالة من JSON الجهاز', () {
    final s = FarmState({
      's': {'t': 26.4, 'h': 62, 'vpd': 1.1, 'soil': [41, null, 55]},
      'a': {'pump': true, 'fan': false},
      'on': [240, 0, 0, 0, 0],
      'irr': {'zone': 1, 'left': 300, 'q': [false, true, false], 'modes': [1, 2, 0]},
      'health': 0,
    });
    expect(s.temp, 26.4);
    expect(s.soil, [41.0, null, 55.0]);
    expect(s.soilAvg, 48.0);
    expect(s.isOn('pump'), true);
    expect(s.onSeconds('pump'), 240);
    expect(s.queued(1), true);
    expect(s.zoneMode(1), 2);
    expect(agoLabel(600), 'قبل 10 د');
  });

  test('طبيب النبات: قراءة رد الذكاء الاصطناعي ودمجه بالبروتوكول الموثق', () {
    final r = AiReport.fromJson({
      'disease_key': 'early_blight',
      'name_ar': 'اللفحة المبكرة',
      'severity': 2,
      'confidence': 87,
      'affected_percent': 18,
      'symptoms': ['بقع بنية بحلقات'],
      'alternatives': [
        {'name_ar': 'التبقع السبتوري', 'confidence': 0.08}
      ],
      'farm_actions': ['fan_on', 'unknown_action'],
      'treatment': {
        'chemical': {'active_ingredient': 'Chlorothalonil', 'dosage': '2 ml/L', 'phi_days': 7}
      },
    }, 'openai/gpt-4o-mini');
    expect(r.confidence, closeTo(0.87, 1e-9));
    expect(r.affected, closeTo(0.18, 1e-9));
    expect(r.farmActions, ['fan_on']);
    final d = r.toDisease();
    expect(d.key, 'early_blight');
    expect(d.protocols.first.trade, 'Daconil');
    expect(d.protocols.first.phiDays, 7);
    expect(d.protocols.length, 1); // نفس المادة الفعالة لا تتكرر
  });

  test('تقييم خطر الفطريات من القراءات', () {
    expect(const FarmSnapshot(temp: 22, hum: 90).fungalLevel, 2);
    expect(const FarmSnapshot(temp: 22, hum: 78).fungalLevel, 1);
    expect(const FarmSnapshot(temp: 33, hum: 40).fungalLevel, 0);
    expect(const FarmSnapshot(temp: 33, hum: 40, risk: 8).fungalLevel, 2);
  });

  test('مراحل النمو: الطماطم', () {
    final t = cropByKey('tomato')!;
    expect(t.stageFor(-1), -1);
    expect(t.stages[t.stageFor(5)].name, 'شتل');
    expect(t.stages[t.stageFor(52)].name, 'إزهار');
    expect(t.stageFor(999), t.stages.length - 1);
  });

  test('التكلفة من السجل اليومي', () {
    final d = DayRec.fromJson({
      'd': 20261208,
      'l': 1000,
      'z': [600, 400, 0],
      'ml': [500, 500, 100],
      'pump': 3600,
      'fan': 0,
      'light': 0,
      'mist': 0,
      'whIn': 0,
      'whOut': 0,
    });
    expect(d.date, DateTime(2026, 12, 8));
    final s = CostSummary([d], CostPrices(waterM3: 5, fertA: 10, fertB: 10, acid: 20, kwh: 1, pumpW: 500), [
      HarvestEntry(zone: 1, date: DateTime(2026, 12, 8), kg: 10),
    ]);
    // ماء 5 + سماد 10 + حمض 2 + كهرباء تقديرية 0.5 kWh × 1 = 17.5
    expect(s.total, closeTo(17.5, 1e-9));
    expect(s.hasMeasured, false);
    expect(s.costPerKg, closeTo(1.75, 1e-9));
    expect(s.dayCost(d), closeTo(17.5, 1e-9));
  });

  test('قراءة الطقس والتحديث من حالة الجهاز', () {
    final s = FarmState({
      'wx': {
        'en': true, 'ok': true, 'rain': [6.2, 0], 'prob': [80, 10], 'tmax': [19.5, 24], 'et0': [2.1, 3.4],
        'factor': 0.6, 'skip': [false, false, true],
      },
      'ota': {'cur': '1.3.0', 'latest': '1.3.1', 'avail': true, 'phase': 'idle', 'pct': 0},
      'gsm': {'en': true, 'up': true, 'reg': true, 'csq': 18, 'sent': 2},
    });
    expect(s.weather.ok, true);
    expect(s.weather.rain.first, 6.2);
    expect(s.weather.skipZone(2), true);
    expect(s.weather.skipZone(0), false);
    expect(s.otaAvailable, true);
    expect(s.gsmCsq, 18);
  });

  test('التوقعات: ميل خطي ونفاد الخزان وجفاف قطاع يدوي', () {
    // خزان ينخفض 1% كل 5 دقائق = 12%/ساعة
    final lvl = List<double?>.generate(36, (i) => 70.0 - i);
    expect(slopePerHour(lvl, 300, windowHours: 3)!, closeTo(-12, 1e-6));
    final soil = List<double?>.generate(24, (i) => 50.0 - i * 0.5); // -6%/ساعة
    final st = FarmState({
      's': {'t': 25, 'h': 60, 'lvl': 35, 'soil': [38.5, 50, 50]},
      'fert': {'mode': 0},
    });
    final preds = PredictionService.compute(
      st: st,
      config: {
        'tank': {'minForPump': 10},
        'zones': [
          {'mode': 0, 'minM': 35},
          {'mode': 1, 'minM': 35},
          {'mode': 1, 'minM': 35},
        ],
      },
      hist: {'lvl': lvl, 's1': soil},
    );
    final tank = preds.firstWhere((p) => p.kind == 'tank');
    expect(tank.hours!, closeTo(25 / 12, 0.01));
    expect(tank.level, 2);
    expect(preds.any((p) => p.kind == 'soil' && p.level >= 1), true);
  });

  test('رمز المشاركة: ترميز وفك', () {
    final p = FarmProfile(id: '1', name: 'x', deviceId: 'farm-a1', host: 'h.hivemq.cloud', username: 'u', password: 'p');
    final code = ShareCode.encode(p: p, farmName: 'مزرعة سبارك', userName: 'أبو أحمد', token: 'abcdefghijkl1234', role: 1);
    expect(code.startsWith('SPARK1:'), true);
    final d = ShareCode.decode('رمزك: $code شكراً')!;
    expect(d.deviceId, 'farm-a1');
    expect(d.token, 'abcdefghijkl1234');
    expect(d.name, contains('أبو أحمد'));
    expect(ShareCode.decode('SPARK1:@@@'), isNull);
  });

  test('الصلاحيات تطابق البرنامج', () {
    expect(commandMinRole({'cmd': 'get_state'}), roleViewer);
    expect(commandMinRole({'cmd': 'irrigate'}), roleWorker);
    expect(commandMinRole({'cmd': 'set_config', 'config': {'fert': {}}}), roleEngineer);
    expect(commandMinRole({'cmd': 'set_config', 'config': {'net': {}}}), roleOwner);
    expect(commandMinRole({'cmd': 'ota_install'}), roleOwner);
  });

  test('المساعد: فصل سطر الإجراءات', () {
    final m = AssistantService.parseReply('شغّل الري للقطاع 2.\nACTIONS: [{"type":"irrigate","zone":2,"minutes":15},{"type":"hack"}]');
    expect(m.text, 'شغّل الري للقطاع 2.');
    expect(m.actions.length, 1);
    expect(m.actions.first.zone, 2);
    expect(m.actions.first.minutes, 15);
  });
}
