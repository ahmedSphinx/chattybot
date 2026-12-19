import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/memory.dart';
import 'database_service.dart';

/// Service for managing persistent user Memory entries.
///
/// Responsibilities:
///   - Create / read / update / delete individual memories
///   - Enable / disable individual memories
///   - Bulk-clear all memories
///   - Persist the global memory-enabled setting via SharedPreferences
///
/// Security:
///   - Memory content is bounded to [MemoryLimits.maxContentLength]
///   - Disabled memories are excluded from context injection
///   - Deleted memories are permanently removed from the DB
///   - Memory cannot grant Tool Engine permissions
///   - Memory creation is never automatic — always explicit or confirmed
class MemoryService {
  MemoryService._();
  static final MemoryService instance = MemoryService._();

  final _uuid = const Uuid();
  final _db = DatabaseService.instance;

  static const String _keyMemoryEnabled = 'memory_global_enabled';

  // ══════════════════════════════════════════════════════════════════════════
  // GLOBAL SETTING
  // ══════════════════════════════════════════════════════════════════════════

  /// Returns whether memory injection is globally enabled.
  ///
  /// When false: no memory is injected into any request, regardless of
  /// individual [Memory.isEnabled] flags. Existing entries are preserved.
  Future<bool> isMemoryGloballyEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    // Default: enabled.
    return prefs.getBool(_keyMemoryEnabled) ?? true;
  }

  /// Sets the global memory-enabled flag.
  Future<void> setMemoryGloballyEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyMemoryEnabled, enabled);
    debugPrint('MemoryService: global memory enabled = $enabled');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a new memory entry.
  ///
  /// Memory is only created explicitly — never automatically from chat logs.
  ///
  /// Throws [MemoryValidationError] if:
  ///   - content is empty
  ///   - content exceeds [MemoryLimits.maxContentLength]
  ///   - total enabled memory count would exceed [MemoryLimits.maxEnabledMemories]
  Future<Memory> createMemory({
    required String content,
    MemorySource source = MemorySource.userSaved,
  }) async {
    final sanitized = _validateContent(content);

    // Enforce max enabled memory count.
    final enabledCount = await _db.getEnabledMemoryCount();
    if (enabledCount >= MemoryLimits.maxEnabledMemories) {
      throw MemoryValidationError(
        'Maximum of ${MemoryLimits.maxEnabledMemories} memories reached. '
        'Delete or disable existing memories before adding new ones.',
      );
    }

    final now = DateTime.now().toUtc();
    final memory = Memory(
      id: _uuid.v4(),
      content: sanitized,
      source: source,
      createdAt: now,
      updatedAt: now,
      isEnabled: true,
    );

    await _db.insertMemory(memory.toDb());
    debugPrint('MemoryService: created memory ${memory.id} (${memory.source.name})');
    return memory;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // READ
  // ══════════════════════════════════════════════════════════════════════════

  /// Returns all memories (enabled and disabled), newest first.
  Future<List<Memory>> getAllMemories() async {
    final rows = await _db.getAllMemories();
    return rows.map(Memory.fromDb).toList();
  }

  /// Returns only enabled memories for context injection.
  ///
  /// Does NOT check the global enabled setting — callers must check
  /// [isMemoryGloballyEnabled] before injecting.
  Future<List<Memory>> getEnabledMemories() async {
    final rows = await _db.getEnabledMemories();
    return rows.map(Memory.fromDb).toList();
  }

  /// Returns the count of all memories.
  Future<int> getTotalCount() => _db.getMemoryCount();

  // ══════════════════════════════════════════════════════════════════════════
  // UPDATE
  // ══════════════════════════════════════════════════════════════════════════

  /// Updates the content of an existing memory.
  ///
  /// Throws [MemoryValidationError] on invalid content.
  Future<Memory> updateContent(String id, String newContent) async {
    final sanitized = _validateContent(newContent);
    final row = await _db.getMemory(id);
    if (row == null) throw ArgumentError('Memory $id not found');

    final existing = Memory.fromDb(row);
    final updated = existing.copyWith(
      content: sanitized,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.updateMemory(updated.toDb());
    return updated;
  }

  /// Enables or disables an individual memory.
  Future<Memory> setEnabled(String id, {required bool enabled}) async {
    final row = await _db.getMemory(id);
    if (row == null) throw ArgumentError('Memory $id not found');

    final existing = Memory.fromDb(row);
    final updated = existing.copyWith(
      isEnabled: enabled,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.updateMemory(updated.toDb());
    debugPrint('MemoryService: memory $id enabled=$enabled');
    return updated;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE
  // ══════════════════════════════════════════════════════════════════════════

  /// Permanently deletes a single memory.
  ///
  /// After deletion, this memory will never appear in context injection.
  Future<void> deleteMemory(String id) async {
    await _db.deleteMemory(id);
    debugPrint('MemoryService: deleted memory $id');
  }

  /// Permanently deletes ALL memories.
  ///
  /// This operation cannot be undone. The UI must confirm before calling.
  Future<void> clearAllMemories() async {
    await _db.deleteAllMemories();
    debugPrint('MemoryService: cleared all memories');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VALIDATION
  // ══════════════════════════════════════════════════════════════════════════

  String _validateContent(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      throw MemoryValidationError('Memory content cannot be empty');
    }
    if (trimmed.length > MemoryLimits.maxContentLength) {
      throw MemoryValidationError(
        'Memory content exceeds ${MemoryLimits.maxContentLength} characters. '
        'Keep memories concise.',
      );
    }
    return trimmed;
  }
}

/// Thrown when memory data fails validation.
class MemoryValidationError implements Exception {
  final String message;
  const MemoryValidationError(this.message);

  @override
  String toString() => 'MemoryValidationError: $message';
}
