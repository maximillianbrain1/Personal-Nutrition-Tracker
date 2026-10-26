import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'fake_hive_db_provider.dart';

class NativeProfileFixture extends HiveDBProvider {
  FakeHiveDBProvider selected;
  NativeProfileFixture(this.selected);
  void select(FakeHiveDBProvider next) {
    selected = next;
    notifyListeners();
  }

  @override
  String get activeProfileId => selected.activeProfileId;
  @override
  Box<String> get trackingBox => selected.trackingBox;
  @override
  Box<String> get trainingBox => selected.trainingBox;
  @override
  Box<String> get wellnessBox => selected.wellnessBox;
  @override
  Box<ConfigDBO> get configBox => selected.configBox;
  @override
  Box<ConfigDBO> get appConfigBox => selected.appConfigBox;
  @override
  Box<IntakeDBO> get intakeBox => selected.intakeBox;
  @override
  Box<UserDBO> get userBox => selected.userBox;
  @override
  Box<WaterIntakeDBO> get waterIntakeBox => selected.waterIntakeBox;
  @override
  Box<UserActivityDBO> get userActivityBox => selected.userActivityBox;
  @override
  Box<TrackedDayDBO> get trackedDayBox => selected.trackedDayBox;
}
