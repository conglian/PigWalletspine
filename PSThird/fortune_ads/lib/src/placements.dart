// ignore_for_file: file_names

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'fortune_ads.dart';
import 'ps_fortune_ads_log.dart';
import 'retry_store.dart';
import 'session_store.dart';
import 'tracking_queue.dart';

/// C152GP 逐版位拉取，版位标识来自应用的 API 接入文档。
enum PSFortunePlacement {
  homeIcon('b94073dd374446d383121aa5718db192', isIcon: true),
  quizIcon('00e48e61734a40fa8e884b045bf70e35', isIcon: true),
  wheelIcon('2545e9556c5a4b51aa0bae5ffddd7d91', isIcon: true),
  wheelBanner('6a934bd2ee914461a075d14ff1b71321'),
  wheelRewardBanner('4ea06c4c9cfd46ca887de80ed9fa6a0e'),
  quizRewardBanner('acc75f5aa9e9432e8b0c0752ecf174bd'),
  tasks('9a924e0a1fbc48868841274b45c54ced');

  const PSFortunePlacement(this.tag, {this.isIcon = false});

  final String tag;
  final bool isIcon;

  bool get isRewardBanner =>
      this == quizRewardBanner || this == wheelRewardBanner;
}

/// 任务接口和落地页产生的事件，由宿主接入自己的埋点系统。
enum PSFortunePlacementEvent {
  request('fa_request'),
  returned('fa_return'),
  requestFailed('fa_return_fail'),
  taskComplete('fa_task_complete'),
  revenue('fa_revenue');

  const PSFortunePlacementEvent(this.analyticsName);

  final String analyticsName;
}

typedef PSFortuneEventReporter =
    void Function(
      PSFortunePlacementEvent event,
      PSFortunePlacement placement, {
      required bool popup,
      num? revenue,
    });

typedef PSFortuneRequestTargeting = ({
  bool isOrganicUser,
  bool isNewUser,
  int payoutTaskCount,
});

/// 已验证可解码、也可点击打开的一条 Offer。
class PSFortuneCreative {
  const PSFortuneCreative({
    required this.placement,
    required this.imageBytes,
    required this.landingPage,
    required this.title,
    this.taskId,
    this.popupImageBytes,
    this.impressionUrl,
    this.clickUrl,
    String? creativeId,
  }) : _creativeId = creativeId;

  final PSFortunePlacement placement;
  final Uint8List imageBytes;
  final Uri landingPage;
  final String title;
  final String? taskId;
  final Uint8List? popupImageBytes;
  final Uri? impressionUrl;
  final Uri? clickUrl;
  final String? _creativeId;

  Object get identity =>
      taskId ?? _creativeId ?? (landingPage, impressionUrl, clickUrl);

  // 任务 ID 可随接口更新，曝光优先按素材 ID 去重。
  String get impressionId =>
      _creativeId ?? taskId ?? identity.hashCode.toString();
}

class PSFortuneIconTaskStatus {
  const PSFortuneIconTaskStatus({
    required this.completed,
    this.nextTaskId,
    this.nextLandingPage,
  });

  final bool completed;
  final String? nextTaskId;
  final Uri? nextLandingPage;
}

class PSFortunePayoutOffer {
  const PSFortunePayoutOffer({
    required this.rewardId,
    required this.taskId,
    required this.landingPage,
    required this.title,
    this.description = '',
    this.progress = 0,
    this.target = 0,
    this.completed = false,
    this.impressionUrl,
    this.clickUrl,
    String? creativeId,
  }) : _creativeId = creativeId;

  final String rewardId;
  final String taskId;
  final Uri landingPage;
  final String title;
  final String description;
  final int progress;
  final int target;
  final bool completed;
  final Uri? impressionUrl;
  final Uri? clickUrl;
  final String? _creativeId;

  String get impressionId => _creativeId ?? rewardId;
}

/// 已通过任务核验的发奖请求。具体币种、入账和奖励弹窗由项目处理。
class PSFortuneRewardRequest {
  const PSFortuneRewardRequest({
    required this.rewardId,
    required this.taskId,
    required this.placement,
    this.rewardStage,
    this.rewardAmount,
    this.rewardConfigKey,
  });

  final String rewardId;
  final String taskId;
  final PSFortunePlacement placement;
  final int? rewardStage;
  final double? rewardAmount;
  final String? rewardConfigKey;
}

/// 一次广告点击对应的落地页会话。版位补拉时仍保留被点广告的任务和奖励参数。
class PSFortuneLandingSession {
  PSFortuneLandingSession({
    required PSFortunePlacement placement,
    required Uri landingPage,
    String? taskId,
    String? rewardId,
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
  }) : this._(
         owner: null,
         placement: placement,
         landingPage: landingPage,
         taskId: taskId,
         rewardId: rewardId ?? taskId,
         rewardStage: rewardStage,
         rewardAmount: rewardAmount,
         rewardConfigKey: rewardConfigKey,
       );

  PSFortuneLandingSession._({
    required PSFortuneAds? owner,
    required this.placement,
    required Uri landingPage,
    required String? taskId,
    required this.rewardId,
    this.rewardStage,
    this.rewardAmount,
    this.rewardConfigKey,
    String? creativeId,
    bool fromPopup = false,
  }) : _owner = owner,
       _creativeId = creativeId,
       _fromPopup = fromPopup,
       _landingPage = landingPage,
       _taskId = taskId;

  final PSFortuneAds? _owner;
  final String? _creativeId;
  final bool _fromPopup;
  final PSFortunePlacement placement;
  final String? rewardId;
  final int? rewardStage;
  final double? rewardAmount;
  final String? rewardConfigKey;
  Uri _landingPage;
  String? _taskId;
  bool _opened = false;
  bool _finishing = false;
  bool _verified = false;
  Future<bool> Function(PSFortuneRewardRequest)? _onCompleted;
  Future<void>? _returnWork;
  Future<void>? _foregroundReturn;

  Uri get landingPage => _landingPage;
  String? get taskId => _taskId;
}

class _PlacementResult {
  const _PlacementResult({
    this.creative,
    this.payoutOffers = const [],
    this.requestFailed = false,
  });

  final PSFortuneCreative? creative;
  final List<PSFortunePayoutOffer> payoutOffers;
  final bool requestFailed;
}

/// 管理任务广告的版位、曝光点击、落地页会话和待发奖记录。
class PSFortuneAds {
  PSFortuneAds({
    FortuneAds Function(FortuneAdsHeaders)? createApi,
    Future<Directory> Function()? cacheDirectory,
    http.Client? mediaClient,
    PSFortuneAdsLog? logger,
    Future<bool> Function(PSFortuneRewardRequest)? onRewardCompleted,
    Map<PSFortunePlacement, String> placementTags = const {},
  }) : _createApi = createApi,
       _cacheDirectory = cacheDirectory ?? getApplicationCacheDirectory,
       _sessionDirectory = cacheDirectory ?? getApplicationSupportDirectory,
       _mediaClient = mediaClient ?? http.Client(),
       _logger = logger ?? PSFortuneAdsLog.instance,
       _rewardHandler = onRewardCompleted,
       _placementTags = Map.unmodifiable(placementTags);

  static final instance = PSFortuneAds();

  static const _maxImageBytes = 5 * 1024 * 1024;
  static const _maxImageSide = 4096;
  static const _maxTrackingLogBytes = 64 * 1024;
  static const _requestTimeout = Duration(seconds: 10);
  static const _storagePath = 'fortune_ads/production';

  final FortuneAds Function(FortuneAdsHeaders)? _createApi;
  final Future<Directory> Function() _cacheDirectory;
  final Future<Directory> Function() _sessionDirectory;
  final http.Client _mediaClient;
  final PSFortuneAdsLog _logger;
  final Map<PSFortunePlacement, String> _placementTags;
  final _active = {
    for (final placement in PSFortunePlacement.values)
      placement: ValueNotifier<PSFortuneCreative?>(null),
  };
  final _payoutOffers = ValueNotifier<List<PSFortunePayoutOffer>>(const []);
  final _payoutRewarded = <String>{};
  final _payoutRewardIdsByTask = <String, String>{};
  final _rewardClaims = <String, Future<bool>>{};
  final _pendingLandings = <String, PSFortuneLandingSession>{};
  final _pendingChecks = <String, Future<void>>{};
  final _landings = <PSFortunePlacement, PSFortuneLandingSession>{};
  final _exposedCreatives =
      <
        PSFortunePlacement,
        ({PSFortuneCreative creative, PSFortuneLandingSession session})
      >{};
  final _initialOffers = <PSFortunePlacement, Future<void>>{};
  Set<PSFortunePlacement> _enabledPlacements = const {};
  final _requests = <PSFortunePlacement, Future<_PlacementResult?>>{};
  final _refreshTokens = <PSFortunePlacement, Object>{};
  final _firstImpressions = <(PSFortunePlacement, bool)>{};
  final _initialPayoutImpressionIds = <String>{};
  late final _tracking = FortuneTrackingQueue(
    send: _sendTracking,
    maxRetries: 0,
  );

  Future<void>? _startup;
  late FutureOr<PSFortuneRequestTargeting> Function(PSFortunePlacement)
  _currentTargeting;
  Future<void>? _retryDrain;
  Future<void>? _payoutRefresh;
  Future<void>? _payoutRefill;
  FortuneAds? _api;
  FortuneSessionStore? _sessionStore;
  FortuneRetryStore? _retryStore;
  PSFortuneLandingSession? _backgroundLanding;
  Future<_PlacementResult?> Function(PSFortunePlacement)? _loadPlacement;
  Future<bool> Function(PSFortuneRewardRequest)? _rewardHandler;
  PSFortuneEventReporter? _eventReporter;
  bool _foreground = true;
  bool _disposed = false;
  int _payoutTaskCount = 1;
  int _nextMediaRequestId = 0;
  static final _trackingProcessId = DateTime.now().microsecondsSinceEpoch;
  static int _nextTrackingEventId = 0;

  ValueListenable<PSFortuneCreative?> creative(PSFortunePlacement placement) =>
      _active[placement]!;

  ValueListenable<List<PSFortunePayoutOffer>> get payoutOffers => _payoutOffers;

  int get payoutTaskCount => _payoutTaskCount;

  /// 下次打开落地页时使用，不影响已打开的页面和当前广告批次。
  bool openLandingExternally = false;

  /// 每个入口在本次进程中只上报第一次真实曝光。
  bool claimFirstImpression(
    PSFortunePlacement placement, {
    bool popup = false,
  }) => _firstImpressions.add((placement, popup));

  /// 冷启动下发的提现任务各自最多发一次合作方曝光回调。
  bool claimFirstPayoutImpression(PSFortunePayoutOffer offer) =>
      _initialPayoutImpressionIds.remove(offer.rewardId);

  void setEventReporter(PSFortuneEventReporter? reporter) {
    _eventReporter = reporter;
  }

  /// 供接入方上报单独收到的确认收入回传。
  void reportConfirmedRevenue(
    PSFortunePlacement placement, {
    required num amount,
    bool popup = false,
  }) {
    if (amount.isFinite && amount > 0) {
      _reportEvent(
        PSFortunePlacementEvent.revenue,
        placement,
        popup: popup,
        revenue: amount,
      );
    }
  }

  void _reportEvent(
    PSFortunePlacementEvent event,
    PSFortunePlacement placement, {
    bool popup = false,
    num? revenue,
  }) {
    try {
      _eventReporter?.call(event, placement, popup: popup, revenue: revenue);
    } catch (_) {
      // 宿主埋点的异常不影响拉取或任务核验。
    }
  }

  Future<void> setRewardHandler(
    Future<bool> Function(PSFortuneRewardRequest)? handler,
  ) {
    _rewardHandler = handler;
    return _resumePendingLandings();
  }

  /// 回到前台时核验进入后台前最后打开的广告落地页。
  void setAppForeground(bool foreground) {
    if (_disposed || _foreground == foreground) return;
    _foreground = foreground;
    if (foreground) unawaited(_retryPending());
    _tracking.setForeground(foreground);
    _api?.setTrackingForeground(foreground);
    if (!foreground) {
      _backgroundLanding = _landings.values
          .where((session) => session._opened && !session._finishing)
          .lastOrNull;
      _backgroundLanding?._foregroundReturn = null;
      return;
    }
    final session = _backgroundLanding;
    _backgroundLanding = null;
    unawaited(_resumePendingLandings());
    if (session == null || !_isActiveLanding(session) || session._finishing) {
      return;
    }
    final work = _queueLandingReturn(session, session._onCompleted);
    session._foregroundReturn = work;
    unawaited(work);
  }

  void dispose() {
    if (_disposed) return;
    setAppForeground(false);
    _disposed = true;
    _tracking.dispose();
    _api?.close();
    _mediaClient.close();
  }

  /// 启动时预取。配置更新只补拉新开启的版位，保留未完成的提现批次。
  Future<void> prefetch({
    required FortuneAdsHeaders headers,
    required bool isOrganicUser,
    required bool isNewUser,
    int payoutTaskCount = 1,
    FutureOr<PSFortuneRequestTargeting> Function(PSFortunePlacement)?
    currentTargeting,
    Iterable<PSFortunePlacement> placements = PSFortunePlacement.values,
  }) async {
    if (_disposed) return;
    _currentTargeting =
        currentTargeting ??
        (_) => (
          isOrganicUser: isOrganicUser,
          isNewUser: isNewUser,
          payoutTaskCount: payoutTaskCount,
        );
    final next = placements.toSet();
    final added = next.difference(_enabledPlacements);
    final removed = _enabledPlacements.difference(next);
    _enabledPlacements = next;
    if (_startup == null || added.contains(PSFortunePlacement.tasks)) {
      _payoutTaskCount = _positiveTaskCount(payoutTaskCount);
    }
    _startup ??= _initialize(headers);
    for (final placement in removed) {
      _refreshTokens.remove(placement);
      _exposedCreatives.remove(placement);
      if (placement == PSFortunePlacement.tasks) {
        _initialPayoutImpressionIds.clear();
        _payoutOffers.value = const [];
      } else {
        _active[placement]!.value = null;
      }
    }
    for (final placement in added) {
      _initialOffers[placement] ??= _loadInitialOffer(placement).whenComplete(
        () {
          _initialOffers.remove(placement);
        },
      );
    }
    await Future.wait([_startup!, ..._initialOffers.values]);
  }

  Future<void> _initialize(FortuneAdsHeaders headers) async {
    final api =
        _createApi?.call(headers) ??
        FortuneAds(headers: () => headers, requestLogger: _log);
    _api = api;
    api.setTrackingForeground(_foreground);
    final directory = _openCache();
    final sessionDirectory = _openLandingJournal(headers);
    final store = _sessionStore = FortuneSessionStore(() => sessionDirectory);
    _retryStore = FortuneRetryStore(() => sessionDirectory);
    final restore = _restoreLandingJournal(store);

    Future<_PlacementResult?> load(PSFortunePlacement placement) async {
      await restore;
      if (_disposed || !_enabledPlacements.contains(placement)) return null;
      return _load(
        api,
        directory,
        placement,
        _currentTargeting,
        appVersion: headers.appVersion,
      );
    }

    _loadPlacement = load;
    await Future.wait([restore, _retryPending()]);
  }

  Future<void> _loadInitialOffer(PSFortunePlacement placement) async {
    final result = await _requestOffer(placement);
    if (result == null ||
        _disposed ||
        !_enabledPlacements.contains(placement)) {
      return;
    }
    _publish(placement, result);
    if (placement == PSFortunePlacement.tasks) {
      _initialPayoutImpressionIds.addAll(
        _payoutOffers.value.map((offer) => offer.rewardId),
      );
    }
  }

  Future<void> _retryPending() {
    final store = _retryStore;
    if (store == null || _loadPlacement == null || !_foreground || _disposed) {
      return Future<void>.value();
    }
    return _retryDrain ??= _drainRetries(store).whenComplete(() {
      _retryDrain = null;
    });
  }

  Future<void> _drainRetries(FortuneRetryStore store) async {
    final entries = await store.snapshot();
    await Future.wait([
      for (final entry in entries.entries) _retryRecord(store, entry),
    ]);
  }

  Future<void> _retryRecord(
    FortuneRetryStore store,
    MapEntry<String, Map<String, dynamic>> entry,
  ) async {
    if (!_foreground || _disposed) return;
    final record = entry.value;
    final placement = PSFortunePlacement.values
        .asNameMap()[record['placement']];
    final name = record['name'];
    final url = _webUri(record['url']);
    // 旧版缓存的启动请求不再补发，只保留曝光和点击。
    if (entry.key.startsWith('startup:') ||
        placement == null ||
        url == null ||
        (name != 'impression' && name != 'click')) {
      await store.remove(entry.key);
      return;
    }
    if (!await _claimRetry(store, entry)) return;
    try {
      await _sendTracking(
        FortuneTrackingEvent(
          id: entry.key,
          placement: placement.name,
          name: name as String,
          url: url,
        ),
        2,
      );
    } catch (_) {
      // The failed replay has already been removed from persistent storage.
    }
  }

  Future<bool> _claimRetry(
    FortuneRetryStore store,
    MapEntry<String, Map<String, dynamic>> entry,
  ) async {
    // Claim the persisted retry before sending so a restart cannot replay it again.
    if (!_foreground || _disposed || !await store.remove(entry.key)) {
      return false;
    }
    if (_foreground && !_disposed) return true;
    await store.put(entry.key, entry.value);
    return false;
  }

  Future<_PlacementResult?> _requestOffer(PSFortunePlacement placement) {
    final load = _loadPlacement;
    if (_disposed || load == null || !_enabledPlacements.contains(placement)) {
      return Future.value(null);
    }
    Future<_PlacementResult?> loadWithRetry() async {
      final result = await load(placement);
      if (_disposed || !_enabledPlacements.contains(placement)) return null;
      if (result != null && !result.requestFailed) return result;
      _log({
        'event': 'retry',
        'source': 'offer',
        'placement': placement.name,
        'attempt': 2,
      });
      return load(placement);
    }

    return _requests[placement] ??= loadWithRetry().whenComplete(() {
      _requests.remove(placement);
    });
  }

  void _publish(PSFortunePlacement placement, _PlacementResult result) {
    if (placement == PSFortunePlacement.tasks) {
      _publishPayoutOffers(result.payoutOffers);
    } else {
      _active[placement]!.value = result.creative;
    }
  }

  Future<void> _refreshPlacement(PSFortunePlacement placement) async {
    if (_disposed || !_enabledPlacements.contains(placement)) return;
    final token = _refreshTokens[placement] = Object();
    await _initialOffers[placement];
    if (_disposed || !identical(_refreshTokens[placement], token)) {
      return;
    }
    final result = await _requestOffer(placement);
    if (!_disposed && identical(_refreshTokens[placement], token)) {
      _publish(placement, result ?? const _PlacementResult());
    }
  }

  /// 锁定本次落地页和任务，等落地页返回后再请求下一条素材。
  PSFortuneLandingSession? beginCreativeClick(
    PSFortuneCreative offer, {
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
  }) {
    final placement = offer.placement;
    final active = _active[placement]!;
    if (!identical(active.value, offer) || _landings.containsKey(placement)) {
      return null;
    }
    final exposed = _exposedCreatives[placement];
    final currentTask = identical(exposed?.creative, offer)
        ? exposed!.session
        : null;
    final session = _createTaskSession(
      placement,
      currentTask?.landingPage ?? offer.landingPage,
      currentTask?.taskId ?? offer.taskId,
      rewardId: currentTask?.rewardId,
      rewardStage: rewardStage,
      rewardAmount: rewardAmount,
      rewardConfigKey: rewardConfigKey,
      creativeId: offer._creativeId,
      fromPopup: placement.isIcon && offer.popupImageBytes != null,
    );
    _landings[placement] = session;
    unawaited(reportClick(offer));
    return session;
  }

  /// 保留提现任务列表，补拉成功后原位更新被点击的任务行。
  PSFortuneLandingSession? beginPayoutClick(PSFortunePayoutOffer offer) {
    const placement = PSFortunePlacement.tasks;
    if (!_payoutOffers.value.contains(offer) ||
        offer.completed ||
        _landings.containsKey(placement)) {
      return null;
    }
    final session = _createTaskSession(
      placement,
      offer.landingPage,
      offer.taskId,
      rewardId: _payoutRewardIdsByTask[offer.taskId] ?? offer.rewardId,
      creativeId: offer._creativeId,
    );
    _landings[placement] = session;
    unawaited(reportPayoutClick(offer));
    return session;
  }

  PSFortuneLandingSession _createTaskSession(
    PSFortunePlacement placement,
    Uri page,
    String? taskId, {
    String? rewardId,
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
    String? creativeId,
    bool fromPopup = false,
  }) {
    final canonicalId = rewardId ?? _payoutRewardIdsByTask[taskId] ?? taskId;
    if (taskId != null && canonicalId != null) {
      _payoutRewardIdsByTask[taskId] = canonicalId;
    }
    return PSFortuneLandingSession._(
      owner: this,
      placement: placement,
      landingPage: page,
      taskId: taskId,
      rewardId: canonicalId,
      rewardStage: rewardStage,
      rewardAmount: rewardAmount,
      rewardConfigKey: rewardConfigKey,
      creativeId: creativeId,
      fromPopup: fromPopup,
    );
  }

  bool _isActiveLanding(PSFortuneLandingSession session) =>
      identical(session._owner, this) &&
      identical(_landings[session.placement], session);

  bool _matchesLandingStatus(PSFortuneLandingSession session, Map status) {
    final type = status['type'];
    if (type is! int || (type != 0 && type != 1)) return false;
    final knownReward = _payoutRewardIdsByTask[_taskId(status['music'])];
    final creativeId = status['transiti']?.toString();
    return (knownReward == null || knownReward == session.rewardId) &&
        (creativeId == null ||
            session._creativeId == null ||
            creativeId == session._creativeId);
  }

  void _applyLandingTaskId(PSFortuneLandingSession session, String? taskId) {
    final rewardId = session.rewardId;
    if (taskId == null || rewardId == null) return;
    final knownReward = _payoutRewardIdsByTask[taskId];
    if (knownReward != null && knownReward != rewardId) return;
    _payoutRewardIdsByTask[taskId] = rewardId;
    session._taskId = taskId;
  }

  /// 仅在实际打开落地页后标记，供返回时判断是否可以查询任务。
  void markLandingOpened(
    PSFortuneLandingSession session, {
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
  }) {
    if (!_isActiveLanding(session) || session._opened) return;
    session._opened = true;
    session._onCompleted = onCompleted;
    // 保持落地页实际打开的顺序，前后台切换只记录最上层广告。
    _landings.remove(session.placement);
    _landings[session.placement] = session;
  }

  /// 关闭 POP 或跳转未打开时，释放会话并结束本次点击流程。
  void cancelLanding(PSFortuneLandingSession session) {
    if (!_isActiveLanding(session) || session._opened || session._finishing) {
      return;
    }
    _releaseLanding(session);
  }

  /// 落地页关闭时核验原任务，同一趟外跳沿用回到前台的核验。
  Future<void> finishLanding(
    PSFortuneLandingSession session, {
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
    bool fromExternalReturn = false,
  }) async {
    if (!_isActiveLanding(session) || !session._opened || session._finishing) {
      return;
    }
    session._finishing = true;
    try {
      final backgroundReturn = fromExternalReturn
          ? session._foregroundReturn
          : null;
      await (backgroundReturn ??
          _queueLandingReturn(session, onCompleted ?? session._onCompleted));
    } finally {
      _releaseLanding(session);
    }
  }

  Future<void> _queueLandingReturn(
    PSFortuneLandingSession session,
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
  ) {
    final previous = session._returnWork;
    if (previous == null && session.placement.isRewardBanner) {
      // 已点击的横幅随弹窗退场，重开时等返回流程填充新素材。
      _active[session.placement]!.value = null;
    }
    return session._returnWork = previous == null
        ? _refreshReturnedLanding(session, onCompleted)
        : previous.then((_) => _refreshReturnedLanding(session, onCompleted));
  }

  Future<void> _refreshReturnedLanding(
    PSFortuneLandingSession session,
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
  ) async {
    if (_disposed) return;
    try {
      final rewardId = session.rewardId;
      if (rewardId == null || session.taskId == null) return;
      if (!_payoutRewarded.contains(rewardId)) {
        // 同一任务可以再次点击。保留尚未结算的原会话及其固定奖励参数。
        _pendingLandings.putIfAbsent(rewardId, () => session);
        await _saveLandingJournal();
      }
      await _checkTaskSession(
        session,
        onCompleted ?? _rewardHandler,
        recheckInFlight: true,
        refreshStatus: true,
      );
    } finally {
      if (session.placement == PSFortunePlacement.tasks) {
        await _refreshCompletedPayoutBatch();
      } else {
        await _refreshPlacement(session.placement);
      }
    }
  }

  Future<void> _checkPendingLanding(
    PSFortuneLandingSession session,
    Future<bool> Function(PSFortuneRewardRequest)? handler, {
    bool refreshStatus = false,
  }) {
    final rewardId = session.rewardId;
    if (rewardId == null || !identical(_pendingLandings[rewardId], session)) {
      return Future.value();
    }
    return _checkTaskSession(session, handler, refreshStatus: refreshStatus);
  }

  Future<void> _checkTaskSession(
    PSFortuneLandingSession session,
    Future<bool> Function(PSFortuneRewardRequest)? handler, {
    bool recheckInFlight = false,
    bool refreshStatus = false,
  }) {
    final rewardId = session.rewardId;
    if (_disposed ||
        rewardId == null ||
        (!refreshStatus &&
            (!_foreground || _payoutRewarded.contains(rewardId)))) {
      return Future<void>.value();
    }
    final ongoing = _pendingChecks[rewardId];
    if (ongoing != null) {
      // A return or a close can follow an impression query sent before completion.
      return recheckInFlight
          ? ongoing.then(
              (_) => _checkTaskSession(
                session,
                handler,
                refreshStatus: refreshStatus,
              ),
            )
          : ongoing;
    }
    final pending = _pendingLandings[rewardId] ?? session;
    return _pendingChecks[rewardId] =
        _verifyLanding(
          pending,
          rewardId,
          handler,
          refreshStatus: refreshStatus,
        ).whenComplete(() {
          _pendingChecks.remove(rewardId);
        });
  }

  Future<void> _verifyLanding(
    PSFortuneLandingSession session,
    String rewardId,
    Future<bool> Function(PSFortuneRewardRequest)? handler, {
    required bool refreshStatus,
  }) async {
    final taskId = session.taskId;
    if (taskId == null) return;
    if (_payoutRewarded.contains(rewardId) || session._verified) {
      if (refreshStatus) {
        await _fetchTaskStatus(
          taskId,
          session.placement,
          popup: session._fromPopup,
        );
      }
    } else {
      final status = await _fetchTaskStatus(
        taskId,
        session.placement,
        popup: session._fromPopup,
      );
      if (_disposed ||
          status == null ||
          !_matchesLandingStatus(session, status)) {
        return;
      }
      // The landing may have closed and saved its reward terms during the request.
      final saved = _pendingLandings[rewardId];
      if (saved != null && !identical(saved, session)) {
        if (!_matchesLandingStatus(saved, status)) return;
        session = saved;
      }
      // music 可能轮换。使用固定 rewardId 去重，并保存最新的 taskId。
      _applyLandingTaskId(session, _taskId(status['music']));
      session._landingPage = _webUri(status['dirt']) ?? session.landingPage;
      session._verified = status['type'] == 1;
      if (session.placement == PSFortunePlacement.tasks) {
        _applyPayoutLandingStatus(rewardId, status);
      }
      if (!session._verified) {
        _pendingLandings.remove(rewardId);
      } else if (!_payoutRewarded.contains(rewardId)) {
        _pendingLandings[rewardId] = session;
        _reportEvent(
          PSFortunePlacementEvent.taskComplete,
          session.placement,
          popup: session._fromPopup,
        );
      }
      await _saveLandingJournal();
    }
    if (!session._verified || _payoutRewarded.contains(rewardId)) return;
    final credited = await _claimReward(
      PSFortuneRewardRequest(
        rewardId: rewardId,
        taskId: session.taskId ?? taskId,
        placement: session.placement,
        rewardStage: session.rewardStage,
        rewardAmount: session.rewardAmount,
        rewardConfigKey: session.rewardConfigKey,
      ),
      handler,
    );
    if (credited) {
      _pendingLandings.remove(rewardId);
      if (session.placement == PSFortunePlacement.tasks) {
        _completePayoutOffer(session, rewardId);
      }
      await _saveLandingJournal();
    }
  }

  Future<bool> _claimReward(
    PSFortuneRewardRequest request,
    Future<bool> Function(PSFortuneRewardRequest)? handler,
  ) async {
    final id = request.rewardId;
    if (_payoutRewarded.contains(id)) return true;
    if (handler == null || !_foreground || _disposed) return false;
    return _rewardClaims[id] ??= Future.sync(() => handler(request))
        .then((credited) {
          if (credited) _payoutRewarded.add(id);
          return credited;
        }, onError: (Object _, StackTrace _) => false)
        .whenComplete(() {
          _rewardClaims.remove(id);
        });
  }

  Future<void> _resumePendingLandings({bool recoverUnverified = false}) async {
    if (!_foreground || _rewardHandler == null) return;
    await Future.wait([
      for (final session in _pendingLandings.values)
        if ((session._verified || recoverUnverified) &&
            !_isActiveLanding(session))
          _checkPendingLanding(session, _rewardHandler),
    ]);
  }

  Future<void> _restoreLandingJournal(FortuneSessionStore store) async {
    final saved = await store.read();
    if (saved['aliases'] case Map aliases) {
      for (final entry in aliases.entries) {
        final taskId = _taskId(entry.key);
        final rewardId = _taskId(entry.value);
        if (taskId != null && rewardId != null) {
          _payoutRewardIdsByTask[taskId] = rewardId;
        }
      }
    }
    if (saved['credited'] case List credited) {
      _payoutRewarded.addAll(credited.map(_taskId).nonNulls);
    }
    if (saved['pending'] case List pending) {
      for (final row in pending.whereType<Map>()) {
        final taskId = _taskId(row['taskId']);
        final rewardId = _taskId(row['rewardId']);
        final landingPage = _webUri(row['landingPage']);
        final placement = PSFortunePlacement.values
            .where((placement) => placement.name == row['placement'])
            .firstOrNull;
        if (taskId == null ||
            rewardId == null ||
            landingPage == null ||
            placement == null ||
            _payoutRewarded.contains(rewardId)) {
          continue;
        }
        _pendingLandings[rewardId] = PSFortuneLandingSession._(
          owner: this,
          placement: placement,
          landingPage: landingPage,
          taskId: taskId,
          rewardId: rewardId,
          rewardStage: row['rewardStage'] is int ? row['rewardStage'] : null,
          rewardAmount: row['rewardAmount'] is num
              ? (row['rewardAmount'] as num).toDouble()
              : null,
          rewardConfigKey: row['rewardConfigKey'] is String
              ? row['rewardConfigKey'] as String
              : null,
          creativeId: row['creativeId'] is String ? row['creativeId'] : null,
          fromPopup: row['fromPopup'] == true,
        ).._verified = row['verified'] == true;
      }
    }
    unawaited(_resumePendingLandings(recoverUnverified: true));
  }

  Future<void> _saveLandingJournal() async {
    await _sessionStore?.write({
      'aliases': {
        for (final entry in _payoutRewardIdsByTask.entries)
          if (entry.key != entry.value) entry.key: entry.value,
      },
      'credited': _payoutRewarded.toList(),
      'pending': [
        for (final session in _pendingLandings.values)
          {
            'placement': session.placement.name,
            'taskId': session.taskId,
            'rewardId': session.rewardId,
            'landingPage': '${session.landingPage}',
            'rewardStage': session.rewardStage,
            if (session.rewardAmount?.isFinite == true)
              'rewardAmount': session.rewardAmount,
            'rewardConfigKey': ?session.rewardConfigKey,
            'creativeId': session._creativeId,
            if (session._fromPopup) 'fromPopup': true,
            'verified': session._verified,
          },
      ],
    });
  }

  void _releaseLanding(PSFortuneLandingSession session) {
    if (!_isActiveLanding(session)) return;
    _landings.remove(session.placement);
  }

  /// 查的是已点击的 Offer，横幅刷新后仍使用原来的任务 ID。
  Future<bool> queryTaskStatus(PSFortuneCreative clicked) async {
    final taskId = clicked.taskId;
    if (taskId == null) return false;
    final status = await _fetchTaskStatus(taskId, clicked.placement);
    return status?['type'] == 1 && status?['type'] is int;
  }

  /// 位置 5 用服务端核验任务是否完成，以及滚动更新的任务 ID。
  Future<PSFortuneIconTaskStatus?> queryIconTaskStatus(
    String taskId, {
    PSFortunePlacement? placement,
  }) async {
    final source =
        placement ??
        _active.entries
            .where(
              (entry) =>
                  entry.key.isIcon && entry.value.value?.taskId == taskId,
            )
            .singleOrNull
            ?.key;
    final status = await _fetchTaskStatus(taskId, source);
    if (status == null) return null;
    final type = status['type'];
    if (type is! int || (type != 0 && type != 1)) return null;
    return PSFortuneIconTaskStatus(
      completed: type == 1,
      nextTaskId: _taskId(status['music']),
      nextLandingPage: _webUri(status['dirt']),
    );
  }

  Future<Map?> _fetchTaskStatus(
    String taskId,
    PSFortunePlacement? placement, {
    bool popup = false,
  }) async {
    if (taskId.trim().isEmpty) return null;
    final rows = await _fetchTaskStatuses([taskId], placement, popup: popup);
    return switch (rows) {
      [Map status] => status,
      _ => null,
    };
  }

  Future<List<dynamic>?> _fetchTaskStatuses(
    List<String> taskIds,
    PSFortunePlacement? placement, {
    bool popup = false,
  }) async {
    final api = _api;
    if (api == null) return null;
    try {
      final response = await api.fetchTaskStatus(checkIds: taskIds);
      final data = response.data;
      if (response.statusCode != 200 || data?['stay'] != 200) return null;
      final rows = data?['pizza'];
      if (rows is! List) return null;
      if (placement != null) {
        for (final row in rows.whereType<Map>()) {
          if (row['mobile'] case final num amount) {
            reportConfirmedRevenue(placement, amount: amount, popup: popup);
          }
        }
      }
      return rows;
    } catch (_) {
      // 请求和响应由 FortuneAds 记录，查询失败无需阻塞用户操作。
      return null;
    }
  }

  Future<void> reportImpression(PSFortuneCreative creative) =>
      _report(creative.impressionUrl, 'impression', creative.placement);

  Future<void> reportClick(PSFortuneCreative creative) =>
      _report(creative.clickUrl, 'click', creative.placement);

  Future<void> reportPayoutImpression(PSFortunePayoutOffer offer) =>
      _report(offer.impressionUrl, 'impression', PSFortunePlacement.tasks);

  Future<void> reportPayoutClick(PSFortunePayoutOffer offer) =>
      _report(offer.clickUrl, 'click', PSFortunePlacement.tasks);

  /// 核验已曝光的具体素材。预取的素材没有进入当前任务检查。
  Future<void> verifyCreativeImpression(
    PSFortuneCreative creative, {
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
    bool fromPopup = false,
  }) {
    final placement = creative.placement;
    if (_disposed ||
        creative.taskId == null ||
        !identical(_active[placement]!.value, creative)) {
      return Future<void>.value();
    }
    final exposed = _exposedCreatives[placement];
    final previous = identical(exposed?.creative, creative)
        ? exposed!.session
        : null;
    final session = previous != null && previous.rewardStage == rewardStage
        ? previous
        : _createTaskSession(
            placement,
            previous?.landingPage ?? creative.landingPage,
            previous?.taskId ?? creative.taskId,
            rewardId: previous?.rewardId,
            rewardStage: rewardStage,
            rewardAmount: rewardAmount,
            rewardConfigKey: rewardConfigKey,
            creativeId: creative._creativeId,
            fromPopup: fromPopup,
          );
    _exposedCreatives[placement] = (creative: creative, session: session);

    final landing = _landings[placement];
    return _checkTaskSession(
      landing != null && landing.rewardId == session.rewardId
          ? landing
          : session,
      _rewardHandler,
      recheckInFlight: true,
      refreshStatus: true,
    );
  }

  Future<void> verifyPayoutImpression(
    PSFortunePayoutOffer offer,
    Future<bool> Function(String rewardId) onCompleted,
  ) => verifyPayoutImpressions([offer], onCompleted);

  /// 同一帧新曝光的提现任务共用一次状态查询。
  Future<void> verifyPayoutImpressions(
    Iterable<PSFortunePayoutOffer> offers,
    Future<bool> Function(String rewardId) onCompleted,
  ) {
    final rewardIds = offers.map((offer) => offer.rewardId).toSet();
    if (_disposed || rewardIds.isEmpty) return Future<void>.value();
    return _refreshCurrentPayoutTasks(
      (request) => onCompleted(request.rewardId),
      rewardIds: rewardIds,
    );
  }

  /// 进入提现页时批量同步当前任务。落地页中的任务按原会话核验。
  Future<void> refreshPayoutTaskStatus(
    Future<bool> Function(String rewardId) onCompleted,
  ) => _refreshCurrentPayoutTasks((request) => onCompleted(request.rewardId));

  Future<void> _refreshCurrentPayoutTasks(
    Future<bool> Function(PSFortuneRewardRequest) onCompleted, {
    Set<String>? rewardIds,
  }) {
    final running = _payoutRefresh;
    if (running != null) {
      if (rewardIds == null) return running;
      return running.then(
        (_) => _refreshCurrentPayoutTasks(onCompleted, rewardIds: rewardIds),
      );
    }
    return _payoutRefresh =
        _refreshPayoutTaskStatus(
          onCompleted,
          rewardIds: rewardIds,
        ).whenComplete(() {
          _payoutRefresh = null;
        });
  }

  Future<void> _refreshPayoutTaskStatus(
    Future<bool> Function(PSFortuneRewardRequest) onCompleted, {
    required Set<String>? rewardIds,
  }) async {
    await _initialOffers[PSFortunePlacement.tasks];
    final offers = [
      for (final offer in _payoutOffers.value)
        if (rewardIds == null || rewardIds.contains(offer.rewardId)) offer,
    ];
    if (_disposed || !_foreground || _api == null || offers.isEmpty) return;

    final activeRewardId = _landings[PSFortunePlacement.tasks]?.rewardId;
    final returning = [
      for (final offer in offers)
        if (_pendingLandings[offer.rewardId] case final session?
            when session.placement == PSFortunePlacement.tasks &&
                offer.rewardId != activeRewardId)
          session,
    ];
    final pending = {
      for (final offer in offers)
        if ((rewardIds != null || !offer.completed) &&
            !_hasPayoutLanding(offer.rewardId))
          offer.rewardId: offer,
    };
    await Future.wait([
      for (final session in returning)
        _checkPendingLanding(
          session,
          onCompleted,
          refreshStatus: rewardIds != null,
        ),
    ]);
    final completions = <PSFortuneLandingSession>[];
    if (pending.isNotEmpty) {
      try {
        final rows = await _fetchTaskStatuses(
          pending.values.map((offer) => offer.taskId).toList(),
          PSFortunePlacement.tasks,
        );
        if (rows != null) {
          final matches = _matchPayoutStatuses(pending.values.toList(), rows);
          if (matches.isNotEmpty) {
            final current = [..._payoutOffers.value];
            var changed = false;
            for (var index = 0; index < current.length; index++) {
              final offer = current[index];
              final status = matches[offer.rewardId];
              if (status == null ||
                  offer.completed ||
                  !identical(pending[offer.rewardId], offer) ||
                  _hasPayoutLanding(offer.rewardId)) {
                continue;
              }
              final updated = _updatePayoutOffer(offer, status);
              current[index] = updated;
              changed = true;
              if (updated.completed &&
                  !_payoutRewarded.contains(offer.rewardId)) {
                // 新批次可能已经下发，先保留已核验但尚未入账的奖励。
                final session = _createTaskSession(
                  PSFortunePlacement.tasks,
                  updated.landingPage,
                  updated.taskId,
                  rewardId: updated.rewardId,
                  creativeId: updated._creativeId,
                ).._verified = true;
                _pendingLandings[updated.rewardId] = session;
                completions.add(session);
              }
            }
            if (changed) {
              _payoutOffers.value = List.unmodifiable(current);
              for (final session in completions) {
                _reportEvent(
                  PSFortunePlacementEvent.taskComplete,
                  session.placement,
                );
              }
              await _saveLandingJournal();
            }
          }
        }
      } catch (_) {
        // 当前任务保留，等待下一次曝光或返回事件查询状态。
      }
    }

    for (final session in completions) {
      await _checkPendingLanding(session, onCompleted);
    }
    await _refreshCompletedPayoutBatch();
  }

  Future<void> _refreshCompletedPayoutBatch() {
    final running = _payoutRefill;
    if (running != null) return running;
    final offers = _payoutOffers.value;
    if (offers.isEmpty || offers.any((offer) => !offer.completed)) {
      return Future<void>.value();
    }
    return _payoutRefill = _refreshPlacement(PSFortunePlacement.tasks)
        .whenComplete(() {
          _payoutRefill = null;
        });
  }

  bool _hasPayoutLanding(String rewardId) =>
      _landings[PSFortunePlacement.tasks]?.rewardId == rewardId ||
      _pendingLandings[rewardId]?.placement == PSFortunePlacement.tasks;

  Map<String, Map> _matchPayoutStatuses(
    List<PSFortunePayoutOffer> offers,
    List rows,
  ) {
    final candidates = rows
        .whereType<Map>()
        .where(
          (row) => row['type'] is int && (row['type'] == 0 || row['type'] == 1),
        )
        .toList();
    final matches = <String, Map>{};
    final used = <Map>{};
    final statusIds = <String, int>{};
    for (final row in candidates) {
      final id = _taskId(row['music']);
      if (id != null) {
        statusIds.update(id, (count) => count + 1, ifAbsent: () => 1);
      }
    }

    bool canBeRotated(Map row) {
      final id = _taskId(row['music']);
      return id == null ||
          (statusIds[id] == 1 && !_payoutRewardIdsByTask.containsKey(id));
    }

    for (final offer in offers) {
      final exact = candidates.where((row) => row['music'] == offer.taskId);
      final known = exact.isNotEmpty
          ? exact
          : candidates.where(
              (row) =>
                  _payoutRewardIdsByTask[_taskId(row['music'])] ==
                  offer.rewardId,
            );
      if (known.length == 1) {
        matches[offer.rewardId] = known.single;
        used.add(known.single);
      }
    }
    for (final offer in offers) {
      final creativeId = offer._creativeId;
      if (matches.containsKey(offer.rewardId) ||
          creativeId == null ||
          offers.where((other) => other._creativeId == creativeId).length !=
              1) {
        continue;
      }
      final matchingCreative = candidates.where(
        (row) =>
            !used.contains(row) &&
            canBeRotated(row) &&
            row['transiti']?.toString() == creativeId,
      );
      if (matchingCreative.length == 1) {
        matches[offer.rewardId] = matchingCreative.single;
        used.add(matchingCreative.single);
      }
    }
    if (matches.isEmpty &&
        offers.length == 1 &&
        rows.length == 1 &&
        candidates.length == 1) {
      final offer = offers.single;
      final row = candidates.single;
      final responseCreativeId = row['transiti']?.toString();
      if (canBeRotated(row) &&
          (offer._creativeId == null ||
              responseCreativeId == null ||
              offer._creativeId == responseCreativeId)) {
        matches[offer.rewardId] = row;
      }
    }
    return matches;
  }

  PSFortunePayoutOffer _updatePayoutOffer(
    PSFortunePayoutOffer offer,
    Map status,
  ) {
    final reportedId = _taskId(status['music']);
    final currentOwner = _payoutRewardIdsByTask[reportedId];
    final taskId =
        reportedId != null &&
            (currentOwner == null || currentOwner == offer.rewardId)
        ? reportedId
        : offer.taskId;
    _payoutRewardIdsByTask.putIfAbsent(taskId, () => offer.rewardId);
    return PSFortunePayoutOffer(
      rewardId: offer.rewardId,
      taskId: taskId,
      landingPage: _webUri(status['dirt']) ?? offer.landingPage,
      title: offer.title,
      description: offer.description,
      progress: _nonnegativeCount(status['bread']) ?? offer.progress,
      target: _nonnegativeCount(status['rope']) ?? offer.target,
      completed: status['type'] == 1,
      impressionUrl: offer.impressionUrl,
      clickUrl: offer.clickUrl,
      creativeId: offer._creativeId,
    );
  }

  void _completePayoutOffer(PSFortuneLandingSession session, String rewardId) {
    _applyPayoutLandingStatus(rewardId, {
      'music': session.taskId,
      'dirt': '${session.landingPage}',
      'type': 1,
    });
  }

  void _applyPayoutLandingStatus(String rewardId, Map status) {
    final current = [..._payoutOffers.value];
    final index = current.indexWhere((offer) => offer.rewardId == rewardId);
    if (index < 0 || current[index].completed) return;
    current[index] = _updatePayoutOffer(current[index], status);
    _payoutOffers.value = List.unmodifiable(current);
  }

  List<PSFortunePayoutOffer> _parsePayoutOffers(List rows) {
    final offers = <PSFortunePayoutOffer>[];
    final seen = <String>{};
    for (final row in rows.whereType<Map>()) {
      final stuff = row['stuff'];
      if (stuff is! Map) continue;
      final taskId = _taskId(stuff['music']);
      final landingPage = _webUri(stuff['dirt']);
      if (taskId == null || landingPage == null) continue;
      final rewardId = _payoutRewardIdsByTask[taskId] ?? taskId;
      if (!seen.add(rewardId)) continue;

      final title = stuff['animal'];
      final description = stuff['working'];
      final progressHint = row['analysis'];
      final tracking = stuff['drive'];
      offers.add(
        PSFortunePayoutOffer(
          rewardId: rewardId,
          taskId: taskId,
          landingPage: landingPage,
          title: title is String ? title : '',
          description: description is String && description.isNotEmpty
              ? description
              : progressHint is String
              ? progressHint
              : '',
          target: _nonnegativeCount(row['master']) ?? 0,
          impressionUrl: tracking is Map ? _webUri(tracking['anywhere']) : null,
          clickUrl: tracking is Map ? _webUri(tracking['dirt']) : null,
          creativeId: stuff['transiti']?.toString(),
        ),
      );
    }
    return offers;
  }

  void _publishPayoutOffers(List<PSFortunePayoutOffer> offers) {
    final selected = offers
        .where(
          (offer) =>
              !_pendingLandings.containsKey(offer.rewardId) &&
              !_payoutRewarded.contains(offer.rewardId),
        )
        .take(payoutTaskCount)
        .toList();
    for (final offer in selected) {
      _payoutRewardIdsByTask.putIfAbsent(offer.taskId, () => offer.rewardId);
    }
    _payoutOffers.value = List.unmodifiable(selected);
  }

  static int? _nonnegativeCount(Object? value) =>
      value is int && value >= 0 ? value : null;

  static int _positiveTaskCount(int count) => count > 0 ? count : 1;

  Future<_PlacementResult?> _load(
    FortuneAds api,
    Future<Directory?> directory,
    PSFortunePlacement placement,
    FutureOr<PSFortuneRequestTargeting> Function(PSFortunePlacement)
    currentTargeting, {
    required String appVersion,
  }) async {
    var receivedSuccessfulResponse = false;
    var reportedResult = false;
    final isTaskList = placement == PSFortunePlacement.tasks;
    try {
      final targeting = await currentTargeting(placement);
      if (_disposed || !_enabledPlacements.contains(placement)) return null;
      if (isTaskList) {
        _payoutTaskCount = _positiveTaskCount(targeting.payoutTaskCount);
      }
      _reportEvent(PSFortunePlacementEvent.request, placement);
      final response = await api.fetchTaskOffers(
        placementTag: _placementTags[placement] ?? placement.tag,
        isOrganicUser: targeting.isOrganicUser,
        isNewUser: targeting.isNewUser,
        appVersion: appVersion,
        count: isTaskList ? _payoutTaskCount : 1,
      );
      receivedSuccessfulResponse = true;
      final offer = response.data;
      final responseRows = offer?['pizza'];
      final businessCode = offer?['stay'];
      final rows = businessCode == 200 && responseRows is List
          ? responseRows
          : null;
      // 有素材数据即可记 offer 返回，图片渲染则由宿主另报曝光。
      final returnedOffer =
          rows != null && rows.any((row) => row is Map && row['stuff'] is Map);
      reportedResult = true;
      _reportEvent(
        returnedOffer
            ? PSFortunePlacementEvent.returned
            : PSFortunePlacementEvent.requestFailed,
        placement,
      );
      if (rows != null) {
        for (final row in rows.whereType<Map>()) {
          if (row['stuff'] case {'mobile': final num amount}) {
            reportConfirmedRevenue(placement, amount: amount);
          }
        }
      }
      final root = await directory;
      final file = root == null
          ? null
          : File('${root.path}/${placement.name}.json');
      if (response.statusCode == 204 || response.statusCode == 205) {
        _log({
          'event': 'noFill',
          'source': 'offer',
          'placement': placement.name,
          'status': response.statusCode,
        });
        if (file != null && await file.exists()) await file.delete();
        return const _PlacementResult();
      }
      if (offer == null) {
        _log({
          'event': 'failed',
          'source': 'offer',
          'placement': placement.name,
          'status': response.statusCode,
          'reason': 'invalid_offer_body',
        });
        return const _PlacementResult(requestFailed: true);
      }

      if (rows == null) {
        _log({
          'event': 'failed',
          'source': 'offer',
          'placement': placement.name,
          'businessCode': businessCode is int ? businessCode : null,
          'reason': 'invalid_task_list',
        });
        return const _PlacementResult(requestFailed: true);
      }
      if (isTaskList) {
        await _save(file, offer);
        return _PlacementResult(payoutOffers: _parsePayoutOffers(rows));
      }
      if (rows case [Map<String, dynamic> first, ...]) {
        final creative = await _prepareCreative(placement, first, file);
        return _PlacementResult(creative: creative);
      }
      return const _PlacementResult();
    } catch (error) {
      if (!reportedResult) {
        _reportEvent(PSFortunePlacementEvent.requestFailed, placement);
      }
      _log({
        'event': 'failed',
        'source': 'load',
        'placement': placement.name,
        'type': error.runtimeType.toString(),
      });
      return receivedSuccessfulResponse ? const _PlacementResult() : null;
    }
  }

  Future<PSFortuneCreative?> _prepareCreative(
    PSFortunePlacement placement,
    Map<String, dynamic> offer,
    File? file,
  ) async {
    final stuff = offer['stuff'];
    if (stuff is! Map) {
      _log({
        'event': 'failed',
        'source': 'offer',
        'placement': placement.name,
        'reason': 'missing_creative',
      });
      return null;
    }

    final landingPage = _webUri(stuff['dirt']);
    final taskId = _taskId(stuff['music']);
    final conversion = stuff['peace'];
    final cachedOffer = placement.isIcon ? null : offer;
    if (landingPage == null) {
      _log({
        'event': 'failed',
        'source': 'offer',
        'placement': placement.name,
        'reason': 'invalid_landing_url',
      });
      await _save(file, cachedOffer);
      return null;
    }
    if (placement.isIcon &&
        (taskId == null || (conversion != 0 && conversion != 1))) {
      _log({
        'event': 'failed',
        'source': 'offer',
        'placement': placement.name,
        'reason': 'invalid_icon_task',
      });
      return null;
    }

    final icon = _assetUri(stuff['feel']);
    final picture = _assetUri(stuff['picture']);
    final preferred = placement.isIcon ? icon : picture;
    final alternate = placement.isIcon ? picture : icon;
    final images = <Uri>{?preferred, ?alternate};
    if (images.isEmpty) {
      _log({
        'event': 'failed',
        'source': 'offer',
        'placement': placement.name,
        'reason': 'missing_image_url',
      });
    }

    final creativeId = stuff['transiti'] ?? taskId;
    final imageKey = creativeId == null ? null : '$creativeId';
    final tracking = stuff['drive'];
    final title = stuff['animal'];
    Uint8List? popupImageBytes;
    // 未转化且下发了 POP 图时先展示弹窗。缺少 POP 地址时，入口直达落地页。
    final popup = placement.isIcon && conversion == 0
        ? _assetUri(stuff['confusio'])
        : null;
    if (popup != null) {
      final popupFile = file == null ? null : File('${file.path}.popup');
      popupImageBytes =
          await _readCachedImage(popupFile, popup, imageKey) ??
          await _downloadImage(popup, placement);
      if (popupImageBytes == null) {
        _log({
          'event': 'failed',
          'source': 'offer',
          'placement': placement.name,
          'reason': 'popup_image_unavailable',
        });
        return null;
      }
      await _save(
        popupFile,
        null,
        image: popup,
        imageKey: imageKey,
        bytes: popupImageBytes,
      );
    }
    for (final image in images) {
      final cached = await _readCachedImage(file, image, imageKey);
      final bytes = cached ?? await _downloadImage(image, placement);
      if (bytes == null) continue;

      await _save(
        file,
        cachedOffer,
        image: image,
        imageKey: imageKey,
        bytes: bytes,
      );
      return PSFortuneCreative(
        placement: placement,
        imageBytes: bytes,
        landingPage: landingPage,
        title: title is String ? title : '',
        taskId: taskId,
        popupImageBytes: popupImageBytes,
        creativeId: stuff['transiti']?.toString(),
        impressionUrl: tracking is Map ? _webUri(tracking['anywhere']) : null,
        clickUrl: tracking is Map ? _webUri(tracking['dirt']) : null,
      );
    }

    await _save(file, cachedOffer);
    return null;
  }

  Future<Directory?> _openCache() async {
    try {
      final root = await _cacheDirectory();
      return await Directory(
        '${root.path}/$_storagePath',
      ).create(recursive: true);
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> _openLandingJournal(FortuneAdsHeaders headers) async {
    try {
      final root = await _sessionDirectory();
      final account = base64Url.encode(
        utf8.encode(jsonEncode([headers.packageName, headers.userId])),
      );
      return await Directory(
        '${root.path}/$_storagePath/account_$account',
      ).create(recursive: true);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _readCachedImage(
    File? file,
    Uri image,
    String? imageKey,
  ) async {
    if (file == null || imageKey == null || imageKey.isEmpty) return null;
    try {
      if (!await file.exists()) return null;
      final cached = jsonDecode(await file.readAsString());
      if (cached is! Map || cached['image'] != '$image') return null;
      if (cached['imageKey'] != imageKey) return null;

      final encoded = cached['bytes'];
      if (encoded is! String ||
          encoded.length > (_maxImageBytes + 2) ~/ 3 * 4) {
        return null;
      }
      final bytes = base64Decode(encoded);
      return await _decodes(bytes) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(
    File? file,
    Map<String, dynamic>? offer, {
    Uri? image,
    String? imageKey,
    Uint8List? bytes,
  }) async {
    if (file == null) return;
    try {
      final temporary = File('${file.path}.tmp');
      final data = jsonEncode({
        'offer': ?offer,
        if (image != null) 'image': '$image',
        'imageKey': ?imageKey,
        if (bytes != null) 'bytes': base64Encode(bytes),
      });
      await temporary.writeAsString(data);
      await temporary.rename(file.path);
    } catch (_) {
      // 可解码的素材仍可在本次进程内使用。
    }
  }

  Future<Uint8List?> _downloadImage(
    Uri uri,
    PSFortunePlacement placement,
  ) async {
    void logFailure(String reason) => _log({
      'event': 'failed',
      'source': 'image',
      'placement': placement.name,
      'reason': reason,
    });

    try {
      return await _send('image', placement, uri, (response) async {
        if (response.statusCode != 200) {
          await response.stream.listen((_) {}).cancel();
          return null;
        }
        if ((response.contentLength ?? 0) > _maxImageBytes) {
          logFailure('size_limit');
          await response.stream.listen((_) {}).cancel();
          return null;
        }

        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          if (buffer.length + chunk.length > _maxImageBytes) {
            logFailure('size_limit');
            return null;
          }
          buffer.add(chunk);
        }
        final bytes = buffer.takeBytes();
        if (await _decodes(bytes)) return bytes;
        logFailure('decode_failed');
        return null;
      });
    } catch (_) {
      return null;
    }
  }

  // 按内容解码 GIF、WebP、PNG、JPEG 等格式。校验首帧后保留原始字节供动图播放。
  static Future<bool> _decodes(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > _maxImageBytes) return false;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width > _maxImageSide ||
          descriptor.height > _maxImageSide) {
        return false;
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: 1,
        targetHeight: 1,
      );
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      return true;
    } catch (_) {
      return false;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  // 任务广告按 drive 下发的完整追踪 URL 发送。
  Future<void> _report(Uri? uri, String event, PSFortunePlacement placement) =>
      uri == null
      ? Future<void>.value()
      : _tracking.enqueue(
          FortuneTrackingEvent(
            id: 'task-$_trackingProcessId-${++_nextTrackingEventId}',
            placement: placement.name,
            name: event,
            url: uri,
          ),
        );

  Future<bool> _sendTracking(FortuneTrackingEvent event, int attempt) async {
    var succeeded = false;
    try {
      succeeded = await _send(
        event.name,
        PSFortunePlacement.values.byName(event.placement),
        event.url,
        (response) async {
          await _readTrackingResult(response);
          return response.statusCode >= 200 && response.statusCode < 300;
        },
        followRedirects: false,
        eventId: event.id,
        attempt: attempt,
      );
      return succeeded;
    } finally {
      if (!succeeded && attempt == 1) {
        await _retryStore?.put(event.id, {
          'placement': event.placement,
          'name': event.name,
          'url': event.url.toString(),
        });
      }
    }
  }

  static Future<Object?> _readTrackingResult(
    http.StreamedResponse response,
  ) async {
    final buffer = BytesBuilder(copy: false);
    var size = 0;
    await for (final chunk in response.stream) {
      size += chunk.length;
      if (size <= _maxTrackingLogBytes) buffer.add(chunk);
    }
    if (size > _maxTrackingLogBytes) {
      return {'sizeBytes': size, 'bodyOmitted': true};
    }
    return utf8.decode(buffer.takeBytes(), allowMalformed: true);
  }

  /// CDN 和埋点使用独立客户端，避免转发拉取 Offer 所用的公共请求头。
  Future<T> _send<T>(
    String operation,
    PSFortunePlacement placement,
    Uri uri,
    Future<T> Function(http.StreamedResponse) read, {
    bool followRedirects = true,
    String? eventId,
    int? attempt,
  }) async {
    final abort = Completer<void>();
    final timer = Timer(_requestTimeout, abort.complete);
    final watch = Stopwatch()..start();
    final target = {
      'source': operation,
      'requestId': ++_nextMediaRequestId,
      'method': 'GET',
      'url': '${uri.origin}${uri.path}',
      'placement': placement.name,
      'eventId': ?eventId,
      'attempt': ?attempt,
    };
    _log({
      'event': 'request',
      ...target,
      'query': uri.queryParametersAll,
      'body': null,
    });
    int? status;
    try {
      final request = http.AbortableRequest(
        'GET',
        uri,
        abortTrigger: abort.future,
      )..followRedirects = followRedirects;
      final response = await _mediaClient.send(request);
      status = response.statusCode;
      final result = await read(response);
      final failed = operation == 'image'
          ? status != 200
          : status < 200 || status >= 300;
      _log({
        'event': failed ? 'failed' : 'response',
        ...target,
        'status': status,
        'elapsedMs': watch.elapsedMilliseconds,
        'result': operation == 'image'
            ? {
                'contentType': response.headers['content-type'],
                'sizeBytes': result is Uint8List
                    ? result.length
                    : response.contentLength,
              }
            : result,
      });
      return result;
    } catch (error) {
      _log({
        'event': 'failed',
        ...target,
        'status': status,
        'type': abort.isCompleted ? 'timeout' : error.runtimeType.toString(),
        'elapsedMs': watch.elapsedMilliseconds,
        'result': null,
      });
      rethrow;
    } finally {
      timer.cancel();
    }
  }

  void _log(Map<String, Object?> entry) => unawaited(_logger.write(entry));

  static Uri? _assetUri(Object? asset) =>
      asset is Map ? _webUri(asset['while']) : null;

  static String? _taskId(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;

  static Uri? _webUri(Object? value) {
    final uri = value is String ? Uri.tryParse(value.trim()) : null;
    if (uri == null || uri.host.isEmpty || !uri.hasScheme) return null;
    return uri.scheme == 'https' || uri.scheme == 'http' ? uri : null;
  }
}
