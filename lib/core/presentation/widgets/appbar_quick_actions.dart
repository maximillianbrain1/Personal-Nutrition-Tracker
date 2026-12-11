import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Shared top-right quick actions for Breakscale's primary tabs:
/// - Live Smart Scale status pill / shortcut
/// - Fast Profile switcher (when multiple household profiles exist)
/// - Dedicated Settings button
class AppbarQuickActions extends StatelessWidget {
  const AppbarQuickActions({super.key});

  @override
  Widget build(BuildContext context) {
    final hasScale = locator.isRegistered<ScaleRepository>();
    final profiles = locator.isRegistered<GetProfilesUsecase>()
        ? locator<GetProfilesUsecase>().getProfiles()
        : const <ProfileEntity>[];
    final activeId = locator.isRegistered<GetProfilesUsecase>()
        ? locator<GetProfilesUsecase>().activeProfileId
        : '';
    final activeProfile = profiles
        .where((p) => p.id == activeId)
        .firstOrNull;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasScale) const _ScaleStatusPill(),
        if (profiles.length > 1 && activeProfile != null)
          Semantics(
            identifier: 'appbar-profile-switcher',
            child: IconButton(
              tooltip: S.of(context).profileLabel,
              onPressed: () => _showProfileQuickSheet(
                context,
                profiles,
                activeId,
              ),
              icon: CircleAvatar(
                radius: 13,
                child: Text(
                  _initial(context, activeProfile),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        Semantics(
          identifier: 'appbar-settings',
          child: IconButton(
            tooltip: S.of(context).settingsLabel,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(
              context,
            ).pushNamed(NavigationOptions.settingsRoute),
          ),
        ),
      ],
    );
  }

  static String _initial(BuildContext context, ProfileEntity profile) {
    final name = profile.name.trim().isEmpty
        ? S.of(context).defaultProfileName
        : profile.name.trim();
    return name.isEmpty ? 'U' : name.characters.first.toUpperCase();
  }

  Future<void> _showProfileQuickSheet(
    BuildContext context,
    List<ProfileEntity> profiles,
    String activeId,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in profiles)
              ListTile(
                leading: CircleAvatar(child: Text(_initial(sheetContext, p))),
                title: Text(
                  p.name.isEmpty
                      ? S.of(sheetContext).defaultProfileName
                      : p.name,
                ),
                trailing: p.id == activeId
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: Theme.of(sheetContext).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  if (p.id != activeId &&
                      locator.isRegistered<ProfileSwitchCoordinator>() &&
                      context.mounted) {
                    await locator<ProfileSwitchCoordinator>().switchTo(
                      context,
                      p,
                    );
                  }
                },
              ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.groups_rounded),
              title: Text(S.of(sheetContext).householdSettingsTitle),
              onTap: () {
                Navigator.of(sheetContext).pop();
                Navigator.of(
                  context,
                ).pushNamed(NavigationOptions.householdSettingsRoute);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ScaleStatusPill extends StatelessWidget {
  const _ScaleStatusPill();

  @override
  Widget build(BuildContext context) {
    final repo = locator<ScaleRepository>();
    return StreamBuilder<ScaleConnectionStatus>(
      stream: repo.connectionStatus,
      initialData: repo.currentStatus,
      builder: (context, statusSnap) {
        final connected = statusSnap.data == ScaleConnectionStatus.connected;
        if (!connected) {
          return Semantics(
            identifier: 'appbar-smart-scale',
            child: IconButton(
              tooltip: S.of(context).smartScaleTitle,
              icon: const Icon(Icons.scale_outlined),
              onPressed: () => Navigator.of(
                context,
              ).pushNamed(NavigationOptions.smartScaleRoute),
            ),
          );
        }
        return StreamBuilder<ScaleReading>(
          stream: repo.readings,
          initialData: repo.latestReading,
          builder: (context, readingSnap) {
            final reading = readingSnap.data;
            final label = reading == null
                ? 'Scale'
                : '${reading.value.toStringAsFixed(0)} ${_unit(reading.unit)}';
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Semantics(
                identifier: 'appbar-smart-scale',
                child: ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.scale_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  label: Text(label),
                  onPressed: () => Navigator.of(
                    context,
                  ).pushNamed(NavigationOptions.smartScaleRoute),
                ),
              ),
            );
          },
        );
      },
    );
  }

  static String _unit(ScaleUnit unit) => switch (unit) {
    ScaleUnit.grams => 'g',
    ScaleUnit.millilitres => 'ml',
    ScaleUnit.fluidOunces => 'fl oz',
  };
}
