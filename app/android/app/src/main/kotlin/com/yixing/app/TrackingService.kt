package com.yixing.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import com.amap.api.location.AMapLocation
import com.amap.api.location.AMapLocationClient
import com.amap.api.location.AMapLocationClientOption
import java.util.concurrent.Executors

// 唯一持续采集客户端；不持有 Activity、MapView 或 Flutter channel
class TrackingService : Service() {
    companion object {
        private const val channelId = "journey_tracking"
        private const val notificationId = 2201
        private const val actionStart = "com.yixing.app.TRACK_START"
        @Volatile var runningTripId: String? = null
            private set
        @Volatile var activeTripId: String? = null
            private set
        @Volatile internal var latestSample: TrackSample? = null
            private set
        private val startLock = Any()
        private data class PendingStart(val tripId: String, val token: Long, val since: Long)
        private var pendingStart: PendingStart? = null

        // Activity 收到服务启动回调之前也保持占用，避免第二个请求获得空闲结果
        fun processingTripId(): String? = synchronized(startLock) {
            expirePending()
            activeTripId ?: pendingStart?.tripId ?: runningTripId
        }

        fun reserveStart(tripId: String, token: Long): Boolean = synchronized(startLock) {
            expirePending()
            if (activeTripId != null || pendingStart != null) return@synchronized false
            pendingStart = PendingStart(tripId, token, SystemClock.elapsedRealtime())
            true
        }

        fun releaseStart(token: Long) = synchronized(startLock) {
            if (pendingStart?.token == token) pendingStart = null
        }

        private fun consumeStart(tripId: String, token: Long): Boolean = synchronized(startLock) {
            expirePending()
            val pending = pendingStart
            if (pending == null || pending.tripId != tripId || pending.token != token) return@synchronized false
            pendingStart = null
            true
        }

        private fun expirePending() {
            val pending = pendingStart ?: return
            if (SystemClock.elapsedRealtime() - pending.since >= 30000L) pendingStart = null
        }

        fun start(context: Context, tripId: String, path: String, requestToken: Long, previousSegmentId: String?) {
            val intent = Intent(context, TrackingService::class.java).apply {
                action = actionStart
                putExtra("tripId", tripId)
                putExtra("path", path)
                putExtra("startToken", requestToken)
                putExtra("previousSegmentId", previousSegmentId)
            }
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
            else context.startService(intent)
        }

        fun stop(context: Context, tripId: String) {
            val reserved = synchronized(startLock) {
                if (pendingStart?.tripId != tripId) false else {
                    pendingStart = null
                    true
                }
            }
            if (activeTripId == tripId || reserved) context.stopService(Intent(context, TrackingService::class.java))
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var client: AMapLocationClient? = null
    private var store: TrackingStore? = null
    private var tripId: String? = null
    private var segmentId: String? = null
    private var databasePath: String? = null
    private var requestToken: Long? = null
    private var previousSegmentId: String? = null
    private var generation = 0
    private var lastSavedAt = 0L
    private var lastLocationError: String? = null
    private var plannedStop = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != actionStart) {
            stopSelf()
            return START_NOT_STICKY
        }
        val requestedTrip = intent.getStringExtra("tripId") ?: run { stopSelf(); return START_NOT_STICKY }
        val path = intent.getStringExtra("path") ?: run { stopSelf(); return START_NOT_STICKY }
        val requestToken = intent.getLongExtra("startToken", Long.MIN_VALUE)
        val requestedPreviousSegment = intent.getStringExtra("previousSegmentId")
        if (requestToken == Long.MIN_VALUE) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (tripId == requestedTrip) {
            if (this.requestToken != requestToken && segmentId == null) {
                // 已排队的旧建段由 token 拒绝，新请求仍需交给 worker
                this.requestToken = requestToken
                previousSegmentId = requestedPreviousSegment
                queueStart(requestedTrip, path, requestToken, requestedPreviousSegment)
            }
            return START_NOT_STICKY
        }
        if (tripId != null) {
            return START_NOT_STICKY
        }
        if (!consumeStart(requestedTrip, requestToken)) {
            // 只撤销迟到 Intent，不能停止其后已经排队的新启动请求
            stopSelf(startId)
            return START_NOT_STICKY
        }
        tripId = requestedTrip
        activeTripId = requestedTrip
        databasePath = path
        this.requestToken = requestToken
        previousSegmentId = requestedPreviousSegment
        try {
            require(canLocate()) { locationUnavailableReason() }
            if (Build.VERSION.SDK_INT >= 26) {
                val notificationManager = getSystemService(NotificationManager::class.java)
                notificationManager.createNotificationChannel(NotificationChannel(channelId, "旅程轨迹记录", NotificationManager.IMPORTANCE_LOW))
            }
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= 29) startForeground(notificationId, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            else startForeground(notificationId, notification)
            queueStart(requestedTrip, path, requestToken, requestedPreviousSegment)
        } catch (error: Exception) {
            fail(error.message ?: "前台服务启动失败")
        }
        return START_NOT_STICKY
    }

    private fun queueStart(requestedTrip: String, path: String, token: Long, oldSegment: String?) {
        worker.execute {
            try {
                val nextStore = TrackingStore(this, path)
                val nextSegment = nextStore.start(requestedTrip, token, oldSegment)
                mainHandler.post {
                    if (tripId != requestedTrip || requestToken != token) {
                        Thread {
                            try { nextStore.interrupt(requestedTrip, nextSegment, "定位服务已停止") } catch (_: Exception) { }
                        }.start()
                        return@post
                    }
                    store = nextStore
                    segmentId = nextSegment
                    startClient(requestedTrip, nextSegment)
                }
            } catch (error: Exception) {
                mainHandler.post {
                    if (tripId == requestedTrip && requestToken == token) fail(error.message ?: "采集启动失败")
                }
            }
        }
    }

    private fun buildNotification(): Notification {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId)
            else Notification.Builder(this)
        return builder.setSmallIcon(applicationInfo.icon)
            .setContentTitle("忆行正在记录旅程轨迹")
            .setContentText("点击返回旅程，暂停或结束后停止记录")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    private fun locationUnavailableReason(): String {
        if (getSharedPreferences("map_service", Context.MODE_PRIVATE).getString("consent", "unknown") != "agreed") return "高德服务同意已撤回"
        if (getString(R.string.amap_android_key).isBlank()) return "高德配置不可用"
        val permission = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!permission) return "定位权限已撤回"
        val manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val enabled = if (Build.VERSION.SDK_INT >= 28) manager.isLocationEnabled else
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER) || manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        if (!enabled) return "系统定位已关闭"
        return ""
    }

    private fun canLocate() = locationUnavailableReason().isEmpty()

    private fun startClient(requestedTrip: String, nextSegment: String) {
        try {
            AMapLocationClient.updatePrivacyShow(applicationContext, true, true)
            AMapLocationClient.updatePrivacyAgree(applicationContext, true)
            val token = ++generation
            val next = AMapLocationClient(applicationContext)
            client = next
            next.setLocationOption(AMapLocationClientOption().apply {
                locationMode = if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED)
                    AMapLocationClientOption.AMapLocationMode.Hight_Accuracy else AMapLocationClientOption.AMapLocationMode.Battery_Saving
                interval = 8000L
                httpTimeOut = 15000L
                isNeedAddress = false
                isLocationCacheEnable = true
            })
            next.setLocationListener { location ->
                mainHandler.post {
                    if (token == generation && tripId == requestedTrip && segmentId == nextSegment) {
                        handleLocation(requestedTrip, nextSegment, location)
                    }
                }
            }
            next.startLocation()
            runningTripId = requestedTrip
            lastSavedAt = System.currentTimeMillis()
            mainHandler.postDelayed({ checkStale(token) }, 30000L)
        } catch (error: Exception) {
            fail(error.message ?: "定位客户端启动失败")
        }
    }

    private fun handleLocation(requestedTrip: String, nextSegment: String, location: AMapLocation?) {
        if (!canLocate()) { fail(locationUnavailableReason()); return }
        if (location == null) { lastLocationError = "定位无结果"; return }
        if (location.errorCode != AMapLocation.LOCATION_SUCCESS) {
            lastLocationError = "定位错误码 ${location.errorCode}"
            return
        }
        val lat = location.latitude
        val lon = location.longitude
        val accuracy = location.accuracy.toDouble()
        val system = location.coordType ?: ""
        if (!lat.isFinite() || !lon.isFinite() || lat !in -90.0..90.0 || lon !in -180.0..180.0 ||
            lat == 0.0 && lon == 0.0 || !accuracy.isFinite() || accuracy < 0 ||
            location.time <= 0 || system != "GCJ02" && system != "WGS84") return
        val sample = TrackSample(location.time, lat, lon, accuracy, system)
        val token = generation
        worker.execute {
            try {
                val saved = store?.save(requestedTrip, nextSegment, sample)
                mainHandler.post {
                    if (token != generation) return@post
                    if (saved == false) { shutdown(true); return@post }
                    if (saved != true) return@post
                    lastSavedAt = System.currentTimeMillis()
                    lastLocationError = null
                    latestSample = sample
                }
            } catch (error: Exception) {
                mainHandler.post { if (token == generation) fail("轨迹保存失败：${error.javaClass.simpleName}") }
            }
        }
    }

    private fun checkStale(token: Int) {
        if (token != generation || tripId == null) return
        if (!canLocate()) { fail(locationUnavailableReason()); return }
        if (System.currentTimeMillis() - lastSavedAt > 90000L) {
            fail("持续 90 秒没有保存有效位置${lastLocationError?.let { "；$it" } ?: ""}")
            return
        }
        mainHandler.postDelayed({ checkStale(token) }, 30000L)
    }

    private fun fail(reason: String) {
        val currentTrip = tripId
        val currentSegment = segmentId
        val currentStore = store
        if (currentTrip != null && currentSegment != null && currentStore != null) {
            worker.execute {
                try { currentStore.interrupt(currentTrip, currentSegment, reason) } catch (_: Exception) { }
            }
        } else if (currentTrip != null && databasePath != null && requestToken != null) {
            val path = databasePath!!
            val token = requestToken!!
            val oldSegment = previousSegmentId
            worker.execute {
                try {
                    val nextStore = TrackingStore(this, path)
                    if (oldSegment == null) nextStore.markFailure(currentTrip, token, reason)
                    else nextStore.markRecoveryFailure(currentTrip, oldSegment, token, reason)
                } catch (_: Exception) { }
            }
        }
        shutdown(false)
    }

    private fun shutdown(expected: Boolean) {
        plannedStop = expected
        generation++
        val previousClient = client
        client = null
        runCatching { previousClient?.setLocationListener(null) }
        runCatching { previousClient?.stopLocation() }
        runCatching { previousClient?.onDestroy() }
        runningTripId = null
        activeTripId = null
        latestSample = null
        tripId = null
        segmentId = null
        databasePath = null
        requestToken = null
        previousSegmentId = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        val currentTrip = tripId
        val currentSegment = segmentId
        val currentStore = store
        val currentPath = databasePath
        val currentToken = requestToken
        val oldSegment = previousSegmentId
        if (!plannedStop && currentTrip != null && currentSegment != null && currentStore != null) {
            worker.execute {
                try { currentStore.interrupt(currentTrip, currentSegment, "定位服务已停止") } catch (_: Exception) { }
            }
        }
        if (!plannedStop && currentTrip != null && currentSegment == null && currentPath != null && currentToken != null) {
            worker.execute {
                try {
                    val nextStore = TrackingStore(this, currentPath)
                    if (oldSegment == null) nextStore.markFailure(currentTrip, currentToken, "定位服务已停止")
                    else nextStore.markRecoveryFailure(currentTrip, oldSegment, currentToken, "定位服务已停止")
                } catch (_: Exception) { }
            }
        }
        // 异步建段完成后可能仍有主线程回调，先使其无法重新启动客户端
        generation++
        tripId = null
        segmentId = null
        databasePath = null
        requestToken = null
        previousSegmentId = null
        val previousClient = client
        client = null
        runCatching { previousClient?.setLocationListener(null) }
        runCatching { previousClient?.stopLocation() }
        runCatching { previousClient?.onDestroy() }
        runningTripId = null
        activeTripId = null
        latestSample = null
        worker.shutdown()
        super.onDestroy()
    }
}
