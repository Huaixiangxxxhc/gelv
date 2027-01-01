import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/app_config.dart';
import 'package:gelv_mobile/core/remote_reference_adapter.dart';

void main() {
  test(
    'throws explicit error when GELV_DATA_BASE_URL is not configured',
    () async {
      final adapter = RemoteReferenceAdapter(baseUrl: '');
      await expectLater(
        adapter.loadAll(),
        throwsA(
          isA<RemoteReferenceException>().having(
            (e) => e.code,
            'code',
            'REMOTE_NOT_CONFIGURED',
          ),
        ),
      );
    },
  );

  test(
    'fetches poetry / lexicon / allusion / manifest from remote base URL',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final files = <String, String>{
        '/records_poetry.json': 'assets/mock/index/records_poetry.json',
        '/records_lexicon.json': 'assets/mock/index/records_lexicon.json',
        '/records_allusion.json': 'assets/mock/index/records_allusion.json',
        '/index_manifest.json': 'assets/mock/index/index_manifest.json',
      };
      server.listen((request) async {
        final file = files[request.uri.path];
        if (file == null) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        request.response.headers.contentType = ContentType(
          'application',
          'json',
          charset: 'utf-8',
        );
        request.response.write(File(file).readAsStringSync());
        await request.response.close();
      });

      final adapter = RemoteReferenceAdapter(
        baseUrl: 'http://127.0.0.1:${server.port}',
      );
      final data = await adapter.loadAll();
      expect(data.poetryWorks, isNotEmpty);
      expect(data.lexiconRecords, isNotEmpty);
      expect(data.allusionRecords, isNotEmpty);
      expect(data.manifest.indexId, isNotEmpty);

      // 缓存：第二次调用直接返回同一对象。
      final cached = await adapter.loadAll();
      expect(identical(cached, data), isTrue);
    },
  );

  test('reports HTTP errors readable', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(jsonEncode({'error': 'boom'}));
      await request.response.close();
    });
    final adapter = RemoteReferenceAdapter(
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    await expectLater(
      adapter.loadAll(),
      throwsA(
        isA<RemoteReferenceException>().having(
          (e) => e.message,
          'message',
          contains('HTTP 500'),
        ),
      ),
    );
  });

  test('ships default online bundle URL on jsDelivr', () {
    expect(
      AppConfig.dataBaseUrl,
      'https://cdn.jsdelivr.net/gh/Huaixiangxxxhc/gelv-online-data@main/gelv-online-bundle.json',
    );
  });

  test('fetches single-file bundle when base URL ends with .json', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final manifest = jsonDecode(
      File('assets/mock/index/index_manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final poetry =
        jsonDecode(
              File('assets/mock/index/records_poetry.json').readAsStringSync(),
            )['records']
            as List<dynamic>;
    final lexicon =
        jsonDecode(
              File('assets/mock/index/records_lexicon.json').readAsStringSync(),
            )['records']
            as List<dynamic>;
    final allusion =
        jsonDecode(
              File('assets/mock/index/records_allusion.json')
                  .readAsStringSync(),
            )['records']
            as List<dynamic>;
    final bundle = jsonEncode({
      'schema_version': '1.0.0',
      'manifest': manifest,
      'records': {'poetry': poetry, 'lexicon': lexicon, 'allusion': allusion},
    });
    final requested = <String>[];
    server.listen((request) async {
      requested.add(request.uri.path);
      if (request.uri.path != '/gelv-online-bundle.json') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      request.response.headers.contentType = ContentType(
        'application',
        'json',
        charset: 'utf-8',
      );
      request.response.write(bundle);
      await request.response.close();
    });

    final adapter = RemoteReferenceAdapter(
      baseUrl: 'http://127.0.0.1:${server.port}/gelv-online-bundle.json',
    );
    final data = await adapter.loadAll();

    expect(requested, ['/gelv-online-bundle.json']);
    expect(data.manifest.indexId, isNotEmpty);
    expect(data.poetryWorks, isNotEmpty);
    expect(data.lexiconRecords, isNotEmpty);
    expect(data.tongjiaziRecords, hasLength(3));
    expect(data.allusionRecords, isNotEmpty);
  });

  test('caches remote bundle on disk and reuses it in a new adapter', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final cacheDir = await Directory.systemTemp.createTemp(
      'gelv-online-cache-',
    );
    addTearDown(() async {
      if (await cacheDir.exists()) {
        await cacheDir.delete(recursive: true);
      }
    });
    final bundle = _bundleJson();
    var gets = 0;
    server.listen((request) async {
      if (request.method == 'GET') {
        gets++;
      }
      await _respond(
        request,
        status: HttpStatus.ok,
        body: request.method == 'HEAD' ? null : bundle,
      );
    });
    final url = 'http://127.0.0.1:${server.port}/gelv-online-bundle.json';
    RemoteReferenceAdapter create() => RemoteReferenceAdapter(
      baseUrl: url,
      cacheDirectoryProvider: () async => cacheDir,
      timeout: const Duration(seconds: 2),
      totalTimeout: const Duration(seconds: 5),
      probeTimeout: const Duration(seconds: 1),
      maxRounds: 1,
    );

    final first = await create().loadAll();
    expect(first.poetryWorks, isNotEmpty);
    expect(gets, 1);

    final second = await create().loadAll();
    expect(second.poetryWorks, isNotEmpty);
    expect(gets, 1, reason: '第二个适配器应从磁盘缓存读取，不再请求网络');
  });

  test('concurrent loadAll calls share a single network request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bundle = _bundleJson();
    var gets = 0;
    server.listen((request) async {
      if (request.method == 'GET') {
        gets++;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      await _respond(
        request,
        status: HttpStatus.ok,
        body: request.method == 'HEAD' ? null : bundle,
      );
    });
    final adapter = RemoteReferenceAdapter(
      baseUrl: 'http://127.0.0.1:${server.port}/gelv-online-bundle.json',
      timeout: const Duration(seconds: 2),
      totalTimeout: const Duration(seconds: 5),
      maxRounds: 1,
    );

    final results = await Future.wait([
      adapter.loadAll(),
      adapter.loadAll(),
      adapter.loadAll(),
    ]);

    expect(gets, 1, reason: '并发调用应合并为一次网络请求');
    expect(identical(results[0], results[1]), isTrue);
    expect(identical(results[1], results[2]), isTrue);
  });

  test(
    'returns stale disk cache immediately while refreshing in background',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final cacheDir = await Directory.systemTemp.createTemp(
        'gelv-stale-cache-',
      );
      addTearDown(() async {
        if (await cacheDir.exists()) {
          await cacheDir.delete(recursive: true);
        }
      });
      final bundle = _bundleJson();
      var gets = 0;
      server.listen((request) async {
        if (request.method == 'GET') {
          gets++;
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        await _respond(
          request,
          status: HttpStatus.ok,
          body: request.method == 'HEAD' ? null : bundle,
        );
      });
      final url = 'http://127.0.0.1:${server.port}/gelv-online-bundle.json';
      RemoteReferenceAdapter create() => RemoteReferenceAdapter(
        baseUrl: url,
        cacheDirectoryProvider: () async => cacheDir,
        timeout: const Duration(seconds: 2),
        totalTimeout: const Duration(seconds: 5),
        maxRounds: 1,
      );

      await create().loadAll();
      expect(gets, 1);

      final metaFile = File(
        '${cacheDir.path}${Platform.pathSeparator}online_reference_meta.json',
      );
      final meta =
          jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      meta['saved_at_ms'] =
          DateTime.now().millisecondsSinceEpoch -
          const Duration(hours: 24).inMilliseconds;
      await metaFile.writeAsString(jsonEncode(meta));

      final sw = Stopwatch()..start();
      final data = await create().loadAll();
      sw.stop();
      expect(data.poetryWorks, isNotEmpty);
      expect(
        sw.elapsedMilliseconds,
        lessThan(1500),
        reason: '过期缓存应立即返回，不能被后台刷新阻塞',
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(gets, greaterThanOrEqualTo(2), reason: '过期缓存应在后台触发刷新');
    },
  );

  test(
    'probes mirror reachability and falls back after the primary fails',
    () async {
      final primary = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final mirror = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => primary.close(force: true));
      addTearDown(() => mirror.close(force: true));
      final primaryRequests = <String>[];
      final mirrorRequests = <String>[];
      final bundle = _bundleJson();

      primary.listen((request) async {
        primaryRequests.add('${request.method} ${request.uri.path}');
        if (request.method == 'HEAD') {
          await _respond(request, status: HttpStatus.ok);
          return;
        }
        await _respond(
          request,
          status: HttpStatus.internalServerError,
          body: jsonEncode({'error': 'primary down'}),
        );
      });
      mirror.listen((request) async {
        mirrorRequests.add('${request.method} ${request.uri.path}');
        await _respond(
          request,
          status: HttpStatus.ok,
          body: request.method == 'HEAD' ? null : bundle,
        );
      });

      final adapter = RemoteReferenceAdapter(
        baseUrl: 'http://127.0.0.1:${primary.port}/gelv-online-bundle.json',
        fallbackBaseUrls: [
          'http://127.0.0.1:${mirror.port}/gelv-online-bundle.json',
        ],
        timeout: const Duration(seconds: 2),
        totalTimeout: const Duration(seconds: 5),
        probeTimeout: const Duration(seconds: 1),
        maxRounds: 1,
      );
      final data = await adapter.loadAll();

      expect(data.poetryWorks, isNotEmpty);
      expect(primaryRequests, [
        'HEAD /gelv-online-bundle.json',
        'GET /gelv-online-bundle.json',
      ]);
      expect(mirrorRequests, [
        'HEAD /gelv-online-bundle.json',
        'GET /gelv-online-bundle.json',
      ]);
    },
  );

  test('falls back between mirrors in four-file directory mode', () async {
    final primary = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final mirror = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => primary.close(force: true));
    addTearDown(() => mirror.close(force: true));
    final mirrorFiles = <String, String>{
      '/records_poetry.json': 'assets/mock/index/records_poetry.json',
      '/records_lexicon.json': 'assets/mock/index/records_lexicon.json',
      '/records_allusion.json': 'assets/mock/index/records_allusion.json',
      '/index_manifest.json': 'assets/mock/index/index_manifest.json',
    };

    primary.listen((request) async {
      if (request.method == 'HEAD' &&
          request.uri.path == '/index_manifest.json') {
        await _respond(request, status: HttpStatus.ok);
        return;
      }
      await _respond(
        request,
        status: HttpStatus.serviceUnavailable,
        body: jsonEncode({'error': 'directory primary unavailable'}),
      );
    });
    mirror.listen((request) async {
      final file = mirrorFiles[request.uri.path];
      if (file == null) {
        await _respond(request, status: HttpStatus.notFound);
        return;
      }
      await _respond(
        request,
        status: HttpStatus.ok,
        body: request.method == 'HEAD' ? null : File(file).readAsStringSync(),
      );
    });

    final adapter = RemoteReferenceAdapter(
      baseUrl: 'http://127.0.0.1:${primary.port}',
      fallbackBaseUrls: ['http://127.0.0.1:${mirror.port}'],
      timeout: const Duration(seconds: 2),
      totalTimeout: const Duration(seconds: 5),
      probeTimeout: const Duration(seconds: 1),
      maxRounds: 1,
    );
    final data = await adapter.loadAll();

    expect(data.poetryWorks, isNotEmpty);
    expect(data.lexiconRecords, isNotEmpty);
    expect(data.allusionRecords, isNotEmpty);
    expect(data.manifest.indexId, isNotEmpty);
  });

  test('returns a readable aggregate error when all mirrors fail', () async {
    final first = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final second = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => first.close(force: true));
    addTearDown(() => second.close(force: true));
    first.listen(
      (request) => _respond(
        request,
        status: HttpStatus.internalServerError,
        body: jsonEncode({'error': 'first failed'}),
      ),
    );
    second.listen(
      (request) => _respond(
        request,
        status: HttpStatus.badGateway,
        body: jsonEncode({'error': 'second failed'}),
      ),
    );

    final adapter = RemoteReferenceAdapter(
      baseUrl: 'http://127.0.0.1:${first.port}/gelv-online-bundle.json',
      fallbackBaseUrls: [
        'http://127.0.0.1:${second.port}/gelv-online-bundle.json',
      ],
      timeout: const Duration(seconds: 2),
      totalTimeout: const Duration(seconds: 5),
      probeTimeout: const Duration(seconds: 1),
      maxRounds: 1,
    );

    await expectLater(
      adapter.loadAll(),
      throwsA(
        isA<RemoteReferenceException>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('在线资料库加载失败'),
            contains('已尝试 2 个地址'),
            contains('127.0.0.1:${first.port}'),
            contains('127.0.0.1:${second.port}'),
            contains('HTTP 502'),
          ),
        ),
      ),
    );
  });

  test(
    'explicit custom base URL is used directly without host switching',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        requests++;
        await _respond(
          request,
          status: HttpStatus.internalServerError,
          body: jsonEncode({'error': 'custom failed'}),
        );
      });

      final adapter = RemoteReferenceAdapter(
        baseUrl: 'http://127.0.0.1:${server.port}/gelv-online-bundle.json',
        maxRounds: 1,
      );

      await expectLater(
        adapter.loadAll(),
        throwsA(
          isA<RemoteReferenceException>().having(
            (error) => error.message,
            'message',
            allOf(contains('HTTP 500'), isNot(contains('jsdelivr.net'))),
          ),
        ),
      );
      expect(requests, 1);
    },
  );
}

String _bundleJson() {
  final manifest = jsonDecode(
    File('assets/mock/index/index_manifest.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final poetry =
      jsonDecode(
            File('assets/mock/index/records_poetry.json').readAsStringSync(),
          )['records']
          as List<dynamic>;
  final lexicon =
      jsonDecode(
            File('assets/mock/index/records_lexicon.json').readAsStringSync(),
          )['records']
          as List<dynamic>;
  final allusion =
      jsonDecode(
            File('assets/mock/index/records_allusion.json').readAsStringSync(),
          )['records']
          as List<dynamic>;
  return jsonEncode({
    'schema_version': '1.0.0',
    'manifest': manifest,
    'records': {'poetry': poetry, 'lexicon': lexicon, 'allusion': allusion},
  });
}

Future<void> _respond(
  HttpRequest request, {
  required int status,
  String? body,
}) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType(
    'application',
    'json',
    charset: 'utf-8',
  );
  if (request.method != 'HEAD' && body != null) {
    request.response.write(body);
  }
  await request.response.close();
}
