import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_container_preset.dart';

class ScaleContainerPresetStore extends ChangeNotifier {
  static const storageKey = 'BreakscaleContainerPresets';
  static const selectedKey = 'BreakscaleActiveContainerId';

  static const defaultPresets = <ScaleContainerPreset>[
    ScaleContainerPreset(
      id: 'preset-dutch-oven',
      name: 'Dutch oven',
      weightGrams: 2410,
    ),
    ScaleContainerPreset(
      id: 'preset-glass-dish',
      name: 'Glass baking dish (2L)',
      weightGrams: 1150,
    ),
    ScaleContainerPreset(
      id: 'preset-mixing-bowl',
      name: 'Steel mixing bowl',
      weightGrams: 320,
    ),
  ];

  final FlutterSecureStorage _storage;
  List<ScaleContainerPreset> _presets = const [];
  String? _selectedId;
  bool _loaded = false;

  ScaleContainerPresetStore({FlutterSecureStorage? storage})
    : _storage = storage ?? SecureAppStorageProvider.secureAppStorage;

  List<ScaleContainerPreset> get presets => List.unmodifiable(_presets);
  String? get selectedId => _selectedId;

  ScaleContainerPreset? get activePreset {
    final id = _selectedId;
    if (id == null) return null;
    for (final preset in _presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  double get activeTareGrams => activePreset?.weightGrams ?? 0;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await load();
  }

  Future<void> load() async {
    _loaded = true;
    final raw = await _storage.read(key: storageKey);
    _selectedId = await _storage.read(key: selectedKey);
    if (raw == null) {
      _presets = List<ScaleContainerPreset>.of(defaultPresets);
      await _persist();
      notifyListeners();
      return;
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      _presets = decoded
          .map(
            (e) =>
                ScaleContainerPreset.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    } on Object {
      _presets = List<ScaleContainerPreset>.of(defaultPresets);
      await _persist();
    }
    if (_selectedId != null && !_presets.any((p) => p.id == _selectedId)) {
      _selectedId = null;
    }
    notifyListeners();
  }

  Future<void> selectPreset(String? id) async {
    await ensureLoaded();
    final valid = id != null && _presets.any((p) => p.id == id) ? id : null;
    _selectedId = valid;
    if (valid == null) {
      await _storage.delete(key: selectedKey);
    } else {
      await _storage.write(key: selectedKey, value: valid);
    }
    notifyListeners();
  }

  Future<ScaleContainerPreset> savePreset({
    required String name,
    required double weightGrams,
    String? id,
  }) async {
    await ensureLoaded();
    final trimmed = name.trim();
    if (trimmed.isEmpty || !weightGrams.isFinite || weightGrams <= 0) {
      throw const FormatException('Container name and positive weight required');
    }
    final preset = ScaleContainerPreset(
      id: id ?? 'container-${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      weightGrams: double.parse(weightGrams.toStringAsFixed(1)),
    );
    final next = <ScaleContainerPreset>[];
    var replaced = false;
    for (final existing in _presets) {
      if (existing.id == preset.id) {
        next.add(preset);
        replaced = true;
      } else {
        next.add(existing);
      }
    }
    if (!replaced) next.add(preset);
    _presets = next;
    await _persist();
    notifyListeners();
    return preset;
  }

  Future<void> deletePreset(String id) async {
    await ensureLoaded();
    _presets = _presets.where((p) => p.id != id).toList();
    if (_selectedId == id) {
      _selectedId = null;
      await _storage.delete(key: selectedKey);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    await _storage.write(
      key: storageKey,
      value: jsonEncode(_presets.map((p) => p.toJson()).toList()),
    );
  }
}
