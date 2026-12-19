import 'dart:convert';

import 'package:dio/dio.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../../models/usage_info.dart';
import '../../tools/tool_call_assembler.dart';
import '../ai_provider.dart';
import 'dio_error_mapper.dart' as base_mapper;

/// Google Gemini adapter using the REST `generateContent` API.
///
/// Phase 3B adds:
///   - Function declarations (Gemini tool format)
///   - functionCall part parsing from response
///   - functionResponse encoding for tool results
class GeminiAdapter extends AIProvider {
  static const _baseUrl = 'https://generativelanguage.googleapis.com/v1beta';

  late final Dio _dio;

  GeminiAdapter() {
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
  String get providerId => 'google';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
    ProviderCapability.tools,
  };

  // ── Model discovery ───────────────────────────────────────────────────────

  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/models',
        queryParameters: {'key': credentialSecret},
      );

      final models = response.data?['models'] as List?;
      if (models == null) return [];

      return models
          .whereType<Map<String, dynamic>>()
          .where((m) {
            final methods =
                (m['supportedGenerationMethods'] as List?)?.cast<String>() ??
                [];
            return methods.contains('generateContent') ||
                methods.contains('streamGenerateContent');
          })
          .map(_parseModel)
          .whereType<ModelInfo>()
          .toList();
    } on DioException catch (e) {
      throw ModelDiscoveryError(
        base_mapper.mapDioError(e, providerName: 'Google Gemini').userMessage,
      );
    } catch (e) {
      throw ModelDiscoveryError('Google Gemini: $e');
    }
  }

  ModelInfo? _parseModel(Map<String, dynamic> json) {
    final name = json['name'] as String?;
    if (name == null) return null;
    final modelId = name.startsWith('models/') ? name.substring(7) : name;
    final displayName = json['displayName'] as String? ?? modelId;
    final inputTokenLimit = json['inputTokenLimit'] as int?;

    return ModelInfo(
      providerId: providerId,
      modelId: modelId,
      displayName: displayName,
      contextWindow: inputTokenLimit,
      capabilities: const ModelCapabilities(
        vision: true,
        tools: true,
        streaming: true,
      ),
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
    final body = _buildBody(request);
    final hasTools = request.tools.isNotEmpty;

    try {
      final response = await _dio.post<ResponseBody>(
        '/models/${request.modelId}:streamGenerateContent',
        data: body,
        queryParameters: {'key': credentialSecret, 'alt': 'sse'},
        options: Options(responseType: ResponseType.stream),
      );

      final lineBuffer = StringBuffer();
      UsageInfo? finalUsage;
      // Gemini delivers function calls as complete objects (not streaming
      // fragments), so we collect them here.
      final functionCalls = <Map<String, dynamic>>[];

      await for (final chunk in response.data!.stream) {
        lineBuffer.write(utf8.decode(chunk, allowMalformed: true));
        final raw = lineBuffer.toString();
        lineBuffer.clear();

        final lines = raw.split('\n');

        for (var i = 0; i < lines.length - 1; i++) {
          final line = lines[i].trim();
          if (!line.startsWith('data: ')) continue;
          final data = line.substring(6).trim();
          if (data.isEmpty || data == '[DONE]') continue;

          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final candidates = json['candidates'] as List?;

            if (candidates != null && candidates.isNotEmpty) {
              final first = candidates.first as Map<String, dynamic>;
              final content = first['content'] as Map<String, dynamic>?;
              final parts = content?['parts'] as List?;

              if (parts != null) {
                for (final part in parts.cast<Map<String, dynamic>>()) {
                  final text = part['text'] as String?;
                  if (text != null && text.isNotEmpty) {
                    yield ChatStreamChunk(delta: text);
                  }

                  // Gemini function call — arrives as a complete object.
                  if (hasTools) {
                    final fc = part['functionCall'] as Map<String, dynamic>?;
                    if (fc != null) {
                      functionCalls.add(fc);
                    }
                  }
                }
              }
            }

            final meta = json['usageMetadata'] as Map<String, dynamic>?;
            if (meta != null) {
              finalUsage = UsageInfo(
                inputTokens: meta['promptTokenCount'] as int?,
                outputTokens: meta['candidatesTokenCount'] as int?,
                totalTokens: meta['totalTokenCount'] as int?,
              );
            }
          } catch (e) {
            if (e is AppError) rethrow;
          }
        }

        if (lines.last.isNotEmpty) lineBuffer.write(lines.last);
      }

      // Emit collected function calls as tool-call deltas.
      // Gemini does not stream them incrementally — emit each as a complete
      // single-fragment delta so ToolCallAssembler can finalise immediately.
      for (var idx = 0; idx < functionCalls.length; idx++) {
        final fc = functionCalls[idx];
        final name = fc['name'] as String? ?? '';
        // Gemini provides args as a JSON object (already parsed), re-encode.
        final argsObj = fc['args'] as Map<String, dynamic>? ?? {};
        final argsJson = jsonEncode(argsObj);
        final callId = 'gemini_fc_$idx';
        // First fragment carries the name + complete arguments.
        yield ChatStreamChunk.toolDelta(
          ToolCallDelta(
            callId: callId,
            toolName: name,
            argumentFragment: argsJson,
            index: idx,
          ),
        );
      }

      yield ChatStreamChunk(delta: '', isDone: true, finalUsage: finalUsage);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        yield ChatStreamChunk(delta: '', isDone: true);
        return;
      }
      throw base_mapper.mapDioError(e, providerName: 'Google Gemini');
    } catch (e) {
      if (e is AppError) rethrow;
      throw ParseError('Google Gemini: $e');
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
        queryParameters: {'key': credentialSecret},
      );
      return ProviderHealthResult.ok('Google Gemini: connection successful.');
    } on DioException catch (e) {
      final err = base_mapper.mapDioError(e, providerName: 'Google Gemini');
      return ProviderHealthResult.fail(err.userMessage, err);
    } catch (e) {
      return ProviderHealthResult.fail('Google Gemini: $e');
    }
  }

  @override
  AppError normalizeError(Object error, StackTrace stackTrace) {
    if (error is AppError) return error;
    if (error is DioException) {
      return base_mapper.mapDioError(error, providerName: 'Google Gemini');
    }
    return ParseError('Google Gemini: $error');
  }

  // ── Request body ──────────────────────────────────────────────────────────

  Map<String, dynamic> _buildBody(ChatRequest request) {
    String? systemInstruction;
    final contents = <Map<String, dynamic>>[];

    for (final m in request.messages) {
      if (m.role == 'system') {
        systemInstruction = m.content;
        continue;
      }
      // Gemini uses 'model' for assistant and 'user' for everything else.
      // Tool results use role='user' with functionResponse parts.
      final geminiRole = m.role == 'assistant' ? 'model' : 'user';
      contents.add({'role': geminiRole, 'parts': _encodeGeminiParts(m)});
    }

    final body = <String, dynamic>{
      'contents': contents,
      'generationConfig': {
        if (request.params['temperature'] != null)
          'temperature': request.params['temperature'],
        if (request.params['max_tokens'] != null)
          'maxOutputTokens': request.params['max_tokens'],
      },
    };

    if (systemInstruction != null) {
      body['systemInstruction'] = {
        'parts': [
          {'text': systemInstruction},
        ],
      };
    }

    // Function declarations — Gemini tool format.
    if (request.tools.isNotEmpty) {
      body['tools'] = [
        {
          'functionDeclarations': request.tools
              .map(
                (t) => {
                  'name': t.name,
                  'description': t.description,
                  'parameters': t.parameters,
                },
              )
              .toList(),
        },
      ];
    }

    return body;
  }

  /// Encodes [ChatMessage] content as Gemini parts.
  List<Map<String, dynamic>> _encodeGeminiParts(ChatMessage m) {
    final parts = <Map<String, dynamic>>[];

    if (m.parts.isEmpty) {
      parts.add({'text': m.content});
      return parts;
    }

    for (final part in m.parts) {
      switch (part) {
        case TextPart():
          if (part.text.isNotEmpty) parts.add({'text': part.text});

        case ImagePart():
          parts.add({
            'inline_data': {
              'mime_type': part.mimeType,
              'data': part.base64Data,
            },
          });

        case FilePart():
          if (part.extractedText != null && part.extractedText!.isNotEmpty) {
            parts.add({
              'text': '--- File: ${part.fileName} ---\n${part.extractedText}',
            });
          }

        case ToolCallPart():
          // Assistant message with function call.
          Map<String, dynamic> args = {};
          try {
            args = jsonDecode(part.argumentsJson) as Map<String, dynamic>;
          } catch (_) {}
          parts.add({
            'functionCall': {'name': part.toolName, 'args': args},
          });

        case ToolResultPart():
          // User message with function response.
          dynamic responseObj;
          try {
            responseObj = jsonDecode(part.output);
          } catch (_) {
            responseObj = {'output': part.output};
          }
          parts.add({
            'functionResponse': {
              'name': part.toolName,
              'response': responseObj,
            },
          });

        case ArtifactPart():
          // Artifact references are metadata — include as text for context.
          parts.add({'text': part.textContent});
      }
    }

    if (parts.isEmpty && m.content.isNotEmpty) {
      parts.add({'text': m.content});
    }
    return parts;
  }
}
