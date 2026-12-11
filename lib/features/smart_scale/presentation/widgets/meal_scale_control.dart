import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/smart_scale/data/scale_container_preset_store.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealScaleControl extends StatefulWidget {
  final bool active;
  final ValueChanged<bool> onActiveChanged;
  final void Function(ScaleCapturedQuantity captured)? onCapture;
  final bool reverseMode;
  final ValueChanged<bool>? onReverseModeChanged;

  const MealScaleControl({
    super.key,
    required this.active,
    required this.onActiveChanged,
    this.onCapture,
    this.reverseMode = false,
    this.onReverseModeChanged,
  });

  @override
  State<MealScaleControl> createState() => _MealScaleControlState();
}

class _MealScaleControlState extends State<MealScaleControl> {
  ScaleContainerPresetStore? _presetStore;

  @override
  void initState() {
    super.initState();
    if (locator.isRegistered<ScaleContainerPresetStore>()) {
      _presetStore = locator<ScaleContainerPresetStore>()..ensureLoaded();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SmartScaleBloc, SmartScaleState>(
      builder: (context, state) {
        if (state.selectedDevice == null) {
          return Padding(
            padding: const EdgeInsets.only(top: Dimens.spacing8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                identifier: 'meal-detail-pair-scale',
                child: TextButton.icon(
                  onPressed: () => Navigator.of(
                    context,
                  ).pushNamed(NavigationOptions.smartScaleRoute),
                  icon: const Icon(Icons.scale_outlined, size: 18),
                  label: Text(S.of(context).smartScaleTitle),
                ),
              ),
            ),
          );
        }
        final reading = state.reading;
        final connected = state.status == ScaleConnectionStatus.connected;
        final store = _presetStore;

        Widget content() {
          final tare = store?.activeTareGrams ?? 0.0;
          final activePreset = store?.activePreset;
          final captured = reading == null
              ? null
              : extractScaleQuantity(
                  reading,
                  reverseMode: widget.reverseMode,
                  containerTareGrams: tare,
                );
          return Container(
            margin: const EdgeInsets.only(top: Dimens.spacing12),
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing12,
              vertical: Dimens.spacing8,
            ),
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: Dimens.borderRadiusM,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.scale_rounded,
                      color: connected
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    const SizedBox(width: Dimens.spacing8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _readingLabel(context, reading, activePreset?.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            connected
                                ? '${S.of(context).smartScaleConnected}'
                                      '${reading?.batteryPercent != null ? ' · ${reading!.batteryPercent}%' : ''}'
                                : S.of(context).smartScaleConnecting,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (captured != null && widget.onCapture != null)
                      Padding(
                        padding: const EdgeInsets.only(right: Dimens.spacing4),
                        child: Semantics(
                          identifier: 'meal-detail-apply-scale',
                          child: FilledButton.tonal(
                            onPressed: () => widget.onCapture!(captured),
                            child: Text(
                              'Use ${captured.formattedValue} ${captured.unitSymbol}',
                            ),
                          ),
                        ),
                      ),
                    Semantics(
                      identifier: 'meal-detail-use-scale',
                      child: Tooltip(
                        message: 'Auto-apply stable weight',
                        child: Switch(
                          value: widget.active,
                          onChanged: widget.onActiveChanged,
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.onReverseModeChanged != null || store != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Dimens.spacing4),
                    child: Wrap(
                      spacing: Dimens.spacing8,
                      runSpacing: Dimens.spacing4,
                      children: [
                        if (widget.onReverseModeChanged != null)
                          Semantics(
                            identifier: 'meal-detail-reverse-scale',
                            child: FilterChip(
                              visualDensity: VisualDensity.compact,
                              label: const Text('Reverse (scoop out)'),
                              selected: widget.reverseMode,
                              onSelected: widget.onReverseModeChanged,
                            ),
                          ),
                        if (store != null && store.presets.isNotEmpty)
                          Semantics(
                            identifier: 'meal-detail-container-tare',
                            child: ActionChip(
                              visualDensity: VisualDensity.compact,
                              avatar: const Icon(
                                Icons.soup_kitchen_outlined,
                                size: 16,
                              ),
                              label: Text(
                                activePreset == null
                                    ? 'Container tare: Off'
                                    : '${activePreset.name} (−${activePreset.weightGrams.toStringAsFixed(0)}g)',
                              ),
                              onPressed: () => _pickContainer(context, store),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        }

        if (store == null) return content();
        return ListenableBuilder(
          listenable: store,
          builder: (context, _) => content(),
        );
      },
    );
  }

  Future<void> _pickContainer(
    BuildContext context,
    ScaleContainerPresetStore store,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.exposure_zero_rounded),
              title: const Text('No container offset (0 g)'),
              selected: store.selectedId == null,
              onTap: () {
                store.selectPreset(null);
                Navigator.of(sheetContext).pop();
              },
            ),
            for (final preset in store.presets)
              ListTile(
                leading: const Icon(Icons.soup_kitchen_outlined),
                title: Text(preset.name),
                subtitle: Text('${preset.weightGrams.toStringAsFixed(0)} g'),
                selected: store.selectedId == preset.id,
                onTap: () {
                  store.selectPreset(preset.id);
                  Navigator.of(sheetContext).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  String _readingLabel(
    BuildContext context,
    ScaleReading? reading,
    String? presetName,
  ) {
    if (reading == null) return S.of(context).smartScaleWaiting;
    final value = reading.value
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
    if (reading.unit == ScaleUnit.grams) {
      return S.of(context).smartScaleReading(value);
    }
    final symbol = reading.unit == ScaleUnit.millilitres ? 'ml' : 'fl oz';
    return '$value $symbol';
  }
}
