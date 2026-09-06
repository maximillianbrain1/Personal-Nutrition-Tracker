part of 'smart_scale_bloc.dart';

sealed class SmartScaleEvent extends Equatable {
  const SmartScaleEvent();

  @override
  List<Object?> get props => [];
}

class InitializeSmartScaleEvent extends SmartScaleEvent {
  final bool connect;

  const InitializeSmartScaleEvent({this.connect = false});

  @override
  List<Object?> get props => [connect];
}

class ScanForScalesEvent extends SmartScaleEvent {
  const ScanForScalesEvent();
}

class ConnectScaleEvent extends SmartScaleEvent {
  final SmartScaleDevice device;

  const ConnectScaleEvent(this.device);

  @override
  List<Object?> get props => [device];
}

class ConnectSelectedScaleEvent extends SmartScaleEvent {
  const ConnectSelectedScaleEvent();
}

class DisconnectScaleEvent extends SmartScaleEvent {
  const DisconnectScaleEvent();
}

class ForgetScaleEvent extends SmartScaleEvent {
  const ForgetScaleEvent();
}

class _ScaleStatusChanged extends SmartScaleEvent {
  final ScaleConnectionStatus status;

  const _ScaleStatusChanged(this.status);

  @override
  List<Object?> get props => [status];
}

class _ScalesDiscovered extends SmartScaleEvent {
  final List<SmartScaleDevice> devices;

  const _ScalesDiscovered(this.devices);

  @override
  List<Object?> get props => [devices];
}

class _ScaleReadingReceived extends SmartScaleEvent {
  final ScaleReading reading;

  const _ScaleReadingReceived(this.reading);

  @override
  List<Object?> get props => [reading];
}
