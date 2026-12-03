import 'dart:io';

import 'package:budong_tongxue/data/server_connection.dart';
import 'package:budong_tongxue/pages/server_connection_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Network extends ServerConnection {
  Uri? stored;
  List<Uri> found = [];
  Uri? reachable;
  @override
  Future<List<Uri>> discover() async => found;
  @override
  Future<Uri?> saved() async => stored;
  @override
  Future<void> save(Uri uri) async {
    stored = uri;
  }

  @override
  Future<String> test(Uri uri) async {
    if (uri == reachable) return 'agent';
    throw const SocketException('offline');
  }
}

class _RealHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('合法地址与端口才能组成 API 地址', () {
    expect(teachingEndpoint(' 192.168.1.4 ', '80').port, 80);
    for (final (ip, port) in [
      ('1.2.3.300', '80'),
      ('1.2.3.4', '65536'),
      ('1.2.3.4', '0'),
      ('1.2.3.4/path', '80')
    ]) {
      expect(() => teachingEndpoint(ip, port), throwsFormatException);
    }
  });

  test('平台发现结果去重并丢弃无效项，保存恢复同一端口', () async {
    const channel = MethodChannel('budong/teaching_network');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? stored;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'discover') {
        return ['10.0.0.5:8080', 'bad', '10.0.0.5:8080'];
      }
      if (call.method == 'save') stored = call.arguments as String;
      return stored;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const network = ServerConnection();
    final results = await network.discover();
    expect(results.single.port, 8080);
    await network.save(results.single);
    expect(await network.saved(), results.single);
  });

  test('健康检查使用指定端口，不带凭据，拒绝错误服务', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var valid = true;
    server.listen((req) {
      expect(req.uri.path, '/api/v1/health');
      expect(req.headers.value('authorization'), isNull);
      req.response.write(valid
          ? '{"data":{"status":"ok","ai_mode":"agent"}}'
          : '{"status":"ok"}');
      req.response.close();
    });
    final target = teachingEndpoint('127.0.0.1', server.port.toString());
    await HttpOverrides.runWithHttpOverrides(() async {
      expect(await const ServerConnection().test(target), 'agent');
      valid = false;
      await expectLater(
          const ServerConnection().test(target), throwsFormatException);
    }, _RealHttp());
  });

  testWidgets('换网发现新地址，手动修改后须重新验证，可保存并恢复', (tester) async {
    final previous = teachingEndpoint('192.168.1.8', '8000');
    final discovered = teachingEndpoint('192.168.43.10', '8080');
    final manual = teachingEndpoint('192.168.43.11', '9000');
    final network = _Network()
      ..stored = previous
      ..found = [discovered]
      ..reachable = discovered;
    Uri? connected;
    final page = MaterialApp(
        home: ServerConnectionPage(
            network: network, onConnect: (url) => connected = url));
    await tester.pumpWidget(page);
    await tester.pumpAndSettle();
    expect(find.textContaining('连接成功（Agent 模式）'), findsOneWidget);
    expect(find.text(discovered.host), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, manual.host);
    await tester.enterText(find.byType(TextField).last, '9000');
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.textContaining('无法验证'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.tap(find.text('保存地址'));
    await tester.pumpAndSettle();
    expect(network.stored, manual);
    network.found = [];
    network.reachable = manual;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page);
    await tester.pumpAndSettle();
    expect(find.textContaining('上次保存的地址'), findsOneWidget);
    await tester.tap(find.text('进入应用'));
    await tester.pumpAndSettle();
    expect(connected, manual);
  });
}
