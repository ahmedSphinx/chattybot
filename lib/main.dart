import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/agent_provider.dart';
import 'providers/artifact_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/connector_provider.dart';
import 'providers/credential_provider.dart';
import 'providers/mcp_provider.dart';
import 'providers/memory_provider.dart';
import 'providers/model_catalog_provider.dart';
import 'providers/project_provider.dart';
import 'providers/recommendation_provider.dart';
import 'providers/attachment_provider.dart';
import 'providers/provider_registry.dart';
import 'providers/ai_provider.dart';
import 'screens/agents_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/connectors_screen.dart';
import 'screens/mcp_screen.dart';
import 'screens/memory_screen.dart';
import 'screens/projects_screen.dart';
import 'screens/settings_screen.dart';
import 'services/artifact_service.dart';
import 'services/custom_provider_service.dart';
import 'services/database_service.dart';
import 'services/oauth_service.dart';
import 'theme/app_theme.dart';
import 'tools/tool_engine.dart';

// Provider adapters
import 'providers/adapters/openai_adapter.dart';
import 'providers/adapters/openrouter_adapter.dart';
import 'providers/adapters/anthropic_adapter.dart';
import 'providers/adapters/gemini_adapter.dart';
import 'providers/adapters/xai_adapter.dart';
import 'providers/adapters/mistral_adapter.dart';
import 'providers/adapters/deepseek_adapter.dart';
import 'providers/adapters/cohere_adapter.dart';
import 'providers/adapters/perplexity_adapter.dart';
import 'providers/adapters/groq_adapter.dart';
import 'providers/adapters/cerebras_adapter.dart';
import 'providers/adapters/together_adapter.dart';
import 'providers/adapters/fireworks_adapter.dart';
import 'providers/adapters/litellm_adapter.dart';
import 'providers/adapters/portkey_adapter.dart';
import 'providers/adapters/ollama_adapter.dart';
import 'providers/adapters/lmstudio_adapter.dart';
import 'providers/adapters/vllm_adapter.dart';
import 'providers/adapters/azure_openai_adapter.dart';
import 'providers/adapters/bedrock_adapter.dart';
import 'providers/adapters/vertex_ai_adapter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Database (must be first — everything else depends on it).
  await DatabaseService.instance.init();

  // 2. Recover any stale in-progress generations from a previous crash.
  await DatabaseService.instance.recoverStaleGenerations();

  // 2b. Initialise ArtifactService (creates artifacts directory if needed).
  await ArtifactService.instance.init();

  // 3. Register all provider adapters and seed built-in provider definitions.
  //    Adapter construction is async so that LiteLLM and Azure read their
  //    base URLs from the database instead of using hardcoded defaults.
  await ProviderRegistry.instance.init(await _buildAdapters());

  // 4. Load and register any user-defined custom providers from the DB.
  await CustomProviderService.instance.loadAndRegisterAll();

  // 5. Create the shared ToolEngine used by chat and MCP. A single engine
  //    means tools registered by MCP servers are immediately available to
  //    normal conversations. (Agents keep their own engine — see
  //    AgentProvider.)
  final sharedToolEngine = ToolEngine.create();
  sharedToolEngine.registerBuiltInTools();

  // 6. Let MCP register its persisted servers' tools into the shared engine
  //    and reconnect servers that were connected last session.
  final mcpProvider = McpProvider();
  await mcpProvider.init(sharedToolEngine.registry);

  runApp(ChattyBotApp(sharedToolEngine: sharedToolEngine, mcpProvider: mcpProvider));
}

/// Constructs all provider adapters.
///
/// LiteLLM and Azure OpenAI read their [baseUrl] from the database so that
/// user-configured values (stored via Settings) are always respected at
/// runtime. All other adapters use their compile-time defaults.
Future<Map<String, AIProvider>> _buildAdapters() async {
  // Read LiteLLM base URL from DB; fall back to default if row absent.
  final liteLLMAdapter = await LiteLLMAdapter.fromDb();

  // Read Azure OpenAI base URL from DB; fall back to empty string that
  // will surface as a clear error when the user has not yet configured it.
  final azureDef = await DatabaseService.instance.getProvider('azure_openai');
  final azureBaseUrl =
      (azureDef?.baseUrl.isNotEmpty == true &&
          azureDef!.baseUrl != 'https://azure.example.com')
      ? azureDef.baseUrl
      : '';
  final azureAdapter = azureBaseUrl.isNotEmpty
      ? AzureOpenAIAdapter(baseUrl: azureBaseUrl)
      : AzureOpenAIAdapter(); // uses its own default which throws a clear error

  return {
    'openai': OpenAIAdapter(),
    'openrouter': OpenRouterAdapter(),
    'anthropic': AnthropicAdapter(),
    'google': GeminiAdapter(),
    'xai': XAIAdapter(),
    'mistral': MistralAdapter(),
    'deepseek': DeepSeekAdapter(),
    'cohere': CohereAdapter(),
    'perplexity': PerplexityAdapter(),
    'groq': GroqAdapter(),
    'cerebras': CerebrasAdapter(),
    'together': TogetherAdapter(),
    'fireworks': FireworksAdapter(),
    'litellm': liteLLMAdapter,
    'portkey': PortkeyAdapter(),
    'ollama': OllamaAdapter(),
    'lmstudio': LMStudioAdapter(),
    'vllm': VLLMAdapter(),
    'azure_openai': azureAdapter,
    'bedrock': BedrockAdapter(),
    'vertex_ai': VertexAIAdapter(),
  };
}

class ChattyBotApp extends StatefulWidget {
  /// The shared ToolEngine used by chat and MCP tools.
  final ToolEngine sharedToolEngine;

  /// MCP provider created in main (already initialised with the shared
  /// engine's registry).
  final McpProvider mcpProvider;

  const ChattyBotApp({
    super.key,
    required this.sharedToolEngine,
    required this.mcpProvider,
  });

  @override
  State<ChattyBotApp> createState() => _ChattyBotAppState();
}

class _ChattyBotAppState extends State<ChattyBotApp> {
  StreamSubscription<Uri>? _oauthSub;
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _listenForOAuthCallbacks();
  }

  @override
  void dispose() {
    _oauthSub?.cancel();
    super.dispose();
  }

  /// Subscribes to OAuth deep-link callbacks (`chattybot://oauth/<id>`).
  ///
  /// This is the missing piece of the connector auth flow: the browser
  /// redirects back into the app, we exchange the authorization code for
  /// tokens, and then surface the result to the user on the Connectors
  /// screen. If the app was killed mid-flow, the callback cold-starts the
  /// app and lands here with the DB already initialised.
  void _listenForOAuthCallbacks() {
    _oauthSub = OAuthService.instance.callbackStream.listen(
      _handleOAuthCallback,
      onError: (Object e) {
        debugPrint('ChattyBotApp: OAuth deep-link stream error: $e');
      },
    );
  }

  Future<void> _handleOAuthCallback(Uri uri) async {
    // Only process our OAuth scheme + path.
    if (uri.scheme != 'chattybot' || !uri.path.startsWith('/oauth/')) {
      return;
    }

    final connectorId = uri.pathSegments.length >= 2 ? uri.pathSegments[1] : '';
    if (connectorId.isEmpty) {
      debugPrint('ChattyBotApp: OAuth callback without connector ID');
      return;
    }

    debugPrint('ChattyBotApp: OAuth callback for $connectorId');

    final connectorProvider = _connectorProvider;
    if (connectorProvider == null) {
      debugPrint(
        'ChattyBotApp: ConnectorProvider not ready — cannot handle callback',
      );
      return;
    }

    // Make sure definitions are loaded (cold-start path).
    if (!connectorProvider.isLoading && connectorProvider.connectors.isEmpty) {
      await connectorProvider.init();
    }

    final ok = await connectorProvider.handleOAuthCallback(
      connectorId: connectorId,
      callbackUri: uri,
    );

    // Surface the result. Push (not replace) so the back stack stays sane
    // when the callback arrives from the browser.
    final navigator = _navigatorKey.currentState;
    if (navigator != null) {
      final message = ok
          ? 'GitHub connected — your account is now available to chats.'
          : null; // Failure already lands in ConnectorProvider.errorMessage.
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ConnectorsScreen(oauthResultMessage: message),
        ),
      );
    }
  }

  ConnectorProvider? get _connectorProvider {
    final context = _navigatorKey.currentContext;
    if (context == null) return null;
    try {
      return Provider.of<ConnectorProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<CredentialProvider>(
          create: (_) => CredentialProvider(),
        ),
        ChangeNotifierProvider<ModelCatalogProvider>(
          create: (_) => ModelCatalogProvider(),
        ),
        ChangeNotifierProvider<ChatProvider>(
          create: (ctx) => ChatProvider()
            ..setToolEngine(widget.sharedToolEngine),
        ),
        ChangeNotifierProvider<RecommendationProvider>(
          create: (ctx) => RecommendationProvider(
            credProvider: ctx.read<CredentialProvider>(),
            catalogProvider: ctx.read<ModelCatalogProvider>(),
          ),
        ),
        ChangeNotifierProvider<AttachmentProvider>(
          create: (_) => AttachmentProvider(),
        ),
        ChangeNotifierProvider<ArtifactProvider>(
          create: (_) => ArtifactProvider(),
        ),
        ChangeNotifierProvider<ProjectProvider>(
          create: (_) => ProjectProvider(),
        ),
        ChangeNotifierProvider<MemoryProvider>(create: (_) => MemoryProvider()),
        ChangeNotifierProvider<AgentProvider>(create: (_) => AgentProvider()),
        ChangeNotifierProvider<McpProvider>.value(value: widget.mcpProvider),
        ChangeNotifierProvider<ConnectorProvider>(
          create: (_) => ConnectorProvider(),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'ChattyBot',
        navigatorKey: _navigatorKey,

        // ── Themes ──────────────────────────────────────────────────────
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.system,

        // ── Routes ──────────────────────────────────────────────────────
        initialRoute: '/',
        routes: {
          '/': (_) => const ChatScreen(),
          '/settings': (_) => const SettingsScreen(),
          '/projects': (_) => const ProjectsScreen(),
          '/memory': (_) => const MemoryScreen(),
          '/agents': (_) => const AgentsScreen(),
          '/mcp': (_) => const McpScreen(),
          '/connectors': (_) => const ConnectorsScreen(),
        },
      ),
    );
  }
}

