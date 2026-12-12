import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';

/// Sizes from the current window, including Split View, rather than a device
/// model or orientation. The body stays at the same tree location on resize.
class AdaptiveAppScaffold extends StatelessWidget {
  final PreferredSizeWidget appBar;
  final Widget body;
  final List<AppNavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onAdd;
  final String addLabel;
  final IconData addIcon;

  const AdaptiveAppScaffold({
    super.key,
    required this.appBar,
    required this.body,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onAdd,
    required this.addLabel,
    this.addIcon = Icons.add,
  });

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= 720;
        return Scaffold(
          appBar: appBar,
          body: Row(
            children: [
              // Keep this slot even when collapsed so resizing never disposes
              // forms, scroll controllers, or listeners in the adjacent body.
              SizedBox(
                width: useRail ? 92 : 0,
                child: useRail
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          border: Border(
                            right: BorderSide(
                              color: palette.border,
                              width: Dimens.hairline,
                            ),
                          ),
                        ),
                        child: NavigationRail(
                          backgroundColor: Colors.transparent,
                          selectedIndex: selectedIndex,
                          onDestinationSelected: onDestinationSelected,
                          labelType: NavigationRailLabelType.all,
                          scrollable: true,
                          destinations: [
                            for (final destination in destinations)
                              NavigationRailDestination(
                                icon: Semantics(
                                  identifier: destination.id,
                                  child: Icon(destination.icon),
                                ),
                                selectedIcon: Semantics(
                                  identifier: destination.id,
                                  child: Icon(destination.selectedIcon),
                                ),
                                label: Text(
                                  destination.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      )
                    : null,
              ),
              Expanded(child: ReadableContent(child: body)),
            ],
          ),
          floatingActionButton: Semantics(
            identifier: 'fab-add-item',
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: Dimens.borderRadiusM,
                boxShadow: [
                  BoxShadow(
                    color: palette.shadow,
                    blurRadius: 0,
                    offset: const Offset(
                      Dimens.shadowOffsetSmall,
                      Dimens.shadowOffsetSmall,
                    ),
                  ),
                ],
              ),
              child: FloatingActionButton(
                onPressed: onAdd,
                tooltip: addLabel,
                child: Icon(addIcon, size: 30),
              ),
            ),
          ),
          floatingActionButtonLocation: useRail
              ? FloatingActionButtonLocation.endFloat
              : FloatingActionButtonLocation.centerDocked,
          bottomNavigationBar: useRail
              ? null
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    border: Border(
                      top: BorderSide(
                        color: palette.border,
                        width: Dimens.hairline,
                      ),
                    ),
                  ),
                  child: BottomAppBar(
                    color: Colors.transparent,
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,
                    height: 78,
                    padding: EdgeInsets.zero,
                    child: Row(
                      children: [
                        for (var i = 0; i < destinations.length; i++) ...[
                          if (i == destinations.length ~/ 2)
                            const SizedBox(width: 68),
                          Expanded(
                            child: Semantics(
                              identifier: destinations[i].id,
                              selected: i == selectedIndex,
                              child: InkWell(
                                borderRadius: Dimens.borderRadiusS,
                                onTap: () => onDestinationSelected(i),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AnimatedContainer(
                                        duration: AppMotion.durationShort,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: i == selectedIndex
                                              ? scheme.primary
                                              : Colors.transparent,
                                          borderRadius: Dimens.borderRadiusS,
                                          border: i == selectedIndex
                                              ? Border.all(
                                                  color: palette.border,
                                                  width: 1.5,
                                                )
                                              : null,
                                        ),
                                        child: Icon(
                                          i == selectedIndex
                                              ? destinations[i].selectedIcon
                                              : destinations[i].icon,
                                          color: i == selectedIndex
                                              ? scheme.onPrimary
                                              : palette.textMuted,
                                          size: 22,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        destinations[i].label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              fontWeight: i == selectedIndex
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              color: i == selectedIndex
                                                  ? palette.textStrong
                                                  : palette.textMuted,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class AppNavigationDestination {
  final String id;
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const AppNavigationDestination({
    required this.id,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

/// Leaves wide windows usable without stretching forms and food rows across
/// the entire display. It does not change identity when constraints change.
class ReadableContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ReadableContent({super.key, required this.child, this.maxWidth = 960});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

/// Protect all routes, including dialogs, from asymmetric side insets. The
/// individual scaffolds continue to own the status bar and home indicator.
class AppWindowInsets extends StatelessWidget {
  final Widget child;

  const AppWindowInsets({super.key, required this.child});

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    child: ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(top: false, bottom: false, child: child),
    ),
  );
}
