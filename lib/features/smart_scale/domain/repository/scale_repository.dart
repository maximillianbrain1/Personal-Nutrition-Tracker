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

  Future<void> loadSelection();
  Future<void> startScanning();
  Future<void> stopScanning();
  Future<void> connect(SmartScaleDevice device);
  Future<void> connectSelected();
  Future<void> setFoodProfile(ScaleFoodProfile profile);
  Future<void> clearFoodProfile();
  Future<void> disconnect();
  Future<void> forget();
}
