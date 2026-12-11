import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/appbar_quick_actions.dart';

class MainAppbar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final IconData iconData;

  const MainAppbar({super.key, required this.title, required this.iconData});

  @override
  Widget build(BuildContext context) {
    return AppBar(
      leading: Icon(iconData),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: const [AppbarQuickActions()],
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}
