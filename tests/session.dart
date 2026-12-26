// Exercise the production client against a temporary library without GPU jobs.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../frontend/lib/studio_client.dart';

Future<void> main() async {
  final root = File.fromUri(Platform.script).parent.parent;
  final home = await Directory.systemTemp.createTemp('vs-session-');
  final random = Random.secure();
  final token = base64Encode(List.generate(32, (_) => random.nextInt(256)));
  try {
    final process = await Process.start(
        root.uri.resolve('runtimes/py/Scripts/python.exe').toFilePath(),
        ['-u', 'backend/server.py'],
        workingDirectory: root.path,
        environment: {'VS_HOME': home.path, 'PYTHONUTF8': '1'});
    process.stderr.listen(stderr.add);
    try {
      process.stdin.writeln(token);
      final port = await process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 45));
      final api = StudioClient(port: port, token: token);
      try {
        final status = await api.request('status');
        final state = await api.request('state');
        if (status['job']['active'] != false || state['voices'].isNotEmpty) {
          throw StateError('Unexpected initial state');
        }
        final created =
            await api.request('voice', {'name': '接口测试', 'consent': '本人录音'});
        final saved = await api.request('state');
        if (saved['voices'].single['id'] != created['id']) {
          throw StateError('Voice round trip failed');
        }
      } finally {
        api.close();
      }
    } finally {
      await process.stdin.close();
      final code = await process.exitCode.timeout(const Duration(seconds: 10),
          onTimeout: () {
        process.kill();
        return process.exitCode;
      });
      if (code != 0) throw StateError('Service exit code $code');
    }
  } finally {
    await home.delete(recursive: true);
  }
  stdout.writeln('Dart / Python session passed');
}
