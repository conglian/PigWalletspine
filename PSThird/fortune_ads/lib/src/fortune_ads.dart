import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_tba_info/flutter_tba_info.dart';

import 'tracking_queue.dart';

/// 广告请求的公共参数。
class FortuneAdsHeaders {
  const FortuneAdsHeaders({
    required this.packageName,
    required this.userId,
    required this.advertisingId,
    required this.countryCode,
    required this.networkType,
    this.appVersion = '',
  });

  static Future<FortuneAdsHeaders> fromDevice({
    required String fallbackCountryCode,
  }) async {
    final tba = FlutterTbaInfo.instance;
    final [
      packageName,
      userId,
      advertisingId,
      country,
      network,
      appVersion,
    ] = await Future.wait([
      _readDeviceValue(tba.getBundleId),
      _readDeviceValue(tba.getDistinctId),
      _readDeviceValue(Platform.isIOS ? tba.getIdfa : tba.getGaid),
      _readDeviceValue(tba.getOsCountry),
      _readDeviceValue(tba.getNetworkType),
      _readDeviceValue(tba.getAppVersion),
    ]);
    final countryCode = country.toUpperCase();
    return FortuneAdsHeaders(
      packageName: packageName,
      userId: userId,
      advertisingId: advertisingId,
      countryCode: RegExp(r'^[A-Z]{2}$').hasMatch(countryCode)
          ? countryCode
          : fallbackCountryCode,
      // flutter_tba_info 只区分 Wi-Fi 和通用移动网络。
      networkType: network.toLowerCase() == 'wifi' ? 1 : 0,
      appVersion: appVersion,
    );
  }

  static Future<String> _readDeviceValue(Future<String> Function() read) async {
    try {
      return (await read().timeout(const Duration(seconds: 5))).trim();
    } catch (_) {
      return '';
    }
  }

  final String packageName;
  final String userId;

  /// Android GAID 或 iOS IDFA。
  final String advertisingId;

  final String countryCode;
  final String appVersion;

  /// 0 未知、1 Wi-Fi、3 3G、4 4G、5 5G。
  final int networkType;

  Map<String, String> get _values => {
    'period': packageName,
    'eat': userId,
    'fall': advertisingId,
    'creative': countryCode,
    'blame': networkType.toString(),
    // 协议头仍是必传字段，固定使用文档列出的版本 14。
    'mountain': '14',
  };
}

/// 竞价时的曝光机会尺寸，单位为逻辑像素。
class FortuneAdOpportunity {
  const FortuneAdOpportunity({required this.width, required this.height});

  final int width;
  final int height;

  Map<String, int> get _values => {'developm': width, 'deal': height};
}

/// 竞价所需的设备信息。
class FortuneAdDevice {
  const FortuneAdDevice({
    required this.userAgent,
    required this.osVersion,
    required this.manufacturer,
    required this.model,
    required this.language,
    required this.carrier,
    required this.mobileCountryCode,
    required this.mobileNetworkCode,
    required this.appVersion,
  });

  final String userAgent;
  final String osVersion;
  final String manufacturer;
  final String model;
  final String language;
  final String carrier;
  final String mobileCountryCode;
  final String mobileNetworkCode;
  final String appVersion;

  Map<String, String> get _values => {
    'nature': userAgent,
    'resoluti': osVersion,
    'mode': manufacturer,
    'inflatio': model,
    'teamt': language,
    'mixture': carrier,
    'selectio': mobileCountryCode,
    'rice': mobileNetworkCode,
    'campaign': appVersion,
  };
}

/// 竞价广告的事件名。
enum FortuneAdEvent {
  impression('IMP'),
  click('CLICK'),
  bidWin('BID_WIN'),
  bidLoss('BID_LOSS'),
  pageLoad('PAGE_LOAD'),
  pageLoaded('PAGE_LOADED');

  const FortuneAdEvent(this._value);

  final String _value;
}

/// Fortune Ads 的 HTTP 客户端，保留接口原始响应供上层判断。
/// 竞价接口使用 SDK token 和曝光尺寸，任务接口按版位及用户分类拉取素材。
/// 任务素材的曝光和点击使用 `drive` 中分别下发的 URL。
/// 应用构建统一使用正式域名。
class FortuneAds {
  FortuneAds({
    required FutureOr<FortuneAdsHeaders> Function() headers,
    HttpClientAdapter? adapter,
    void Function(Map<String, Object?>)? requestLogger,
    String? baseUrl,
  }) : _headers = headers,
       _requestLogger = requestLogger,
       _baseUrl = baseUrl ?? _defaultBaseUrl,
       _dio = Dio(
         BaseOptions(
           baseUrl: baseUrl ?? _defaultBaseUrl,
           connectTimeout: const Duration(seconds: 10),
           sendTimeout: const Duration(seconds: 10),
           receiveTimeout: const Duration(seconds: 15),
           followRedirects: false,
         ),
       ) {
    if (adapter != null) _dio.httpClientAdapter = adapter;
  }

  static const _defaultBaseUrl = 'https://cr2u59.piggywalletspinfunpro.com';
  static int _lastRequestId = 0;
  static int _lastBidEventId = 0;

  final FutureOr<FortuneAdsHeaders> Function() _headers;
  final void Function(Map<String, Object?>)? _requestLogger;
  final String _baseUrl;
  final Dio _dio;
  late final _bidEvents = FortuneTrackingQueue(
    send: (event, attempt) async {
      await _request<String>(
        'POST',
        '/api/train',
        query: {'worth': event.placement},
        body: event.body,
        responseType: ResponseType.plain,
        validateStatus: (status) => status == 200,
        eventId: event.id,
        attempt: attempt,
      );
      return true;
    },
    onDropped: (event, attempts) => _log({
      'event': 'retry_exhausted',
      'source': 'bidEvent',
      'eventId': event.id,
      'placement': event.placement,
      'attempts': attempts,
    }),
  );

  /// POST /api/lake 获取单个竞价结果。HTTP 204 时 data 为空。
  /// [providerFields] 对应文档中三方竞价 SDK 的私有字段。
  Future<Response<Map<String, dynamic>>> bid({
    required String placementTag,
    required String facebookToken,
    required String taurusXToken,
    required Map<String, String> providerFields,
    required FortuneAdOpportunity opportunity,
    required FortuneAdDevice device,
  }) => _request(
    'POST',
    '/api/lake',
    query: {'worth': placementTag},
    body: _bidBody(
      facebookToken,
      taurusXToken,
      providerFields,
      opportunity,
      device,
    ),
  );

  /// POST /api/farm 获取竞价结果数组。HTTP 204 时 data 为空。
  /// [providerFields] 对应文档中三方竞价 SDK 的私有字段。
  Future<Response<List<dynamic>>> bidMany({
    required String placementTag,
    required String facebookToken,
    required String taurusXToken,
    required Map<String, String> providerFields,
    required FortuneAdOpportunity opportunity,
    required FortuneAdDevice device,
  }) => _request(
    'POST',
    '/api/farm',
    query: {'worth': placementTag},
    body: _bidBody(
      facebookToken,
      taurusXToken,
      providerFields,
      opportunity,
      device,
    ),
  );

  /// POST /api/temperat 拉取 XDJ offer 列表。HTTP 204 时 data 为空。
  Future<Response<Map<String, dynamic>>> fetchXdjOffers({
    required String placementTag,
  }) => _request('POST', '/api/temperat', query: {'worth': placementTag});

  /// POST /api/train 上报竞价广告事件，HTTP 200 表示成功。
  /// [payload] 来自竞价响应的 `entrance.march`。
  /// H5 页面开始加载、加载完成或点击时，传入对应的 [pageUrl]。
  /// 点击和曝光仅发送一次，其他事件重试时沿用原事件 ID 和参数。
  Future<void> reportAdEvent({
    required String placementTag,
    required FortuneAdEvent event,
    required String payload,
    Uri? pageUrl,
  }) => _bidEvents.enqueue(
    FortuneTrackingEvent(
      id: 'bid-${++_lastBidEventId}',
      placement: placementTag,
      name: event._value,
      url: Uri.parse(_baseUrl).resolve('/api/train'),
      retryOnFailure:
          event != FortuneAdEvent.impression && event != FortuneAdEvent.click,
      body: {
        'mud': event._value,
        'teaching': payload,
        if (pageUrl != null) 'dirt': pageUrl.toString(),
      },
    ),
  );

  /// 生成 /api/tourist 互动广告链接，供页面打开。
  Uri interactiveAdLink({required String placementTag, required String gaid}) =>
      Uri.parse(_baseUrl).replace(
        path: '/api/tourist',
        queryParameters: {'worth': placementTag, 'independ': gaid},
      );

  /// GET /api/inspecti 拉取互动广告入口。HTTP 204 时 data 为空。
  Future<Response<Map<String, dynamic>>> fetchInteractiveAd({
    required String placementTag,
  }) => _request('GET', '/api/inspecti', query: {'worth': placementTag});

  /// GET /api/bit 拉取自建广告。HTTP 204 时 data 为空。
  Future<Response<Map<String, dynamic>>> fetchHouseAd({
    required String placementTag,
  }) => _request('GET', '/api/bit', query: {'worth': placementTag});

  /// POST /api/team 拉取任务 offer。业务状态和列表位于 `stay`、`pizza`。
  /// 图标和奖励弹窗 Banner 均指定 [count] 为 1。
  Future<Response<Map<String, dynamic>>> fetchTaskOffers({
    required String placementTag,
    required bool isOrganicUser,
    required bool isNewUser,
    required String appVersion,
    int? count,
  }) async {
    // 2xx 结束本轮拉取，响应体可能为空或无法解析。
    final response = await _request<String>(
      'POST',
      '/api/team',
      query: {
        'worth': placementTag,
        'beautifu': isOrganicUser ? 1 : 0,
        'kind': isNewUser ? 1 : 0,
        'ground': appVersion,
        'requirem': ?count,
      },
      responseType: ResponseType.plain,
      validateStatus: (status) =>
          status != null && status >= 200 && status < 300,
    );
    Map<String, dynamic>? data;
    final body = response.data;
    if (body != null && body.isNotEmpty) {
      try {
        if (jsonDecode(body) case Map<String, dynamic> offer) data = offer;
      } on FormatException {
        // 保留状态码，由版位处理缺少有效广告数据的情况。
      }
    }
    return Response(
      data: data,
      requestOptions: response.requestOptions,
      statusCode: response.statusCode,
      statusMessage: response.statusMessage,
      headers: response.headers,
      isRedirect: response.isRedirect,
      redirects: response.redirects,
      extra: response.extra,
    );
  }

  /// POST /api/charge 查询任务状态。[checkIds] 取自下发任务的 `music`。
  /// 任务版位在落地页退出后使用已点击任务的 ID 查询。
  Future<Response<Map<String, dynamic>>> fetchTaskStatus({
    required List<String> checkIds,
  }) => _request('POST', '/api/charge', body: {'leg': checkIds});

  /// GET /api/topic 上报任务事件。
  /// 文档列出 common、emergenc、click 等事件名，未列出完整查询字段。
  /// [requiredQuery] 使用服务端确认的必传查询字段。
  Future<Response<String>> reportTaskEvent({
    required Map<String, String> requiredQuery,
  }) => _request(
    'GET',
    '/api/topic',
    query: requiredQuery,
    responseType: ResponseType.plain,
  );

  /// 挂起或恢复竞价事件队列，已发出的请求继续结算。
  void setTrackingForeground(bool foreground) =>
      _bidEvents.setForeground(foreground);

  /// 释放此客户端的连接。
  void close() {
    _bidEvents.dispose();
    _dio.close();
  }

  Future<Response<T>> _request<T>(
    String method,
    String path, {
    Map<String, Object>? query,
    Map<String, Object>? body,
    ResponseType responseType = ResponseType.json,
    ValidateStatus? validateStatus,
    String? eventId,
    int? attempt,
  }) async {
    final target = {
      'source': 'api',
      'requestId': ++_lastRequestId,
      'method': method,
      'url': '$_baseUrl$path',
      'eventId': ?eventId,
      'attempt': ?attempt,
    };
    final elapsed = Stopwatch()..start();
    try {
      Map<String, String>? headers;
      try {
        headers = (await _headers())._values;
      } finally {
        _log({
          'event': 'request',
          ...target,
          'query': query,
          'body': body,
          'headers': headers?.map(
            (key, value) => MapEntry(
              key,
              (key == 'eat' || key == 'fall') && value.isNotEmpty
                  ? '[REDACTED]'
                  : value,
            ),
          ),
        });
      }
      final response = await _dio.request<T>(
        path,
        queryParameters: query,
        data: body,
        options: Options(
          method: method,
          headers: headers,
          contentType: body == null ? null : Headers.jsonContentType,
          responseType: responseType,
          validateStatus: validateStatus,
        ),
      );
      _log({
        'event': 'response',
        ...target,
        'status': response.statusCode,
        'elapsedMs': elapsed.elapsedMilliseconds,
        'result': response.data,
      });
      return response;
    } on DioException catch (error) {
      _log({
        'event': 'failed',
        ...target,
        'status': error.response?.statusCode,
        'elapsedMs': elapsed.elapsedMilliseconds,
        'result': error.response?.data,
        'type': error.type.name,
        'cause': (error.error?.runtimeType ?? error.runtimeType).toString(),
      });
      rethrow;
    } catch (error) {
      _log({
        'event': 'failed',
        ...target,
        'status': null,
        'elapsedMs': elapsed.elapsedMilliseconds,
        'result': null,
        'type': error.runtimeType.toString(),
      });
      rethrow;
    }
  }

  void _log(Map<String, Object?> entry) {
    try {
      _requestLogger?.call(
        entry.map((key, value) => MapEntry(key, _snapshot(value))),
      );
    } catch (_) {
      // 日志回调出错时，请求仍按原流程完成。
    }
  }

  static Object? _snapshot(Object? value) => switch (value) {
    Map<String, Object?> values => values.map(
      (key, item) => MapEntry(key, _snapshot(item)),
    ),
    List<Object?> values => values.map(_snapshot).toList(),
    _ => value,
  };

  static Map<String, Object> _bidBody(
    String facebookToken,
    String taurusXToken,
    Map<String, String> providerFields,
    FortuneAdOpportunity opportunity,
    FortuneAdDevice device,
  ) => {
    'bear': facebookToken,
    'diet': taurusXToken,
    'inflation': providerFields,
    'advertis': opportunity._values,
    'due': device._values,
  };
}
