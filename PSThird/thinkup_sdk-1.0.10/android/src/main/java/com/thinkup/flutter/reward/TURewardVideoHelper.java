package com.thinkup.flutter.reward;

import android.app.Activity;
import android.content.Context;
import android.text.TextUtils;

//import com.thinkup.china.api.TUAppDownloadListener;
import com.thinkup.core.api.TUAdInfo;
import com.thinkup.core.api.TUAdMultipleLoadedListener;
import com.thinkup.core.api.TUAdSourceStatusListener;
import com.thinkup.core.api.TUAdStatusInfo;
import com.thinkup.core.api.TUNetworkConfirmInfo;
import com.thinkup.core.api.TURequestingInfo;
import com.thinkup.core.api.TUShowConfig;
//import com.thinkup.core.api.TUSDK;
import com.thinkup.core.api.AdError;
import com.thinkup.flutter.TUFlutterEventManager;
import com.thinkup.flutter.utils.Const;
import com.thinkup.flutter.utils.FlutterPluginUtil;
import com.thinkup.flutter.utils.MsgTools;

import com.thinkup.flutter.utils.Utils;
import com.thinkup.rewardvideo.api.TURewardVideoAd;
import com.thinkup.rewardvideo.api.TURewardVideoExListener;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

public class TURewardVideoHelper {

    Activity mActivity;
    TURewardVideoAd mRewardVideoAd;
    String mPlacementId;
    private String trackedShowId;
    private TURewardVideoAd trackedShow;

    public TURewardVideoHelper() {
        mActivity = FlutterPluginUtil.getActivity();
    }

    private TURewardVideoExListener createAdListener(final String showRequestId) {
        return new TURewardVideoExListener() {
            @Override
            public void onRewardFailed(TUAdInfo atAdInfo) {
                //todo
            }

            @Override
            public void onDeeplinkCallback(TUAdInfo atAdInfo, boolean isSuccess) {
                MsgTools.printMsg("video onDeeplinkCallback: " + mPlacementId);

                Map<String, Object> extraMap = new HashMap<>();
                extraMap.put(Const.CallbackKey.isDeeplinkSuccess, isSuccess);

                TUFlutterEventManager.getInstance().sendCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.DeeplinkCallbackKey,
                        mPlacementId, atAdInfo.toString(), null, extraMap);
            }

            @Override
            public void onDownloadConfirm(Context context, TUAdInfo atAdInfo, TUNetworkConfirmInfo atNetworkConfirmInfo) {
                MsgTools.printMsg("video onDownloadConfirm: " + mPlacementId);
            }

            @Override
            public void onRewardedVideoAdAgainPlayStart(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdAgainPlayStart: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AgainPlayStartCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onRewardedVideoAdAgainPlayEnd(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdAgainPlayEnd: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AgainPlayEndCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onRewardedVideoAdAgainPlayFailed(AdError adError, TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdAgainPlayFailed: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AgainPlayFailCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), adError.getFullErrorInfo(), showRequestId);
            }

            @Override
            public void onRewardedVideoAdAgainPlayClicked(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdAgainPlayClicked: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AgainClickCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onAgainReward(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onAgainReward: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AgainRewardCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onAgainRewardFailed(TUAdInfo atAdInfo) {
                //todo
            }


            @Override
            public void onRewardedVideoAdLoaded() {
                MsgTools.printMsg("onRewardedVideoAdLoaded: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.LoadedCallbackKey,
                        mPlacementId, null, null);
            }

            @Override
            public void onRewardedVideoAdFailed(AdError adError) {
                MsgTools.printMsg("onRewardedVideoAdFailed: " + mPlacementId + ", " + adError.getFullErrorInfo());

                TUFlutterEventManager.getInstance().sendCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.LoadFailCallbackKey,
                        mPlacementId, null, adError.getFullErrorInfo());
            }

            @Override
            public void onRewardedVideoAdPlayStart(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdPlayStart: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.PlayStartCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onRewardedVideoAdPlayEnd(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdPlayEnd: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.PlayEndCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onRewardedVideoAdPlayFailed(AdError adError, TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdPlayFailed: " + mPlacementId + ", " + adError.getFullErrorInfo());

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.PlayFailCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), adError.getFullErrorInfo(), showRequestId);
                releaseTrackedShow(showRequestId);
            }

            @Override
            public void onRewardedVideoAdClosed(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdClosed: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.CloseCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
                releaseTrackedShow(showRequestId);
            }

            @Override
            public void onRewardedVideoAdPlayClicked(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onRewardedVideoAdPlayClicked: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.ClickCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onReward(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onReward: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.RewardCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }
        };
    }

    private void initRewardVideo(final String placementId) {
        mPlacementId = placementId;
        mRewardVideoAd = new TURewardVideoAd(mActivity, placementId);
        mRewardVideoAd.setAdListener(createAdListener(null));

        mRewardVideoAd.setAdSourceStatusListener(new TUAdSourceStatusListener() {
            @Override
            public void onAdSourceBiddingAttempt(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceBiddingAttempt: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AdSourceBiddingAttemptCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceBiddingFilled(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceBiddingFilled: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AdSourceBiddingFilledCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceBiddingFail(TUAdInfo adInfo, AdError adError) {
                MsgTools.printMsg("onAdSourceBiddingFail: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AdSourceBiddingFailCallbackKey,
                        mPlacementId, adInfo, adError);
            }

            @Override
            public void onAdSourceAttempt(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceAttempt: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AdSourceAttemptCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceLoadFilled(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceLoadFilled: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AdSourceLoadFilledCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceLoadFail(TUAdInfo adInfo, AdError adError) {
                MsgTools.printMsg("onAdSourceLoadFail: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.AdSourceLoadFailCallbackKey,
                        mPlacementId, adInfo, adError);
            }
        });

        mRewardVideoAd.setAdMultipleLoadedListener(new TUAdMultipleLoadedListener() {
            @Override
            public void onAdMultipleLoaded(TURequestingInfo tuRequestingInfo) {
                MsgTools.printMsg("onAdMultipleLoaded: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendCallbackToFlutter(
                        Const.CallbackMethodCall.rewardedVideoCall, Const.RewardVideoCallback.MultipleLoadedCallbackKey,
                        mPlacementId, Utils.getRequestingInfo(tuRequestingInfo), null);
            }
        });

        //download
//        try {
//            if (TUSDK.isCnSDK()) {
//                mRewardVideoAd.setAdDownloadListener(new TUAppDownloadListener() {
//                    @Override
//                    public void onDownloadStart(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("video onDownloadStart: " + mPlacementId + ", " + totalBytes + ", " + currBytes + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadStartKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadUpdate(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("video onDownloadUpdate: " + mPlacementId);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadUpdateKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadPause(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("video onDownloadPause: " + mPlacementId);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadPauseKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadFinish(TUAdInfo atAdInfo, long totalBytes, String fileName, String appName) {
//                        MsgTools.printMsg("video onDownloadFinish: " + mPlacementId + ", " + totalBytes  + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadFinishedKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, -1, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadFail(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("video onDownloadFail: " + mPlacementId + ", " + totalBytes + ", " + currBytes + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadFailedKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onInstalled(TUAdInfo atAdInfo, String fileName, String appName) {
//                        MsgTools.printMsg("video onInstalled: " + mPlacementId + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadInstalledKey,
//                                mPlacementId, atAdInfo.toString(), -1, -1, fileName, appName);
//                    }
//                });
//            }
//        } catch (Throwable e) {
//        }

    }

    public void loadRewardedVideo(final String placementId, final Map<String, Object> settings) {
        MsgTools.printMsg("loadRewardedVideo: " + placementId + ", settings: " + settings);

        if (mRewardVideoAd == null) {
            initRewardVideo(placementId);
        }

        String userId = "";
        String userData = "";
        try {
            if (settings.containsKey(Const.RewardedVideo.USER_ID)) {
                userId = settings.get(Const.RewardedVideo.USER_ID).toString();
            }
        } catch (Exception e) {
            e.printStackTrace();
        }

        try {
            if (settings.containsKey(Const.RewardedVideo.USER_DATA)) {
                userData = settings.get(Const.RewardedVideo.USER_DATA).toString();
            }
        } catch (Exception e) {
            e.printStackTrace();
        }

        MsgTools.printMsg("loadRewardedVideo: " + placementId + ", userId: " + userId + ", userData: " + userData);

        settings.put("user_id", userId);
        settings.put("user_custom_data", userData);


        mRewardVideoAd.setLocalExtra(settings);
        mRewardVideoAd.load();
    }

    public boolean showTrackedAd(String requestId) {
        Activity activity = FlutterPluginUtil.getActivity();
        if (mRewardVideoAd == null || activity == null || activity.isFinishing() || activity.isDestroyed()) {
            return false;
        }
        // The SDK shares its load cache by placement. Keep each show's listener
        // on its own instance so a later show cannot relabel an older callback.
        TURewardVideoAd ad = new TURewardVideoAd(activity, mPlacementId);
        if (!ad.isAdReady()) {
            return false;
        }
        ad.setAdListener(createAdListener(requestId));
        retainTrackedShow(requestId, ad);
        try {
            ad.show(activity);
            return true;
        } catch (RuntimeException error) {
            releaseTrackedShow(requestId);
            throw error;
        }
    }

    private synchronized void retainTrackedShow(String requestId, TURewardVideoAd ad) {
        trackedShowId = requestId;
        trackedShow = ad;
    }

    private synchronized void releaseTrackedShow(String requestId) {
        if (trackedShow != null && requestId != null && requestId.equals(trackedShowId)) {
            trackedShow = null;
            trackedShowId = null;
        }
    }

    public void showRewardedVideo(final String scenario) {
        MsgTools.printMsg("showRewardedVideo: " + mPlacementId + ", scenario: " + scenario);

        if (mRewardVideoAd != null) {
            if (!TextUtils.isEmpty(scenario)) {
                mRewardVideoAd.show(mActivity, scenario);
            } else {
                mRewardVideoAd.show(mActivity);
            }
        }
    }

    public void showConfigRewardedVideo(final String scenario, final String showCustomExt) {
        MsgTools.printMsg("showConfigRewardedVideo: " + mPlacementId + ", scenario: " + scenario + ", customShowExt: " + showCustomExt);

        if (mRewardVideoAd != null) {
            TUShowConfig.Builder builder = new TUShowConfig.Builder();

            if (!TextUtils.isEmpty(scenario)) {
                builder.scenarioId(scenario);
            }
            if (!TextUtils.isEmpty(showCustomExt)) {
                builder.showCustomExt(showCustomExt);
            }
            mRewardVideoAd.show(mActivity, builder.build());
        }
    }

    public boolean isAdReady() {
        MsgTools.printMsg("video isAdReady: " + mPlacementId);

        boolean isReady = false;
        if (mRewardVideoAd != null) {
            isReady = mRewardVideoAd.isAdReady();
        }

        MsgTools.printMsg("video isAdReady: " + mPlacementId + ", " + isReady);
        return isReady;
    }

    public Map<String, Object> checkAdStatus() {
        MsgTools.printMsg("video checkAdStatus: " + mPlacementId);

        Map<String, Object> map = new HashMap<>(5);

        if (mRewardVideoAd != null) {
            TUAdStatusInfo atAdStatusInfo = mRewardVideoAd.checkAdStatus();
            boolean loading = atAdStatusInfo.isLoading();
            boolean ready = atAdStatusInfo.isReady();
            TUAdInfo atTopAdInfo = atAdStatusInfo.getTUTopAdInfo();

            map.put("isLoading", loading);
            map.put("isReady", ready);

            if (atTopAdInfo != null) {
                map.put("adInfo", atTopAdInfo.toString());
            }

            return map;
        }

        map.put("isLoading", false);
        map.put("isReady", false);

        return map;
    }

    public String checkValidAdCaches() {
        MsgTools.printMsg("video checkValidAdCaches: " + mPlacementId);

        if (mRewardVideoAd != null) {
            List<TUAdInfo> vaildAds = mRewardVideoAd.checkValidAdCaches();
            if (vaildAds == null) {
                return "";
            }

            JSONArray jsonArray = new JSONArray();

            int size = vaildAds.size();
            for (int i = 0; i < size; i++) {
                try {
                    jsonArray.put(new JSONObject(vaildAds.get(i).toString()));
                } catch (Throwable e) {
                    e.printStackTrace();
                }
            }
            return jsonArray.toString();
        }
        return "";
    }

    public void entryScenario(final String placementId,final String sceneID) {
        MsgTools.printMsg("entryRewardVideoScenario: " + mPlacementId + "sceneID: " + sceneID);
        if (mRewardVideoAd == null) {
            initRewardVideo(placementId);
        }
        mRewardVideoAd.entryAdScenario(sceneID);
    }
}
