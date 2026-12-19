/// JSON-Schema-based argument validator for tool calls.
///
/// Phase 3A implements a bounded, self-contained validator that covers the
/// cases needed to safely gate tool execution. A heavyweight JSON Schema
/// library is intentionally not introduced — the existing pubspec has no
/// such dependency and adding one for Phase 3A is not justified.
///
/// What this validator covers:
///   - JSON parse check
///   - Required field presence
///   - Type checking for: string, number, integer, boolean, array, object
///   - Null / missing value for non-nullable required fields
///   - Unknown properties at the top level (flagged as a warning, not error,
///     to stay forward-compatible with schema evolution)
///
/// Known limitations (documented, not bugs):
///   - Does not validate `enum` constraints.
///   - Does not validate `minLength` / `maxLength` / `pattern` on strings.
///   - Does not validate `minimum` / `maximum` on numbers.
///   - Does not validate `items` schema recursively for arrays.
///   - Does not validate nested object schemas recursively.
///   - allOf / anyOf / oneOf / not are not supported.
///
/// Security contract:
///   - This validator checks that arguments conform to the declared schema.
///   - It does NOT evaluate or execute any argument values.
///   - It does NOT allow arguments to override permissions.
///   - Malformed JSON always produces a validation failure — it never crashes.
library;

import 'dart:convert';

import 'package:chattybot/providers/ai_provider.dart' show ToolDefinition;

/// Result of argument validation.
class ValidationResult {
  /// True when all required constraints passed.
  final bool isValid;

  /// Failure reason in plain language. Empty when [isValid] is true.
  final String reason;

  /// Non-fatal warnings (unknown properties, etc.).
  final List<String> warnings;

  const ValidationResult._({
    required this.isValid,
    this.reason = '',
    this.warnings = const [],
  });

  factory ValidationResult.ok({List<String>? warnings}) => ValidationResult._(
        isValid: true,
        warnings: warnings ?? const [],
      );

  factory ValidationResult.fail(String reason, {List<String>? warnings}) =>
      ValidationResult._(
        isValid: false,
        reason: reason,
        warnings: warnings ?? const [],
      );

  @override
  String toString() =>
      isValid ? 'ValidationResult(ok)' : 'ValidationResult(fail: $reason)';
}

/// Validates [argumentsJson] against [definition.parameters].
///
/// Always returns a [ValidationResult] — never throws.
class ToolArgumentValidator {
  const ToolArgumentValidator._();

  /// Main entry point. Validates the raw JSON string from a model against
  /// the tool's parameter schema.
  static ValidationResult validate(
    ToolDefinition definition,
    String argumentsJson,
  ) {
    // ── 1. Parse JSON ─────────────────────────────────────────────────────
    Map<String, dynamic> args;
    try {
      final decoded = jsonDecode(argumentsJson);
      if (decoded is! Map<String, dynamic>) {
        return ValidationResult.fail(
          'Arguments must be a JSON object, got ${decoded.runtimeType}.',
        );
      }
      args = decoded;
    } catch (e) {
      return ValidationResult.fail('Malformed JSON arguments: $e');
    }

    return validateParsed(definition, args);
  }

  /// Validates already-parsed arguments. Useful when the caller has already
  /// done JSON parsing.
  static ValidationResult validateParsed(
    ToolDefinition definition,
    Map<String, dynamic> args,
  ) {
    final schema = definition.parameters;
    final warnings = <String>[];

    // ── 2. Extract schema shape ───────────────────────────────────────────
    final properties =
        (schema['properties'] as Map?)?.cast<String, dynamic>() ?? {};
    final required =
        (schema['required'] as List?)?.cast<String>() ?? <String>[];
    final additionalProperties = schema['additionalProperties'];
    final strictAdditional = additionalProperties == false;

    // ── 3. Required fields ────────────────────────────────────────────────
    for (final key in required) {
      if (!args.containsKey(key) || args[key] == null) {
        return ValidationResult.fail(
          'Required parameter "$key" is missing or null.',
          warnings: warnings,
        );
      }
    }

    // ── 4. Type checking for declared properties ──────────────────────────
    for (final entry in properties.entries) {
      final key = entry.key;
      final propSchema = entry.value as Map<String, dynamic>? ?? {};
      final value = args[key];

      // Skip absent optional fields.
      if (!args.containsKey(key)) continue;

      final typeResult = _checkType(key, value, propSchema);
      if (!typeResult.isValid) return typeResult;
    }

    // ── 5. Unknown properties ─────────────────────────────────────────────
    if (strictAdditional) {
      for (final key in args.keys) {
        if (!properties.containsKey(key)) {
          return ValidationResult.fail(
            'Unknown parameter "$key" is not allowed by the schema.',
            warnings: warnings,
          );
        }
      }
    } else {
      for (final key in args.keys) {
        if (!properties.containsKey(key)) {
          warnings.add(
            'Unknown parameter "$key" not declared in schema. '
            'Passing it through but it may be ignored by the tool.',
          );
        }
      }
    }

    return ValidationResult.ok(warnings: warnings.isEmpty ? null : warnings);
  }

  // ── Type checking ─────────────────────────────────────────────────────────

  static ValidationResult _checkType(
    String key,
    dynamic value,
    Map<String, dynamic> propSchema,
  ) {
    final declared = propSchema['type'] as String?;
    if (declared == null) return ValidationResult.ok();

    switch (declared) {
      case 'string':
        if (value is! String) {
          return ValidationResult.fail(
            'Parameter "$key" must be a string, got ${_typeName(value)}.',
          );
        }
      case 'number':
        if (value is! num) {
          return ValidationResult.fail(
            'Parameter "$key" must be a number, got ${_typeName(value)}.',
          );
        }
      case 'integer':
        if (value is! int && !(value is num && value == value.truncate())) {
          return ValidationResult.fail(
            'Parameter "$key" must be an integer, got ${_typeName(value)}.',
          );
        }
      case 'boolean':
        if (value is! bool) {
          return ValidationResult.fail(
            'Parameter "$key" must be a boolean, got ${_typeName(value)}.',
          );
        }
      case 'array':
        if (value is! List) {
          return ValidationResult.fail(
            'Parameter "$key" must be an array, got ${_typeName(value)}.',
          );
        }
      case 'object':
        if (value is! Map) {
          return ValidationResult.fail(
            'Parameter "$key" must be an object, got ${_typeName(value)}.',
          );
        }
      case 'null':
        if (value != null) {
          return ValidationResult.fail(
            'Parameter "$key" must be null, got ${_typeName(value)}.',
          );
        }
    }

    return ValidationResult.ok();
  }

  static String _typeName(dynamic value) {
    if (value == null) return 'null';
    if (value is String) return 'string';
    if (value is bool) return 'boolean';
    if (value is int) return 'integer';
    if (value is double) return 'number';
    if (value is List) return 'array';
    if (value is Map) return 'object';
    return value.runtimeType.toString();
  }
}
