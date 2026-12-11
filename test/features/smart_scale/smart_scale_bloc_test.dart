import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/smart_scale_device.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';

class _FakeScaleRepository implements ScaleRepository {
  final readingController = StreamController<ScaleReading>.broadcast();
  final statusController = StreamController<ScaleConnectionStatus>.broadcast();
  final devicesController =
      StreamController<List<SmartScaleDevice>>.broadcast();
  var connectCalls = 0;
  var disconnectCalls = 0;

  @override
  ScaleConnectionStatus currentStatus = ScaleConnectionStatus.idle;

  @override
  SmartScaleDevice? selectedDevice;

  @override
  ScaleReading? latestReading;

  @override
  void acquireSession() {}

  @override
  Future<void> releaseSession({bool clearFoodDisplay = true}) async {}

  @override
  Stream<ScaleReading> get readings => readingController.stream;

  @override
  Stream<ScaleConnectionStatus> get connectionStatus => statusController.stream;

  @override
  Stream<List<SmartScaleDevice>> get discoveredDevices =>
      devicesController.stream;

  @override
  Future<void> connect(SmartScaleDevice device) async {
    connectCalls++;
    selectedDevice = device;
    currentStatus = ScaleConnectionStatus.connected;
    statusController.add(currentStatus);
  }

  @override
  Future<void> connectSelected() async {
    connectCalls++;
    currentStatus = ScaleConnectionStatus.connected;
    statusController.add(currentStatus);
  }

  @override
  Future<void> setFoodProfile(ScaleFoodProfile profile) async {}

  @override
  Future<void> clearFoodProfile() async {}

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    currentStatus = ScaleConnectionStatus.disconnected;
    statusController.add(currentStatus);
  }

  @override
  Future<void> forget() async => selectedDevice = null;

  @override
  Future<void> loadSelection() async {}

  @override
  Future<void> startScanning() async {
    currentStatus = ScaleConnectionStatus.scanning;
    statusController.add(currentStatus);
  }

  @override
  Future<void> stopScanning() async {}
}

void main() {
  final device = SmartScaleDevice(
    id: 'platform-id',
    name: 'COSORI Nutrition Scale',
    addressBytes: Uint8List.fromList([1, 2, 3, 4, 5, 6]),
  );

  test('connects, receives a reading, and disconnects', () async {
    final repository = _FakeScaleRepository();
    final bloc = SmartScaleBloc(repository);
    addTearDown(bloc.close);

    bloc.add(ConnectScaleEvent(device));
    await bloc.stream.firstWhere(
      (state) => state.status == ScaleConnectionStatus.connected,
    );
    expect(repository.connectCalls, 1);
    expect(bloc.state.selectedDevice, device);

    final reading = ScaleReading(
      value: 83.4,
      unit: ScaleUnit.grams,
      stable: true,
      timestamp: DateTime.utc(2026),
    );
    repository.readingController.add(reading);
    await bloc.stream.firstWhere((state) => state.reading == reading);
    expect(bloc.state.reading, reading);

    bloc.add(const DisconnectScaleEvent());
    await bloc.stream.firstWhere(
      (state) => state.status == ScaleConnectionStatus.disconnected,
    );
    expect(repository.disconnectCalls, 1);
  });
}
