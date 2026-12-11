import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/smart_scale_device.dart';

enum ScaleConnectionStatus {
  idle,
  scanning,
  connecting,
  connected,
  disconnected,
  permissionDenied,
  bluetoothOff,
  error,
}

abstract class ScaleRepository {
  Stream<ScaleReading> get readings;
  Stream<ScaleConnectionStatus> get connectionStatus;
  Stream<List<SmartScaleDevice>> get discoveredDevices;

  ScaleConnectionStatus get currentStatus;
  SmartScaleDevice? get selectedDevice;
  ScaleReading? get latestReading;

  Future<void> loadSelection();
  Future<void> startScanning();
  Future<void> stopScanning();
  Future<void> connect(SmartScaleDevice device);
  Future<void> connectSelected();
  Future<void> setFoodProfile(ScaleFoodProfile profile);
  Future<void> clearFoodProfile();

  /// Holds an active screen lease so switching between ingredients keeps the
  /// BLE session alive instead of tearing down and re-handshaking on each food.
  void acquireSession();

  /// Releases an active screen lease, optionally clearing any on-scale food
  /// display immediately while keeping the transport warm until idle expiry.
  Future<void> releaseSession({bool clearFoodDisplay = true});

  Future<void> disconnect();
  Future<void> forget();
}
