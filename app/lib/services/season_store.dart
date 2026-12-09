import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// سجل الحصاد والملاحظات لكل مزرعة (محفوظ على الجوال)
class HarvestEntry {
  final int zone; // 1..3
  final DateTime date;
  final double kg;
  final double pricePerKg; // سعر البيع (اختياري، 0 = غير محدد)
  final String note;
  HarvestEntry({required this.zone, required this.date, this.kg = 0, this.pricePerKg = 0, this.note = ''});

  Map<String, dynamic> toJson() => {'z': zone, 't': date.millisecondsSinceEpoch, 'kg': kg, 'p': pricePerKg, 'n': note};
  factory HarvestEntry.fromJson(Map<String, dynamic> j) => HarvestEntry(
        zone: (j['z'] as num?)?.toInt() ?? 1,
        date: DateTime.fromMillisecondsSinceEpoch((j['t'] as num?)?.toInt() ?? 0),
        kg: (j['kg'] as num?)?.toDouble() ?? 0,
        pricePerKg: (j['p'] as num?)?.toDouble() ?? 0,
        note: (j['n'] ?? '') as String,
      );
}

class SeasonStore {
  SeasonStore._();
  static final instance = SeasonStore._();

  String _k(String farmId) => 'harvest_$farmId';

  Future<List<HarvestEntry>> load(String farmId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_k(farmId));
    if (raw == null) return [];
    try {
      final l = (jsonDecode(raw) as List).map((e) => HarvestEntry.fromJson((e as Map).cast<String, dynamic>())).toList();
      l.sort((a, b) => b.date.compareTo(a.date));
      return l;
    } catch (_) {
      return [];
    }
  }

  Future<void> save(String farmId, List<HarvestEntry> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_k(farmId), jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  Future<void> add(String farmId, HarvestEntry e) async {
    final l = await load(farmId);
    l.insert(0, e);
    await save(farmId, l);
  }

  Future<void> remove(String farmId, HarvestEntry e) async {
    final l = await load(farmId);
    l.removeWhere((x) => x.date == e.date && x.zone == e.zone && x.kg == e.kg && x.note == e.note);
    await save(farmId, l);
  }
}

/// أسعار حساب التكلفة (بالشيكل) — محفوظة على الجوال
class CostPrices {
  double waterM3; // ₪ لكل متر مكعب ماء
  double fertA, fertB, acid; // ₪ لكل لتر محلول مركز
  double kwh; // ₪ لكل كيلوواط ساعة (0 إذا كانت الطاقة شمسية بالكامل)
  double pumpW, fanW, lightW, mistW; // قدرة الأجهزة
  String currency;

  CostPrices({
    this.waterM3 = 5,
    this.fertA = 12,
    this.fertB = 12,
    this.acid = 15,
    this.kwh = 0.6,
    this.pumpW = 370,
    this.fanW = 60,
    this.lightW = 100,
    this.mistW = 120,
    this.currency = '₪',
  });

  static const _k = 'cost_prices';

  Map<String, dynamic> toJson() => {
        'water': waterM3, 'a': fertA, 'b': fertB, 'acid': acid, 'kwh': kwh,
        'pumpW': pumpW, 'fanW': fanW, 'lightW': lightW, 'mistW': mistW, 'cur': currency,
      };

  static Future<CostPrices> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_k);
    if (raw == null) return CostPrices();
    try {
      final j = (jsonDecode(raw) as Map).cast<String, dynamic>();
      double d(String k, double def) => (j[k] as num?)?.toDouble() ?? def;
      return CostPrices(
        waterM3: d('water', 5),
        fertA: d('a', 12),
        fertB: d('b', 12),
        acid: d('acid', 15),
        kwh: d('kwh', 0.6),
        pumpW: d('pumpW', 370),
        fanW: d('fanW', 60),
        lightW: d('lightW', 100),
        mistW: d('mistW', 120),
        currency: (j['cur'] ?? '₪') as String,
      );
    } catch (_) {
      return CostPrices();
    }
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(_k, jsonEncode(toJson()));
}
