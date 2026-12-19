import 'dart:convert';

import 'package:dio/dio.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../../models/usage_info.dart';
import '../ai_provider.dart';
import 'dio_error_mapper.dart';

/// Azure OpenAI adapter.
///
/// Azure's API is largely OpenAI-compatible but differs in several ways:
///   - Base URL is per-deployment:
///     `https://<resource>.openai.azure.com/openai/deployments/<deployment>`
///   - Authentication uses `api-key: <key>` header (not Bearer).
///   - All requests require `?api-version=<version>` query parameter.
///   - The `/models` discovery endpoint is unavailable per-deployment;
///     models are added manually by deployment name.
///   - Chat endpoint: `POST /chat/completions?api-version=...`
///
/// Credential stored in secure storage: the Azure API key from the portal.
///
/// `ProviderDefinition.baseUrl` should be set to:
/// `https://<resource-name>.openai.azure.com/openai/deployments/<deployment-name>`
///
/// The deployment name acts as the model ID in requests.
///
/// Phase 0 fix: [baseUrl] is now read from the database at startup via
/// [main._buildAdapters]. An empty or unconfigured [baseUrl] produces a clear
/// [ProviderUnavailableError] instead of silently using a placeholder URL.
class AzureOpenAIAdapter extends AIProvider {
  /// Azure API version. Override via a custom provider if a different
  /// api-version is required.
  static const _apiVersion = '2024-10-21';

  final String _baseUrl;
  late final Dio _dio;

  /// [baseUrl] should be the full deployment URL, e.g.:
  /// `https://<resource>.openai.azure.com/openai/deployments/<deployment>`
  ///
  /// Pass an empty string (or omit) when the user has not yet configured the
  /// deployment URL — [streamChat] and [validateCredential] will then throw
  /// a human-readable [ProviderUnavailableError].
  AzureOpenAIAdapter({String baseUrl = ''}) : _baseUrl = baseUrl {
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl.isNotEmpty
            ? _baseUrl
            : 'https://unconfigured.invalid',
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 120),
        sendTimeout: const Duration(seconds: 30),
        headers: {'Content-Type': 'application/json'},
        queryParameters: {'api-version': _apiVersion},
      ),
    );
  }

  @override
  String get providerId => 'azure_openai';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
    ProviderCapability.tools,
  };

  // ── Model discovery ───────────────────────────────────────────────────────

  /// Azure deployments don't expose a model list at the deployment level.
  /// Models (deployments) must be added manually by the user.
  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async => [];

  // ── Streaming chat ────────────────────────────────────────────────────────

  @override
  Stream<ChatStreamChunk> streamChat(
    ChatRequest request,
    String credentialSecret, {
    void Function()? onCancel,
  }) async* {
    if (_baseUrl.isEmpty) {
      throw ProviderUnavailableError(
        'Azure OpenAI base URL is not configured. '
        'Go to Settings → Providers → Azure OpenAI and tap the edit icon '
        'next to Base URL to set your deployment URL.',
      );
    }

    final cancelToken = CancelToken();
    final body = _buildBody(request, stream: true);

    try {
      final response = await _dio.post<ResponseBody>(
        '/chat/completions',
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'api-key': credentialSecret},
        ),
      );

      final lineBuffer = StringBuffer();
      bool receivedDone = false;
      UsageInfo? streamUsage;

      await for (final chunk in response.data!.stream) {
        if (cancelToken.isCancelled) break;

        lineBuffer.write(utf8.decode(chunk, allowMalformed: true));
        final raw = lineBuffer.toString();
        lineBuffer.clear();

        final lines = raw.split('\n');
        for (var i = 0; i < lines.length - 1; i++) {
          final line = lines[i].trim();
          if (!line.startsWith('data: ')) continue;
          final data = line.substring(6).trim();
          if (data == '[DONE]') {
            receivedDone = true;
            yield ChatStreamChunk(
              delta: '',
              isDone: true,
              finalUsage: streamUsage,
            );
            return;
          }
          if (data.isEmpty) continue;
          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final usage = _extractUsage(json);
            if (usage != null) streamUsage = usage;
            final delta = _extractDelta(json);
            if (delta != null && delta.isNotEmpty) {
              yield ChatStreamChunk(delta: delta);
            }
          } catch (_) {}
        }
        if (lines.last.isNotEmpty) lineBuffer.write(lines.last);
      }

      if (!receivedDone && !cancelToken.isCancelled) {
        throw NetworkError(
          'Azure OpenAI: stream ended without a completion signal.',
        );
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        yield ChatStreamChunk(delta: '', isDone: true);
        return;
      }
      throw mapDioError(e, providerName: 'Azure OpenAI');
    } catch (e) {
      if (e is AppError) rethrow;
      throw ParseError('Azure OpenAI: $e');
    }
  }

  // ── Credential validation ─────────────────────────────────────────────────

  @override
  Future<ProviderHealthResult> validateCredential(
    String credentialSecret,
  ) async {
    if (_baseUrl.isEmpty) {
      return ProviderHealthResult.fail(
        'Azure OpenAI base URL is not configured. '
        'Set the deployment URL in Settings → Providers → Azure OpenAI.',
      );
    }
    try {
      await _dio.post<Map<String, dynamic>>(
        '/chat/completions',
        data: {
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
          'max_tokens': 1,
          'stream': false,
        },
        options: Options(headers: {'api-key': credentialSecret}),
      );
      return ProviderHealthResult.ok('Azure OpenAI: connection successful.');
    } on DioException catch (e) {
      final err = mapDioError(e, providerName: 'Azure OpenAI');
      return ProviderHealthResult.fail(err.userMessage, err);
    } catch (e) {
      return ProviderHealthResult.fail('Azure OpenAI: $e');
    }
  }

  @override
  AppError normalizeError(Object error, StackTrace stackTrace) {
    if (error is AppError) return error;
    if (error is DioException) {
      return mapDioError(error, providerName: 'Azure OpenAI');
    }
    return ParseError('Azure OpenAI: $error');
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Map<String, dynamic> _buildBody(ChatRequest request, {required bool stream}) {
    return {
      'messages': request.messages.map((m) => m.toJson()).toList(),
      if (request.params['temperature'] != null)
        'temperature': request.params['temperature'],
      if (request.params['max_tokens'] != null)
        'max_tokens': request.params['max_tokens'],
      if (request.params['top_p'] != null) 'top_p': request.params['top_p'],
      'stream': stream,
    };
  }

  String? _extractDelta(Map<String, dynamic> json) {
    try {
      final choices = json['choices'] as List?;
      if (choices == null || choices.isEmpty) return null;
      return ((choices.first as Map<String, dynamic>)['delta']
              as Map<String, dynamic>?)?['content']
          as String?;
    } catch (_) {
      return null;
    }
  }

  UsageInfo? _extractUsage(Map<String, dynamic> json) {
    try {
      final usage = json['usage'] as Map<String, dynamic>?;
      if (usage == null) return null;
      return UsageInfo(
        inputTokens: usage['prompt_tokens'] as int?,
        outputTokens: usage['completion_tokens'] as int?,
        totalTokens: usage['total_tokens'] as int?,
      );
    } catch (_) {
      return null;
    }
  }
}
