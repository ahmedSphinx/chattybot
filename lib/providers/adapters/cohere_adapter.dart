import 'dart:convert';

import 'package:dio/dio.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../../models/usage_info.dart';
import '../ai_provider.dart';
import 'dio_error_mapper.dart';

/// Cohere v2 adapter.
///
/// Cohere's v2 API is NOT fully OpenAI-compatible:
///   - Chat endpoint: POST /v2/chat   (not /chat/completions)
///   - Models endpoint: GET /v2/models
///   - Auth: Bearer token via Authorization header
///   - Request body uses `model`, `messages`, and optionally `stream`
///   - Streaming response uses Server-Sent Events with data: lines
///   - Usage is reported in event type "message-end"
class CohereAdapter extends AIProvider {
  static const _baseUrl = 'https://api.cohere.com';

  late final Dio _dio;

  CohereAdapter() {
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 120),
        sendTimeout: const Duration(seconds: 30),
        headers: {'Content-Type': 'application/json'},
      ),
    );
  }

  @override
  String get providerId => 'cohere';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.tools,
    ProviderCapability.webSearch,
  };

  // ── Model discovery ───────────────────────────────────────────────────────

  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/v2/models',
        options: Options(headers: _authHeaders(credentialSecret)),
      );

      final models = response.data?['models'] as List?;
      if (models == null) return [];

      return models
          .whereType<Map<String, dynamic>>()
          .map((json) {
            // Only include generative (chat) models.
            final endpoints =
                (json['endpoints'] as List?)?.cast<String>() ?? [];
            if (!endpoints.contains('chat') && !endpoints.contains('v2/chat')) {
              return null;
            }
            final name = json['name'] as String?;
            if (name == null || name.isEmpty) return null;
            return ModelInfo(
              providerId: providerId,
              modelId: name,
              displayName: name,
              contextWindow: json['context_length'] as int?,
              discoverySource: ModelDiscoverySource.dynamic,
              lastDiscoveredAt: DateTime.now(),
            );
          })
          .whereType<ModelInfo>()
          .toList();
    } on DioException catch (e) {
      throw ModelDiscoveryError(
        mapDioError(e, providerName: 'Cohere').userMessage,
      );
    } catch (e) {
      if (e is AppError) rethrow;
      throw ModelDiscoveryError('Cohere: $e');
    }
  }

  // ── Streaming chat ────────────────────────────────────────────────────────

  @override
  Stream<ChatStreamChunk> streamChat(
    ChatRequest request,
    String credentialSecret, {
    void Function()? onCancel,
  }) async* {
    final body = _buildBody(request, stream: true);

    try {
      final response = await _dio.post<ResponseBody>(
        '/v2/chat',
        data: body,
        options: Options(
          responseType: ResponseType.stream,
          headers: _authHeaders(credentialSecret),
        ),
      );

      final lineBuffer = StringBuffer();
      bool receivedDone = false;
      UsageInfo? finalUsage;

      await for (final chunk in response.data!.stream) {
        lineBuffer.write(utf8.decode(chunk, allowMalformed: true));
        final raw = lineBuffer.toString();
        lineBuffer.clear();

        final lines = raw.split('\n');

        for (var i = 0; i < lines.length - 1; i++) {
          final line = lines[i].trim();
          if (!line.startsWith('data: ')) continue;
          final data = line.substring(6).trim();
          if (data.isEmpty) continue;

          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final type = json['type'] as String?;

            switch (type) {
              case 'content-delta':
                // {"type":"content-delta","index":0,"delta":{"message":{"content":{"type":"text","text":"..."}}}}
                final delta =
                    (json['delta']
                            as Map<
                              String,
                              dynamic
                            >?)?['message']?['content']?['text']
                        as String?;
                if (delta != null && delta.isNotEmpty) {
                  yield ChatStreamChunk(delta: delta);
                }

              case 'message-end':
                // {"type":"message-end","finish_reason":"COMPLETE","usage":{...}}
                final usageRaw = json['usage'] as Map<String, dynamic>?;
                if (usageRaw != null) {
                  final billed =
                      usageRaw['billed_units'] as Map<String, dynamic>?;
                  final inputTokens =
                      billed?['input_tokens'] as int? ??
                      usageRaw['input_tokens'] as int?;
                  final outputTokens =
                      billed?['output_tokens'] as int? ??
                      usageRaw['output_tokens'] as int?;
                  finalUsage = UsageInfo(
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    totalTokens: (inputTokens ?? 0) + (outputTokens ?? 0),
                  );
                }
                receivedDone = true;
                yield ChatStreamChunk(
                  delta: '',
                  isDone: true,
                  finalUsage: finalUsage,
                );
                return;
            }
          } catch (e) {
            if (e is AppError) rethrow;
          }
        }

        if (lines.last.isNotEmpty) lineBuffer.write(lines.last);
      }

      if (!receivedDone) {
        throw NetworkError('Cohere: stream ended without a completion signal.');
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        yield ChatStreamChunk(delta: '', isDone: true);
        return;
      }
      throw mapDioError(e, providerName: 'Cohere');
    } catch (e) {
      if (e is AppError) rethrow;
      throw ParseError('Cohere: $e');
    }
  }

  // ── Credential validation ─────────────────────────────────────────────────

  @override
  Future<ProviderHealthResult> validateCredential(
    String credentialSecret,
  ) async {
    try {
      await _dio.get<dynamic>(
        '/v2/models',
        options: Options(headers: _authHeaders(credentialSecret)),
      );
      return ProviderHealthResult.ok('Cohere: connection successful.');
    } on DioException catch (e) {
      final err = mapDioError(e, providerName: 'Cohere');
      return ProviderHealthResult.fail(err.userMessage, err);
    } catch (e) {
      return ProviderHealthResult.fail('Cohere: $e');
    }
  }

  @override
  AppError normalizeError(Object error, StackTrace stackTrace) {
    if (error is AppError) return error;
    if (error is DioException) {
      return mapDioError(error, providerName: 'Cohere');
    }
    return ParseError('Cohere: $error');
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Map<String, String> _authHeaders(String secret) {
    if (secret.isEmpty) return {};
    return {'Authorization': 'Bearer $secret'};
  }

  Map<String, dynamic> _buildBody(ChatRequest request, {required bool stream}) {
    return {
      'model': request.modelId,
      'messages': request.messages.map((m) => m.toJson()).toList(),
      if (request.params['temperature'] != null)
        'temperature': request.params['temperature'],
      if (request.params['max_tokens'] != null)
        'max_tokens': request.params['max_tokens'],
      'stream': stream,
    };
  }
}
