part of 'smart_scale_bloc.dart';

class SmartScaleState extends Equatable {
  final ScaleConnectionStatus status;
  final SmartScaleDevice? selectedDevice;
  final List<SmartScaleDevice> devices;
  final ScaleReading? reading;
  final String? error;

  const SmartScaleState({
    this.status = ScaleConnectionStatus.idle,
    this.selectedDevice,
    this.devices = const [],
    this.reading,
    this.error,
  });

  SmartScaleState copyWith({
    ScaleConnectionStatus? status,
    SmartScaleDevice? selectedDevice,
    List<SmartScaleDevice>? devices,
    ScaleReading? reading,
    String? error,
    bool clearError = false,
    bool clearSelectedDevice = false,
  }) {
    return SmartScaleState(
      status: status ?? this.status,
      selectedDevice: clearSelectedDevice
          ? null
          : selectedDevice ?? this.selectedDevice,
      devices: devices ?? this.devices,
      reading: reading ?? this.reading,
      error: clearError ? null : error ?? this.error,
    );
  }

  @override
  List<Object?> get props => [status, selectedDevice, devices, reading, error];
}
