import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';

enum AppleIntelligenceAvailability {
  available,
  deviceNotEligible,
  notEnabled,
  modelNotReady,
  unsupported,
}

/// On-device only. This service never selects or calls an external provider.
class AppleIntelligenceService {
  static const channel = MethodChannel('breakscale/apple-intelligence');
  static const _enabledKey = 'AppleIntelligenceEnabled';
  final FlutterSecureStorage storage;
  final MethodChannel bridge;
  int _nextId = 0;

  AppleIntelligenceService({
    this.storage = SecureAppStorageProvider.secureAppStorage,
    this.bridge = channel,
  });

  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<bool> isEnabled() async =>
      _supported && await storage.read(key: _enabledKey) == 'true';

  Future<void> setEnabled(bool value) =>
      storage.write(key: _enabledKey, value: '$value');

  Future<AppleIntelligenceAvailability> availability() async {
    if (!_supported) return AppleIntelligenceAvailability.unsupported;
    try {
      final value = await bridge.invokeMethod<String>('availability');
      return AppleIntelligenceAvailability.values.firstWhere(
        (item) => item.name == value,
        orElse: () => AppleIntelligenceAvailability.unsupported,
      );
    } on PlatformException {
      return AppleIntelligenceAvailability.unsupported;
    } on MissingPluginException {
      return AppleIntelligenceAvailability.unsupported;
    }
  }

  Future<void> prewarm() async {
    if (!await isEnabled()) return;
    try {
      await bridge.invokeMethod<void>('prewarm');
    } on PlatformException {
      // Preparation is optional; generation checks availability again.
    } on MissingPluginException {
      // Older builds and other platforms retain ordinary entry.
    }
  }

  AppleIntelligenceRequest request(String task, String input) {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';
    final request = AppleIntelligenceRequest._(bridge, id);
    request.result = _generate(task, input, request);
    return request;
  }

  Future<Map<String, dynamic>> _generate(
    String task,
    String input,
    AppleIntelligenceRequest request,
  ) async {
    if (!await isEnabled() ||
        await availability() != AppleIntelligenceAvailability.available) {
      throw const AppleIntelligenceException('unavailable');
    }
    if (request.cancelled) {
      throw const AppleIntelligenceException('cancelled');
    }
    if (input.trim().isEmpty || input.length > 14000) {
      throw const AppleIntelligenceException('inputLimit');
    }
    try {
      final response = await bridge
          .invokeMapMethod<String, dynamic>('generate', {
            'id': request.id,
            'task': task,
            'input': input,
          })
          .timeout(const Duration(seconds: 45));
      if (request.cancelled) {
        throw const AppleIntelligenceException('cancelled');
      }
      if (response == null) {
        throw const AppleIntelligenceException('invalidResponse');
      }
      return response;
    } on TimeoutException {
      await request.cancel();
      throw const AppleIntelligenceException('timeout');
    } on PlatformException {
      throw const AppleIntelligenceException('generationFailed');
    } on MissingPluginException {
      throw const AppleIntelligenceException('unavailable');
    }
  }
}

class AppleIntelligenceRequest {
  final MethodChannel _bridge;
  final String id;
  bool cancelled = false;
  late final Future<Map<String, dynamic>> result;
  AppleIntelligenceRequest._(this._bridge, this.id);

  Future<void> cancel() async {
    cancelled = true;
    try {
      await _bridge.invokeMethod<void>('cancel', {'id': id});
    } on PlatformException {
      // The local cancellation flag still prevents accepting late results.
    } on MissingPluginException {
      // No native request exists on an unsupported build.
    }
  }
}

class AppleIntelligenceException implements Exception {
  final String reason;
  const AppleIntelligenceException(this.reason);
  @override
  String toString() => 'AppleIntelligenceException($reason)';
}
