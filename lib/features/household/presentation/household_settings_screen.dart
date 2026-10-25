import 'package:opennutritracker/features/household_sharing/presentation/household_library_screen.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/generated/l10n.dart';

class HouseholdSettingsScreen extends StatefulWidget {
  const HouseholdSettingsScreen({super.key});

  @override
  State<HouseholdSettingsScreen> createState() =>
      _HouseholdSettingsScreenState();
}

class _HouseholdSettingsScreenState extends State<HouseholdSettingsScreen> {
  late List<ProfileEntity> _profiles;
  final Set<String> _saving = {};

  @override
  void initState() {
    super.initState();
    _profiles = locator<GetProfilesUsecase>().getProfiles();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.householdSettingsTitle)),
      body: Semantics(
        identifier: 'household-members-list',
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Semantics(
              identifier: 'household-shared-library',
              child: ListTile(
                leading: const Icon(Icons.library_books_outlined),
                title: Text(
                  s.householdLibraryTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(s.householdLibraryOffline),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const HouseholdLibraryScreen(),
                  ),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text(s.householdSettingsDescription),
            ),
            for (final profile in _profiles)
              SwitchListTile(
                secondary: const CircleAvatar(
                  child: Icon(Icons.person_outline_rounded),
                ),
                title: Text(
                  profile.name.isEmpty ? s.defaultProfileName : profile.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  profile.isHouseholdMember
                      ? s.householdMemberIncluded
                      : s.householdMemberExcluded,
                ),
                value: profile.isHouseholdMember,
                onChanged: _saving.contains(profile.id)
                    ? null
                    : (value) => _setMembership(profile, value),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _setMembership(ProfileEntity profile, bool value) async {
    setState(() => _saving.add(profile.id));
    final updated = ProfileEntity(
      id: profile.id,
      name: profile.name,
      createdAt: profile.createdAt,
      boxSuffix: profile.boxSuffix,
      imagePath: profile.imagePath,
      isHouseholdMember: value,
    );
    await locator<UpdateProfileUsecase>().updateProfile(updated);
    if (!mounted) return;
    setState(() {
      _profiles = [
        for (final current in _profiles)
          if (current.id == updated.id) updated else current,
      ];
      _saving.remove(profile.id);
    });
  }
}
