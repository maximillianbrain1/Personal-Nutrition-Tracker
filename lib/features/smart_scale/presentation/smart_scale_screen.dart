import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/smart_scale/data/scale_container_preset_store.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_container_preset.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class SmartScaleScreen extends StatefulWidget {
  const SmartScaleScreen({super.key});

  @override
  State<SmartScaleScreen> createState() => _SmartScaleScreenState();
}

class _SmartScaleScreenState extends State<SmartScaleScreen> {
  late final SmartScaleBloc _bloc;
  late final ScaleContainerPresetStore _presetStore;
  bool _reversePreview = false;

  @override
  void initState() {
    super.initState();
    _bloc = locator<SmartScaleBloc>()
      ..add(const InitializeSmartScaleEvent(connect: true));
    _presetStore = locator.isRegistered<ScaleContainerPresetStore>()
        ? locator<ScaleContainerPresetStore>()
        : ScaleContainerPresetStore();
    _presetStore.ensureLoaded();
  }

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BlocProvider.value(
      value: _bloc,
      child: Scaffold(
        backgroundColor: palette.canvas,
        appBar: AppBar(title: Text(S.of(context).smartScaleTitle)),
        body: ReadableContent(
          maxWidth: 720,
          child: BlocBuilder<SmartScaleBloc, SmartScaleState>(
            builder: (context, state) {
              return ListenableBuilder(
                listenable: _presetStore,
                builder: (context, _) => ListView(
                  padding: const EdgeInsets.all(Dimens.spacing16),
                  children: [
                    Text(
                      S.of(context).smartScaleDescription,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: palette.textMuted,
                      ),
                    ),
                    const SizedBox(height: Dimens.spacing8),
                    Text(
                      'Supports COSORI Nutrition Scale (with live on-scale macros), '
                      'Bluetooth GATT Weight Scales, Decent, Acaia, and BLE kitchen scales.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.textMuted,
                      ),
                    ),
                    const SizedBox(height: Dimens.spacing16),
                    if (state.selectedDevice != null) ...[
                      _buildDeviceCard(context, palette, state),
                      const SizedBox(height: Dimens.spacing16),
                      _buildLiveReadoutCard(context, palette, state),
                    ],
                    if (state.error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: Dimens.spacing12),
                        child: AppCard(
                          padding: const EdgeInsets.all(Dimens.spacing12),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              const SizedBox(width: Dimens.spacing12),
                              Expanded(
                                child: Text(
                                  state.error!,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ],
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
                    if (state.devices.isNotEmpty) ...[
                      const SizedBox(height: Dimens.spacing16),
                      for (final device in state.devices)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: Dimens.spacing8,
                          ),
                          child: Semantics(
                            identifier: 'smart-scale-device',
                            child: AppCard(
                              padding: EdgeInsets.zero,
                              child: ListTile(
                                leading: const Icon(Icons.bluetooth_rounded),
                                title: Text(
                                  device.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  [
                                    device.protocol.displayLabel,
                                    if (device.rssi != null)
                                      '${device.rssi} dBm',
                                  ].join(' · '),
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                ),
                                onTap: () =>
                                    _bloc.add(ConnectScaleEvent(device)),
                              ),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: Dimens.spacing16),
                    _buildActionButtons(context, state),
                    const SizedBox(height: Dimens.spacing24),
                    _buildContainersSection(context, palette, state.reading),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceCard(
    BuildContext context,
    AppPalette palette,
    SmartScaleState state,
  ) {
    final device = state.selectedDevice!;
    final connected = state.status == ScaleConnectionStatus.connected;
    final battery = state.reading?.batteryPercent;
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          Icons.scale_rounded,
          color: connected
              ? Theme.of(context).colorScheme.primary
              : palette.textMuted,
        ),
        title: Text(
          device.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            _statusLabel(context, state.status),
            device.protocol.displayLabel,
            if (battery != null) 'Battery $battery%',
          ].join(' · '),
        ),
        trailing: state.status == ScaleConnectionStatus.connecting
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : connected
            ? Icon(
                Icons.check_circle_rounded,
                color: Theme.of(context).colorScheme.primary,
              )
            : null,
      ),
    );
  }

  Widget _buildLiveReadoutCard(
    BuildContext context,
    AppPalette palette,
    SmartScaleState state,
  ) {
    final reading = state.reading;
    final activePreset = _presetStore.activePreset;
    final tareGrams = _presetStore.activeTareGrams;
    final captured = reading == null
        ? null
        : extractScaleQuantity(
            reading,
            reverseMode: _reversePreview,
            containerTareGrams: tareGrams,
          );
    final rawText = reading == null
        ? S.of(context).smartScaleWaiting
        : '${reading.value.toStringAsFixed(1)} ${_unitSymbol(reading.unit)}';

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Live Scale Readout',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: palette.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (reading != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: reading.stable
                        ? Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.14)
                        : palette.surfaceMuted,
                    borderRadius: Dimens.borderRadiusS,
                  ),
                  child: Text(
                    reading.stable ? 'Stable' : 'Settling…',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: reading.stable
                          ? Theme.of(context).colorScheme.primary
                          : palette.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Dimens.spacing12),
          Text(
            rawText,
            style: Theme.of(
              context,
            ).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (activePreset != null || _reversePreview) ...[
            const SizedBox(height: Dimens.spacing4),
            Text(
              captured == null
                  ? 'Net usable weight: —'
                  : 'Net usable: ${captured.formattedValue} ${captured.unitSymbol}'
                        '${captured.isReverseDelta ? ' (scooped out)' : ''}'
                        '${activePreset != null && !captured.isReverseDelta ? ' after −${activePreset.weightGrams.toStringAsFixed(0)} g (${activePreset.name})' : ''}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: Dimens.spacing12),
          Wrap(
            spacing: Dimens.spacing8,
            runSpacing: Dimens.spacing8,
            children: [
              Semantics(
                identifier: 'smart-scale-reverse-toggle',
                child: FilterChip(
                  label: const Text('Reverse weigh (scoop from jar/pot)'),
                  selected: _reversePreview,
                  onSelected: (v) => setState(() => _reversePreview = v),
                ),
              ),
              if (reading?.tared == true)
                const Chip(
                  avatar: Icon(Icons.exposure_zero_rounded, size: 16),
                  label: Text('Tared'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons(BuildContext context, SmartScaleState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
            child: OutlinedButton.icon(
              onPressed: () => _bloc.add(const ConnectSelectedScaleEvent()),
              icon: const Icon(Icons.sync_rounded),
              label: Text(S.of(context).smartScaleReconnectAction),
            ),
          ),
        ],
        if (state.selectedDevice != null &&
            state.status == ScaleConnectionStatus.connected) ...[
          const SizedBox(height: Dimens.spacing12),
          Semantics(
            identifier: 'smart-scale-disconnect',
            child: OutlinedButton(
              onPressed: () => _bloc.add(const DisconnectScaleEvent()),
              child: const Text('Disconnect'),
            ),
          ),
        ],
        if (state.selectedDevice != null) ...[
          const SizedBox(height: Dimens.spacing8),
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
  }

  Widget _buildContainersSection(
    BuildContext context,
    AppPalette palette,
    ScaleReading? reading,
  ) {
    final presets = _presetStore.presets;
    final activeId = _presetStore.selectedId;
    final canCaptureScale =
        reading != null &&
        reading.stable &&
        reading.unit == ScaleUnit.grams &&
        reading.value > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Saved Pots & Containers (Tare Presets)',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Semantics(
              identifier: 'smart-scale-add-container',
              child: TextButton.icon(
                onPressed: () => _showAddContainerDialog(
                  context,
                  initialGrams: canCaptureScale ? reading.value : null,
                ),
                icon: const Icon(Icons.add_rounded),
                label: Text(canCaptureScale ? 'Save scale weight' : 'Add'),
              ),
            ),
          ],
        ),
        Text(
          'Select an empty pot or bowl to automatically subtract its weight '
          'when weighing cooked batch yields or portions.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: palette.textMuted),
        ),
        const SizedBox(height: Dimens.spacing12),
        AppCard(
          padding: EdgeInsets.zero,
          child: RadioGroup<String?>(
            groupValue: activeId,
            onChanged: (v) => _presetStore.selectPreset(v),
            child: Column(
              children: [
                Semantics(
                  identifier: 'smart-scale-container-none',
                  child: const RadioListTile<String?>(
                    value: null,
                    title: Text('No container offset (0 g)'),
                  ),
                ),
                for (final preset in presets) ...[
                  const Divider(height: 1),
                  Semantics(
                    identifier: 'smart-scale-container-${preset.id}',
                    child: ListTile(
                      leading: Radio<String?>(value: preset.id),
                      title: Text(
                        preset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${preset.weightGrams.toStringAsFixed(0)} g',
                      ),
                      onTap: () => _presetStore.selectPreset(preset.id),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Edit',
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: () => _showAddContainerDialog(
                              context,
                              existing: preset,
                            ),
                          ),
                          IconButton(
                            tooltip: S.of(context).dialogDeleteLabel,
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () =>
                                _presetStore.deletePreset(preset.id),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showAddContainerDialog(
    BuildContext context, {
    ScaleContainerPreset? existing,
    double? initialGrams,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final weightCtrl = TextEditingController(
      text: existing != null
          ? existing.weightGrams.toStringAsFixed(1).replaceFirst('.0', '')
          : initialGrams != null
          ? initialGrams.toStringAsFixed(1).replaceFirst('.0', '')
          : '',
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existing == null ? 'Save Container Tare' : 'Edit Container'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              identifier: 'container-preset-name',
              child: TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Container name (e.g. Dutch oven)',
                ),
              ),
            ),
            const SizedBox(height: Dimens.spacing12),
            Semantics(
              identifier: 'container-preset-weight',
              child: TextField(
                controller: weightCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(r'^\d+([.,]\d{0,1})?$'),
                  ),
                ],
                decoration: const InputDecoration(
                  labelText: 'Empty weight (g)',
                  suffixText: 'g',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(S.of(dialogContext).dialogCancelLabel),
          ),
          Semantics(
            identifier: 'container-preset-save',
            child: FilledButton(
              onPressed: () async {
                final weight = double.tryParse(
                  weightCtrl.text.replaceAll(',', '.'),
                );
                if (nameCtrl.text.trim().isEmpty ||
                    weight == null ||
                    weight <= 0) {
                  return;
                }
                await _presetStore.savePreset(
                  id: existing?.id,
                  name: nameCtrl.text,
                  weightGrams: weight,
                );
                if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              },
              child: Text(S.of(dialogContext).buttonSaveLabel),
            ),
          ),
        ],
      ),
    );
  }

  String _unitSymbol(ScaleUnit unit) => switch (unit) {
    ScaleUnit.grams => 'g',
    ScaleUnit.millilitres => 'ml',
    ScaleUnit.fluidOunces => 'fl oz',
  };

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
