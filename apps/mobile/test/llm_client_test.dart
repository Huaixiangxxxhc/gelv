import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/adapter_exceptions.dart';
import 'package:gelv_mobile/features/assistant/rag/llm_client.dart';

const String _testKey = 'test-secret-123456789';
const String _badKey = 'bad-secret-123456789';

void main() {
  test('fetches OpenAI-compatible model list with bearer token', () async {
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? receivedPath;
    String? receivedAuth;
    server.listen((request) async {
      receivedPath = request.uri.path;
      receivedAuth = request.headers.value(HttpHeaders.authorizationHeader);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'data': [
            {'id': 'deepseek-chat'},
            {'id': 'deepseek-reasoner'},
          ],
        }),
      );
      await request.response.close();
    });

    final models = await fetchOpenAiModels(
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
      apiKey: _testKey,
    );

    expect(receivedPath, '/v1/models');
    expect(receivedAuth, 'Bearer $_testKey');
    expect(models, ['deepseek-chat', 'deepseek-reasoner']);
  });

  test(
    'surfaces provider error message when model list request fails',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'error': {'message': 'invalid api key'},
          }),
        );
        await request.response.close();
      });

      await expectLater(
        fetchOpenAiModels(
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          apiKey: _badKey,
        ),
        throwsA(
          isA<AdapterException>()
              .having((e) => e.code, 'code', 'AI_HTTP_ERROR')
              .having((e) => e.message, 'message', contains('invalid api key')),
        ),
      );
    },
  );
}
