import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../domain/household_draft.dart';

/// Offline native schema rehearsal only. There is deliberately no sync,
/// invitation, share acceptance, CKContainer, or upload method.
class HouseholdCloudKitBridge {
  static const channel = MethodChannel('breakscale/household-cloudkit');

  Future<Map<String, dynamic>> preview(HouseholdDraft draft) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return {'mode': 'localOnly', 'reason': 'unsupportedPlatform'};
    }
    final response = await channel.invokeMapMethod<String, dynamic>(
      'previewDraft',
      draft.toCloudKitDraft(),
    );
    if (response == null) throw StateError('Missing CloudKit draft response');
    return response;
  }
}
