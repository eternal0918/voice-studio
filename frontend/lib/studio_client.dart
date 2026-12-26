import 'dart:convert';
import 'dart:io';

typedef JsonMap = Map<String, dynamic>;

/// Owns the loopback session. No Flutter or page-state dependencies.
class StudioClient {
  final String _port;
  final String _token;
  StudioClient({required String port, required String token})
      : _port = port,
        _token = token;

  factory StudioClient.fromEnvironment() => StudioClient(
      port: Platform.environment['VS_PORT']!,
      token: Platform.environment['VS_TOKEN']!);

  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..findProxy = (_) => 'DIRECT';

  Future<JsonMap> request(String a, [JsonMap? body]) async {
    final status = a == 'status';
    final uri =
        Uri.http('127.0.0.1:' + _port, '/' + (status ? 'status' : 'action'));
    final req = await _client.openUrl(status ? 'GET' : 'POST', uri);
    req.headers.set('Authorization', 'Bearer ' + _token);
    if (!status) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'action': a, ...?body})));
    }
    final resp = await req.close().timeout(const Duration(seconds: 25));
    final map = jsonDecode(await utf8.decoder.bind(resp).join()) as JsonMap;
    if (resp.statusCode != 200) throw Exception(map['error'] ?? '请求失败');
    return map;
  }

  void close() => _client.close(force: true);
}
