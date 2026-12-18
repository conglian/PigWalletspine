package com.example.piggywalletspinearn

import android.os.Handler
import android.os.Looper
import io.cloudx.sdk.CloudX
import io.cloudx.sdk.CloudXAd
import io.cloudx.sdk.CloudXAdExpirationListener
import io.cloudx.sdk.CloudXError
import io.cloudx.sdk.CloudXFullscreenAd
import io.cloudx.sdk.CloudXFullscreenAdListener
import io.cloudx.sdk.CloudXInterstitialAd
import io.cloudx.sdk.CloudXInterstitialListener
import io.cloudx.sdk.CloudXReward
import io.cloudx.sdk.CloudXRewardedAd
import io.cloudx.sdk.CloudXRewardedListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class CloudXAdBridge(
    private val activity: GameActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private data class Placement(val id: String, val rewarded: Boolean)

    private class Ad(val placement: Placement, val sdkAd: CloudXFullscreenAd<*>) {
        var requestId: String? = null
        var finished = false
    }

    private val platformErrorCode = Regex(
        """\bplatformCode:\s*\[([^\]]+)\]""",
        RegexOption.IGNORE_CASE,
    )
    private val channel = MethodChannel(messenger, "com.piggywallet.spinfun.pro/cloudx")
    private val main = Handler(Looper.getMainLooper())
    private val cached = mutableMapOf<Placement, Ad>()
    private val showing = mutableMapOf<String, Ad>()
    private var disposed = false

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "load" -> {
                    val tags = call.argument<List<String>>("tags").orEmpty()
                    load(call.placement(), tags)
                    result.success(null)
                }
                "isReady" -> result.success(cached[call.placement()]?.sdkAd?.isAdReady == true)
                "show" -> {
                    show(call.placement(), call.requiredString("requestId"))
                    result.success(null)
                }
                "release" -> {
                    showing[call.requiredString("requestId")]?.let { finish(it, destroyNow = true) }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: RuntimeException) {
            result.error("CLOUDX_${call.method.uppercase()}", error.message, null)
        }
    }

    private fun load(placement: Placement, tags: List<String>) {
        check(CloudX.isInitialized()) { "CloudX is not initialized" }
        cached.remove(placement)?.sdkAd?.destroy()

        val sdkAd = if (placement.rewarded) CloudX.createRewarded(activity, placement.id)
            else CloudX.createInterstitial(activity, placement.id)
        val ad = Ad(placement, sdkAd)
        val events = object : CloudXFullscreenAdListener {
            override fun onAdLoaded(cloudXAd: CloudXAd) = onMain {
                if (cached[placement] === ad) emit("loaded", ad, cloudXAd)
            }

            override fun onAdLoadFailed(adUnitId: String, cloudXError: CloudXError) = onMain {
                if (cached[placement] === ad) {
                    cached.remove(placement)
                    emit("loadFailed", ad, error = cloudXError)
                    ad.sdkAd.destroy()
                }
            }

            override fun onAdDisplayed(cloudXAd: CloudXAd) = onMain {
                if (ad.requestId != null && !ad.finished) emit("displayed", ad, cloudXAd)
            }

            override fun onAdClicked(cloudXAd: CloudXAd) = Unit

            override fun onAdDisplayFailed(cloudXAd: CloudXAd, cloudXError: CloudXError) = onMain {
                if (ad.requestId != null && !ad.finished) {
                    emit("displayFailed", ad, error = cloudXError)
                    finish(ad)
                }
            }

            override fun onAdHidden(cloudXAd: CloudXAd) = onMain {
                if (ad.requestId != null && !ad.finished) {
                    close(ad)
                }
            }
        }
        when (sdkAd) {
            is CloudXRewardedAd -> sdkAd.listener =
                object : CloudXRewardedListener, CloudXFullscreenAdListener by events {
                    override fun onUserRewarded(cloudXAd: CloudXAd, reward: CloudXReward) = Unit
                }
            is CloudXInterstitialAd -> sdkAd.listener =
                object : CloudXInterstitialListener, CloudXFullscreenAdListener by events {}
        }
        sdkAd.expirationListener = object : CloudXAdExpirationListener {
            override fun onExpiredAdReloaded(expiredAd: CloudXAd, newAd: CloudXAd) = onMain {
                if (cached[placement] === ad) emit("loaded", ad, newAd)
            }
        }
        cached[placement] = ad
        try {
            sdkAd.setExtraParameter("tags", tags.takeIf { it.isNotEmpty() })
            sdkAd.load()
        } catch (error: RuntimeException) {
            if (cached[placement] === ad) {
                cached.remove(placement)
                sdkAd.destroy()
            }
            throw error
        }
    }

    private fun close(ad: Ad) {
        if (ad.finished) return
        emit("closed", ad)
        finish(ad)
    }

    private fun show(placement: Placement, requestId: String) {
        check(!activity.isFinishing && !activity.isDestroyed) { "Ad Activity is unavailable" }
        val ad = checkNotNull(cached[placement]) { "Ad cache is empty" }
        check(ad.sdkAd.isAdReady) { "Ad cache is no longer ready" }
        cached.remove(placement)
        ad.requestId = requestId
        showing[requestId] = ad
        try {
            ad.sdkAd.show(activity, null, null)
        } catch (error: RuntimeException) {
            finish(ad, destroyNow = true)
            throw error
        }
    }

    private fun finish(ad: Ad, destroyNow: Boolean = false) {
        if (ad.finished) return
        ad.finished = true
        val requestId = checkNotNull(ad.requestId)
        if (destroyNow) {
            showing.remove(requestId)?.sdkAd?.destroy()
        } else {
            // Let the SDK return from its terminal callback before cleanup.
            main.post { showing.remove(requestId)?.sdkAd?.destroy() }
        }
    }

    private fun emit(event: String, ad: Ad, info: CloudXAd? = null, error: CloudXError? = null) {
        channel.invokeMethod(event, mapOf(
            "adUnitId" to ad.placement.id,
            "rewarded" to ad.placement.rewarded,
            "requestId" to ad.requestId,
            "revenue" to info?.revenue,
            "adFormat" to (info?.adFormat?.name?.lowercase()
                ?: if (ad.placement.rewarded) "rewarded" else "interstitial"),
            "networkName" to info?.networkName,
            "networkPlacement" to info?.networkPlacement,
            "creativeId" to info?.creativeId,
            "placement" to info?.placement,
            "adValues" to info?.adValues,
            "error" to error?.formattedMessage,
            "errorCode" to error?.code?.code,
            "platformCode" to error?.let {
                platformErrorCode.find(it.formattedMessage)?.groupValues?.get(1)?.trim()
                    ?: it.code.name
            },
        ))
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        main.removeCallbacksAndMessages(null)
        cached.values.forEach { it.sdkAd.destroy() }
        showing.values.forEach { it.sdkAd.destroy() }
        cached.clear()
        showing.clear()
    }

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == main.looper) {
            if (!disposed) block()
        } else {
            main.post { if (!disposed) block() }
        }
    }

    private fun MethodCall.placement() = Placement(requiredString("adUnitId"), argument<Boolean>("rewarded") == true)

    private fun MethodCall.requiredString(name: String): String =
        requireNotNull(argument<String>(name)?.takeIf { it.isNotBlank() }) { "Missing $name" }
}
