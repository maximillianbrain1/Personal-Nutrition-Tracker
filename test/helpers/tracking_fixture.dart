import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

class TrackingTestDB extends HiveDBProvider {
  late Box<String> box;
  String profile = 'a';
  @override
  Box<String> get trackingBox => box;
  @override
  String get activeProfileId => profile;
  void switched(Box<String> next) {
    box = next;
    profile = 'b';
    notifyListeners();
  }
}
