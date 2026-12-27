import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_studio/data/studio_client.dart';

void main() {
  test('loopback client sends authenticated status and action requests',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = StudioClient(port: server.port.toString(), token: 'test');
    addTearDown(() async {
      client.close();
      await server.close(force: true);
    });
    final requests = <Object>[];
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      requests.add([
        req.method,
        req.uri.path,
        req.headers.value(HttpHeaders.authorizationHeader),
        if (body.isNotEmpty) jsonDecode(body)
      ]);
      final response = req.response;
      response.headers.contentType = ContentType.json;
      if (req.method == 'GET') {
        response.write('{"ready":true}');
      } else {
        response.statusCode = 400;
        response.write(jsonEncode({'error': '校对失败'}));
      }
      await response.close();
    });

    expect(await client.request('status'), {'ready': true});
    await expectLater(client.request('clip', {'text': '中文'}),
        throwsA(predicate((e) => e.toString().contains('校对失败'))));
    expect(requests, [
      ['GET', '/status', 'Bearer test'],
      [
        'POST',
        '/action',
        'Bearer test',
        {'action': 'clip', 'text': '中文'}
      ]
    ]);
  });
}
