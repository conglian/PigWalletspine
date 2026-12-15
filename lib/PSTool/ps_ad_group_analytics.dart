import 'dart:async';

import '../PSModel/PSAdModel.dart';
import 'PSTBAEventTool.dart';
import 'ps_user_properties.dart';

void reportPSAdGroup(PSAdModel model) {
  ps_event_fire('group_id', {
    'group_name': model.groupName,
    'group_id': model.groupIds,
  });
  setPSAdGroupProperties(model);
}

void setPSAdGroupProperties(PSAdModel model) {
  unawaited(
    PSUserProperties.set({
      'group_name': model.groupName.isEmpty ? null : model.groupName,
      'group_id': model.groupIds.isEmpty ? null : model.groupIds.join(','),
    }),
  );
}
