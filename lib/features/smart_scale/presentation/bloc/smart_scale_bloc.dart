import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/smart_scale_device.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';

part 'smart_scale_event.dart';
part 'smart_scale_state.dart';

class SmartScaleBloc extends Bloc<SmartScaleEvent, SmartScaleState> {
  final ScaleRepository _repository;
  final _log = Logger('SmartScaleBloc');
  late final StreamSubscription<ScaleConnectionStatus> _statusSubscription;
  late final StreamSubscription<List<SmartScaleDevice>> _devicesSubscription;
  late final StreamSubscription<ScaleReading> _readingSubscription;

  SmartScaleBloc(this._repository)
    : super(
        SmartScaleState(
          status: _repository.currentStatus,
          selectedDevice: _repository.selectedDevice,
          reading: _repository.latestReading,
        ),
      ) {
    on<InitializeSmartScaleEvent>(_initialize);
    on<ScanForScalesEvent>(
      (event, emit) => _run(emit, _repository.startScanning),
    );
    on<ConnectScaleEvent>(
      (event, emit) => _run(emit, () => _repository.connect(event.device)),
    );
    on<ConnectSelectedScaleEvent>(
      (event, emit) => _run(emit, _repository.connectSelected),
    );
    on<DisconnectScaleEvent>(
      (event, emit) => _run(emit, _repository.disconnect),
    );
    on<ForgetScaleEvent>((event, emit) => _run(emit, _repository.forget));
    on<_ScaleStatusChanged>((event, emit) {
      emit(
        state.copyWith(
          status: event.status,
          selectedDevice: _repository.selectedDevice,
          clearError: event.status != ScaleConnectionStatus.error,
        ),
      );
    });
    on<_ScalesDiscovered>(
      (event, emit) => emit(state.copyWith(devices: event.devices)),
    );
    on<_ScaleReadingReceived>(
      (event, emit) => emit(state.copyWith(reading: event.reading)),
    );

    _statusSubscription = _repository.connectionStatus.listen(
      (status) => add(_ScaleStatusChanged(status)),
    );
    _devicesSubscription = _repository.discoveredDevices.listen(
      (devices) => add(_ScalesDiscovered(devices)),
    );
    _readingSubscription = _repository.readings.listen(
      (reading) => add(_ScaleReadingReceived(reading)),
    );
  }

  Future<void> _initialize(
    InitializeSmartScaleEvent event,
    Emitter<SmartScaleState> emit,
  ) async {
    await _repository.loadSelection();
    emit(
      state.copyWith(
        selectedDevice: _repository.selectedDevice,
        reading: _repository.latestReading,
      ),
    );
    if (event.connect && _repository.selectedDevice != null) {
      await _run(emit, _repository.connectSelected);
    }
  }

  Future<void> _run(
    Emitter<SmartScaleState> emit,
    Future<void> Function() action,
  ) async {
    try {
      await action();
      emit(
        state.copyWith(
          selectedDevice: _repository.selectedDevice,
          clearSelectedDevice: _repository.selectedDevice == null,
          clearError: true,
        ),
      );
    } on Object catch (error, stackTrace) {
      _log.warning('SmartScale action failed', error, stackTrace);
      emit(state.copyWith(error: _friendlyErrorMessage(error)));
    }
  }

  static String _friendlyErrorMessage(Object error) {
    if (error is TimeoutException) {
      return 'Scale timed out. Wake the scale and keep your phone nearby.';
    }
    if (error is FormatException) {
      return error.message.isNotEmpty
          ? error.message
          : 'Could not verify the Bluetooth scale connection.';
    }
    if (error is PlatformException) {
      final msg = (error.message ?? '').trim();
      if (msg.toLowerCase().contains('permission') ||
          msg.toLowerCase().contains('denied')) {
        return 'Bluetooth permission was not granted.';
      }
      if (msg.toLowerCase().contains('timeout') ||
          msg.toLowerCase().contains('disconnected')) {
        return 'Scale disconnected. Tap Reconnect after waking the scale.';
      }
      return 'Could not connect to the Bluetooth scale.';
    }
    return 'Could not complete the Bluetooth scale request.';
  }

  @override
  Future<void> close() async {
    await _statusSubscription.cancel();
    await _devicesSubscription.cancel();
    await _readingSubscription.cancel();
    return super.close();
  }
}
