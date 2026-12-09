import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../models/farm_profile.dart';
import 'farm_connection.dart';

/// التحكم من أي مكان عبر وسيط MQTT سحابي (مثل HiveMQ Cloud) مع تشفير TLS
///
/// المواضيع:  spark/{deviceId}/state  (محتفظ به)   ← حالة الحساسات والمشغلات
///            spark/{deviceId}/config (محتفظ به)   ← الإعدادات
///            spark/{deviceId}/alerts (محتفظ به)   ← آخر 20 تنبيهاً
///            spark/{deviceId}/alert               ← تنبيه جديد
///            spark/{deviceId}/status (محتفظ به)   ← online / offline
///            spark/{deviceId}/cmd                 → الأوامر
///            spark/{deviceId}/resp                ← ردود الأوامر
class MqttFarmConnection extends FarmConnection {
  final FarmProfile p;
  MqttServerClient? _client;
  StreamSubscription? _sub;
  final _pending = <String, Completer<Map<String, dynamic>>>{};
  final _rnd = Random();
  bool _manualDisconnect = false;
  Timer? _retry;

  MqttFarmConnection(this.p);

  String get _base => 'spark/${p.deviceId}/';

  @override
  Future<void> connect() async {
    _manualDisconnect = false;
    _retry?.cancel();
    setStatus(ConnStatus.connecting);
    final cid = 'app-${p.deviceId}-${_rnd.nextInt(1 << 30).toRadixString(16)}';
    final c = MqttServerClient.withPort(p.host, cid, p.port);
    c.logging(on: false);
    c.keepAlivePeriod = 30;
    c.connectTimeoutPeriod = 8000;
    c.autoReconnect = true;
    c.resubscribeOnAutoReconnect = true;
    if (p.tls) {
      c.secure = true;
      c.securityContext = SecurityContext.defaultContext;
    }
    c.onConnected = () => setStatus(ConnStatus.connected);
    c.onAutoReconnect = () => setStatus(ConnStatus.connecting);
    c.onAutoReconnected = () => setStatus(ConnStatus.connected);
    c.onDisconnected = () {
      if (!_manualDisconnect) {
        setStatus(ConnStatus.error, 'انقطع الاتصال بالخادم');
        _scheduleRetry();
      } else {
        setStatus(ConnStatus.disconnected);
      }
    };
    c.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(cid)
        .authenticateAs(p.username.isEmpty ? null : p.username, p.password.isEmpty ? null : p.password)
        .startClean();
    _client = c;
    try {
      await c.connect();
    } catch (e) {
      c.disconnect();
      setStatus(ConnStatus.error, 'تعذر الاتصال بالخادم: $e');
      _scheduleRetry();
      return;
    }
    if (c.connectionStatus?.state != MqttConnectionState.connected) {
      setStatus(ConnStatus.error, 'رفض الخادم الاتصال (${c.connectionStatus?.returnCode})');
      c.disconnect();
      _scheduleRetry();
      return;
    }
    for (final t in ['state', 'config', 'alerts', 'alert', 'status', 'resp']) {
      c.subscribe('$_base$t', MqttQos.atLeastOnce);
    }
    c.subscribe('${_base}cam/#', MqttQos.atMostOnce); // كاميرات ESP32-CAM: meta, img, dx, status, alert
    _sub?.cancel();
    _sub = c.updates?.listen(_onMessages);
    setStatus(ConnStatus.connected);
  }

  void _scheduleRetry() {
    if (_manualDisconnect) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 8), () {
      if (!_manualDisconnect && status != ConnStatus.connected) connect();
    });
  }

  void _onMessages(List<MqttReceivedMessage<MqttMessage?>> msgs) {
    for (final m in msgs) {
      final pub = m.payload as MqttPublishMessage;
      final topic = m.topic;
      if (!topic.startsWith(_base)) continue;
      final kind = topic.substring(_base.length);
      if (kind.startsWith('cam/')) {
        final parts = kind.split('/'); // cam, id, sub
        if (parts.length != 3) continue;
        final cam = parts[1], sub = parts[2];
        if (sub == 'img') {
          emit('cam_img', {'cam': cam, 'bytes': Uint8List.fromList(pub.payload.message)});
        } else if (sub != 'cmd') {
          final t = utf8.decode(pub.payload.message, allowMalformed: true);
          dynamic d = t;
          try {
            d = jsonDecode(t);
          } catch (_) {}
          emit('cam_$sub', {'cam': cam, 'data': d});
        }
        continue;
      }
      final text = utf8.decode(pub.payload.message, allowMalformed: true);
      if (kind == 'status') {
        emit('online', text == 'online');
        continue;
      }
      dynamic data;
      try {
        data = jsonDecode(text);
      } catch (_) {
        continue;
      }
      if (kind == 'resp' && data is Map<String, dynamic>) {
        final rid = data['rid']?.toString();
        final comp = rid == null ? null : _pending.remove(rid);
        if (comp != null && !comp.isCompleted) comp.complete(data);
        continue;
      }
      emit(kind, data);
    }
  }

  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> cmd, {Duration timeout = const Duration(seconds: 10)}) async {
    final c = _client;
    if (c == null || c.connectionStatus?.state != MqttConnectionState.connected) {
      return {'ok': false, 'msg': 'غير متصل بالخادم'};
    }
    final rid = '${DateTime.now().microsecondsSinceEpoch}${_rnd.nextInt(999)}';
    final body = Map<String, dynamic>.from(cmd)..['rid'] = rid;
    if (p.token.isNotEmpty) body['tok'] = p.token;   // رمز المستخدم: الجهاز يحدد الصلاحيات منه
    final comp = Completer<Map<String, dynamic>>();
    _pending[rid] = comp;
    final b = MqttClientPayloadBuilder()..addUTF8String(jsonEncode(body));
    c.publishMessage('${_base}cmd', MqttQos.atLeastOnce, b.payload!);
    try {
      return await comp.future.timeout(timeout);
    } on TimeoutException {
      _pending.remove(rid);
      return {'ok': false, 'msg': 'الجهاز لم يرد — قد يكون غير متصل'};
    }
  }

  @override
  Future<bool> sendCam(String camId, Map<String, dynamic> cmd) async {
    final c = _client;
    if (c == null || c.connectionStatus?.state != MqttConnectionState.connected) return false;
    final body = Map<String, dynamic>.from(cmd);
    if (p.token.isNotEmpty) body['tok'] = p.token;
    final b = MqttClientPayloadBuilder()..addUTF8String(jsonEncode(body));
    c.publishMessage('${_base}cam/$camId/cmd', MqttQos.atLeastOnce, b.payload!);
    return true;
  }

  @override
  Future<void> disconnect() async {
    _manualDisconnect = true;
    _retry?.cancel();
    await _sub?.cancel();
    _sub = null;
    _client?.disconnect();
    _client = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete({'ok': false, 'msg': 'تم قطع الاتصال'});
    }
    _pending.clear();
    setStatus(ConnStatus.disconnected);
  }
}
