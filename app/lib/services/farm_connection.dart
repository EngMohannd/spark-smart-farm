import 'dart:async';

enum ConnStatus { disconnected, connecting, connected, error }

/// حدث وارد من الجهاز
class FarmEvent {
  final String type; // state | config | alerts | alert | online
  final dynamic data;
  FarmEvent(this.type, this.data);
}

/// واجهة موحدة: نفس الأوامر تعمل عبر الإنترنت (MQTT) أو محلياً (HTTP) أو في الوضع التجريبي
abstract class FarmConnection {
  final _events = StreamController<FarmEvent>.broadcast();
  final _status = StreamController<ConnStatus>.broadcast();
  ConnStatus _current = ConnStatus.disconnected;
  String lastError = '';

  Stream<FarmEvent> get events => _events.stream;
  Stream<ConnStatus> get statusStream => _status.stream;
  ConnStatus get status => _current;

  void emit(String type, dynamic data) {
    if (!_events.isClosed) _events.add(FarmEvent(type, data));
  }

  void setStatus(ConnStatus s, [String err = '']) {
    _current = s;
    if (err.isNotEmpty) lastError = err;
    if (!_status.isClosed) _status.add(s);
  }

  Future<void> connect();
  Future<void> disconnect();

  /// يرسل أمراً ويعيد رد الجهاز {ok, msg, data?}
  Future<Map<String, dynamic>> send(Map<String, dynamic> cmd, {Duration timeout = const Duration(seconds: 10)});

  /// أمر لكاميرا ESP32-CAM تابعة للمزرعة (عبر MQTT). يعيد false إذا لم تكن القناة تدعمه
  Future<bool> sendCam(String camId, Map<String, dynamic> cmd) async => false;

  Future<void> dispose() async {
    await disconnect();
    await _events.close();
    await _status.close();
  }
}
