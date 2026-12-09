import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// ذاكرة محلية لكل مزرعة: آخر حالة وإعدادات وتنبيهات وسجل يومي
/// تُعرض فوراً عند فتح التطبيق أو انقطاع الاتصال، ثم تُستبدل بالبيانات الحية عند عودته
class OfflineCache {
  OfflineCache._();

  static String _k(String farmId, String part) => 'cache_${farmId}_$part';

  static Future<void> put(String farmId, String part, Object data) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_k(farmId, part), jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, 'd': data}));
  }

  /// يعيد (البيانات، وقت الحفظ) أو null
  static Future<(dynamic, DateTime)?> get(String farmId, String part) async {
    final raw = (await SharedPreferences.getInstance()).getString(_k(farmId, part));
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map;
      return (j['d'], DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()));
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear(String farmId) async {
    final sp = await SharedPreferences.getInstance();
    for (final p in ['state', 'config', 'alerts', 'daylog']) {
      await sp.remove(_k(farmId, p));
    }
  }
}
