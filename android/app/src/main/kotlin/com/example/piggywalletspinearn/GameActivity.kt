package com.example.piggywalletspinearn

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import android.os.Bundle
import com.facebook.FacebookSdk
import com.facebook.appevents.AppEventsLogger
import com.facebook.appevents.AppEventsConstants
import com.google.firebase.analytics.FirebaseAnalytics
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class GameActivity : FlutterActivity() {
    private val CHANNEL = "com.example.piggywalletspinearn/facebook"
    private val pendingDeepLinks = ArrayDeque<String>()
    private var deepLinkChannel: EventChannel? = null
    private var deepLinkSink: EventChannel.EventSink? = null
    private var userPropertiesChannel: MethodChannel? = null
    private var cloudXAds: CloudXAdBridge? = null

    companion object {
        internal var current: GameActivity? = null
            private set

        private const val DEEP_LINK_CHANNEL = "com.piggywallet.spinfun.pro/adjust_deeplinks"
        private const val USER_PROPERTIES_CHANNEL = "com.piggywallet.spinfun.pro/user_properties"
        private const val ADJUST_LINK_HOST = "piggywallet152.go.link"
        private const val PENDING_DEEP_LINKS_KEY = "pending_adjust_deep_links"
        private const val MAX_DEEP_LINK_LENGTH = 8192
        private const val MAX_PENDING_DEEP_LINKS = 16
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        savedInstanceState?.getStringArrayList(PENDING_DEEP_LINKS_KEY)?.let {
            pendingDeepLinks.addAll(it)
        }
        super.onCreate(savedInstanceState)
        current = this
        if (savedInstanceState == null) receiveDeepLink(intent)

        MethodChannel(flutterEngine!!.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "initFacebook" -> {
                    val appId = call.argument<String>("app_id")
                    val clientToken = call.argument<String>("client_token")
                    val appName = call.argument<String>("app_name")

                    if (appId != null && clientToken != null && appName != null) {
                        FacebookSdk.setApplicationId(appId)
                        FacebookSdk.setClientToken(clientToken)
                        FacebookSdk.setApplicationName(appName)
                        FacebookSdk.sdkInitialize(applicationContext)
                        AppEventsLogger.activateApp(application)
                        result.success(true)
                    } else {
                        result.error("INIT_ERROR", "Missing params", null)
                    }
                }

                "logPurchase" -> {
                    val amount = call.argument<Double>("amount")
                    val currency = call.argument<String>("currency")
                    val logger = AppEventsLogger.newLogger(this)

                    if (amount != null && currency != null) {
                        logger.logPurchase(
                            java.math.BigDecimal(amount),
                            java.util.Currency.getInstance(currency)
                        )
                        // Ad Impression event
                        val params = Bundle().apply {
                            putString(
                                AppEventsConstants.EVENT_PARAM_CURRENCY,
                                currency // 建议不要写死 USD
                            )
                        }

                        logger.logEvent(
                            AppEventsConstants.EVENT_NAME_AD_IMPRESSION,
                            amount, // Ad_Impression_Value
                            params
                        )
                        result.success(true)
                    } else {
                        result.error("PURCHASE_ERROR", "Missing amount or currency", null)
                    }
                }

                else -> result.notImplemented()

            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        cloudXAds = CloudXAdBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        userPropertiesChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            USER_PROPERTIES_CHANNEL,
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "setUserProperties") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val properties = call.arguments as? Map<*, *>
                if (properties == null || properties.any { (name, value) ->
                    name !is String || (value != null && value !is String)
                }) {
                    result.error("INVALID_PROPERTIES", "Expected string user properties", null)
                    return@setMethodCallHandler
                }
                val analytics = FirebaseAnalytics.getInstance(applicationContext)
                properties.forEach { (name, value) ->
                    analytics.setUserProperty(name as String, value as String?)
                }
                result.success(null)
            }
        }
        deepLinkChannel = EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEEP_LINK_CHANNEL,
        ).apply {
            setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    deepLinkSink = events
                    while (pendingDeepLinks.isNotEmpty()) {
                        events.success(pendingDeepLinks.removeFirst())
                    }
                }

                override fun onCancel(arguments: Any?) {
                    deepLinkSink = null
                }
            })
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        cloudXAds?.dispose()
        cloudXAds = null
        userPropertiesChannel?.setMethodCallHandler(null)
        userPropertiesChannel = null
        deepLinkChannel?.setStreamHandler(null)
        deepLinkChannel = null
        deepLinkSink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receiveDeepLink(intent)
    }

    internal fun deliverEntryIntent(intent: Intent) {
        onNewIntent(intent)
    }

    override fun onDestroy() {
        if (current === this) current = null
        super.onDestroy()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putStringArrayList(PENDING_DEEP_LINKS_KEY, ArrayList(pendingDeepLinks))
    }

    private fun receiveDeepLink(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        val link = uri.toString()
        if (
            !uri.isHierarchical || link.length > MAX_DEEP_LINK_LENGTH ||
            link.any { it.isWhitespace() || it.isISOControl() || it == '\\' }
        ) return

        val allowed = when (uri.scheme) {
            "https" -> uri.encodedAuthority == ADJUST_LINK_HOST
            BuildConfig.ADJUST_DEEP_LINK_SCHEME -> link.startsWith("${uri.scheme}://")
            else -> false
        }
        if (!allowed) return

        val sink = deepLinkSink
        if (sink != null) {
            sink.success(link)
        } else {
            if (pendingDeepLinks.size == MAX_PENDING_DEEP_LINKS) pendingDeepLinks.removeFirst()
            pendingDeepLinks.addLast(link)
        }
    }
}
