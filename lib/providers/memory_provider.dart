import 'package:flutter/foundation.dart';

import '../models/memory.dart';
import '../services/memory_service.dart';

/// State management for the Memory feature.
///
/// Follows the existing ChangeNotifier pattern.
///
/// Responsibilities:
///   - Load / display all memories
///   - Create, edit, enable/disable, delete individual memories
///   - Clear all memories
///   - Load and toggle the global memory enabled setting
class MemoryProvider extends ChangeNotifier {
  final _svc = MemoryService.instance;

  List<Memory> _memories = [];
  bool _globalEnabled = true;
  bool _isLoading = false;
  bool _isSaving = false;
  String? _errorMessage;

  List<Memory> get memories => List.unmodifiable(_memories);
  List<Memory> get enabledMemories =>
      _memories.where((m) => m.isEnabled).toList();
  bool get globalEnabled => _globalEnabled;
  bool get isLoading => _isLoading;
  bool get isSaving => _isSaving;
  String? get errorMessage => _errorMessage;
  int get totalCount => _memories.length;
  int get enabledCount => _memories.where((m) => m.isEnabled).length;

  // ══════════════════════════════════════════════════════════════════════════
  // LOAD
  // ══════════════════════════════════════════════════════════════════════════

  /// Loads all memories and the global enabled setting.
  Future<void> load() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        _svc.getAllMemories(),
        _svc.isMemoryGloballyEnabled(),
      ]);
      _memories = results[0] as List<Memory>;
      _globalEnabled = results[1] as bool;
    } catch (e) {
      _errorMessage = 'Failed to load memories: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // GLOBAL SETTING
  // ══════════════════════════════════════════════════════════════════════════

  /// Toggles the global memory injection setting.
  Future<void> setGlobalEnabled(bool enabled) async {
    try {
      await _svc.setMemoryGloballyEnabled(enabled);
      _globalEnabled = enabled;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to update setting: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a new memory entry.
  ///
  /// Returns the created memory, or null on validation failure.
  Future<Memory?> createMemory({
    required String content,
    MemorySource source = MemorySource.userSaved,
  }) async {
    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final memory = await _svc.createMemory(content: content, source: source);
      _memories = [memory, ..._memories]; // newest first
      _isSaving = false;
      notifyListeners();
      return memory;
    } on MemoryValidationError catch (e) {
      _isSaving = false;
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _isSaving = false;
      _errorMessage = 'Failed to save memory: $e';
      notifyListeners();
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // UPDATE
  // ══════════════════════════════════════════════════════════════════════════

  /// Updates the content of an existing memory.
  Future<bool> updateContent(String id, String newContent) async {
    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updated = await _svc.updateContent(id, newContent);
      _memories = _memories.map((m) => m.id == id ? updated : m).toList();
      _isSaving = false;
      notifyListeners();
      return true;
    } on MemoryValidationError catch (e) {
      _isSaving = false;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _isSaving = false;
      _errorMessage = 'Failed to update memory: $e';
      notifyListeners();
      return false;
    }
  }

  /// Enables or disables an individual memory entry.
  Future<void> setEnabled(String id, {required bool enabled}) async {
    try {
      final updated = await _svc.setEnabled(id, enabled: enabled);
      _memories = _memories.map((m) => m.id == id ? updated : m).toList();
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to update memory: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE
  // ══════════════════════════════════════════════════════════════════════════

  /// Permanently deletes a single memory entry.
  Future<void> deleteMemory(String id) async {
    try {
      await _svc.deleteMemory(id);
      _memories = _memories.where((m) => m.id != id).toList();
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to delete memory: $e';
      notifyListeners();
    }
  }

  /// Permanently deletes ALL memories.
  ///
  /// The UI must confirm before calling this.
  Future<void> clearAllMemories() async {
    _isSaving = true;
    notifyListeners();

    try {
      await _svc.clearAllMemories();
      _memories = [];
    } catch (e) {
      _errorMessage = 'Failed to clear memories: $e';
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
