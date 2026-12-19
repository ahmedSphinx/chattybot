import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../errors.dart';
import '../models/artifact.dart';
import '../models/artifact_contract.dart';
import '../models/attachment.dart';
import '../models/conversation.dart';
import '../models/message.dart';
import '../models/model_info.dart';
import '../models/request_snapshot.dart';
import '../models/source.dart';
import '../models/usage_info.dart';
import '../providers/ai_provider.dart';
import '../providers/provider_registry.dart';
import '../services/artifact_service.dart';
import '../services/capability_validator.dart';
import '../services/context_composer.dart';
import '../services/credential_manager.dart';
import '../services/database_service.dart';
import '../services/fallback_service.dart';
import '../services/model_catalog_service.dart';
import '../utils/token_estimator.dart';
import '../tools/tools.dart';
import '../services/search_credential_service.dart';

/// How long to wait between DB writes during streaming to avoid
/// SQLite write storms.
const _dbThrottleDuration = Duration(milliseconds: 300);

/// Drives the chat UI.
///
/// A [ChatProvider] owns a single active [Conversation] and its [Message]
/// list. It delegates every generation request to the [ProviderRegistry],
/// which routes it to the correct [AIProvider] adapter.
///
/// Responsibilities:
///   - Construct conversation context (only completed messages).
///   - Per-model context-length guard (no orphan assistant messages).
///   - Build a [RequestSnapshot] before the request begins.
///   - Streaming with throttled DB writes.
///   - Cancellation (cancelled ≠ completed).
///   - Retry from stored [RequestSnapshot].
///   - Startup recovery of stale generations.
class ChatProvider extends ChangeNotifier {
  ChatProvider();

  final _db = DatabaseService.instance;
  final _registry = ProviderRegistry.instance;
  final _credMgr = CredentialManager.instance;
  final _catalog = ModelCatalogService.instance;
  final _searchCredSvc = SearchCredentialService.instance;
  final _artifactSvc = ArtifactService.instance;
  final _contextComposer = ContextComposer.instance;
  final _uuid = const Uuid();

  Conversation? _conversation;
  List<Message> _messages = [];

  /// idle | sending | streaming | completed | failed | cancelled
  String _generationStatus = 'idle';
  String? _errorMessage;

  /// Used to signal cancellation to the active stream.
  bool _cancelRequested = false;

  // ── Phase 3B: Tool Engine ─────────────────────────────────────────────────
  // The ToolEngine is initialised once via [initToolEngine] and then used
  // for every tool-capable request. Call initToolEngine from main.dart after
  // provider wiring is complete, passing your UiConfirmationService.
  ToolEngine? _toolEngine;

  /// The active [ToolEngine], or null when not yet initialised.
  ToolEngine? get toolEngine => _toolEngine;

  /// Initialises the [ToolEngine] with the given [confirmationService].
  ///
  /// When [searchBackend] is null, [SearchCredentialService] is used to build
  /// the backend automatically from stored credentials. If no key is stored,
  /// a [NotConfiguredSearchBackend] is used — the model receives a clear error
  /// rather than fake stub results.
  void initToolEngine({
    ToolConfirmationService? confirmationService,
    SearchBackend? searchBackend,
  }) {
    _toolEngine = ToolEngine.create(confirmationService: confirmationService);
    _toolEngine!.registerBuiltInTools(searchBackend: searchBackend);
  }

  /// Adopts an externally-created [ToolEngine] (see main.dart) so chat and MCP
  /// share one registry — tools registered by MCP servers are immediately
  /// available to conversations.
  void setToolEngine(ToolEngine engine) {
    _toolEngine = engine;
  }

  /// Async variant: reads the Brave API key from [SearchCredentialService]
  /// and initialises the tool engine with the appropriate backend.
  ///
  /// Call this from main.dart after the database and secure storage are ready:
  /// ```dart
  /// await chatProvider.initToolEngineAsync(
  ///   confirmationService: UiConfirmationService(navKey: _navKey),
  /// );
  /// ```
  Future<void> initToolEngineAsync({
    ToolConfirmationService? confirmationService,
    bool grounded = true,
  }) async {
    final backend = await _searchCredSvc.buildBackend(grounded: grounded);
    initToolEngine(
      confirmationService: confirmationService,
      searchBackend: backend,
    );
  }

  // ── Getters ───────────────────────────────────────────────────────────────

  List<Message> get messages => List.unmodifiable(_messages);
  Conversation? get conversation => _conversation;
  String get generationStatus => _generationStatus;
  String? get errorMessage => _errorMessage;
  bool get isBusy =>
      _generationStatus == 'sending' || _generationStatus == 'streaming';

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() async {
    _conversation = await _db.getOrCreateDefaultConversation();
    _messages = await _db.getMessagesForConversation(_conversation!.id);
    notifyListeners();
  }

  Future<void> reload() async {
    _conversation = await _db.getOrCreateDefaultConversation();
    _messages = await _db.getMessagesForConversation(_conversation!.id);
    notifyListeners();
  }

  /// Switch to a specific conversation by ID.
  Future<void> loadConversation(String conversationId) async {
    final c = await _db.getConversation(conversationId);
    if (c == null) return;
    _conversation = c;
    _messages = await _db.getMessagesForConversation(conversationId);
    _generationStatus = 'idle';
    _errorMessage = null;
    _cancelRequested = false;
    notifyListeners();
  }

  /// Create a brand-new empty conversation and switch to it.
  Future<Conversation> newConversation() async {
    final now = DateTime.now();
    final c = Conversation(
      id: _uuid.v4(),
      title: null,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insertConversation(c);
    _conversation = c;
    _messages = [];
    _generationStatus = 'idle';
    _errorMessage = null;
    _cancelRequested = false;
    notifyListeners();
    return c;
  }

  /// Rename the current conversation.
  Future<void> renameConversation(String newTitle) async {
    if (_conversation == null) return;
    final updated = _conversation!.copyWith(title: newTitle.trim());
    await _db.updateConversation(updated);
    _conversation = updated;
    notifyListeners();
  }

  /// Set (or clear) the system prompt for the current conversation.
  ///
  /// Pass null or an empty string to remove the system prompt.
  /// The change persists to the database immediately.
  Future<void> setSystemPrompt(String? prompt) async {
    if (_conversation == null) return;
    final trimmed = prompt?.trim();
    final updated = _conversation!.copyWith(
      systemPrompt: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
    );
    await _db.updateConversation(updated);
    _conversation = updated;
    notifyListeners();
  }

  /// Rename any conversation by ID (for the drawer renaming non-active convs).
  Future<void> renameAnyConversation(String id, String newTitle) async {
    final c = await _db.getConversation(id);
    if (c == null) return;
    final updated = c.copyWith(title: newTitle.trim());
    await _db.updateConversation(updated);
    // If renaming the active conversation, update local state too.
    if (_conversation?.id == id) {
      _conversation = updated;
      notifyListeners();
    }
  }

  /// Delete [conversationId]. If it is the active conversation, load the
  /// next available one (or create a fresh default).
  Future<void> deleteConversation(String conversationId) async {
    await _db.deleteConversation(conversationId);
    if (_conversation?.id == conversationId) {
      final remaining = await _db.getAllConversations();
      if (remaining.isNotEmpty) {
        await loadConversation(remaining.first.id);
      } else {
        _conversation = await _db.getOrCreateDefaultConversation();
        _messages = [];
        _generationStatus = 'idle';
        _errorMessage = null;
        notifyListeners();
      }
    }
  }

  /// Returns all conversations ordered by updatedAt DESC.
  Future<List<Conversation>> getAllConversations() => _db.getAllConversations();

  // ── Send message ──────────────────────────────────────────────────────────

  /// Sends [userText] using [providerId]/[modelId]/[credentialId].
  ///
  /// [credentialId] may be null — in that case the default credential for
  /// [providerId] is used.
  ///
  /// [params] are generation parameters (temperature, max_tokens, etc.).
  ///
  /// [attachments] are the processed [Attachment] records to include.
  /// Their IDs are stored on the user message; their ContentParts are built
  /// into the ChatRequest messages.
  ///
  /// The full [RequestSnapshot] is built and stored before any network call.
  Future<void> sendMessage(
    String userText, {
    required String providerId,
    required String modelId,
    String? credentialId,
    Map<String, dynamic> params = const {},
    List<Attachment> attachments = const [],
  }) async {
    if (isBusy) return;
    _errorMessage = null;
    _cancelRequested = false;

    final conversationId = _conversation!.id;
    final now = DateTime.now();

    // ── 1. Resolve credential ─────────────────────────────────────────────

    String resolvedCredentialId;
    String credentialSecret;

    try {
      if (credentialId != null && credentialId.isNotEmpty) {
        final r = await _credMgr.resolveCredential(credentialId);
        resolvedCredentialId = r.meta.credentialId;
        credentialSecret = r.secret;
      } else {
        final r = await _credMgr.resolveDefaultCredential(providerId);
        resolvedCredentialId = r.meta.credentialId;
        credentialSecret = r.secret;
      }
    } on AppError catch (e) {
      _errorMessage = e.userMessage;
      notifyListeners();
      return;
    }

    // ── 2. Resolve provider display name and model info ───────────────────

    final providerDef = await _db.getProvider(providerId);
    final providerDisplayName = providerDef?.displayName ?? providerId;

    ModelInfo? modelInfo = await _catalog.getModel(providerId, modelId);
    final modelDisplayName = modelInfo?.displayName ?? modelId;

    // ── 2b. Pre-flight: provider exists and is enabled ────────────────────

    final providerEnabled = providerDef?.isEnabled ?? false;
    if (!providerEnabled) {
      _errorMessage = ProviderUnavailableError(
        '"$providerDisplayName" is disabled. Enable it in Settings → Providers.',
      ).userMessage;
      notifyListeners();
      return;
    }

    if (!_registry.hasAdapter(providerId)) {
      _errorMessage = UnknownProviderError(
        'No adapter registered for "$providerDisplayName".',
      ).userMessage;
      notifyListeners();
      return;
    }

    // ── 2c. Pre-flight: model availability ────────────────────────────────

    // Determine if any attachment requires vision.
    final hasVisionAttachment = attachments.any(
      (a) => a.isReady && a.requiresVision,
    );

    if (modelInfo != null) {
      try {
        final requirements = RequestRequirements.fromChatRequest(
          ChatRequest(
            modelId: modelId,
            messages: const [],
            requiresVision: hasVisionAttachment,
            requiresAudio: false,
          ),
        );
        CapabilityValidator.validate(modelInfo, requirements);
      } on AppError catch (e) {
        _errorMessage = e.userMessage;
        notifyListeners();
        return;
      }
    }

    // ── 3. Context-length guard (before creating any DB records) ──────────

    if (modelInfo?.contextWindow != null) {
      final limit = modelInfo!.contextWindow!;
      // Reserve ~20% for output, apply 10% safety margin.
      final inputBudget = (limit * 0.7).toInt();

      final contextMessages = await _buildContextMessages(
        userText: userText,
        pendingAttachments: attachments,
        tokenBudget: inputBudget,
      );
      final estimated = estimateChatTokenCount(contextMessages);

      if (estimated > inputBudget) {
        _errorMessage = ContextLimitError(
          'This conversation is too long for ${modelInfo.displayName} '
          '(~$estimated tokens estimated, limit ~$inputBudget). '
          'Start a new conversation or delete some messages.',
        ).userMessage;
        notifyListeners();
        return;
      }
    }

    // ── 4. Build immutable request snapshot ───────────────────────────────

    final snapshot = RequestSnapshot(
      providerId: providerId,
      providerDisplayName: providerDisplayName,
      modelId: modelId,
      modelDisplayName: modelDisplayName,
      credentialId: resolvedCredentialId,
      params: Map<String, dynamic>.from(params),
      requestedAt: now,
    );

    // ── 5. Insert user message ────────────────────────────────────────────

    final attachmentIds = attachments
        .where((a) => a.isReady)
        .map((a) => a.id)
        .toList();

    final userMsg = Message(
      id: _uuid.v4(),
      conversationId: conversationId,
      role: 'user',
      content: userText,
      status: 'completed',
      createdAt: now,
      attachmentIds: attachmentIds,
    );
    await _db.insertMessage(userMsg);
    _messages = [..._messages, userMsg];

    // Auto-title: set conversation title from the first user message.
    if (_conversation!.title == null || _conversation!.title!.isEmpty) {
      final autoTitle = userText.length > 60
          ? '${userText.substring(0, 57)}…'
          : userText;
      final titled = _conversation!.copyWith(title: autoTitle);
      await _db.updateConversation(titled);
      _conversation = titled;
    }

    notifyListeners();

    // ── 6. Insert assistant placeholder ───────────────────────────────────

    final assistantMsg = Message(
      id: _uuid.v4(),
      conversationId: conversationId,
      role: 'assistant',
      content: '',
      status: 'sending',
      createdAt: now.add(const Duration(milliseconds: 1)),
      modelIdSnapshot: modelId,
      paramsSnapshot: Map<String, dynamic>.from(params),
      providerId: providerId,
      credentialId: resolvedCredentialId,
      requestSnapshot: snapshot,
    );
    await _db.insertMessage(assistantMsg);
    _messages = [..._messages, assistantMsg];
    _generationStatus = 'sending';
    notifyListeners();

    // ── 7. Stream + tool loop ─────────────────────────────────────────────

    try {
      final adapter = _registry.getAdapter(providerId);

      // Determine whether we should include tools in this request.
      final engine = _toolEngine;
      final modelSupportsTools = modelInfo?.capabilities.tools ?? false;
      final hasRegisteredTools =
          engine != null && engine.registry.enabledEntries.isNotEmpty;
      final useTools = modelSupportsTools && hasRegisteredTools;

      // Run the bounded tool-execution loop.
      await _runToolLoop(
        adapter: adapter,
        assistantMsg: assistantMsg,
        engine: useTools ? engine : null,
        modelId: modelId,
        params: params,
        credentialSecret: credentialSecret,
        modelInfo: modelInfo,
        hasVisionAttachment: hasVisionAttachment,
        attachments: attachments,
      );

      // ── 8. Finalise ───────────────────────────────────────────────────
      await _credMgr.touchCredential(resolvedCredentialId);
      final updated = _conversation!.copyWith(updatedAt: DateTime.now());
      await _db.updateConversation(updated);
      _conversation = updated;
      await _catalog.setSelection(providerId, modelId);
    } on AppError catch (e) {
      await _handleErrorWithFallback(
        assistantMsg,
        e,
        providerId,
        modelId,
        userText,
        params,
      );
    } catch (e, st) {
      final appErr = ProviderRegistry.instance.hasAdapter(providerId)
          ? _registry.getAdapter(providerId).normalizeError(e, st)
          : ParseError('Unexpected error: $e');
      await _handleErrorWithFallback(
        assistantMsg,
        appErr,
        providerId,
        modelId,
        userText,
        params,
      );
    }
  }

  // ── Tool execution loop ───────────────────────────────────────────────────

  /// Runs the bounded tool-execution loop for one model turn.
  ///
  /// Algorithm per round:
  ///   1. Build context (history + any pending tool results).
  ///   2. Build ChatRequest (with or without tool definitions).
  ///   3. Stream response, collecting text + tool-call deltas.
  ///   4. If no tool calls → finalise and return.
  ///   5. Assemble + validate tool calls.
  ///   6. Execute each tool through the ToolEngine (policy + confirmation).
  ///   7. Append tool-result messages to the conversation.
  ///   8. Repeat until: final text response | max rounds | cancellation.
  Future<void> _runToolLoop({
    required AIProvider adapter,
    required Message assistantMsg,
    required ToolEngine? engine,
    required String modelId,
    required Map<String, dynamic> params,
    required String credentialSecret,
    required ModelInfo? modelInfo,
    required bool hasVisionAttachment,
    required List<Attachment> attachments,
  }) async {
    final maxRounds = engine?.maxToolRounds ?? 1;
    // Track executed call IDs to prevent duplicate execution.
    final executedCallIds = <String>{};
    // Collected sources from all rounds (attached to final assistant msg).
    final allSources = <Source>[];
    // Accumulated text for the final assistant response.
    final accumulated = StringBuffer();
    bool firstChunk = true;
    DateTime lastDbWrite = DateTime.now();

    for (int round = 0; round < maxRounds; round++) {
      if (_cancelRequested) break;

      // Build context including any tool-result messages appended in prior rounds.
      final contextMessages = await _buildContextMessages(
        exclude: assistantMsg.id,
        pendingAttachments: round == 0 ? attachments : const [],
      );

      final toolDefs = (engine != null)
          ? engine.registry.enabledDefinitions
          : <ToolDefinition>[];

      final request = ChatRequest(
        modelId: modelId,
        messages: contextMessages,
        params: params,
        tools: toolDefs,
        toolChoice: ToolChoice.auto,
        requiresVision: hasVisionAttachment && round == 0,
        requiresAudio: false,
      );

      // ── Stream one response ───────────────────────────────────────────
      final assembler = ToolCallAssembler();
      accumulated.clear(); // re-use the buffer for this round's text

      await for (final chunk in adapter.streamChat(
        request,
        credentialSecret,
        onCancel: () => _cancelRequested = true,
      )) {
        if (_cancelRequested) {
          assistantMsg.content = accumulated.toString();
          assistantMsg.status = 'cancelled';
          await _db.updateMessage(assistantMsg);
          _generationStatus = 'idle';
          notifyListeners();
          return;
        }

        if (chunk.isDone) {
          if (chunk.finalUsage != null) {
            assistantMsg.usageInfo = _attachCost(chunk.finalUsage!, modelInfo);
          }
          break;
        }

        if (chunk.type == ChunkType.toolCallDelta &&
            chunk.toolCallDelta != null) {
          assembler.addDelta(chunk.toolCallDelta!);
          continue;
        }

        // Text chunk.
        if (firstChunk) {
          firstChunk = false;
          _generationStatus = 'streaming';
        }
        accumulated.write(chunk.delta);
        assistantMsg.content = accumulated.toString();
        assistantMsg.status = 'streaming';

        final now2 = DateTime.now();
        if (now2.difference(lastDbWrite) >= _dbThrottleDuration) {
          await _db.updateMessage(assistantMsg);
          lastDbWrite = now2;
        }
        notifyListeners();
      }

      // ── Assemble tool calls ───────────────────────────────────────────
      final assembled = assembler.completeAll();
      final completedCalls = assembled.whereType<ToolCall>().toList();
      final assemblyErrors = assembled
          .whereType<ToolCallAssemblyError>()
          .toList();

      // Log assembly errors as diagnostic info (not shown to user).
      if (assemblyErrors.isNotEmpty) {
        debugPrint(
          'ChatProvider: ${assemblyErrors.length} tool call assembly '
          'error(s): ${assemblyErrors.map((e) => e.reason).join('; ')}',
        );
      }

      // Deduplicate: skip calls already executed in previous rounds.
      final newCalls = completedCalls
          .where((c) => !executedCallIds.contains(c.callId))
          .toList();

      if (newCalls.isEmpty) {
        // No tool calls — this is the final text response.
        break;
      }

      if (engine == null) {
        // Tools were streamed but engine is not available — treat as text.
        break;
      }

      // ── Persist tool call parts on the assistant message ─────────────
      final toolCallParts = newCalls
          .map(
            (c) => ToolCallPart(
              callId: c.callId,
              toolName: c.toolName,
              argumentsJson: c.argumentsJson,
            ),
          )
          .toList();

      // Assign tool parts + persist.
      // We do a full replace here because toolParts is final on Message.
      final assistantWithCalls = assistantMsg.copyWith(
        content: accumulated.toString(),
        toolParts: toolCallParts,
        status: 'streaming',
      );
      // Mutate mutable fields on the live object.
      assistantMsg.content = assistantWithCalls.content;
      assistantMsg.status = 'streaming';
      await _db.updateMessage(assistantMsg);
      // Store tool parts separately via direct DB update (toolCallsJson col).
      await _db.updateMessageToolParts(assistantMsg.id, toolCallParts);
      notifyListeners();

      // ── Execute each tool call ────────────────────────────────────────
      final toolResultParts = <ToolResultPart>[];
      final roundSources = <Source>[];

      for (final call in newCalls) {
        if (_cancelRequested) break;
        executedCallIds.add(call.callId);

        final result = await engine.executor.execute(call);

        // Extract sources from web_search results.
        if (result.isSuccess) {
          final rawSources =
              result.structuredOutput?['sources'] as List<dynamic>?;
          if (rawSources != null) {
            for (final s in rawSources) {
              if (s is Map<String, dynamic>) {
                try {
                  roundSources.add(Source.fromJson(s));
                } catch (_) {}
              }
            }
          }
        }

        toolResultParts.add(
          ToolResultPart(
            callId: call.callId,
            toolName: call.toolName,
            output: result.outputForModel,
            isSuccess: result.isSuccess,
            isTruncated: result.isTruncated,
          ),
        );
      }

      allSources.addAll(roundSources);

      // ── Append tool-result message to conversation ────────────────────
      final toolResultMsg = Message(
        id: _uuid.v4(),
        conversationId: assistantMsg.conversationId,
        role: 'tool',
        content: toolResultParts.map((p) => p.textContent).join('\n'),
        status: 'completed',
        createdAt: DateTime.now(),
        toolParts: toolResultParts,
        sources: roundSources,
      );
      await _db.insertMessage(toolResultMsg);
      _messages = [..._messages, toolResultMsg];
      notifyListeners();

      // Prepare for the next round — reset firstChunk so streaming status works.
      firstChunk = true;
    }

    // ── Final persistence ─────────────────────────────────────────────────
    assistantMsg.content = accumulated.toString();
    assistantMsg.status = 'completed';
    if (allSources.isNotEmpty) {
      await _db.updateMessageSources(assistantMsg.id, allSources, const []);
    }
    await _db.updateMessage(assistantMsg);
    _generationStatus = 'idle';
    notifyListeners();

    // ── Phase 4: Extract and persist artifacts ────────────────────────────
    await _extractAndPersistArtifacts(assistantMsg);
  }

  // ── Retry ─────────────────────────────────────────────────────────────────

  /// Retries the generation for [messageId] using its stored [RequestSnapshot].
  ///
  /// The original provider/model/credential are used regardless of what the
  /// user has selected in the UI. Changing the model is done by sending a
  /// new message.
  Future<void> retryMessage(String messageId) async {
    if (isBusy) return;

    final msg = _messages.where((m) => m.id == messageId).firstOrNull;
    if (msg == null || msg.role != 'assistant') return;

    final snap = msg.requestSnapshot;
    if (snap == null) {
      _errorMessage = 'Cannot retry: no request snapshot found.';
      notifyListeners();
      return;
    }

    // Remove the old failed/cancelled assistant message from the list and DB.
    await _db.deleteMessage(messageId);
    _messages = _messages.where((m) => m.id != messageId).toList();

    // Re-send using the original snapshot.
    await sendMessage(
      _messages.lastWhere((m) => m.role == 'user').content,
      providerId: snap.providerId,
      modelId: snap.modelId,
      credentialId: snap.credentialId,
      params: snap.params,
    );
  }

  // ── Retry by finding the user message that preceded a failed assistant msg ─

  /// Retries by looking up the user message that preceded [failedAssistantId].
  Future<void> retryAfterFailure(String failedAssistantId) async {
    if (isBusy) return;

    final index = _messages.indexWhere((m) => m.id == failedAssistantId);
    if (index <= 0) return;

    final failed = _messages[index];
    if (failed.role != 'assistant') return;

    final snap = failed.requestSnapshot;
    if (snap == null) {
      _errorMessage = 'Cannot retry: no request snapshot found.';
      notifyListeners();
      return;
    }

    // Find the user message immediately before the failed assistant message.
    String? userContent;
    for (var i = index - 1; i >= 0; i--) {
      if (_messages[i].role == 'user') {
        userContent = _messages[i].content;
        break;
      }
    }
    if (userContent == null) return;

    // Remove the failed assistant message.
    await _db.deleteMessage(failedAssistantId);
    _messages = _messages.where((m) => m.id != failedAssistantId).toList();
    notifyListeners();

    await sendMessage(
      userContent,
      providerId: snap.providerId,
      modelId: snap.modelId,
      credentialId: snap.credentialId,
      params: snap.params,
    );
  }

  // ── Stop generation ───────────────────────────────────────────────────────

  void stopGeneration() {
    _cancelRequested = true;
  }

  // ── Clear conversation ────────────────────────────────────────────────────

  Future<void> clearConversation() async {
    if (_conversation == null) return;
    await _db.deleteAllMessagesForConversation(_conversation!.id);
    _messages = [];
    _generationStatus = 'idle';
    _errorMessage = null;
    notifyListeners();
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  /// Builds the list of [ChatMessage]s to send as context.
  ///
  /// Rules:
  ///   - If the active conversation has a [systemPrompt], it is prepended as
  ///     the first message with role 'system'.
  ///   - Include completed user messages.
  ///   - Include completed assistant messages.
  ///   - Exclude failed, cancelled, interrupted, or sending messages.
  ///   - Exclude the message with [exclude] id (the placeholder being filled).
  ///   - Optionally append [userText] as the last user message.
  ///
  /// Phase 5: delegates to [ContextComposer] which injects memory and
  /// project instructions in priority order, respecting the token budget.
  Future<List<ChatMessage>> _buildContextMessages({
    String? exclude,
    String? userText,
    List<Attachment> pendingAttachments = const [],
    int? tokenBudget,
  }) async {
    if (_conversation == null) return const [];

    final composed = await _contextComposer.compose(
      conversation: _conversation!,
      history: _messages,
      excludeMessageId: exclude,
      userText: userText,
      pendingAttachments: pendingAttachments,
      tokenBudget: tokenBudget,
    );

    return composed.messages;
  }

  // ── Phase 4: Artifact extraction ─────────────────────────────────────────

  /// Extracts artifact contracts from the completed assistant message content,
  /// persists each as a new [Artifact], and stores [ArtifactPart]s on the
  /// message.
  ///
  /// If extraction fails entirely, the message content is left intact and no
  /// artifact is created. Malformed individual artifacts are skipped.
  Future<void> _extractAndPersistArtifacts(Message assistantMsg) async {
    if (assistantMsg.content.isEmpty) return;
    if (_conversation == null) return;

    ArtifactExtractionResult result;
    try {
      result = ArtifactExtractor.extract(assistantMsg.content);
    } catch (e) {
      debugPrint('ChatProvider: artifact extraction failed: $e');
      return;
    }

    if (!result.hasArtifacts) return;

    final artifactParts = <ArtifactPart>[];

    for (final contract in result.contracts) {
      try {
        final type = contract.toArtifactType();
        if (type == null) {
          debugPrint(
            'ChatProvider: skipping artifact with unknown type ${contract.type}',
          );
          continue;
        }

        final artifact = await _artifactSvc.createArtifact(
          conversationId: _conversation!.id,
          sourceMessageId: assistantMsg.id,
          title: contract.title,
          type: type,
          language: contract.language,
          initialContent: contract.content,
          source: ArtifactVersionSource.generated,
          metadata: contract.metadata,
        );

        artifactParts.add(
          ArtifactPart(
            artifactId: artifact.id,
            title: artifact.title,
            type: artifact.type.name,
            initialVersion: artifact.currentVersion,
          ),
        );

        debugPrint(
          'ChatProvider: persisted artifact ${artifact.id} '
          '"${artifact.title}" (${artifact.type.name})',
        );
      } on ArtifactValidationError catch (e) {
        debugPrint('ChatProvider: artifact validation failed: $e');
      } catch (e) {
        debugPrint('ChatProvider: failed to persist artifact: $e');
      }
    }

    if (artifactParts.isEmpty) return;

    // Update the message: replace content with cleaned text, append artifact parts.
    // Existing toolParts are preserved alongside the new artifact parts.
    final allParts = [...assistantMsg.toolParts, ...artifactParts];
    assistantMsg.content = result.cleanedText;

    await _db.updateMessage(assistantMsg);
    await _db.updateMessageToolParts(assistantMsg.id, allParts);

    // Refresh the message in the list so the UI shows artifact cards.
    final idx = _messages.indexWhere((m) => m.id == assistantMsg.id);
    if (idx != -1) {
      _messages = List.of(_messages)
        ..[idx] = assistantMsg.copyWith(toolParts: allParts);
    }
    notifyListeners();
  }

  // ── Phase 4: Artifact regeneration ───────────────────────────────────────

  /// Regenerates an artifact using the original message that created it.
  ///
  /// Finds the assistant message that referenced the artifact, re-runs the
  /// model request using the original snapshot, and creates a new artifact
  /// version with the result. The existing artifact and version history are
  /// preserved.
  Future<void> regenerateArtifact(String artifactId) async {
    if (isBusy) return;

    final artifact = await _artifactSvc.getArtifact(artifactId);
    if (artifact == null) {
      _errorMessage = 'Artifact not found.';
      notifyListeners();
      return;
    }

    // Find the source message that created this artifact.
    final sourceMessageId = artifact.sourceMessageId;
    if (sourceMessageId == null) {
      _errorMessage = 'Cannot regenerate: no source message for this artifact.';
      notifyListeners();
      return;
    }

    // Find the preceding user message to re-send.
    final idx = _messages.indexWhere((m) => m.id == sourceMessageId);
    if (idx <= 0) {
      _errorMessage = 'Cannot regenerate: source message not found.';
      notifyListeners();
      return;
    }

    final assistantMsg = _messages[idx];
    final snap = assistantMsg.requestSnapshot;
    if (snap == null) {
      _errorMessage = 'Cannot regenerate: no request snapshot.';
      notifyListeners();
      return;
    }

    // Mark the artifact as generating.
    final generating = artifact.copyWith(
      status: ArtifactStatus.generating,
      updatedAt: DateTime.now().toUtc(),
    );
    await _artifactSvc.updateArtifact(generating);
    notifyListeners();

    // Find the user message before the assistant message.
    String? userContent;
    for (var i = idx - 1; i >= 0; i--) {
      if (_messages[i].role == 'user') {
        userContent = _messages[i].content;
        break;
      }
    }

    if (userContent == null) {
      await _artifactSvc.updateArtifact(
        artifact.copyWith(
          status: ArtifactStatus.error,
          errorMessage: 'No user message found to regenerate from.',
        ),
      );
      notifyListeners();
      return;
    }

    // Re-send will automatically produce a new assistant message and go
    // through the artifact extraction path. The existing artifact becomes
    // a sibling — regeneration creates a new artifact per the new message.
    // For a true in-place version bump, the caller should use
    // ArtifactService.createVersion directly.
    try {
      await sendMessage(
        userContent,
        providerId: snap.providerId,
        modelId: snap.modelId,
        credentialId: snap.credentialId,
        params: snap.params,
      );
    } catch (e) {
      await _artifactSvc.updateArtifact(
        artifact.copyWith(
          status: ArtifactStatus.error,
          errorMessage: 'Regeneration failed: $e',
        ),
      );
      notifyListeners();
    }
  }

  /// Loads all artifacts for the current conversation.
  Future<List<Artifact>> getConversationArtifacts() async {
    if (_conversation == null) return [];
    return _artifactSvc.getArtifactsByConversation(_conversation!.id);
  }

  Future<void> _handleError(Message assistantMsg, AppError error) async {
    assistantMsg.status = 'failed';
    await _db.updateMessage(assistantMsg);
    _errorMessage = error.userMessage;
    _generationStatus = 'idle';
    notifyListeners();
  }

  /// Handles an error from a primary request.
  /// If fallback is enabled and the error qualifies, attempts the fallback
  /// provider. Cancellation and client-side validation errors never fall back.
  Future<void> _handleErrorWithFallback(
    Message assistantMsg,
    AppError error,
    String primaryProviderId,
    String primaryModelId,
    String userText,
    Map<String, dynamic> params,
  ) async {
    // Cancellation and context-limit errors never trigger fallback.
    if (error is CancelledError || error is ContextLimitError) {
      await _handleError(assistantMsg, error);
      return;
    }

    final fallbackConfig = await FallbackService.instance.load();
    if (!fallbackConfig.enabled ||
        !fallbackConfig.isComplete ||
        fallbackConfig.fallbackProviderId == primaryProviderId) {
      await _handleError(assistantMsg, error);
      return;
    }

    // Only fall back when the primary matches the configured primary.
    if (fallbackConfig.primaryProviderId != primaryProviderId ||
        fallbackConfig.primaryModelId != primaryModelId) {
      await _handleError(assistantMsg, error);
      return;
    }

    final fallbackProviderId = fallbackConfig.fallbackProviderId!;
    final fallbackModelId = fallbackConfig.fallbackModelId!;

    // Mark the failed placeholder as failed before the retry.
    await _handleError(assistantMsg, error);

    // Attempt fallback — this creates a new assistant message tagged with the
    // fallback provider.
    await sendMessage(
      userText,
      providerId: fallbackProviderId,
      modelId: fallbackModelId,
      params: params,
    );
  }

  /// Attaches estimated cost to [usage] if model pricing is available.
  UsageInfo _attachCost(UsageInfo usage, ModelInfo? modelInfo) {
    if (modelInfo == null) return usage;
    if (usage.inputTokens == null && usage.outputTokens == null) return usage;

    double? cost;
    if (modelInfo.inputPricePer1M != null &&
        modelInfo.outputPricePer1M != null) {
      final inputCost =
          (usage.inputTokens ?? 0) / 1e6 * modelInfo.inputPricePer1M!;
      final outputCost =
          (usage.outputTokens ?? 0) / 1e6 * modelInfo.outputPricePer1M!;
      cost = inputCost + outputCost;
    }

    return usage.copyWith(estimatedCostUsd: cost);
  }
}
