package com.thinkup.flutter.interstitial;

import android.app.Activity;
import android.content.Context;
import android.text.TextUtils;

//import com.thinkup.china.api.TUAppDownloadListener;
import com.thinkup.core.api.TUAdInfo;
import com.thinkup.core.api.TUAdMultipleLoadedListener;
import com.thinkup.core.api.TUAdSourceStatusListener;
import com.thinkup.core.api.TUAdStatusInfo;
import com.thinkup.core.api.TUNetworkConfirmInfo;
//import com.thinkup.core.api.TUSDK;
import com.thinkup.core.api.AdError;
import com.thinkup.core.api.TURequestingInfo;
import com.thinkup.core.api.TUShowConfig;

import com.thinkup.flutter.TUFlutterEventManager;
import com.thinkup.flutter.utils.Const;
import com.thinkup.flutter.utils.FlutterPluginUtil;
import com.thinkup.flutter.utils.MsgTools;
import com.thinkup.flutter.utils.Utils;
import com.thinkup.interstitial.api.TUInterstitial;
import com.thinkup.interstitial.api.TUInterstitialExListener;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

public class TUInterstitialHelper {

    Activity mActivity;
    TUInterstitial mInterstitialAd;
    String mPlacementId;
    private String trackedShowId;
    private TUInterstitial trackedShow;

    public TUInterstitialHelper() {
        mActivity = FlutterPluginUtil.getActivity();
    }

    private TUInterstitialExListener createAdListener(final String showRequestId) {
        return new TUInterstitialExListener() {
            @Override
            public void onInterstitialAdReward(TUAdInfo atAdInfo) {
                // The Flutter interstitial API has no reward event.
            }

            @Override
            public void onDeeplinkCallback(TUAdInfo atAdInfo, boolean isSuccess) {
                MsgTools.printMsg("interstitial onDeeplinkCallback: " + mPlacementId);

                Map<String, Object> extraMap = new HashMap<>();
                extraMap.put(Const.CallbackKey.isDeeplinkSuccess, isSuccess);

                TUFlutterEventManager.getInstance().sendCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.DeeplinkCallbackKey,
                        mPlacementId, atAdInfo.toString(), null, extraMap);
            }

            @Override
            public void onDownloadConfirm(Context context, TUAdInfo atAdInfo, TUNetworkConfirmInfo atNetworkConfirmInfo) {
                MsgTools.printMsg("interstitial onDownloadConfirm: " + mPlacementId);
            }

            @Override
            public void onInterstitialAdLoaded() {
                MsgTools.printMsg("onInterstitialAdLoaded: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.LoadedCallbackKey,
                        mPlacementId, null, null);
            }

            @Override
            public void onInterstitialAdLoadFail(AdError adError) {
                MsgTools.printMsg("onInterstitialAdLoadFail: " + mPlacementId + ", " + adError.getFullErrorInfo());

                TUFlutterEventManager.getInstance().sendCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.LoadFailCallbackKey,
                        mPlacementId, null, adError.getFullErrorInfo());
            }

            @Override
            public void onInterstitialAdClicked(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onInterstitialAdClicked: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.ClickCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onInterstitialAdShow(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onInterstitialAdShow: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.ShowCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onInterstitialAdClose(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onInterstitialAdClose: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.CloseCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
                releaseTrackedShow(showRequestId);
            }

            @Override
            public void onInterstitialAdVideoStart(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onInterstitialAdVideoStart: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.PlayStartCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onInterstitialAdVideoEnd(TUAdInfo atAdInfo) {
                MsgTools.printMsg("onInterstitialAdVideoEnd: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.PlayEndCallbackKey,
                        mPlacementId, atAdInfo == null ? null : atAdInfo.toString(), null, showRequestId);
            }

            @Override
            public void onInterstitialAdVideoError(AdError adError) {
                MsgTools.printMsg("onInterstitialAdVideoError: " + mPlacementId + ", " + adError.getFullErrorInfo());

                TUFlutterEventManager.getInstance().sendFullscreenCallback(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.PlayFailCallbackKey,
                        mPlacementId, null, adError.getFullErrorInfo(), showRequestId);
                releaseTrackedShow(showRequestId);
            }
        };
    }

    private void initInterstitial(final String placementId) {
        mPlacementId = placementId;
        mInterstitialAd = new TUInterstitial(mActivity, placementId);
        mInterstitialAd.setAdListener(createAdListener(null));

        mInterstitialAd.setAdSourceStatusListener(new TUAdSourceStatusListener() {
            @Override
            public void onAdSourceBiddingAttempt(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceBiddingAttempt: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.AdSourceBiddingAttemptCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceBiddingFilled(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceBiddingFilled: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.AdSourceBiddingFilledCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceBiddingFail(TUAdInfo adInfo, AdError adError) {
                MsgTools.printMsg("onAdSourceBiddingFail: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.AdSourceBiddingFailCallbackKey,
                        mPlacementId, adInfo, adError);
            }

            @Override
            public void onAdSourceAttempt(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceAttempt: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.AdSourceAttemptCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceLoadFilled(TUAdInfo adInfo) {
                MsgTools.printMsg("onAdSourceLoadFilled: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.AdSourceLoadFilledCallbackKey,
                        mPlacementId, adInfo, null);
            }

            @Override
            public void onAdSourceLoadFail(TUAdInfo adInfo, AdError adError) {
                MsgTools.printMsg("onAdSourceLoadFail: " + mPlacementId + ", " + (adInfo != null ? adInfo.getAdsourceId() : ""));

                TUFlutterEventManager.getInstance().sendAdSourceCallbackMsgToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.AdSourceLoadFailCallbackKey,
                        mPlacementId, adInfo, adError);
            }
        });

        mInterstitialAd.setAdMultipleLoadedListener(new TUAdMultipleLoadedListener() {
            @Override
            public void onAdMultipleLoaded(TURequestingInfo tuRequestingInfo) {
                MsgTools.printMsg("onAdMultipleLoaded: " + mPlacementId);

                TUFlutterEventManager.getInstance().sendCallbackToFlutter(
                        Const.CallbackMethodCall.InterstitialCall, Const.InterstitialCallback.MultipleLoadedCallbackKey,
                        mPlacementId, Utils.getRequestingInfo(tuRequestingInfo), null);
            }
        });

        //download
//        try {
//            if (TUSDK.isCnSDK()) {
//                mInterstitialAd.setAdDownloadListener(new TUAppDownloadListener() {
//                    @Override
//                    public void onDownloadStart(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("interstitial onDownloadStart: " + mPlacementId + ", " + totalBytes + ", " + currBytes + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadStartKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadUpdate(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("interstitial onDownloadUpdate: " + mPlacementId);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadUpdateKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadPause(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("interstitial onDownloadPause: " + mPlacementId);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadPauseKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadFinish(TUAdInfo atAdInfo, long totalBytes, String fileName, String appName) {
//                        MsgTools.printMsg("interstitial onDownloadFinish: " + mPlacementId + ", " + totalBytes + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadFinishedKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, -1, fileName, appName);
//                    }
//
//                    @Override
//                    public void onDownloadFail(TUAdInfo atAdInfo, long totalBytes, long currBytes, String fileName, String appName) {
//                        MsgTools.printMsg("interstitial onDownloadFail: " + mPlacementId + ", " + totalBytes + ", " + currBytes + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadFailedKey,
//                                mPlacementId, atAdInfo.toString(), totalBytes, currBytes, fileName, appName);
//                    }
//
//                    @Override
//                    public void onInstalled(TUAdInfo atAdInfo, String fileName, String appName) {
//                        MsgTools.printMsg("interstitial onInstalled: " + mPlacementId + ", " + fileName + ", " + appName);
//
//                        TUFlutterEventManager.getInstance().sendDownloadMsgToFlutter(Const.CallbackMethodCall.DownloadCall, Const.DownloadCallCallback.DownloadInstalledKey,
//                                mPlacementId, atAdInfo.toString(), -1, -1, fileName, appName);
//                    }
//                });
//            }
//        } catch (Throwable e) {
//        }
    }

    public void loadInterstitial(final String placementId, final Map<String, Object> settings) {
        MsgTools.printMsg("loadInterstitial: " + placementId + ", settings: " + settings);

        if (mInterstitialAd == null) {
            initInterstitial(placementId);
        }

        if (settings != null) {

            try {
                if (settings.containsKey(Const.Interstitial.UseRewardedVideoAsInterstitialKey)) {
                    if ((boolean) settings.get(Const.Interstitial.UseRewardedVideoAsInterstitialKey)) {

                        MsgTools.printMsg("loadInterstitial: " + placementId + ", is_use_rewarded_video_as_interstitial: " + true);
                        settings.put("is_use_rewarded_video_as_interstitial", true);
                    }
                }
            } catch (Throwable e) {
            }

            try {
                Map<String, Object> map = (Map<String, Object>) settings.get(Const.SIZE);
                if (map != null) {
                    int width = Utils.dip2px(mActivity, Double.parseDouble(map.get(Const.WIDTH).toString()));
                    int height = Utils.dip2px(mActivity, Double.parseDouble(map.get(Const.HEIGHT).toString()));

                    MsgTools.printMsg("loadInterstitial: " + placementId + ", width: " + width + ", height: " + height);

                    settings.put("key_width", width);
                    settings.put("key_height", height);
                }
            } catch (Throwable e) {
                e.printStackTrace();
            }
        }

        mInterstitialAd.setLocalExtra(settings);
        mInterstitialAd.load();
    }

    public boolean showTrackedAd(String requestId) {
        Activity activity = FlutterPluginUtil.getActivity();
        if (mInterstitialAd == null || activity == null || activity.isFinishing() || activity.isDestroyed()) {
            return false;
        }
        // The SDK shares its load cache by placement. Keep each show's listener
        // on its own instance so a later show cannot relabel an older callback.
        TUInterstitial ad = new TUInterstitial(activity, mPlacementId);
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

    private synchronized void retainTrackedShow(String requestId, TUInterstitial ad) {
        trackedShowId = requestId;
        trackedShow = ad;
    }

    private synchronized void releaseTrackedShow(String requestId) {
        if (trackedShow != null && requestId != null && requestId.equals(trackedShowId)) {
            trackedShow = null;
            trackedShowId = null;
        }
    }

    public void showInterstitialAd(final String scenario) {
        MsgTools.printMsg("showInterstitialAd: " + mPlacementId + ", scenario: " + scenario);

        if (mInterstitialAd != null) {
            if (!TextUtils.isEmpty(scenario)) {
                mInterstitialAd.show(mActivity, scenario);
            } else {
                mInterstitialAd.show(mActivity);
            }
        }
    }

    public void showConfigInterstitialAd(final String scenario, final String showCustomExt) {
        MsgTools.printMsg(" == showConfigInterstitialAd: " + mPlacementId + ", scenario: " + scenario + ", customShowExt: " + showCustomExt);

        if (mInterstitialAd != null) {

            TUShowConfig.Builder builder = new TUShowConfig.Builder();
            if (!TextUtils.isEmpty(scenario)) {
                builder.scenarioId(scenario);
            }
            if (!TextUtils.isEmpty(showCustomExt)) {
                builder.showCustomExt(showCustomExt);
            }
            mInterstitialAd.show(mActivity, builder.build());
        }
    }

    public boolean isAdReady() {
        MsgTools.printMsg("interstitial isAdReady: " + mPlacementId);

        boolean isReady = false;
        if (mInterstitialAd != null) {
            isReady = mInterstitialAd.isAdReady();
        }

        MsgTools.printMsg("interstitial isAdReady: " + mPlacementId + ", " + isReady);
        return isReady;
    }

    public Map<String, Object> checkAdStatus() {
        MsgTools.printMsg("interstitial checkAdStatus: " + mPlacementId);

        Map<String, Object> map = new HashMap<>(5);

        if (mInterstitialAd != null) {
            TUAdStatusInfo atAdStatusInfo = mInterstitialAd.checkAdStatus();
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
        MsgTools.printMsg("interstitial checkValidAdCaches: " + mPlacementId);

        if (mInterstitialAd != null) {
            List<TUAdInfo> vaildAds = mInterstitialAd.checkValidAdCaches();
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
        MsgTools.printMsg("entryInterstitialScenario: " + mPlacementId + "sceneID: " + sceneID);
        if (mInterstitialAd == null) {
            initInterstitial(placementId);
        }
        mInterstitialAd.entryAdScenario(sceneID);
    }
}
