// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/conversation.dart';
import '../models/generation_params.dart';
import '../models/provider_definition.dart';
import '../providers/attachment_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/credential_provider.dart';
import '../providers/model_catalog_provider.dart';
import '../providers/recommendation_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/attach_picker_sheet.dart';
import '../widgets/attachment_preview_strip.dart';
import '../widgets/message_bubble.dart';
import '../widgets/model_picker.dart';
import '../widgets/recommendation_sheet.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CHAT SCREEN — primary screen of the application
// ═══════════════════════════════════════════════════════════════════════════
//
// Layout:
//   Drawer      — conversation list
//   AppBar      — title + model picker + actions
//   Body        — message list or empty state
//   Composer    — credential selector + params + text input + send/stop

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _inputFocus = FocusNode();

  bool _initialized = false;

  /// Per-request credential override — null means use provider default.
  /// Automatically reset after each send.
  String? _overrideCredentialId;

  /// Current generation parameters (temperature, top_p, max_tokens).
  GenerationParams _params = GenerationParams.defaults;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_initialized) return;
      _initialized = true;
      final chat = context.read<ChatProvider>();
      final models = context.read<ModelCatalogProvider>();
      final creds = context.read<CredentialProvider>();
      await Future.wait([chat.init(), models.init(), creds.init()]);
      if (mounted) _scrollToBottom();
    });
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      final max = _scrollCtrl.position.maxScrollExtent;
      if (animated) {
        _scrollCtrl.animateTo(
          max,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      } else {
        _scrollCtrl.jumpTo(max);
      }
    });
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    final attProv = context.read<AttachmentProvider>();

    // Allow send if there's text OR attachments (or both).
    if (text.isEmpty && !attProv.hasAttachments) return;

    final chat = context.read<ChatProvider>();
    final models = context.read<ModelCatalogProvider>();

    final providerId = models.selectedProviderId;
    final modelId = models.selectedModelId;

    if (providerId == null || modelId == null) {
      _showNoModelSnack();
      return;
    }

    // Collect ready attachments before clearing.
    final attachments = List.of(
      attProv.stagedAttachments.where((a) => a.isReady),
    );

    // Warn when errored attachments would be silently dropped.
    final failedCount =
        attProv.stagedAttachments.where((a) => !a.isReady).length;
    if (failedCount > 0 && mounted) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(failedCount == 1
              ? 'Send without 1 failed attachment?'
              : 'Send without $failedCount failed attachments?'),
          content: const Text(
            'Attachments that failed to process will not be included in '
            'this message. The rest will be sent normally.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send anyway'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    // Persist attachment metadata to DB now (before send).
    await attProv.persistStagedAttachments();

    final credId = _overrideCredentialId;
    final params = _params.toMap();

    _inputCtrl.clear();
    setState(() => _overrideCredentialId = null);

    // Clear staged attachments (files already persisted — don't delete them).
    attProv.clear();

    // Re-focus the input after send so the user can keep typing.
    _inputFocus.requestFocus();

    await chat.sendMessage(
      text,
      providerId: providerId,
      modelId: modelId,
      credentialId: credId,
      params: params,
      attachments: attachments,
    );
    _scrollToBottom();
  }

  void _showNoModelSnack() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Select a model first — tap the model button above.',
        ),
        action: SnackBarAction(
          label: 'Choose',
          onPressed: () {
            final catalog = context.read<ModelCatalogProvider>();
            // Trigger the model picker
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: Colors.transparent,
              builder: (_) =>
                  ChangeNotifierProvider<ModelCatalogProvider>.value(
                    value: catalog,
                    child: const ModelPickerButton(),
                  ),
            );
          },
        ),
      ),
    );
  }

  void _showParamsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GenerationParamsSheet(
        initial: _params,
        onSave: (p) => setState(() => _params = p),
      ),
    );
  }

  void _showRenameDialog(ChatProvider chat) {
    final ctrl = TextEditingController(text: chat.conversation?.title ?? '');
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Rename conversation'),
        content: AppTextField(
          controller: ctrl,
          label: 'Title',
          textInputAction: TextInputAction.done,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final title = ctrl.text.trim();
              if (title.isNotEmpty) {
                await chat.renameConversation(title);
              }
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _showClearConfirmDialog(
    BuildContext context,
    ChatProvider chat,
  ) async {
    if (chat.messages.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No messages to clear.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Clear messages?'),
        content: const Text(
          'All messages in this conversation will be permanently deleted. '
          'The conversation itself will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await chat.clearConversation();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: cs.surfaceContainerLowest,

      // ── Conversation drawer ─────────────────────────────────────────────
      drawer: _ConversationDrawer(
        onSelected: () => _scaffoldKey.currentState?.closeDrawer(),
      ),

      // ── App bar ─────────────────────────────────────────────────────────
      appBar: AppBar(
        backgroundColor: cs.surface,
        surfaceTintColor: cs.surfaceTint,
        leading: IconButton(
          icon: const Icon(Icons.menu_rounded),
          tooltip: 'Conversations',
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
        ),
        title: Consumer<ChatProvider>(
          builder: (context2, chat, child2) {
            final title = chat.conversation?.title;
            return Text(
              (title != null && title.isNotEmpty) ? title : 'ChattyBot',
              overflow: TextOverflow.ellipsis,
            );
          },
        ),
        actions: [
          // Model picker button
          const ModelPickerButton(),
          const SizedBox(width: AppSpacing.xs),
          // Overflow menu
          Consumer<ChatProvider>(
            builder: (ctx2, chat, child2) => PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: 'More',
              itemBuilder: (ctx3) => [
                const PopupMenuItem(
                  value: 'new',
                  child: ListTile(
                    leading: Icon(Icons.add_comment_outlined),
                    title: Text('New conversation'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'rename',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Rename'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'clear',
                  child: ListTile(
                    leading: Icon(Icons.cleaning_services_outlined),
                    title: Text('Clear messages'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'settings',
                  child: ListTile(
                    leading: Icon(Icons.settings_outlined),
                    title: Text('Settings'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
              onSelected: (action) {
                switch (action) {
                  case 'new':
                    chat.newConversation();
                  case 'rename':
                    _showRenameDialog(chat);
                  case 'clear':
                    _showClearConfirmDialog(context, chat);
                  case 'settings':
                    Navigator.pushNamed(context, '/settings');
                }
              },
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),

      body: Column(
        children: [
          // ── Error banner ────────────────────────────────────────────────
          _ErrorBanner(),
          // ── Messages ────────────────────────────────────────────────────
          Expanded(child: _MessageList(scrollCtrl: _scrollCtrl)),
          // ── Composer ────────────────────────────────────────────────────
          _Composer(
            inputCtrl: _inputCtrl,
            focusNode: _inputFocus,
            overrideCredentialId: _overrideCredentialId,
            params: _params,
            onOverrideCredentialChanged: (id) =>
                setState(() => _overrideCredentialId = id),
            onSend: _send,
            onParamsTap: _showParamsSheet,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MESSAGE LIST
// ═══════════════════════════════════════════════════════════════════════════

class _MessageList extends StatelessWidget {
  final ScrollController scrollCtrl;
  const _MessageList({required this.scrollCtrl});

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (context, chat, _) {
        final messages = chat.messages;

        if (messages.isEmpty) {
          return _EmptyChatState();
        }

        // Auto-scroll on new message / streaming
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!scrollCtrl.hasClients) return;
          final max = scrollCtrl.position.maxScrollExtent;
          // Only auto-scroll if user is near the bottom
          final pos = scrollCtrl.position.pixels;
          if (max - pos < 200) {
            scrollCtrl.animateTo(
              max,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            );
          }
        });

        return ListView.builder(
          controller: scrollCtrl,
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.sm,
            horizontal: AppSpacing.xs,
          ),
          itemCount: messages.length,
          itemBuilder: (_, i) {
            final msg = messages[i];
            return MessageBubble(
              key: ValueKey(msg.id),
              message: msg,
              onRetry: msg.status == 'failed' && msg.role == 'assistant'
                  ? () => chat.retryAfterFailure(msg.id)
                  : null,
            );
          },
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// EMPTY CHAT STATE
// ═══════════════════════════════════════════════════════════════════════════

class _EmptyChatState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final catalog = context.watch<ModelCatalogProvider>();
    final hasModel = catalog.selectedProviderId != null;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: cs.primaryContainer.withAlpha(80),
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 36,
                color: cs.primary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Start a conversation',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              hasModel
                  ? 'Type a message below to begin.'
                  : 'Select a model using the button above, then type a message.',
              style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// COMPOSER
// ═══════════════════════════════════════════════════════════════════════════

class _Composer extends StatefulWidget {
  final TextEditingController inputCtrl;
  final FocusNode focusNode;
  final String? overrideCredentialId;
  final GenerationParams params;
  final ValueChanged<String?> onOverrideCredentialChanged;
  final VoidCallback onSend;
  final VoidCallback onParamsTap;

  const _Composer({
    required this.inputCtrl,
    required this.focusNode,
    required this.overrideCredentialId,
    required this.params,
    required this.onOverrideCredentialChanged,
    required this.onSend,
    required this.onParamsTap,
  });

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  String _prompt = '';

  @override
  void initState() {
    super.initState();
    _prompt = widget.inputCtrl.text;
    widget.inputCtrl.addListener(_onPromptChanged);
  }

  @override
  void dispose() {
    widget.inputCtrl.removeListener(_onPromptChanged);
    super.dispose();
  }

  void _onPromptChanged() {
    final t = widget.inputCtrl.text;
    if (t != _prompt) {
      setState(() => _prompt = t);
      // Notify recommendation provider in AUTO mode (no-op in other modes).
      context.read<RecommendationProvider>().onPromptChanged(t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Consumer<ChatProvider>(
      builder: (ctx2, chat, child2) {
        final busy = chat.isBusy;

        return SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(
                top: BorderSide(color: cs.outlineVariant.withAlpha(80)),
              ),
            ),
            padding: EdgeInsets.only(
              left: AppSpacing.sm,
              right: AppSpacing.sm,
              top: AppSpacing.xs + 2,
              bottom: AppSpacing.sm,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Attachment error banner (permission denied, etc.) ──
                _AttachmentErrorBanner(),
                // ── Attachment preview strip ─────────────────────────────
                const AttachmentPreviewStrip(),
                // ── Secondary controls row ──────────────────────────────────
                _ComposerControls(
                  overrideCredentialId: widget.overrideCredentialId,
                  params: widget.params,
                  onOverrideCredentialChanged:
                      widget.onOverrideCredentialChanged,
                  onParamsTap: widget.onParamsTap,
                  currentPrompt: _prompt,
                ),
                const SizedBox(height: 4),
                // ── Text input + send button ─────────────────────────────────
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Attach button
                    _AttachButton(),
                    const SizedBox(width: 2),
                    Expanded(
                      child: TextField(
                        controller: widget.inputCtrl,
                        focusNode: widget.focusNode,
                        maxLines: 6,
                        minLines: 1,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.newline,
                        style: const TextStyle(fontSize: 15),
                        decoration: InputDecoration(
                          hintText: 'Message…',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm + 2,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.card),
                            borderSide: BorderSide(
                              color: cs.outlineVariant.withAlpha(120),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.card),
                            borderSide: BorderSide(
                              color: cs.primary.withAlpha(180),
                              width: 1.5,
                            ),
                          ),
                        ),
                        onSubmitted: busy ? null : (_) => widget.onSend(),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // Send / Stop button
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: busy
                          ? _StopButton(
                              key: const ValueKey('stop'),
                              onTap: () => chat.stopGeneration(),
                            )
                          : _SendButton(
                              key: const ValueKey('send'),
                              onTap: widget.onSend,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ATTACH BUTTON
// ═══════════════════════════════════════════════════════════════════════════

class _AttachButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final attProv = context.watch<AttachmentProvider>();
    final hasAttachments = attProv.hasAttachments;

    return Tooltip(
      message: 'Add attachment',
      child: Material(
        color: hasAttachments ? cs.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.item),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.item),
          onTap: () => _showAttachPicker(context),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            child: Icon(
              Icons.attach_file_rounded,
              size: 20,
              color: hasAttachments ? cs.primary : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  void _showAttachPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider<AttachmentProvider>.value(
        value: context.read<AttachmentProvider>(),
        child: const AttachPickerSheet(),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  final VoidCallback onTap;
  const _SendButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.primary,
      borderRadius: BorderRadius.circular(AppRadius.item),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.item),
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          child: Icon(Icons.send_rounded, color: cs.onPrimary, size: 20),
        ),
      ),
    );
  }
}

class _StopButton extends StatelessWidget {
  final VoidCallback onTap;
  const _StopButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.errorContainer,
      borderRadius: BorderRadius.circular(AppRadius.item),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.item),
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          child: Icon(Icons.stop_rounded, color: cs.onErrorContainer, size: 20),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// COMPOSER CONTROLS ROW (credential + params)
// ═══════════════════════════════════════════════════════════════════════════

// ═══════════════════════════════════════════════════════════════════════════
// COMPOSER CONTROLS ROW (credential + recommend + params)
// ═══════════════════════════════════════════════════════════════════════════

class _ComposerControls extends StatelessWidget {
  final String? overrideCredentialId;
  final GenerationParams params;
  final ValueChanged<String?> onOverrideCredentialChanged;
  final VoidCallback onParamsTap;
  final String currentPrompt;

  const _ComposerControls({
    required this.overrideCredentialId,
    required this.params,
    required this.onOverrideCredentialChanged,
    required this.onParamsTap,
    required this.currentPrompt,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasCustomParams = !params.isDefault;

    return Row(
      children: [
        // Credential selector (conditionally shown)
        Expanded(
          child: _CredentialSelector(
            overrideCredentialId: overrideCredentialId,
            onChanged: onOverrideCredentialChanged,
          ),
        ),
        // Recommend button
        RecommendButton(promptText: currentPrompt),
        const SizedBox(width: AppSpacing.xs),
        // Generation params button — highlighted when non-default
        Tooltip(
          message: hasCustomParams
              ? 'Generation parameters (custom)'
              : 'Generation parameters',
          child: GestureDetector(
            onTap: onParamsTap,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: hasCustomParams
                  ? BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                    )
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 16,
                    color: hasCustomParams
                        ? cs.primary
                        : cs.onSurfaceVariant.withAlpha(160),
                  ),
                  if (hasCustomParams) ...[
                    const SizedBox(width: 3),
                    Text(
                      'Custom',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CREDENTIAL SELECTOR
// ═══════════════════════════════════════════════════════════════════════════

class _CredentialSelector extends StatelessWidget {
  final String? overrideCredentialId;
  final ValueChanged<String?> onChanged;

  const _CredentialSelector({
    required this.overrideCredentialId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final models = context.watch<ModelCatalogProvider>();
    final creds = context.watch<CredentialProvider>();

    final providerId = models.selectedProviderId;
    if (providerId == null) return const SizedBox.shrink();

    final state = creds.stateFor(providerId);
    if (state == null) return const SizedBox.shrink();

    // No-auth providers: nothing to show
    if (state.definition.authType == AuthType.none) {
      return const SizedBox.shrink();
    }

    final enabled = state.credentials.where((c) => c.isEnabled).toList();
    // Only show selector when multiple credentials exist
    if (enabled.length <= 1) return const SizedBox.shrink();

    final defaultCred = state.defaultCredential;
    final isOverriding =
        overrideCredentialId != null &&
        overrideCredentialId != defaultCred?.credentialId;

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.chip),
      onTap: () =>
          _showCredentialPicker(context, state, defaultCred?.credentialId),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: isOverriding
            ? BoxDecoration(
                color: cs.secondaryContainer,
                borderRadius: BorderRadius.circular(AppRadius.chip),
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.key_outlined,
              size: 13,
              color: isOverriding ? cs.onSecondaryContainer : cs.outline,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                _label(enabled, defaultCred?.credentialId),
                style: TextStyle(
                  fontSize: 12,
                  color: isOverriding
                      ? cs.onSecondaryContainer
                      : cs.onSurfaceVariant,
                  fontWeight: isOverriding
                      ? FontWeight.w600
                      : FontWeight.normal,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isOverriding) ...[
              const SizedBox(width: 3),
              GestureDetector(
                onTap: () => onChanged(null),
                child: Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: cs.onSecondaryContainer,
                ),
              ),
            ] else
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: cs.outline,
              ),
          ],
        ),
      ),
    );
  }

  String _label(List creds, String? defaultCredId) {
    if (overrideCredentialId != null) {
      final c = creds
          .where((c) => c.credentialId == overrideCredentialId)
          .firstOrNull;
      return c?.displayName ?? 'Custom key';
    }
    final def = creds.where((c) => c.credentialId == defaultCredId).firstOrNull;
    return def != null ? '${def.displayName} (default)' : 'Default key';
  }

  void _showCredentialPicker(
    BuildContext context,
    dynamic state,
    String? defaultCredId,
  ) {
    final cs = Theme.of(context).colorScheme;
    final enabled = (state.credentials as List)
        .where((c) => c.isEnabled)
        .toList();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg + MediaQuery.of(ctx).viewPadding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const DragHandle(),
            Text(
              'Select Credential',
              style: Theme.of(
                ctx,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This overrides the default for this message only.',
              style: Theme.of(
                ctx,
              ).textTheme.bodySmall?.copyWith(color: cs.outline),
            ),
            const SizedBox(height: AppSpacing.lg),
            for (final c in enabled) ...[
              ListTile(
                leading: Icon(
                  Icons.key_outlined,
                  size: 18,
                  color:
                      c.credentialId == (overrideCredentialId ?? defaultCredId)
                      ? cs.primary
                      : cs.onSurfaceVariant,
                ),
                title: Text(c.displayName),
                subtitle: c.isDefault ? const Text('Default') : null,
                trailing:
                    c.credentialId == (overrideCredentialId ?? defaultCredId)
                    ? Icon(Icons.check_rounded, color: cs.primary, size: 18)
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.item),
                ),
                onTap: () {
                  if (c.credentialId == defaultCredId) {
                    onChanged(null);
                  } else {
                    onChanged(c.credentialId as String);
                  }
                  Navigator.pop(ctx);
                },
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// GENERATION PARAMETERS SHEET
// ═══════════════════════════════════════════════════════════════════════════

class _GenerationParamsSheet extends StatefulWidget {
  final GenerationParams initial;
  final ValueChanged<GenerationParams> onSave;

  const _GenerationParamsSheet({required this.initial, required this.onSave});

  @override
  State<_GenerationParamsSheet> createState() => _GenerationParamsSheetState();
}

class _GenerationParamsSheetState extends State<_GenerationParamsSheet> {
  late double? _temperature;
  late double? _topP;
  late int? _maxTokens;
  final _maxTokensCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _temperature = widget.initial.temperature;
    _topP = widget.initial.topP;
    _maxTokens = widget.initial.maxTokens;
    if (_maxTokens != null) _maxTokensCtrl.text = '$_maxTokens';
  }

  @override
  void dispose() {
    _maxTokensCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DragHandle(),
          Row(
            children: [
              Text(
                'Generation Parameters',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  setState(() {
                    _temperature = null;
                    _topP = null;
                    _maxTokens = null;
                    _maxTokensCtrl.clear();
                  });
                },
                child: const Text('Reset to defaults'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'These apply to the next message only.',
            style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
          ),
          const SizedBox(height: AppSpacing.lg),

          // ── Temperature ─────────────────────────────────────────────────
          _ParamRow(
            label: 'Temperature',
            description: 'Controls creativity vs. consistency.',
            value: _temperature != null
                ? _temperature!.toStringAsFixed(2)
                : 'default',
          ),
          Row(
            children: [
              Text('0', style: TextStyle(fontSize: 12, color: cs.outline)),
              Expanded(
                child: Slider(
                  value: _temperature ?? 1.0,
                  min: 0,
                  max: 2,
                  divisions: 40,
                  onChanged: (v) => setState(
                    () => _temperature = double.parse(v.toStringAsFixed(2)),
                  ),
                ),
              ),
              Text('2', style: TextStyle(fontSize: 12, color: cs.outline)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // ── Top-P ───────────────────────────────────────────────────────
          _ParamRow(
            label: 'Top-P',
            description: 'Nucleus sampling threshold.',
            value: _topP != null ? _topP!.toStringAsFixed(2) : 'default',
          ),
          Row(
            children: [
              Text('0', style: TextStyle(fontSize: 12, color: cs.outline)),
              Expanded(
                child: Slider(
                  value: _topP ?? 1.0,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  onChanged: (v) => setState(
                    () => _topP = double.parse(v.toStringAsFixed(2)),
                  ),
                ),
              ),
              Text('1', style: TextStyle(fontSize: 12, color: cs.outline)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // ── Max tokens ──────────────────────────────────────────────────
          _ParamRow(
            label: 'Max tokens',
            description: 'Maximum length of the response.',
            value: _maxTokens != null ? '$_maxTokens' : 'default',
          ),
          const SizedBox(height: AppSpacing.xs),
          AppTextField(
            controller: _maxTokensCtrl,
            label: 'Max tokens',
            hint: 'Leave empty for model default',
            prefixIcon: Icons.numbers_rounded,
            keyboardType: TextInputType.number,
            onChanged: (v) =>
                setState(() => _maxTokens = int.tryParse(v.trim())),
          ),
          const SizedBox(height: AppSpacing.xl),

          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                widget.onSave(
                  GenerationParams(
                    temperature: _temperature,
                    topP: _topP,
                    maxTokens: _maxTokens,
                  ),
                );
                Navigator.pop(context);
              },
              child: const Text('Apply'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ParamRow extends StatelessWidget {
  final String label;
  final String description;
  final String value;
  const _ParamRow({
    required this.label,
    required this.description,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  description,
                  style: TextStyle(fontSize: 11, color: cs.outline),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: value == 'default'
                  ? cs.surfaceContainerHighest
                  : cs.primaryContainer,
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: value == 'default' ? cs.outline : cs.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ATTACHMENT ERROR BANNER
// ═══════════════════════════════════════════════════════════════════════════

/// Surfaces AttachmentProvider.errorMessage (permission denials, picker
/// failures) inside the composer — previously set but never displayed.
class _AttachmentErrorBanner extends StatefulWidget {
  @override
  State<_AttachmentErrorBanner> createState() => _AttachmentErrorBannerState();
}

class _AttachmentErrorBannerState extends State<_AttachmentErrorBanner> {
  String? _dismissed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final error = context.watch<AttachmentProvider>().errorMessage;

    if (error == null) {
      _dismissed = null;
      return const SizedBox.shrink();
    }
    if (error == _dismissed) return const SizedBox.shrink();

    return Material(
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 14,
              color: cs.onErrorContainer,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                error,
                style: TextStyle(fontSize: 12, color: cs.onErrorContainer),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            GestureDetector(
              onTap: () => setState(() => _dismissed = error),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: cs.onErrorContainer.withAlpha(180),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ERROR BANNER
// ═══════════════════════════════════════════════════════════════════════════

class _ErrorBanner extends StatefulWidget {
  @override
  State<_ErrorBanner> createState() => _ErrorBannerState();
}

class _ErrorBannerState extends State<_ErrorBanner> {
  String? _dismissedError;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final error = context.watch<ChatProvider>().errorMessage;

    // Reset dismissed state when the error changes
    if (error != _dismissedError && error == null) {
      // error cleared by provider — reset dismissed tracker
      _dismissedError = null;
    }

    if (error == null || error == _dismissedError) {
      return const SizedBox.shrink();
    }

    return Material(
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 16,
              color: cs.onErrorContainer,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                error,
                style: TextStyle(fontSize: 13, color: cs.onErrorContainer),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            GestureDetector(
              onTap: () => setState(() => _dismissedError = error),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: cs.onErrorContainer.withAlpha(180),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CONVERSATION DRAWER
// ═══════════════════════════════════════════════════════════════════════════

class _ConversationDrawer extends StatefulWidget {
  final VoidCallback onSelected;
  const _ConversationDrawer({required this.onSelected});

  @override
  State<_ConversationDrawer> createState() => _ConversationDrawerState();
}

class _ConversationDrawerState extends State<_ConversationDrawer> {
  List<Conversation> _conversations = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final chat = context.read<ChatProvider>();
    final convs = await chat.getAllConversations();
    if (mounted) {
      setState(() {
        _conversations = convs;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final chat = context.watch<ChatProvider>();
    final activeId = chat.conversation?.id;

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ChattyBot',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          'Conversations',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // New conversation button
                  IconButton(
                    icon: const Icon(Icons.add_rounded),
                    tooltip: 'New conversation',
                    onPressed: () async {
                      await chat.newConversation();
                      widget.onSelected();
                      _load();
                    },
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: cs.outlineVariant.withAlpha(80)),

            // ── List ──────────────────────────────────────────────────────
            Expanded(
              child: _loading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.lg),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : _conversations.isEmpty
                  ? _DrawerEmptyState(
                      onNewConversation: () async {
                        await chat.newConversation();
                        widget.onSelected();
                        _load();
                      },
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                        horizontal: AppSpacing.sm,
                      ),
                      itemCount: _conversations.length,
                      itemBuilder: (_, i) {
                        final c = _conversations[i];
                        return _ConversationTile(
                          conversation: c,
                          isActive: c.id == activeId,
                          onTap: () async {
                            await chat.loadConversation(c.id);
                            widget.onSelected();
                          },
                          onRename: () => _showRename(context, chat, c),
                          onDelete: () => _confirmDelete(context, chat, c),
                        );
                      },
                    ),
            ),

            // ── Footer: Agents · Projects · Memory · Settings ────────────
            Divider(height: 1, color: cs.outlineVariant.withAlpha(80)),
            ListTile(
              leading: Icon(
                Icons.smart_toy_outlined,
                color: cs.onSurfaceVariant,
              ),
              title: Text('Agents', style: theme.textTheme.bodyMedium),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/agents');
              },
            ),
            ListTile(
              leading: Icon(Icons.folder_outlined, color: cs.onSurfaceVariant),
              title: Text('Projects', style: theme.textTheme.bodyMedium),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/projects');
              },
            ),
            ListTile(
              leading: Icon(
                Icons.psychology_outlined,
                color: cs.onSurfaceVariant,
              ),
              title: Text('Memory', style: theme.textTheme.bodyMedium),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/memory');
              },
            ),
            Divider(height: 1, color: cs.outlineVariant.withAlpha(40)),
            ListTile(
              leading: Icon(
                Icons.settings_outlined,
                color: cs.onSurfaceVariant,
              ),
              title: Text('Settings', style: theme.textTheme.bodyMedium),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/settings');
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ChatProvider chat,
    Conversation c,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: const Text(
          'This conversation and all its messages will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await chat.deleteConversation(c.id);
      _load();
    }
  }

  Future<void> _showRename(
    BuildContext context,
    ChatProvider chat,
    Conversation c,
  ) async {
    final ctrl = TextEditingController(text: c.title ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Rename conversation'),
        content: AppTextField(
          controller: ctrl,
          label: 'Title',
          textInputAction: TextInputAction.done,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (confirmed == true && ctrl.text.trim().isNotEmpty) {
      if (chat.conversation?.id == c.id) {
        await chat.renameConversation(ctrl.text.trim());
      } else {
        await chat.renameAnyConversation(c.id, ctrl.text.trim());
      }
      _load();
    }
  }
}

// ── Conversation tile ─────────────────────────────────────────────────────

class _ConversationTile extends StatelessWidget {
  final Conversation conversation;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  const _ConversationTile({
    required this.conversation,
    required this.isActive,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final title = conversation.title?.isNotEmpty == true
        ? conversation.title!
        : 'New conversation';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.item),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 1,
          ),
          decoration: BoxDecoration(
            color: isActive
                ? cs.primaryContainer.withAlpha(100)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.item),
            border: isActive
                ? Border.all(color: cs.primary.withAlpha(60))
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: isActive
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: isActive ? cs.primary : cs.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _fmtDate(conversation.updatedAt),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.outline,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              // Overflow actions
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 16,
                  color: cs.onSurfaceVariant.withAlpha(160),
                ),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'rename',
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined, size: 16),
                      title: Text('Rename'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline_rounded, size: 16),
                      title: Text('Delete'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
                onSelected: (action) {
                  if (action == 'rename') onRename();
                  if (action == 'delete') onDelete();
                },
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmtDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

// ── Drawer empty state ────────────────────────────────────────────────────

class _DrawerEmptyState extends StatelessWidget {
  final VoidCallback onNewConversation;
  const _DrawerEmptyState({required this.onNewConversation});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.chat_bubble_outline_rounded,
            size: 40,
            color: cs.outlineVariant,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'No conversations yet',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Start a conversation to begin.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: cs.outline),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('New conversation'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm + 2,
              ),
            ),
            onPressed: onNewConversation,
          ),
        ],
      ),
    );
  }
}
