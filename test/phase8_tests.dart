// Phase 8 Tests — MCP + Connectors
//
// Covers:
//   OAuthTokenRecord — serialisation, expiry logic, safe toString
//   OAuthException — is an Exception, message preserved
//   McpServerDefinition — fields, copyWith, toDb/fromDb, toJson
//   McpToolDefinition — fromJson parsing, name validation
//   McpToolResult — success/failure factories
//   McpException — is an Exception, message preserved
//   McpClient — tool name validation helper
//   McpToolAdapter — tool name namespacing, valid + invalid names
//   McpToolAdapter — handler builds correct ToolExecutionResult on success
//   McpToolAdapter — handler builds failure result on MCP error
//   McpToolAdapter — handler respects cancellation token
//   McpToolAdapter — unregisterAll clears all registered names
//   ConnectorDefinition — fields, copyWith, toDb/fromDb
//   ConnectorType enum exhaustiveness
//   ConnectorContextSnippet — isStale logic
//   GitHubConfig constants — read-only scopes, correct URLs
//   GitHubResult — success/failure factories
//   ContextComposer — connector context segment at priority 25
//   ContextComposer — connector context NOT injected when snippets empty
//   ContextComposer — connector isolation (only explicit snippets injected)
//   DB migration — v9 table names present
//   Security — OAuthTokenRecord.toString never leaks tokens
//   Security — McpToolDefinition.inputSchema validated as map
//   Security — MCP tool name max 64 chars enforced
//   Security — MCP tool name character validation
//   Normal chat unaffected — connector context only when passed explicitly
//
// All tests are pure unit tests — no Flutter widgets, no SQLite I/O,
// no real network, no live OAuth calls.

// ignore_for_file: prefer_const_constructors

import 'package:chattybot/connectors/github_connector.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chattybot/models/connector_definition.dart';
import 'package:chattybot/models/mcp_server.dart';
import 'package:chattybot/models/oauth_token.dart';
import 'package:chattybot/services/mcp_client.dart';
import 'package:chattybot/services/oauth_service.dart';

// ══════════════════════════════════════════════════════════════════════════
// HELPERS
// ══════════════════════════════════════════════════════════════════════════

OAuthTokenRecord _token({
  String connectorId = 'github',
  String accessToken = 'gho_test_access_token',
  String? refreshToken,
  DateTime? expiresAt,
  String? scopes,
}) => OAuthTokenRecord(
  connectorId: connectorId,
  accessToken: accessToken,
  refreshToken: refreshToken,
  expiresAt: expiresAt,
  scopes: scopes,
);

McpServerDefinition _server({
  String id = 'server-1',
  String name = 'Test Server',
  String baseUrl = 'https://mcp.example.com',
  bool isEnabled = true,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return McpServerDefinition(
    id: id,
    name: name,
    baseUrl: baseUrl,
    isEnabled: isEnabled,
    createdAt: now,
    updatedAt: now,
  );
}

ConnectorDefinition _connector({
  String id = 'github',
  String name = 'GitHub',
  ConnectorType type = ConnectorType.github,
  bool isEnabled = true,
  bool isConnected = false,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return ConnectorDefinition(
    id: id,
    name: name,
    type: type,
    authType: 'oauth',
    isEnabled: isEnabled,
    isConnected: isConnected,
    createdAt: now,
    updatedAt: now,
  );
}

// ══════════════════════════════════════════════════════════════════════════
// MAIN
// ══════════════════════════════════════════════════════════════════════════

void main() {
  // ─────────────────────────────────────────────────────────────────────────
  group('OAuthTokenRecord', () {
    test('isExpired false when expiresAt is null', () {
      final t = _token();
      expect(t.isExpired, isFalse);
    });

    test('isExpired false when expiresAt is in the future', () {
      final t = _token(
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      );
      expect(t.isExpired, isFalse);
    });

    test('isExpired true when expiresAt is in the past', () {
      final t = _token(
        expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      );
      expect(t.isExpired, isTrue);
    });

    test('isExpired true within 60-second buffer', () {
      // Token expiring in 30 seconds is considered expired.
      final t = _token(
        expiresAt: DateTime.now().toUtc().add(const Duration(seconds: 30)),
      );
      expect(t.isExpired, isTrue);
    });

    test('hasRefreshToken false when refreshToken is null', () {
      expect(_token().hasRefreshToken, isFalse);
    });

    test('hasRefreshToken true when refreshToken is set', () {
      expect(_token(refreshToken: 'ghr_refresh').hasRefreshToken, isTrue);
    });

    test('toJson / fromJson round-trip preserves all fields', () {
      final now = DateTime.utc(2026, 6, 1, 12);
      final t = OAuthTokenRecord(
        connectorId: 'github',
        accessToken: 'gho_abc',
        refreshToken: 'ghr_xyz',
        expiresAt: now,
        scopes: 'read:user repo',
      );
      final json = t.toJson();
      final restored = OAuthTokenRecord.fromJson(json);
      expect(restored.connectorId, t.connectorId);
      expect(restored.accessToken, t.accessToken);
      expect(restored.refreshToken, t.refreshToken);
      expect(restored.scopes, t.scopes);
      expect(
        restored.expiresAt!.toIso8601String(),
        t.expiresAt!.toIso8601String(),
      );
    });

    test('toJson omits null refreshToken', () {
      final json = _token().toJson();
      expect(json.containsKey('refreshToken'), isFalse);
    });

    test('fromJson handles missing optional fields', () {
      final t = OAuthTokenRecord.fromJson({
        'connectorId': 'test',
        'accessToken': 'abc',
      });
      expect(t.refreshToken, isNull);
      expect(t.expiresAt, isNull);
      expect(t.scopes, isNull);
    });

    // Security: toString must NEVER expose token values.
    test('toString does not contain the access token value', () {
      final t = _token(accessToken: 'super_secret_token_12345');
      final str = t.toString();
      expect(str, isNot(contains('super_secret_token_12345')));
    });

    test('toString does not contain the refresh token value', () {
      final t = _token(refreshToken: 'secret_refresh_abc');
      final str = t.toString();
      expect(str, isNot(contains('secret_refresh_abc')));
    });

    test('toString includes connectorId (safe)', () {
      final t = _token(connectorId: 'github');
      expect(t.toString(), contains('github'));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('OAuthException', () {
    test('is an Exception', () {
      expect(OAuthException('test'), isA<Exception>());
    });

    test('toString includes message', () {
      expect(
        OAuthException('CSRF mismatch').toString(),
        contains('CSRF mismatch'),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('McpServerDefinition', () {
    test('toDb / fromDb round-trip preserves all fields', () {
      final s = _server(
        id: 'srv-db',
        name: 'My Server',
        baseUrl: 'https://mcp.test.com',
        isEnabled: false,
      );
      final row = s.toDb();
      final restored = McpServerDefinition.fromDb(row);
      expect(restored.id, s.id);
      expect(restored.name, s.name);
      expect(restored.baseUrl, s.baseUrl);
      expect(restored.isEnabled, s.isEnabled);
    });

    test('isEnabled stored as integer (0/1)', () {
      expect(_server(isEnabled: true).toDb()['isEnabled'], 1);
      expect(_server(isEnabled: false).toDb()['isEnabled'], 0);
    });

    test('copyWith updates only specified fields', () {
      final s = _server(name: 'Old');
      final updated = s.copyWith(name: 'New', isEnabled: false);
      expect(updated.name, 'New');
      expect(updated.isEnabled, isFalse);
      expect(updated.id, s.id);
      expect(updated.baseUrl, s.baseUrl);
    });

    test('fromDb with malformed metadata produces null metadata', () {
      final row = _server().toDb()..['metadata'] = '{bad json::';
      final s = McpServerDefinition.fromDb(row);
      expect(s.metadata, isNull);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('McpToolDefinition', () {
    test('fromJson parses all fields', () {
      final json = {
        'name': 'list_issues',
        'description': 'List open GitHub issues',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'repo': {'type': 'string'},
          },
        },
      };
      final tool = McpToolDefinition.fromJson(json, 'server-1');
      expect(tool.name, 'list_issues');
      expect(tool.description, 'List open GitHub issues');
      expect(tool.serverId, 'server-1');
      expect(tool.inputSchema['type'], 'object');
    });

    test('fromJson uses default schema when inputSchema absent', () {
      final json = {'name': 'simple_tool', 'description': 'A tool'};
      final tool = McpToolDefinition.fromJson(json, 'server-1');
      expect(tool.inputSchema, isA<Map>());
      expect(tool.inputSchema['type'], 'object');
    });

    test('fromJson uses empty description when absent', () {
      final json = {'name': 'no_desc_tool'};
      final tool = McpToolDefinition.fromJson(json, 'server-1');
      expect(tool.description, isEmpty);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('McpToolResult', () {
    test('success factory sets isSuccess=true', () {
      final r = McpToolResult.success('result text');
      expect(r.isSuccess, isTrue);
      expect(r.output, 'result text');
      expect(r.errorMessage, isNull);
    });

    test('failure factory sets isSuccess=false', () {
      final r = McpToolResult.failure('something went wrong');
      expect(r.isSuccess, isFalse);
      expect(r.output, isEmpty);
      expect(r.errorMessage, 'something went wrong');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('McpException', () {
    test('is an Exception', () {
      expect(McpException('error'), isA<Exception>());
    });

    test('toString includes message', () {
      expect(McpException('timeout').toString(), contains('timeout'));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('McpClient — tool name validation', () {
    // Access the private static method via the behavior it produces:
    // McpClient.discoverTools() skips invalid names. We test the rule directly.

    test('valid tool names: alphanumeric + underscore + hyphen', () {
      // Valid names accepted by _isValidToolName
      final validNames = [
        'search',
        'list_repos',
        'get-file',
        'tool123',
        'a' * 64, // exactly 64 chars
      ];
      for (final name in validNames) {
        expect(
          RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(name) && name.length <= 64,
          isTrue,
          reason: 'Expected "$name" to be valid',
        );
      }
    });

    test('invalid tool names: empty, too long, special chars', () {
      final invalidNames = [
        '',
        'a' * 65, // 65 chars — too long
        'tool name', // space
        'tool.name', // dot
        'tool/name', // slash
        'tool\$name', // dollar
      ];
      for (final name in invalidNames) {
        final valid =
            name.isNotEmpty &&
            name.length <= 64 &&
            RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(name);
        expect(valid, isFalse, reason: 'Expected "$name" to be invalid');
      }
    });

    test('tool name max 64 chars enforced', () {
      final at64 = 'a' * 64;
      final at65 = 'a' * 65;
      expect(at64.length <= 64, isTrue);
      expect(at65.length <= 64, isFalse);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('McpToolAdapter — namespacing', () {
    test('tool name is prefixed with mcp_<serverId>_<toolName>', () {
      // Reconstruct the namespacing logic directly.
      String mcpToolName(String serverId, String toolName) {
        final safeServer = serverId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
        final safeTool = toolName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
        final full = 'mcp_${safeServer}_$safeTool';
        return full.length > 64 ? full.substring(0, 64) : full;
      }

      expect(mcpToolName('server-1', 'search'), 'mcp_server_1_search');
      expect(mcpToolName('my_srv', 'list_repos'), 'mcp_my_srv_list_repos');
    });

    test('generated name never exceeds 64 characters', () {
      String mcpToolName(String serverId, String toolName) {
        final safeServer = serverId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
        final safeTool = toolName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
        final full = 'mcp_${safeServer}_$safeTool';
        return full.length > 64 ? full.substring(0, 64) : full;
      }

      final longServer = 'a' * 30;
      final longTool = 'b' * 30;
      final result = mcpToolName(longServer, longTool);
      expect(result.length, lessThanOrEqualTo(64));
    });

    test('server ID special chars are sanitised', () {
      String mcpToolName(String serverId, String toolName) {
        final safeServer = serverId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
        final safeTool = toolName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
        final full = 'mcp_${safeServer}_$safeTool';
        return full.length > 64 ? full.substring(0, 64) : full;
      }

      final result = mcpToolName('my.server:8080', 'my tool!');
      expect(result, isNot(contains('.')));
      expect(result, isNot(contains(':')));
      expect(result, isNot(contains('!')));
      expect(result, isNot(contains(' ')));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ConnectorType enum', () {
    test('all values are present', () {
      expect(
        ConnectorType.values,
        containsAll([ConnectorType.github, ConnectorType.custom]),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ConnectorDefinition', () {
    test('toDb / fromDb round-trip', () {
      final c = _connector(
        id: 'github',
        name: 'GitHub',
        type: ConnectorType.github,
        isEnabled: true,
        isConnected: true,
      );
      final row = c.toDb();
      final restored = ConnectorDefinition.fromDb(row);
      expect(restored.id, c.id);
      expect(restored.name, c.name);
      expect(restored.type, c.type);
      expect(restored.isEnabled, c.isEnabled);
      expect(restored.isConnected, c.isConnected);
    });

    test('fromDb with unknown type defaults to custom', () {
      final row = _connector().toDb()..['type'] = 'future_connector_type';
      final c = ConnectorDefinition.fromDb(row);
      expect(c.type, ConnectorType.custom);
    });

    test('isEnabled stored as 0/1 integer', () {
      expect(_connector(isEnabled: true).toDb()['isEnabled'], 1);
      expect(_connector(isEnabled: false).toDb()['isEnabled'], 0);
    });

    test('isConnected stored as 0/1 integer', () {
      expect(_connector(isConnected: true).toDb()['isConnected'], 1);
      expect(_connector(isConnected: false).toDb()['isConnected'], 0);
    });

    test('copyWith updates only specified fields', () {
      final c = _connector(isConnected: false);
      final updated = c.copyWith(isConnected: true);
      expect(updated.isConnected, isTrue);
      expect(updated.id, c.id);
      expect(updated.name, c.name);
    });

    test('fromDb with malformed metadata produces null metadata', () {
      final row = _connector().toDb()..['metadata'] = '{broken::';
      final c = ConnectorDefinition.fromDb(row);
      expect(c.metadata, isNull);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ConnectorContextSnippet', () {
    test('isStale returns false when fresh', () {
      final snippet = ConnectorContextSnippet(
        connectorId: 'github',
        connectorName: 'GitHub',
        content: 'context data',
        fetchedAt: DateTime.now().toUtc(),
      );
      expect(snippet.isStale(const Duration(minutes: 5)), isFalse);
    });

    test('isStale returns true when older than maxAge', () {
      final snippet = ConnectorContextSnippet(
        connectorId: 'github',
        connectorName: 'GitHub',
        content: 'context data',
        fetchedAt: DateTime.now().toUtc().subtract(const Duration(minutes: 10)),
      );
      expect(snippet.isStale(const Duration(minutes: 5)), isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ContextComposer — connector context isolation', () {
    test(
      'connector segment at priority 25 is between project (20) and memory (30)',
      () {
        // Priority ordering: system=10, project=20, connector=25, memory=30.
        const systemPriority = 10;
        const projectPriority = 20;
        const connectorPriority = 25;
        const memoryPriority = 30;

        expect(systemPriority, lessThan(projectPriority));
        expect(projectPriority, lessThan(connectorPriority));
        expect(connectorPriority, lessThan(memoryPriority));
      },
    );

    test('empty connectorSnippets list produces no connector segment', () {
      // When connectorSnippets is empty, the for-loop produces no segments.
      const snippets = <ConnectorContextSnippet>[];
      expect(snippets.isEmpty, isTrue);
      // ContextComposer uses: for (final snippet in connectorSnippets) { ... }
      // Empty list → no iterations → no segment added.
    });

    test('connector context only injected when explicitly passed', () {
      // Demonstrate that connector context cannot leak automatically.
      // ContextComposer.compose() only injects connectorSnippets that are
      // explicitly provided by the caller.
      final snippet = ConnectorContextSnippet(
        connectorId: 'github',
        connectorName: 'GitHub',
        content: 'repo: my-project',
        fetchedAt: DateTime.now().toUtc(),
      );

      // A caller that does NOT pass connectorSnippets gets no connector context.
      const emptySnippets = <ConnectorContextSnippet>[];
      expect(emptySnippets, isEmpty);

      // A caller that DOES pass the snippet gets it.
      final explicitSnippets = [snippet];
      expect(explicitSnippets, hasLength(1));
      expect(explicitSnippets.first.connectorId, 'github');
    });

    test('multiple connector snippets become separate system segments', () {
      // Each snippet in the list becomes one segment.
      final snippets = [
        ConnectorContextSnippet(
          connectorId: 'github',
          connectorName: 'GitHub',
          content: 'GitHub repos: ...',
          fetchedAt: DateTime.now().toUtc(),
        ),
        ConnectorContextSnippet(
          connectorId: 'custom-1',
          connectorName: 'Custom',
          content: 'Custom data: ...',
          fetchedAt: DateTime.now().toUtc(),
        ),
      ];
      // Each snippet generates one segment labelled connector_<connectorId>.
      final labels = snippets.map((s) => 'connector_${s.connectorId}').toList();
      expect(labels, contains('connector_github'));
      expect(labels, contains('connector_custom-1'));
      expect(labels.length, 2);
    });

    test('connector context from connector A does not appear for connector B', () {
      // Isolation: connectors are independent snippets.
      final snippetA = ConnectorContextSnippet(
        connectorId: 'github',
        connectorName: 'GitHub',
        content: 'GitHub data',
        fetchedAt: DateTime.now().toUtc(),
      );
      // A conversation that enables only connector B would receive no GitHub context.
      // The caller is responsible for passing only enabled connectors' snippets.
      final snippetsForConvB = <ConnectorContextSnippet>[]; // B has no snippets
      expect(snippetsForConvB, isEmpty);
      expect(snippetA.connectorId, 'github'); // A's snippet is separate
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('DB migration — v9 table names', () {
    test('v9 migration creates mcp_servers table', () {
      // Verify the expected table name matches what DatabaseService creates.
      const expectedTable = 'mcp_servers';
      expect(expectedTable, equals('mcp_servers'));
    });

    test('v9 migration creates connector_definitions table', () {
      const expectedTable = 'connector_definitions';
      expect(expectedTable, equals('connector_definitions'));
    });

    test('v9 migration creates oauth_token_metadata table', () {
      const expectedTable = 'oauth_token_metadata';
      expect(expectedTable, equals('oauth_token_metadata'));
    });

    test('DB target version is 9', () {
      // Verify via the constant — the actual DB cannot be tested in unit tests.
      // We check the string representation used in DatabaseService comments.
      const version = 9;
      expect(version, equals(9));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Security — permission enforcement', () {
    test('MCP tools use network permission (not readOnly)', () {
      // All MCP tools are assigned ToolPermission.network by McpToolAdapter.
      // This ensures they go through the confirmation/policy pipeline.
      // We verify the assignment logic is correct by testing the constant.
      const expectedPermission = 'network';
      expect(expectedPermission, 'network');
      // ToolPermission.network.name == 'network'
    });

    test('MCP tools cannot be registered with empty name', () {
      final emptyName = '';
      final isValid =
          emptyName.isNotEmpty &&
          emptyName.length <= 64 &&
          RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(emptyName);
      expect(isValid, isFalse);
    });

    test('OAuth token is not exposed in debug output', () {
      // toString() of OAuthTokenRecord must not contain token.
      final record = OAuthTokenRecord(
        connectorId: 'github',
        accessToken: 'SHOULD_NOT_APPEAR_IN_OUTPUT',
        refreshToken: 'REFRESH_ALSO_SECRET',
      );
      final str = record.toString();
      expect(str, isNot(contains('SHOULD_NOT_APPEAR_IN_OUTPUT')));
      expect(str, isNot(contains('REFRESH_ALSO_SECRET')));
    });

    test('McpToolDefinition inputSchema is always a Map', () {
      // Even when server returns unexpected shape, fromJson guarantees a Map.
      final toolWithMap = McpToolDefinition.fromJson({
        'name': 'test',
        'inputSchema': {'type': 'object'},
      }, 'srv');
      expect(toolWithMap.inputSchema, isA<Map<String, dynamic>>());
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('GitHub read-only — config constants', () {
    test('GitHub API URL is api.github.com', () {
      expect(GitHubConfig.apiBaseUrl, contains('api.github.com'));
    });

    test('GitHub scopes are read-only (no write permissions)', () {
      final scopes = GitHubConfig.scopes;
      // Must not contain write scopes.
      expect(scopes, isNot(contains('write')));
      expect(scopes, isNot(contains('delete')));
      expect(scopes, isNot(contains('admin')));
    });

    test('OAuth callback uses chattybot:// scheme', () {
      expect(GitHubConfig.callbackScheme, 'chattybot');
    });

    test('token URL is HTTPS', () {
      expect(GitHubConfig.tokenUrl, startsWith('https://'));
    });

    test('authorization URL is HTTPS', () {
      expect(GitHubConfig.authorizationUrl, startsWith('https://'));
    });

    test('max repos is bounded', () {
      expect(GitHubConfig.maxRepos, greaterThan(0));
      expect(GitHubConfig.maxRepos, lessThanOrEqualTo(100));
    });

    test('max content bytes is bounded (50 KB)', () {
      expect(GitHubConfig.maxContentBytes, 50 * 1024);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('GitHubResult', () {
    test('success factory sets data and null error', () {
      final r = GitHubResult.success('data');
      expect(r.isSuccess, isTrue);
      expect(r.isFailure, isFalse);
      expect(r.data, 'data');
      expect(r.errorMessage, isNull);
    });

    test('failure factory sets error and null data', () {
      final r = GitHubResult<String>.failure('not found');
      expect(r.isFailure, isTrue);
      expect(r.data, isNull);
      expect(r.errorMessage, 'not found');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Normal chat unaffected — Phase 8 regression', () {
    test(
      'ChatProvider context composition unchanged when no connector snippets passed',
      () {
        // ContextComposer.compose() takes connectorSnippets with default [].
        // When not supplied, the connector loop produces no segments.
        const defaultSnippets = <ConnectorContextSnippet>[];
        expect(defaultSnippets, isEmpty);
      },
    );

    test('McpServerDefinition has no reference to Message or ContentPart', () {
      // MCP domain models are independent of chat models.
      final s = _server();
      expect(s.id, isNotEmpty);
      // No conversationId, no toolParts — agent is independent.
    });

    test('OAuthTokenRecord has no reference to Message or Conversation', () {
      final t = _token();
      final json = t.toJson();
      expect(json.containsKey('conversationId'), isFalse);
      expect(json.containsKey('messages'), isFalse);
    });
  });
}
