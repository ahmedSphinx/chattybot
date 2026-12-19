import 'dart:convert';

import 'package:dio/dio.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../../models/usage_info.dart';
import '../../tools/tool_call_assembler.dart';
import '../ai_provider.dart';
import 'dio_error_mapper.dart';

/// Reusable adapter for any provider that follows the OpenAI Chat Completions
/// API contract:
///   POST /chat/completions
///   GET  /models
///
/// Concrete adapters (OpenAI, Groq, Together AI, etc.) extend this class.
/// They may override [buildRequestBody] or [parseModels] for minor differences.
///
/// Phase 3B: adds tool-definition sending and tool-call delta parsing.
/// Tool calling is only enabled when:
///   1. [request.tools] is non-empty.
///   2. The model's capabilities declare [ProviderCapability.tools].
///      Subclasses that support tools must override [supportsTools] → true.
abstract class OpenAICompatibleAdapter extends AIProvider {
  OpenAICompatibleAdapter({
    required this.baseUrl,
    required this.providerName,
    Map<String, String> extraHeaders = const {},
  }) {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 120),
        sendTimeout: const Duration(seconds: 30),
        headers: {'Content-Type': 'application/json', ...extraHeaders},
      ),
    );
  }

  final String baseUrl;
  final String providerName;
  late final Dio _dio;

  // ── AIProvider interface ──────────────────────────────────────────────────

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
  };

  /// Whether this concrete adapter declares tool-calling support.
  ///
  /// Defaults to false so thin wrappers (Groq, Together, etc.) that have
  /// NOT been verified for tool calling continue to work without sending
  /// unexpected `tools` fields.
  ///
  /// Subclasses that have been verified to support function calling
  /// MUST override and return true, AND must add [ProviderCapability.tools]
  /// to [providerCapabilities].
  bool get supportsTools => false;

  @override
  AppError normalizeError(Object error, StackTrace stackTrace) {
    if (error is AppError) return error;
    if (error is DioException) {
      return mapDioError(error, providerName: providerName);
    }
    return ParseError('$providerName: unexpected error: $error');
  }

  // ── Model discovery ───────────────────────────────────────────────────────

  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/models',
        options: _authOptions(credentialSecret),
      );

      final data = response.data?['data'];
      if (data == null || data is! List) {
        throw const ModelDiscoveryError('Unexpected /models response shape.');
      }

      return data
          .whereType<Map<String, dynamic>>()
          .map((j) => parseModelJson(j))
          .whereType<ModelInfo>()
          .toList();
    } on DioException catch (e) {
      throw ModelDiscoveryError(
        mapDioError(e, providerName: providerName).userMessage,
      );
    } catch (e) {
      if (e is AppError) rethrow;
      throw ModelDiscoveryError(
        '$providerName: failed to parse model list: $e',
      );
    }
  }

  /// Parses a single model JSON entry. Subclasses may override.
  ModelInfo? parseModelJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null || id.isEmpty) return null;

    final name =
        json['name'] as String? ?? json['display_name'] as String? ?? id;

    final contextLength =
        json['context_length'] as int? ?? json['context_window'] as int?;

    // OpenRouter sends pricing inside an object.
    double? inputPrice;
    double? outputPrice;
    final pricing = json['pricing'] as Map<String, dynamic>?;
    if (pricing != null) {
      final promptStr = pricing['prompt'] as String?;
      final completionStr = pricing['completion'] as String?;
      if (promptStr != null) {
        inputPrice = double.tryParse(promptStr);
        if (inputPrice != null) inputPrice = inputPrice * 1e6;
      }
      if (completionStr != null) {
        outputPrice = double.tryParse(completionStr);
        if (outputPrice != null) outputPrice = outputPrice * 1e6;
      }
    }

    return ModelInfo(
      providerId: providerId,
      modelId: id,
      displayName: name,
      contextWindow: contextLength,
      inputPricePer1M: inputPrice,
      outputPricePer1M: outputPrice,
      discoverySource: ModelDiscoverySource.dynamic,
      lastDiscoveredAt: DateTime.now(),
    );
  }

  // ── Streaming chat ────────────────────────────────────────────────────────

  @override
  Stream<ChatStreamChunk> streamChat(
    ChatRequest request,
    String credentialSecret, {
    void Function()? onCancel,
  }) async* {
    final cancelToken = CancelToken();

    final body = buildRequestBody(request, stream: true);

    try {
      final response = await _dio.post<ResponseBody>(
        '/chat/completions',
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: buildAuthHeaders(credentialSecret),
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

            // Usage may arrive on the last chunk before [DONE].
            final maybeUsage = _extractUsage(json);
            if (maybeUsage != null) streamUsage = maybeUsage;

            // Text delta.
            final textDelta = _extractTextDelta(json);
            if (textDelta != null && textDelta.isNotEmpty) {
              yield ChatStreamChunk(delta: textDelta);
            }

            // Tool-call deltas — only processed when this adapter supports
            // tools and the request actually included tool definitions.
            if (supportsTools && request.tools.isNotEmpty) {
              final toolDeltas = _extractToolCallDeltas(json);
              for (final td in toolDeltas) {
                yield ChatStreamChunk.toolDelta(td);
              }
            }
          } catch (_) {
            // Skip malformed SSE chunks.
          }
        }

        if (lines.last.isNotEmpty) {
          lineBuffer.write(lines.last);
        }
      }

      if (!receivedDone && !cancelToken.isCancelled) {
        throw NetworkError(
          '$providerName: stream ended without a completion signal.',
        );
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        yield ChatStreamChunk(delta: '', isDone: true);
        return;
      }
      throw mapDioError(e, providerName: providerName);
    } catch (e) {
      if (e is AppError) rethrow;
      throw ParseError('$providerName: stream error: $e');
    }
  }

  // ── Credential validation ─────────────────────────────────────────────────

  @override
  Future<ProviderHealthResult> validateCredential(
    String credentialSecret,
  ) async {
    try {
      await _dio.get<dynamic>(
        '/models',
        options: _authOptions(credentialSecret),
      );
      return ProviderHealthResult.ok('$providerName: connection successful.');
    } on DioException catch (e) {
      final err = mapDioError(e, providerName: providerName);
      return ProviderHealthResult.fail(err.userMessage, err);
    } catch (e) {
      return ProviderHealthResult.fail('$providerName: $e');
    }
  }

  // ── Request body ──────────────────────────────────────────────────────────

  /// Subclasses may override to modify the request body structure.
  Map<String, dynamic> buildRequestBody(
    ChatRequest request, {
    required bool stream,
  }) {
    final body = <String, dynamic>{
      'model': request.modelId,
      'messages': request.messages.map(_encodeMessage).toList(),
      if (request.params['temperature'] != null)
        'temperature': request.params['temperature'],
      if (request.params['max_tokens'] != null)
        'max_tokens': request.params['max_tokens'],
      if (request.params['top_p'] != null) 'top_p': request.params['top_p'],
      'stream': stream,
    };

    // Include tool definitions only when this adapter supports tools and
    // tools were requested.
    if (supportsTools && request.tools.isNotEmpty) {
      body['tools'] = request.tools.map((t) => t.toJson()).toList();
      body['tool_choice'] = _encodeToolChoice(request.toolChoice);
    }

    return body;
  }

  /// Encodes a [ChatMessage] to the OpenAI wire format.
  ///
  /// Handles text-only, multipart image, and tool call / tool result messages.
  Map<String, dynamic> _encodeMessage(ChatMessage m) {
    // ── Tool result message ─────────────────────────────────────────────────
    // role = 'tool': one ToolResultPart per message (OpenAI convention).
    if (m.role == 'tool') {
      final resultPart = m.parts.whereType<ToolResultPart>().firstOrNull;
      if (resultPart != null) {
        return {
          'role': 'tool',
          'tool_call_id': resultPart.callId,
          'content': resultPart.output,
        };
      }
      return {'role': 'tool', 'content': m.content};
    }

    // ── Assistant message with tool calls ───────────────────────────────────
    final toolCallParts = m.parts.whereType<ToolCallPart>().toList();
    if (toolCallParts.isNotEmpty) {
      return {
        'role': 'assistant',
        'content': m.content.isEmpty ? null : m.content,
        'tool_calls': toolCallParts
            .map(
              (tc) => {
                'id': tc.callId,
                'type': 'function',
                'function': {
                  'name': tc.toolName,
                  'arguments': tc.argumentsJson,
                },
              },
            )
            .toList(),
      };
    }

    // ── Image message ───────────────────────────────────────────────────────
    final imageParts = m.parts.whereType<ImagePart>().toList();
    if (imageParts.isNotEmpty) {
      final content = <Map<String, dynamic>>[];
      final textContent = m.parts
          .whereType<TextPart>()
          .map((p) => p.text)
          .join('\n');
      if (textContent.isNotEmpty) {
        content.add({'type': 'text', 'text': textContent});
      } else if (m.content.isNotEmpty) {
        content.add({'type': 'text', 'text': m.content});
      }
      for (final img in imageParts) {
        content.add({
          'type': 'image_url',
          'image_url': {
            'url': 'data:${img.mimeType};base64,${img.base64Data}',
            'detail': 'auto',
          },
        });
      }
      return {'role': m.role, 'content': content};
    }

    // ── Plain text ──────────────────────────────────────────────────────────
    return m.toJson();
  }

  // ── Delta extraction ──────────────────────────────────────────────────────

  String? _extractTextDelta(Map<String, dynamic> json) {
    try {
      final choices = json['choices'] as List?;
      if (choices == null || choices.isEmpty) return null;
      final delta =
          (choices.first as Map<String, dynamic>)['delta']
              as Map<String, dynamic>?;
      return delta?['content'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Extracts zero or more [ToolCallDelta] objects from an SSE chunk.
  ///
  /// OpenAI streaming tool-call format:
  /// ```json
  /// {
  ///   "choices": [{
  ///     "delta": {
  ///       "tool_calls": [{
  ///         "index": 0,
  ///         "id": "call_abc",
  ///         "type": "function",
  ///         "function": {"name": "search", "arguments": "{\"q\":"}
  ///       }]
  ///     }
  ///   }]
  /// }
  /// ```
  List<ToolCallDelta> _extractToolCallDeltas(Map<String, dynamic> json) {
    try {
      final choices = json['choices'] as List?;
      if (choices == null || choices.isEmpty) return const [];
      final delta =
          (choices.first as Map<String, dynamic>)['delta']
              as Map<String, dynamic>?;
      final toolCalls = delta?['tool_calls'] as List?;
      if (toolCalls == null) return const [];

      final result = <ToolCallDelta>[];
      for (final tc in toolCalls) {
        final tcMap = tc as Map<String, dynamic>;
        final index = tcMap['index'] as int? ?? 0;
        final callId = tcMap['id'] as String? ?? '';
        final fn = tcMap['function'] as Map<String, dynamic>?;
        final name = fn?['name'] as String?;
        final argFragment = fn?['arguments'] as String? ?? '';

        // callId may only arrive on the first fragment; subsequent fragments
        // have an empty id. We use the index as a stable key when id is absent.
        final stableId = callId.isNotEmpty ? callId : 'tc_idx_$index';

        result.add(
          ToolCallDelta(
            callId: stableId,
            toolName: name,
            argumentFragment: argFragment,
            index: index,
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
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

  String _encodeToolChoice(ToolChoice choice) => switch (choice) {
    ToolChoice.auto => 'auto',
    ToolChoice.none => 'none',
    ToolChoice.required => 'required',
  };

  Options _authOptions(String credentialSecret) =>
      Options(headers: buildAuthHeaders(credentialSecret));

  /// Returns the auth headers for a request.
  /// Subclasses (local, custom providers) may override.
  Map<String, String> buildAuthHeaders(String credentialSecret) {
    if (credentialSecret.isEmpty) return {};
    return {'Authorization': 'Bearer $credentialSecret'};
  }

  // ── Non-streaming send (collect stream) ───────────────────────────────────

  @override
  Future<ChatResponse> sendChat(
    ChatRequest request,
    String credentialSecret,
  ) async {
    final body = buildRequestBody(request, stream: false);
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/chat/completions',
        data: body,
        options: _authOptions(credentialSecret),
      );
      final data = response.data;
      final choices = data?['choices'] as List?;
      if (choices == null || choices.isEmpty) throw const ParseError();
      final content =
          (choices.first as Map<String, dynamic>)['message']?['content']
              as String? ??
          '';
      final usage = data != null ? _extractUsage(data) : null;
      return ChatResponse(content: content, usage: usage);
    } on DioException catch (e) {
      throw mapDioError(e, providerName: providerName);
    } catch (e) {
      if (e is AppError) rethrow;
      throw ParseError('$providerName: $e');
    }
  }
}
