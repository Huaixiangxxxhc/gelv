import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/adapter_exceptions.dart';

/// 拉取 OpenAI 兼容供应商的可用模型列表（GET {baseUrl}/models）。
Future<List<String>> fetchOpenAiModels({
  required String baseUrl,
  required String apiKey,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final request = await client
        .getUrl(Uri.parse('$base/models'))
        .timeout(timeout);
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = _errorDetail(body);
      throw AdapterException(
        '获取模型列表失败（HTTP ${response.statusCode}）'
        '${detail.isEmpty ? '' : '：$detail'}。请检查 Base URL 与 API Key。',
        code: 'AI_HTTP_ERROR',
      );
    }
    final decoded = jsonDecode(body);
    final rawList = switch (decoded) {
      List() => decoded,
      Map<String, dynamic>() =>
        decoded['data'] is List
            ? decoded['data'] as List
            : decoded['models'] is List
            ? decoded['models'] as List
            : null,
      _ => null,
    };
    if (rawList == null) {
      throw const AdapterException(
        '供应商模型列表格式异常：缺少 data 数组。',
        code: 'AI_MODELS_BAD_RESPONSE',
      );
    }
    final models = <String>[];
    for (final item in rawList) {
      String? id;
      if (item is String) {
        id = item.trim();
      } else if (item is Map) {
        for (final field in const ['id', 'name', 'model']) {
          final value = item[field];
          if (value is String && value.trim().isNotEmpty) {
            id = value.trim();
            break;
          }
        }
      }
      if (id != null && id.isNotEmpty && !models.contains(id)) {
        models.add(id);
      }
    }
    if (models.isEmpty) {
      throw const AdapterException(
        '供应商未返回可用模型列表，请检查 Base URL 或手动填写模型名。',
        code: 'AI_NO_MODELS',
      );
    }
    return List.unmodifiable(models);
  } on AdapterException {
    rethrow;
  } on SocketException catch (error) {
    final host = Uri.tryParse(baseUrl)?.host ?? baseUrl;
    throw AdapterException(
      '无法连接模型服务（$host）：${error.message}。请检查 Base URL、网络、代理或防火墙。',
      code: 'AI_NETWORK_ERROR',
    );
  } on TimeoutException {
    throw AdapterException(
      '获取模型列表超时（$baseUrl）。请检查网络与 Base URL。',
      code: 'AI_TIMEOUT',
    );
  } catch (error) {
    throw AdapterException('获取模型列表失败：$error', code: 'AI_NETWORK_ERROR');
  } finally {
    client.close(force: true);
  }
}

/// 模型补全抽象：便于在测试中注入假模型，生产使用 OpenAI 兼容接口。
abstract interface class LlmClient {
  Future<String> complete({
    required String systemPrompt,
    required String userPrompt,
  });
}

class OpenAiCompatibleClient implements LlmClient {
  OpenAiCompatibleClient({
    required this.apiKey,
    required this.baseUrl,
    required this.model,
    this.timeout = const Duration(seconds: 45),
  });

  final String apiKey;
  final String baseUrl;
  final String model;
  final Duration timeout;

  @override
  Future<String> complete({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final base = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      final request = await client
          .postUrl(Uri.parse('$base/chat/completions'))
          .timeout(timeout);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.write(
        jsonEncode({
          'model': model,
          'temperature': 0.2,
          'top_p': 0.9,
          'max_tokens': 900,
          'response_format': {'type': 'json_object'},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        }),
      );
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = _errorDetail(body);
        throw AdapterException(
          '模型服务请求失败（HTTP ${response.statusCode}）'
          '${detail.isEmpty ? '' : '：$detail'}。请检查 API Key、Base URL、模型名与网络。',
          code: 'AI_HTTP_ERROR',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const AdapterException('模型服务返回格式异常。', code: 'AI_BAD_RESPONSE');
      }
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map<String, dynamic>) {
          final message = first['message'];
          if (message is Map<String, dynamic> && message['content'] is String) {
            return message['content'] as String;
          }
        }
      }
      throw const AdapterException(
        '模型返回格式异常：缺少 choices[0].message.content。',
        code: 'AI_BAD_RESPONSE',
      );
    } on AdapterException {
      rethrow;
    } on SocketException catch (error) {
      final host = Uri.tryParse(baseUrl)?.host ?? baseUrl;
      final hint = host.contains('api.openai.com')
          ? '当前仍在使用默认 OpenAI 地址，网络不可达。请在“设置 → 模型服务配置”中填写可访问的 API Base URL 与模型名。'
          : '请检查 API Base URL、网络连接、代理或防火墙设置。';
      throw AdapterException(
        '无法连接模型服务（$host）：${error.message}。$hint',
        code: 'AI_NETWORK_ERROR',
      );
    } on TimeoutException {
      throw AdapterException(
        '模型服务请求超时（$baseUrl）。若使用默认 OpenAI 地址，请确认网络可达或改为可访问的 API Base URL。',
        code: 'AI_TIMEOUT',
      );
    } catch (error) {
      throw AdapterException('模型服务调用失败：$error', code: 'AI_NETWORK_ERROR');
    } finally {
      client.close(force: true);
    }
  }
}

String _errorDetail(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      final error = decoded['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        final message = (error['message'] as String)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        return _truncate(message, 180);
      }
    }
  } on FormatException {
    // Fall through to plain text detail.
  }
  final flat = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  return _truncate(flat, 160);
}

String _truncate(String value, int maxRunes) {
  final runes = value.runes.toList(growable: false);
  if (runes.length <= maxRunes) {
    return value;
  }
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}
