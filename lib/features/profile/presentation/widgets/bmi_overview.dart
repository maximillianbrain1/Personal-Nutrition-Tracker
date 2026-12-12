import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_info_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class BMIOverview extends StatelessWidget {
  final double bmiValue;
  final UserNutritionalStatus nutritionalStatus;

  const BMIOverview({
    super.key,
    required this.bmiValue,
    required this.nutritionalStatus,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final ringColor = _ringColor(context, palette);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(Dimens.spacing20),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: Dimens.borderRadiusL,
        border: Border.all(color: palette.border, width: Dimens.hairline),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 0,
            offset: const Offset(Dimens.shadowOffset, Dimens.shadowOffset),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing20,
              vertical: Dimens.spacing16,
            ),
            decoration: BoxDecoration(
              color: ringColor.withValues(alpha: isDark ? 0.24 : 0.18),
              borderRadius: Dimens.borderRadiusM,
              border: Border.all(color: palette.border, width: Dimens.hairline),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${bmiValue.roundToPrecision(1)}',
                  style: text.displaySmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: palette.textStrong,
                  ),
                ),
                Text(
                  S.of(context).bmiLabel.toUpperCase(),
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: palette.textStrong,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Dimens.spacing16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AutoSizeText(
                        nutritionalStatus.getName(context),
                        maxLines: 1,
                        minFontSize: 13,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: palette.textStrong,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: Dimens.borderRadiusS,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BmiInfoScreen(),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(Dimens.spacing4),
                        child: Icon(
                          Icons.help_outline_rounded,
                          size: 20,
                          color: palette.textStrong,
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: Dimens.borderRadiusS,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SourcesScreen(),
                        ),
                      ),
                      child: Tooltip(
                        message: S.of(context).sourcesIconTooltip,
                        child: Padding(
                          padding: const EdgeInsets.all(Dimens.spacing4),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                            color: palette.textStrong,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Dimens.spacing4),
                Text(
                  S.of(context).nutritionalStatusRiskLabel(
                        nutritionalStatus.getRiskStatus(context),
                      ),
                  style: text.bodyMedium?.copyWith(color: palette.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The single colour the BMI ring and its border lean on. A healthy reading
  /// rests on the active accent (so it follows the picker / Material You); the
  /// rest of the scale shades toward the theme's error colour as risk climbs,
  /// matching the rest of the calm-flat surfaces rather than Material's
  /// container roles.
  Color _ringColor(BuildContext context, AppPalette palette) {
    final scheme = Theme.of(context).colorScheme;
    switch (nutritionalStatus) {
      case UserNutritionalStatus.normalWeight:
        return scheme.primary;
      case UserNutritionalStatus.underWeight:
      case UserNutritionalStatus.preObesity:
      case UserNutritionalStatus.obesityClassI:
      case UserNutritionalStatus.obesityClassII:
      case UserNutritionalStatus.obesityClassIII:
        return scheme.error;
    }
  }
}
