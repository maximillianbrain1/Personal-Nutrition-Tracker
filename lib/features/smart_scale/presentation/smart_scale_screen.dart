import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class SmartScaleScreen extends StatefulWidget {
  const SmartScaleScreen({super.key});

  @override
  State<SmartScaleScreen> createState() => _SmartScaleScreenState();
}

class _SmartScaleScreenState extends State<SmartScaleScreen> {
  late final SmartScaleBloc _bloc;

  @override
  void initState() {
    super.initState();
    _bloc = locator<SmartScaleBloc>()..add(const InitializeSmartScaleEvent());
  }

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _bloc,
      child: Scaffold(
        appBar: AppBar(title: Text(S.of(context).smartScaleTitle)),
        body: ReadableContent(
          maxWidth: 720,
          child: BlocBuilder<SmartScaleBloc, SmartScaleState>(
            builder: (context, state) {
              return ListView(
                padding: const EdgeInsets.all(Dimens.spacing16),
                children: [
                  Text(S.of(context).smartScaleDescription),
                  const SizedBox(height: Dimens.spacing20),
                  if (state.selectedDevice != null)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.scale_rounded,
                          color: state.status == ScaleConnectionStatus.connected
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        title: Text(state.selectedDevice!.name),
                        subtitle: Text(_statusLabel(context, state.status)),
                        trailing:
                            state.status == ScaleConnectionStatus.connecting
                            ? const SizedBox.square(
                                dimension: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : null,
                      ),
                    ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: Dimens.spacing12),
                      child: Text(
                        state.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (state.devices.isEmpty &&
                      state.status == ScaleConnectionStatus.scanning)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: Dimens.spacing24,
                      ),
                      child: Column(
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: Dimens.spacing12),
                          Text(
                            S.of(context).smartScaleWakeHint,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  for (final device in state.devices)
                    Semantics(
                      identifier: 'smart-scale-device',
                      child: Card(
                        child: ListTile(
                          leading: const Icon(Icons.bluetooth_rounded),
                          title: Text(
                            device.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: device.rssi == null
                              ? null
                              : Text('${device.rssi} dBm'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _bloc.add(ConnectScaleEvent(device)),
                        ),
                      ),
                    ),
                  const SizedBox(height: Dimens.spacing16),
                  if (state.status != ScaleConnectionStatus.scanning)
                    Semantics(
                      identifier: 'smart-scale-scan',
                      child: FilledButton.icon(
                        onPressed: () => _bloc.add(const ScanForScalesEvent()),
                        icon: const Icon(Icons.bluetooth_searching_rounded),
                        label: Text(S.of(context).smartScaleScanAction),
                      ),
                    ),
                  if (state.selectedDevice != null &&
                      state.status != ScaleConnectionStatus.connected) ...[
                    const SizedBox(height: Dimens.spacing12),
                    Semantics(
                      identifier: 'smart-scale-reconnect',
                      child: OutlinedButton(
                        onPressed: () =>
                            _bloc.add(const ConnectSelectedScaleEvent()),
                        child: Text(S.of(context).smartScaleReconnectAction),
                      ),
                    ),
                  ],
                  if (state.selectedDevice != null) ...[
                    const SizedBox(height: Dimens.spacing12),
                    Semantics(
                      identifier: 'smart-scale-forget',
                      child: TextButton(
                        onPressed: () => _bloc.add(const ForgetScaleEvent()),
                        child: Text(S.of(context).smartScaleForgetAction),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _statusLabel(BuildContext context, ScaleConnectionStatus status) =>
      switch (status) {
        ScaleConnectionStatus.connected => S.of(context).smartScaleConnected,
        ScaleConnectionStatus.connecting => S.of(context).smartScaleConnecting,
        ScaleConnectionStatus.scanning => S.of(context).smartScaleScanning,
        ScaleConnectionStatus.permissionDenied =>
          S.of(context).smartScalePermissionDenied,
        ScaleConnectionStatus.bluetoothOff =>
          S.of(context).smartScaleBluetoothOff,
        ScaleConnectionStatus.error => S.of(context).smartScaleError,
        _ => S.of(context).smartScaleDisconnected,
      };
}
