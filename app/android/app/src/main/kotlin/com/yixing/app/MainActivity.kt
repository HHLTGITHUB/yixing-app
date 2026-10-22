package com.yixing.app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.View
import com.amap.api.location.AMapLocation
import com.amap.api.location.AMapLocationClient
import com.amap.api.location.AMapLocationClientOption
import com.amap.api.maps.CameraUpdateFactory
import com.amap.api.maps.CoordinateConverter
import com.amap.api.maps.MapsInitializer
import com.amap.api.maps.TextureMapView
import com.amap.api.maps.model.LatLng
import com.amap.api.maps.model.Marker
import com.amap.api.maps.model.MarkerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class MainActivity : FlutterActivity() {
    private val channelName = "com.yixing.app/map"
    private val viewName = "com.yixing.app/map-view"
    private val requestCode = 7401
    private val notificationRequestCode = 7402
    private val preferences by lazy { getSharedPreferences("map_service", Context.MODE_PRIVATE) }
    private var channel: MethodChannel? = null
    private var trackingChannel: MethodChannel? = null
    private var videoMediaBridge: VideoMediaBridge? = null
    private var backupDocumentBridge: BackupDocumentBridge? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var surface: MapSurface? = null
    private var locationClient: AMapLocationClient? = null
    private var permissionResult: MethodChannel.Result? = null
    private var notificationResult: MethodChannel.Result? = null
    private var foreground = true
    private var locationGeneration = 0
    private var privacyPrepared = false
    private var lastMapPosition: LatLng? = null

    // 引擎只注册桥接，用户同意前不创建任何高德实例
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        videoMediaBridge = VideoMediaBridge(flutterEngine.dartExecutor.binaryMessenger)
        backupDocumentBridge = BackupDocumentBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).also {
            it.setMethodCallHandler(::handleCall)
        }
        trackingChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.yixing.app/tracking").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "runningTripId" -> result.success(TrackingService.processingTripId())
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else if (notificationResult != null) {
                            result.error("notification_busy", "通知授权请求正在进行", null)
                        } else {
                            notificationResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode)
                        }
                    }
                    "stop" -> {
                        TrackingService.stop(this, call.argument<String>("tripId") ?: "")
                        result.success(null)
                    }
                    "start" -> {
                        val tripId = call.argument<String>("tripId") ?: ""
                        val path = call.argument<String>("path") ?: ""
                        val startToken = call.argument<Number>("startToken")?.toLong()
                        val previousSegmentId = call.argument<String>("previousSegmentId")
                        if (startToken == null) result.error("start_token_missing", "采集启动请求标记缺失", null)
                        else if (!foreground) result.error("not_foreground", "请在应用前台开始记录", null)
                        else if (!hasConsent() || !hasKey()) result.error("consent_required", "请先在地图页同意高德服务", null)
                        else if (permissionLevel() == "denied") result.error("permission_required", "请先授予定位权限", null)
                        else if (!serviceEnabled()) result.error("location_disabled", "请开启系统定位", null)
                        else if (TrackingService.processingTripId() == tripId) result.error("tracking_busy", "已有轨迹服务正在处理该旅程", null)
                        else if (TrackingService.processingTripId() != null) result.error("tracking_busy", "另一段旅程正在记录", null)
                        else {
                            Thread {
                                try {
                                    TrackingStore(this, path).checkStart(tripId)
                                    runOnUiThread {
                                        if (!TrackingService.reserveStart(tripId, startToken)) {
                                            result.error("tracking_busy", "已有轨迹服务正在处理旅程", null)
                                            return@runOnUiThread
                                        }
                                        try {
                                            preparePrivacy(true)
                                            stopLocation()
                                            TrackingService.start(this, tripId, path, startToken, previousSegmentId)
                                            result.success(null)
                                        } catch (error: Exception) {
                                            TrackingService.releaseStart(startToken)
                                            result.error("service_start_failed", error.message ?: "服务启动失败", null)
                                        }
                                    }
                                } catch (error: Exception) {
                                    runOnUiThread { result.error("tracking_not_ready", error.message ?: "轨迹数据库未就绪", null) }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            viewName,
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                    if (!hasConsent() || !hasKey()) return EmptyMapView(context)
                    val generation = (args as? Map<*, *>)?.get("generation") as? Int ?: -1
                    surface?.dispose()
                    return try {
                        MapSurface(this@MainActivity, context, generation).also {
                            surface = it
                            lastMapPosition?.let(it::updatePosition)
                            if (foreground) it.resume() else it.pause()
                        }
                    } catch (error: Exception) {
                        sendEvent(mapOf("type" to "mapError", "generation" to generation,
                            "code" to error.javaClass.simpleName))
                        EmptyMapView(context)
                    }
                }
            },
        )
    }

    private fun hasKey() = getString(R.string.amap_android_key).isNotBlank()
    private fun hasConsent() = preferences.getString("consent", "unknown") == "agreed"

    private fun permissionLevel(): String = when {
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED -> "precise"
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED -> "approximate"
        else -> "denied"
    }

    private fun serviceEnabled(): Boolean {
        val manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= 28) manager.isLocationEnabled
        else manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
            manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
    }

    private fun networkAvailable(): Boolean {
        val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = manager.activeNetwork ?: return false
        return manager.getNetworkCapabilities(network)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    }

    private fun state(): Map<String, Any> {
        // 进程重启后先恢复已保存的真实同意状态，再允许创建地图
        if (hasConsent() && hasKey() && !privacyPrepared) preparePrivacy(true)
        val requested = preferences.getBoolean("permission_requested", false)
        val canRequest = !requested ||
            shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION) ||
            shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_COARSE_LOCATION)
        return mapOf(
            "keyAvailable" to hasKey(),
            "consent" to preferences.getString("consent", "unknown")!!,
            "permission" to permissionLevel(),
            "canRequest" to canRequest,
            "serviceEnabled" to serviceEnabled(),
            "networkAvailable" to networkAvailable(),
            "permissionRequested" to requested,
        )
    }

    // 同意状态来自页面实际操作，地图和定位的合规接口都在实例化前调用
    private fun preparePrivacy(agreed: Boolean) {
        MapsInitializer.updatePrivacyShow(applicationContext, true, true)
        MapsInitializer.updatePrivacyAgree(applicationContext, agreed)
        AMapLocationClient.updatePrivacyShow(applicationContext, true, true)
        AMapLocationClient.updatePrivacyAgree(applicationContext, agreed)
        privacyPrepared = agreed
    }

    private fun updateConsent(agreed: Boolean) {
        stopLocation()
        if (!agreed) {
            stopService(Intent(this, TrackingService::class.java))
            surface?.dispose()
            preferences.edit().putString("consent", "declined").apply()
        }
        preparePrivacy(agreed)
        if (agreed) preferences.edit().putString("consent", "agreed").apply()
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "state" -> result.success(state())
                "consent" -> {
                    val agreed = call.argument<Boolean>("agreed") == true
                    if (agreed && !hasKey()) result.error("missing_key", "高德配置不可用", null)
                    else {
                        updateConsent(agreed)
                        result.success(state())
                    }
                }
                "requestPermission" -> {
                    if (!hasConsent()) result.error("consent_required", "请先同意地图服务", null)
                    else if (permissionLevel() != "denied") result.success(state())
                    else if (permissionResult != null) result.error("permission_busy", "授权请求正在进行", null)
                    else {
                        preferences.edit().putBoolean("permission_requested", true).apply()
                        permissionResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                            requestCode,
                        )
                    }
                }
                "start" -> { startLocation(call.argument<Int>("session") ?: 0); result.success(state()) }
                "stop" -> { stopLocation(); result.success(null) }
                "recenter" -> result.success(surface?.recenter() == true)
                "openSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "openLocationSettings" -> {
                    startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                    result.success(null)
                }
                "openPrivacy" -> {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://lbs.amap.com/pages/privacy/")))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("native_${error.javaClass.simpleName}", "地图服务暂不可用", null)
        }
    }

    // 页面和 Activity 双重停止；旧客户端回调由代数和实例身份一起隔离
    private fun startLocation(session: Int) {
        if (!foreground || !hasConsent() || !hasKey() || permissionLevel() == "denied" || !serviceEnabled()) return
        if (TrackingService.activeTripId != null) {
            val generation = ++locationGeneration
            showTrackingSample(session, generation)
            return
        }
        if (locationClient != null) return
        val generation = ++locationGeneration
        val client = AMapLocationClient(applicationContext)
        locationClient = client
        try {
            client.setLocationOption(AMapLocationClientOption().apply {
                locationMode = if (permissionLevel() == "precise")
                    AMapLocationClientOption.AMapLocationMode.Hight_Accuracy
                else AMapLocationClientOption.AMapLocationMode.Battery_Saving
                interval = 8000L
                httpTimeOut = 15000L
                isNeedAddress = false
                isLocationCacheEnable = true
            })
            client.setLocationListener { location ->
                runOnUiThread {
                    if (generation != locationGeneration || locationClient !== client || !foreground) return@runOnUiThread
                    handleLocation(location, session)
                }
            }
            client.startLocation()
        } catch (error: Exception) {
            stopLocation()
            throw error
        }
    }

    // 地图预览共享已提交的服务样本，不另开第二个定位客户端
    private fun showTrackingSample(session: Int, generation: Int) {
        if (!foreground || generation != locationGeneration || TrackingService.activeTripId == null) return
        TrackingService.latestSample?.let { sample ->
            try {
                val original = LatLng(sample.latitude, sample.longitude)
                val shown = if (sample.coordinateSystem == "WGS84")
                    CoordinateConverter(this).from(CoordinateConverter.CoordType.GPS).coord(original).convert()
                else original
                lastMapPosition = shown
                surface?.updatePosition(shown)
                sendEvent(mapOf("type" to "location", "session" to session,
                    "latitude" to sample.latitude, "longitude" to sample.longitude,
                    "accuracy" to sample.accuracy, "recordedAt" to sample.recordedAt,
                    "coordinateSystem" to sample.coordinateSystem, "source" to -1,
                    "cached" to false, "permission" to permissionLevel()))
            } catch (_: Exception) { }
        }
        mainHandler.postDelayed({ showTrackingSample(session, generation) }, 8000L)
    }

    private fun handleLocation(location: AMapLocation?, session: Int) {
        if (location == null) {
            sendEvent(mapOf("type" to "locationError", "session" to session, "code" to "null_result", "message" to "定位没有返回位置"))
            return
        }
        if (location.errorCode != AMapLocation.LOCATION_SUCCESS) {
            sendEvent(mapOf(
                "type" to "locationError",
                "session" to session,
                "code" to location.errorCode.toString(),
                "message" to (location.errorInfo ?: "定位失败"),
            ))
            return
        }
        val latitude = location.latitude
        val longitude = location.longitude
        val coordinateSystem = location.coordType ?: ""
        if (!latitude.isFinite() || !longitude.isFinite() ||
            latitude == 0.0 && longitude == 0.0 || latitude !in -90.0..90.0 ||
            longitude !in -180.0..180.0 || !location.accuracy.isFinite() ||
            location.accuracy < 0 || location.time <= 0 ||
            coordinateSystem != "GCJ02" && coordinateSystem != "WGS84") {
            sendEvent(mapOf("type" to "locationError", "session" to session, "code" to "invalid_result", "message" to "定位结果缺少有效坐标或时间"))
            return
        }
        // 原始坐标原样发给 Flutter；仅标记位置使用高德官方转换器
        try {
            val original = LatLng(latitude, longitude)
            val mapPosition = if (coordinateSystem == "WGS84") {
                CoordinateConverter(this).from(CoordinateConverter.CoordType.GPS).coord(original).convert()
            } else original
            lastMapPosition = mapPosition
            surface?.updatePosition(mapPosition)
        } catch (error: Exception) {
            sendEvent(mapOf("type" to "locationError", "session" to session,
                "code" to "map_coordinate_error", "message" to "地图坐标处理失败"))
            return
        }
        sendEvent(mapOf(
            "type" to "location",
            "session" to session,
            "latitude" to latitude,
            "longitude" to longitude,
            "accuracy" to location.accuracy.toDouble(),
            "recordedAt" to location.time,
            "coordinateSystem" to coordinateSystem,
            "source" to location.locationType,
            "cached" to (location.locationType == AMapLocation.LOCATION_TYPE_FIX_CACHE ||
                location.locationType == AMapLocation.LOCATION_TYPE_LAST_LOCATION_CACHE),
            "permission" to permissionLevel(),
        ))
    }

    private fun stopLocation() {
        locationGeneration++
        locationClient?.setLocationListener(null)
        locationClient?.stopLocation()
        locationClient?.onDestroy()
        locationClient = null
        lastMapPosition = null
        if (permissionLevel() == "denied" || !serviceEnabled()) surface?.clearPosition()
    }

    fun sendEvent(event: Map<String, Any>) { channel?.invokeMethod("event", event) }
    internal fun clearSurface(view: MapSurface) { if (surface === view) surface = null }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == this.requestCode) {
            permissionResult?.success(state())
            permissionResult = null
        } else if (requestCode == notificationRequestCode) {
            notificationResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            notificationResult = null
        }
    }

    override fun onPause() {
        foreground = false
        stopLocation()
        surface?.pause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        foreground = true
        surface?.resume()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (backupDocumentBridge?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        backupDocumentBridge?.dispose()
        videoMediaBridge?.close()
        videoMediaBridge = null
        stopLocation()
        surface?.dispose()
        channel?.setMethodCallHandler(null)
        trackingChannel?.setMethodCallHandler(null)
        channel = null
        trackingChannel = null
        super.onDestroy()
    }
}

private class EmptyMapView(context: Context) : PlatformView {
    private val view = View(context)
    override fun getView(): View = view
    override fun dispose() {}
}

internal class MapSurface(
    private val activity: MainActivity,
    context: Context,
    private val generation: Int,
) : PlatformView {
    private val view = TextureMapView(context)
    private val map get() = view.map
    private var marker: Marker? = null
    private var position: LatLng? = null
    private var centered = false
    private var disposed = false

    init {
        view.onCreate(null)
        map.uiSettings.isScaleControlsEnabled = true
        map.uiSettings.isZoomControlsEnabled = true
        map.setOnMapLoadedListener {
            if (!disposed) activity.sendEvent(mapOf("type" to "mapReady", "generation" to generation))
        }
        map.moveCamera(CameraUpdateFactory.newLatLngZoom(LatLng(34.3, 108.9), 4f))
    }

    override fun getView(): View = view

    fun updatePosition(next: LatLng) {
        if (disposed) return
        position = next
        if (marker == null) marker = map.addMarker(MarkerOptions().position(next).title("当前位置"))
        else marker?.position = next
        if (!centered) recenter()
    }

    fun clearPosition() {
        marker?.remove()
        marker = null
        position = null
    }

    fun recenter(): Boolean {
        val current = position ?: return false
        if (disposed) return false
        centered = true
        map.animateCamera(CameraUpdateFactory.newLatLngZoom(current, 16f))
        return true
    }

    fun pause() { if (!disposed) view.onPause() }
    fun resume() { if (!disposed) view.onResume() }

    override fun dispose() {
        if (disposed) return
        disposed = true
        view.onPause()
        view.onDestroy()
        activity.clearSurface(this)
    }
}
