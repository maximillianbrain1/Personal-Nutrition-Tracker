import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealScaleControl extends StatelessWidget {
  final bool active;
  final ValueChanged<bool> onActiveChanged;

  const MealScaleControl({
    super.key,
    required this.active,
    required this.onActiveChanged,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SmartScaleBloc, SmartScaleState>(
      builder: (context, state) {
        if (state.selectedDevice == null) return const SizedBox.shrink();
        final reading = state.reading;
        final connected = state.status == ScaleConnectionStatus.connected;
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
          child: Row(
            children: [
              Icon(
                Icons.scale_rounded,
                color: connected ? Theme.of(context).colorScheme.primary : null,
              ),
              const SizedBox(width: Dimens.spacing8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _readingLabel(context, reading),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      connected
                          ? S.of(context).smartScaleConnected
                          : S.of(context).smartScaleConnecting,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Semantics(
                identifier: 'meal-detail-use-scale',
                child: Switch(value: active, onChanged: onActiveChanged),
              ),
            ],
          ),
        );
      },
    );
  }

  String _readingLabel(BuildContext context, ScaleReading? reading) {
    if (reading == null) return S.of(context).smartScaleWaiting;
    if (reading.unit != ScaleUnit.grams) {
      return S.of(context).smartScaleUseGrams;
    }
    final value = reading.value
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
    return S.of(context).smartScaleReading(value);
  }
}
