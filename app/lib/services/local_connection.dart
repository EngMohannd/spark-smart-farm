import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/farm_profile.dart';
import 'farm_connection.dart';

/// التحكم المحلي اللاسلكي بدون إنترنت: عبر راوتر المزرعة أو مباشرة بشبكة الجهاز
/// (SPARK-FARM-xxxx ← العنوان 192.168.4.1)
class LocalFarmConnection extends FarmConnection {
  final FarmProfile p;
  Timer? _poll;
  int _lastAlertSeq = -1;
  bool _busy = false;
  int _fails = 0;

  LocalFarmConnection(this.p);

  Uri _uri(String path) {
    final h = p.localHost.trim();
    final base = h.startsWith('http') ? h : 'http://$h';
    return Uri.parse('$base$path');
  }

  Map<String, String> get _headers => {'Content-Type': 'application/json', 'X-Token': p.token};

  @override
  Future<void> connect() async {
    setStatus(ConnStatus.connecting);
    _lastAlertSeq = -1;
    final ok = await _fetchState();
    if (!ok) {
      setStatus(ConnStatus.error, lastError.isEmpty ? 'تعذر الوصول للجهاز على ${p.localHost}' : lastError);
    } else {
      final cfg = await send({'cmd': 'get_config'});
      if (cfg['ok'] == true) emit('config', cfg['data']);
    }
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _fetchState());
  }

  Future<bool> _fetchState() async {
    if (_busy) return status == ConnStatus.connected;
    _busy = true;
    try {
      final r = await http.get(_uri('/api/state'), headers: _headers).timeout(const Duration(seconds: 4));
      if (r.statusCode == 401) {
        setStatus(ConnStatus.error, 'مفتاح التحكم المحلي غير صحيح');
        return false;
      }
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      _fails = 0;
      if (status != ConnStatus.connected) {
        setStatus(ConnStatus.connected);
        emit('online', true);
      }
      emit('state', data);
      final seq = (data['alertSeq'] as num?)?.toInt() ?? 0;
      if (seq != _lastAlertSeq) {
        _lastAlertSeq = seq;
        _busy = false;
        final a = await send({'cmd': 'alerts', 'n': 30});
        if (a['ok'] == true) emit('alerts', a['data']);
      }
      return true;
    } catch (e) {
      _fails++;
      if (_fails >= 3 && status != ConnStatus.error) {
        setStatus(ConnStatus.error, 'انقطع الاتصال بالجهاز المحلي');
        emit('online', false);
      }
      return false;
    } finally {
      _busy = false;
    }
  }

  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> cmd, {Duration timeout = const Duration(seconds: 10)}) async {
    try {
      final body = Map<String, dynamic>.from(cmd)..['tok'] = p.token;
      final r = await http.post(_uri('/api/cmd'), headers: _headers, body: jsonEncode(body)).timeout(timeout);
      final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (cmd['cmd'] == 'set_config' && data['ok'] == true) emit('config', data['data']);
      if (cmd['cmd'] != 'alerts' && cmd['cmd'] != 'history') unawaited(_fetchState());
      return data;
    } catch (e) {
      return {'ok': false, 'msg': 'تعذر الوصول للجهاز'};
    }
  }

  @override
  Future<void> disconnect() async {
    _poll?.cancel();
    _poll = null;
    setStatus(ConnStatus.disconnected);
  }
}
