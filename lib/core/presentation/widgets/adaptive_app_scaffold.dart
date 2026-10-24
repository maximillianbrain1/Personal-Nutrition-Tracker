import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';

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

  const AdaptiveAppScaffold({
    super.key,
    required this.appBar,
    required this.body,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onAdd,
    required this.addLabel,
  });

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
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
                width: useRail ? 88 : 0,
                child: useRail
                    ? NavigationRail(
                        backgroundColor: palette.surface,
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
                      )
                    : null,
              ),
              Expanded(child: ReadableContent(child: body)),
            ],
          ),
          floatingActionButton: Semantics(
            identifier: 'fab-add-item',
            child: FloatingActionButton(
              onPressed: onAdd,
              tooltip: addLabel,
              child: const Icon(Icons.add, size: 30),
            ),
          ),
          floatingActionButtonLocation: useRail
              ? FloatingActionButtonLocation.endFloat
              : FloatingActionButtonLocation.centerDocked,
          bottomNavigationBar: useRail
              ? null
              : BottomAppBar(
                  color: palette.surface,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  height: 78,
                  padding: EdgeInsets.zero,
                  shape: const CircularNotchedRectangle(),
                  notchMargin: 8,
                  child: Row(
                    children: [
                      for (var i = 0; i < destinations.length; i++) ...[
                        if (i == destinations.length ~/ 2)
                          const SizedBox(width: 64),
                        Expanded(
                          child: Semantics(
                            identifier: destinations[i].id,
                            selected: i == selectedIndex,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => onDestinationSelected(i),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      i == selectedIndex
                                          ? destinations[i].selectedIcon
                                          : destinations[i].icon,
                                      color: i == selectedIndex
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                          : palette.textMuted,
                                      size: 26,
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
                                            color: i == selectedIndex
                                                ? Theme.of(
                                                    context,
                                                  ).colorScheme.primary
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
