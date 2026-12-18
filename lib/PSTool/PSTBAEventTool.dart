import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tba_info/flutter_tba_info.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';

import 'ps_analytics_outbox.dart';

const psTbaTaskKey = 'task_nun_string';

// 升级前缓存的 TBA 事件会绕过埋点构造逻辑，补发时同步更新事件名和属性。
String _upgradeEventBody(String body) {
  if (!body.contains('"task_num"') && !body.contains('h5_show')) return body;
  final event = jsonDecode(body);
  if (event case {'infima': ' h5_show' || 'h5_show'}) {
    event['infima'] = 'hweb_show';
  }
  if (event case {'hermetic': Map<String, dynamic> properties}) {
    final value = properties.remove('task_num');
    if (value != null) properties[psTbaTaskKey] ??= value.toString();
  }
  return jsonEncode(event);
}

void ps_session_fire() async {
  var baseBody = await PSRequestHelpers().baseBody();
  baseBody["chinook"] = {};
  PSRequestHelpers().post(baseBody, 2);
}

void ps_ad_fire(Map<String, dynamic> body) async {
  var baseBody = await PSRequestHelpers().baseBody();
  baseBody["braid"] = body;
  PSRequestHelpers().post(baseBody, 3);
}

void ps_event_fire(String name, Map<String, dynamic> body) async {
  try {
    final eventBody = jsonDecode(jsonEncode(body));
    final request = PSRequestHelpers();
    final baseBody = await request.baseBody();
    baseBody['infima'] = name;
    baseBody['hermetic'] = eventBody;
    await request.post(baseBody, 0);
  } catch (error) {
    'Could not prepare analytics event: ${error.runtimeType}'.log();
  }
}

Future<bool> ps_user_event_fire(String name, String value) async {
  try {
    final request = PSRequestHelpers();
    final body = await request.baseBody();
    body['infima'] = 'crewel';
    body['hermetic'] = {name: value};
    return await request.post(body, 4) != null;
  } catch (error) {
    'Could not prepare user event [$name]: ${error.runtimeType}'.log();
    return false;
  }
}

void ps_install_fire() async {
  var baseBody = await PSRequestHelpers().baseBody();
  var map = await FlutterTbaInfo.instance.getReferrerMap();
  baseBody["material"] = map['build'];
  baseBody["erode"] = map['referrer_url'];
  baseBody["lea"] = map['install_version'];
  baseBody["wile"] = map['user_agent'];
  baseBody["freight"] = 'strewn';
  baseBody["grovel"] = map['referrer_click_timestamp_seconds'];
  baseBody["doberman"] = map['install_begin_timestamp_seconds'];
  baseBody["defy"] = map['referrer_click_timestamp_server_seconds'];
  baseBody["chair"] = map['install_begin_timestamp_server_seconds'];
  baseBody["espouse"] = map['install_first_seconds'];
  baseBody["ojibwa"] = map['last_update_seconds'];
  baseBody["infima"] = 'handsome';
  PSRequestHelpers().post(baseBody, 1);
}

class PSRequestHelpers {
  static final PSRequestHelpers _instance = PSRequestHelpers._internal();

  factory PSRequestHelpers() {
    return _instance;
  }

  PSRequestHelpers._internal();

  static String cloak_Url =
      "https://actress.piggywalletspinfunpro.com/rueful/gloomy";

  static String tba_event_Url_debug =
      "https://test-appian.piggywalletspinfunpro.com/sextet/tiresome/youth";

  static String tba_event_Url_release =
      "https://appian.piggywalletspinfunpro.com/thrust/herschel/kochab";

  static String tba_event_Url = kDebugMode ? tba_event_Url_debug : tba_event_Url_release;

  final Map<String, String> normalHeader = {
    'Content-Type': 'application/json',
  };

  Map<String, String> eventHeader = {
    'Content-Type': 'application/json',
  };

  late final _eventOutbox = PSAnalyticsOutbox(
    send: (url, headers, body) =>
        _postEncoded(url, headers, _upgradeEventBody(body), 'event'),
    shouldRetry: (body) {
      try {
        return switch (jsonDecode(body)) {
          {'infima': 'fa_impression' || 'fa_click'} => false,
          _ => true,
        };
      } on FormatException {
        return true;
      }
    },
    onStorageError: (error) =>
        'Could not save or read pending analytics events: ${error.runtimeType}'
            .log(),
  );

  void startEventRetry() => _eventOutbox.start();

  Future<dynamic> getCloak() async {
    var url = Uri.parse("${cloak_Url}?cab=${await FlutterTbaInfo.instance.getBundleId()}&afghan=sarasota&merry=${await FlutterTbaInfo.instance.getAppVersion()}&archaic=${DateTime.now().millisecondsSinceEpoch}");
    "scratch play land config request ${url}".log();
    try {
      var response = await http.get(
        url,
        headers: normalHeader,
      );
      return _handleResponse(response);
    } catch (e) {
      "upload event [cloak] faild error $e".log();
    }
  }

  Future<dynamic> post(dynamic data, int type) async {
    var eventName = "";
    if (type == 0) {
      eventName = "event";
    } else if (type == 1) {
      eventName = "install";
    } else if (type == 2) {
      eventName = "session";
    } else if (type == 4) {
      eventName = "user_event";
    } else {
      eventName = "ad";
    }
    try {
      final url = Uri.parse(tba_event_Url);
      final headers = Map<String, String>.of(eventHeader);
      final body = jsonEncode(data);
      return type == 0
          ? await _eventOutbox.send(url, headers, body)
          : await _postEncoded(url, headers, body, eventName);
    } catch (e) {
      "upload event [$eventName] faild error $e".log();
    }
  }

  Future<String?> _postEncoded(
    Uri url,
    Map<String, String> headers,
    String body,
    String eventName,
  ) async {
    "upload event [$eventName] url $url \n $body".log();
    try {
      final response = eventName == 'event' || eventName == 'user_event'
          ? await _postEventWithDeadline(url, headers, body)
          : await http.post(url, headers: headers, body: body);
      final result = _handleResponse(
        response,
        acceptCreated: eventName != 'user_event',
      );
      'upload event [$eventName] success $result'.log();
      return result;
    } catch (error) {
      'upload event [$eventName] faild error $error'.log();
      return null;
    }
  }

  Future<http.Response> _postEventWithDeadline(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest('POST', url, abortTrigger: abort.future)
      ..headers.addAll(headers)
      ..body = body;
    final client = http.Client();
    try {
      return await client.send(request).then(http.Response.fromStream).timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          abort.complete();
          throw TimeoutException('Analytics event request timed out');
        },
      );
    } finally {
      client.close();
    }
  }

  String _handleResponse(http.Response response, {bool acceptCreated = true}) {
    if (response.statusCode == 200 ||
        (acceptCreated && response.statusCode == 201)) {
      return response.body;
    } else {
      throw Exception('Request failed with status: ${response.statusCode}');
    }
  }

  void _refreshHeader() async {
    eventHeader = {
      'Content-Type': 'application/json',
    };
  }

  void init() {
    _refreshHeader();
  }


}
// request parmerters
extension RequestHelpersExtension on PSRequestHelpers {
  Future<String> getConfigQueryString() async {
    var queryBody = {
      "walter": await FlutterTbaInfo.instance.getBundleId(),
      "rancid": 'perky',
      "advise": await FlutterTbaInfo.instance.getAppVersion(),
    };
    'queryBody=$queryBody'.log();
    return Uri(queryParameters: queryBody).query;
  }

  Future<Map<String, dynamic>> baseBody() async {
    Map<String, dynamic> baseBody = {};

    Map<String, dynamic> sheppard = {
      "walter": await FlutterTbaInfo.instance.getBundleId(),
      'advise' : await FlutterTbaInfo.instance.getAppVersion(),
      "sora": await FlutterTbaInfo.instance.getLogId(),
      "digamma": await FlutterTbaInfo.instance.getDeviceModel(),
    };
    baseBody['sheppard'] = sheppard;

    Map<String, dynamic> smutty = {
      "rancid": 'perky',
      'barr' : await FlutterTbaInfo.instance.getDistinctId(),
      'plaguey' : await FlutterTbaInfo.instance.getBrand(),
      "moliere": await FlutterTbaInfo.instance.getOperator(),
      'operant' : await FlutterTbaInfo.instance.getAndroidId(),
    };
    baseBody['smutty'] = smutty;

    Map<String, dynamic> chromium = {
      'basso' : DateTime.now().millisecondsSinceEpoch,
      'glamour' : await FlutterTbaInfo.instance.getManufacturer(),
      'pyle' : await FlutterTbaInfo.instance.getOsVersion(),
      "complain": await FlutterTbaInfo.instance.getNetworkType(),
      'dyadic' : await FlutterTbaInfo.instance.getSystemLanguage(),
      "symphony": await FlutterTbaInfo.instance.getGaid(),
      'prickle' : await FlutterTbaInfo.instance.getOsCountry(),
    };
    baseBody['chromium'] = chromium;
    return baseBody;
  }

}
