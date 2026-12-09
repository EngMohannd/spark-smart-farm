import 'dart:typed_data';

/// كاميرا ESP32-CAM تابعة للمزرعة
class CamData {
  final String id;
  Map<String, dynamic> meta = {};
  Uint8List? image;
  DateTime? imageAt; // وقت وصول الصورة للتطبيق
  Map<String, dynamic>? dx; // آخر تقرير تشخيص (نفس صيغة طبيب النبات)
  bool online = true;
  String? lastAlert;
  String? localIp; // للكاميرات المضافة يدوياً على الشبكة المحلية
  CamData(this.id);

  String get name => (meta['name'] ?? id) as String;
  int get zone => (meta['zone'] as num?)?.toInt() ?? 1;
  String get crop => (meta['crop'] ?? 'طماطم') as String;
  bool get autoDx => meta['auto'] == true;
  bool get hasKey => meta['key'] == true;
  List<int> get times => (meta['times'] is List) ? (meta['times'] as List).map((e) => (e as num).toInt()).toList() : const [9, 15];
  int get shotTs => (meta['ts'] as num?)?.toInt() ?? 0;
  int get dxTs => (dx?['ts'] as num?)?.toInt() ?? (meta['dxTs'] as num?)?.toInt() ?? 0;
  DateTime? get shotTime => shotTs > 0 ? DateTime.fromMillisecondsSinceEpoch(shotTs * 1000) : imageAt;
}
