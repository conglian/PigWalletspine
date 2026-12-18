import 'dart:async';

import '../PSModel/PSAdModel.dart';
import 'PSTBAEventTool.dart';
import 'ps_extension_help.dart';
import 'ps_user_properties.dart';

Future<bool> reportPSAdGroup(PSAdModel model) async {
  setPSAdGroupProperties(model);
  final [nameReported, idReported] = await Future.wait([
    ps_user_event_fire('group_name', model.groupName),
    ps_user_event_fire('group_id', model.groupIds.join(',')),
  ]);
  'Ad group user events accepted: group_name=$nameReported, group_id=$idReported'
      .log();
  return nameReported && idReported;
}

void setPSAdGroupProperties(PSAdModel model) {
  unawaited(
    PSUserProperties.set({
      'group_name': model.groupName.isEmpty ? null : model.groupName,
      'group_id': model.groupIds.isEmpty ? null : model.groupIds.join(','),
    }),
  );
}
