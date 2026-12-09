/// بيانات الاتصال بمزرعة واحدة. التطبيق يدعم أكثر من مزرعة.
enum ConnMode { cloud, local, demo }

class FarmProfile {
  final String id;
  String name;
  ConnMode mode;

  // عبر الإنترنت (MQTT)
  String deviceId;
  String host;
  int port;
  String username;
  String password;
  bool tls;

  // محلي (HTTP على نفس الشبكة أو نقطة وصول الجهاز 192.168.4.1)
  String localHost;
  String token;

  FarmProfile({
    required this.id,
    required this.name,
    this.mode = ConnMode.cloud,
    this.deviceId = '',
    this.host = '',
    this.port = 8883,
    this.username = '',
    this.password = '',
    this.tls = true,
    this.localHost = '192.168.4.1',
    this.token = 'spark1234',
  });

  factory FarmProfile.demo() =>
      FarmProfile(id: 'demo', name: 'مزرعة سبارك (تجريبي)', mode: ConnMode.demo, deviceId: 'farm-demo');

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mode': mode.name,
        'deviceId': deviceId,
        'host': host,
        'port': port,
        'username': username,
        'password': password,
        'tls': tls,
        'localHost': localHost,
        'token': token,
      };

  factory FarmProfile.fromJson(Map<String, dynamic> j) => FarmProfile(
        id: j['id'] as String,
        name: (j['name'] ?? 'مزرعة') as String,
        mode: ConnMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => ConnMode.cloud),
        deviceId: (j['deviceId'] ?? '') as String,
        host: (j['host'] ?? '') as String,
        port: (j['port'] ?? 8883) as int,
        username: (j['username'] ?? '') as String,
        password: (j['password'] ?? '') as String,
        tls: (j['tls'] ?? true) as bool,
        localHost: (j['localHost'] ?? '192.168.4.1') as String,
        token: (j['token'] ?? 'spark1234') as String,
      );

  String get modeLabel => switch (mode) {
        ConnMode.cloud => 'عبر الإنترنت',
        ConnMode.local => 'شبكة محلية',
        ConnMode.demo => 'وضع تجريبي',
      };
}
