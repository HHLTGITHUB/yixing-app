package com.yixing.app

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.io.File
import java.util.UUID

// sqflite 负责建库和升级；原生连接只打开已经就绪的同一文件
internal class TrackingStore(private val context: Context, path: String) {
    private val file = File(path).canonicalFile

    init {
        require(file == context.getDatabasePath("yixing.db").canonicalFile) { "数据库路径不一致" }
        require(file.isFile) { "数据库文件不存在" }
    }

    private fun <T> withDatabase(block: (SQLiteDatabase) -> T): T {
        val db = SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE)
        try {
            db.rawQuery("PRAGMA busy_timeout = 5000", null).use { it.moveToFirst() }
            db.setForeignKeyConstraintsEnabled(true)
            db.rawQuery("PRAGMA user_version", null).use {
                // v5 媒体、v6 封面和 v7 手动城市均不改变 v4 轨迹表与采集事务
                require(it.moveToFirst() && it.getInt(0) in 4..7) { "数据库版本未就绪" }
            }
            return block(db)
        } finally {
            db.close()
        }
    }

    fun checkStart(tripId: String) = withDatabase { db ->
        db.rawQuery("SELECT status FROM trip WHERE id = ? AND deleted_at IS NULL", arrayOf(tripId)).use {
            require(it.moveToFirst() && it.getString(0) == "ACTIVE") { "旅程不在进行中" }
        }
    }

    fun markRecoveryFailure(tripId: String, segmentId: String, requestToken: Long, reason: String) = withDatabase { db ->
        db.execSQL("UPDATE tracking_session SET state = 'INTERRUPTED', error = ?, updated_at = ? WHERE trip_id = ? AND current_segment_id = ? AND state = 'STARTING' AND updated_at = ?",
            arrayOf<Any>(reason, maxOf(System.currentTimeMillis(), requestToken + 1), tripId, segmentId, requestToken))
    }

    fun start(tripId: String, requestToken: Long, previousSegmentId: String? = null): String = withDatabase { db ->
        db.beginTransaction()
        try {
            if (previousSegmentId == null) {
                db.rawQuery(
                    "SELECT 1 FROM tracking_session WHERE trip_id = ? AND state = 'STARTING' AND current_segment_id IS NULL AND updated_at = ?",
                    arrayOf(tripId, requestToken.toString()),
                ).use {
                    require(it.moveToFirst()) { "采集启动请求已失效" }
                }
            } else {
                // 旧段身份与 token 同时匹配后，才允许在本事务内封存并建新段
                db.rawQuery(
                    "SELECT 1 FROM tracking_session t JOIN tracking_segment s ON s.id = t.current_segment_id WHERE t.trip_id = ? AND t.enabled = 1 AND t.state = 'STARTING' AND t.current_segment_id = ? AND t.updated_at = ? AND s.trip_id = t.trip_id AND s.ended_at IS NULL",
                    arrayOf(tripId, previousSegmentId, requestToken.toString()),
                ).use {
                    require(it.moveToFirst()) { "采集恢复请求已失效" }
                }
            }
            val now = System.currentTimeMillis()
            var latest = 0L
            db.rawQuery("SELECT started_at, updated_at FROM trip WHERE id = ? AND status = 'ACTIVE' AND deleted_at IS NULL", arrayOf(tripId)).use {
                require(it.moveToFirst()) { "旅程不在进行中" }
                latest = maxOf(it.getLong(0), it.getLong(1))
            }
            db.rawQuery("SELECT MAX(recorded_at) FROM track_point WHERE trip_id = ?", arrayOf(tripId)).use {
                if (it.moveToFirst() && !it.isNull(0)) latest = maxOf(latest, it.getLong(0))
            }
            db.rawQuery("SELECT MAX(started_at) FROM tracking_segment WHERE trip_id = ?", arrayOf(tripId)).use {
                if (it.moveToFirst() && !it.isNull(0)) latest = maxOf(latest, it.getLong(0))
            }
            require(now >= latest) { "设备时间早于已保存记录" }
            // 旧进程消失时关闭旧段，但不补造消失期间的轨迹
            db.execSQL("UPDATE tracking_segment SET end_reason = COALESCE(end_reason, 'INTERRUPTED') WHERE id = (SELECT current_segment_id FROM tracking_session WHERE trip_id = ?)", arrayOf<Any>(tripId))
            val segmentId = UUID.randomUUID().toString()
            db.execSQL("INSERT INTO tracking_segment(id, trip_id, started_at) VALUES(?, ?, ?)", arrayOf<Any>(segmentId, tripId, now))
            db.execSQL("INSERT OR IGNORE INTO tracking_session(trip_id, enabled, state, updated_at) VALUES(?, 1, 'STARTING', ?)", arrayOf<Any>(tripId, now))
            db.execSQL("UPDATE tracking_session SET enabled = 1, state = 'STARTING', current_segment_id = ?, error = NULL, updated_at = ? WHERE trip_id = ?", arrayOf<Any>(segmentId, now, tripId))
            db.setTransactionSuccessful()
            segmentId
        } finally {
            db.endTransaction()
        }
    }

    fun save(tripId: String, segmentId: String, sample: TrackSample): Boolean? = withDatabase { db ->
        db.beginTransaction()
        try {
            var startedAt = 0L
            db.rawQuery("""
                SELECT s.started_at FROM tracking_session t
                JOIN tracking_segment s ON s.id = t.current_segment_id
                JOIN trip p ON p.id = t.trip_id
                WHERE t.trip_id = ? AND t.current_segment_id = ? AND t.enabled = 1
                  AND t.state IN ('STARTING', 'RECORDING') AND p.status = 'ACTIVE'
                  AND p.deleted_at IS NULL AND s.ended_at IS NULL
            """.trimIndent(), arrayOf(tripId, segmentId)).use {
                if (it.moveToFirst()) startedAt = it.getLong(0)
            }
            if (startedAt == 0L) return@withDatabase false
            if (sample.recordedAt < startedAt ||
                sample.recordedAt > System.currentTimeMillis() + 30000L) return@withDatabase null
            // 样本重试使用由原始样本与记录段生成的稳定 ID
            val sampleKey = "$segmentId:${sample.recordedAt}:${sample.latitude}:${sample.longitude}:${sample.accuracy}"
            val pointId = UUID.nameUUIDFromBytes(sampleKey.toByteArray(Charsets.UTF_8)).toString()
            db.execSQL("""
                INSERT OR IGNORE INTO track_point
                (id, trip_id, recorded_at, latitude, longitude, accuracy_meters, coordinate_system, segment_id)
                VALUES(?, ?, ?, ?, ?, ?, ?, ?)
            """.trimIndent(), arrayOf<Any>(pointId, tripId, sample.recordedAt, sample.latitude,
                sample.longitude, sample.accuracy, sample.coordinateSystem, segmentId))
            val inserted = db.rawQuery("SELECT changes()", null).use { it.moveToFirst() && it.getInt(0) == 1 }
            if (inserted) db.execSQL("UPDATE tracking_session SET state = 'RECORDING', error = NULL, updated_at = ? WHERE trip_id = ? AND current_segment_id = ?", arrayOf<Any>(System.currentTimeMillis(), tripId, segmentId))
            db.setTransactionSuccessful()
            if (inserted) true else null
        } finally {
            db.endTransaction()
        }
    }

    fun markFailure(tripId: String, requestToken: Long, reason: String) = withDatabase { db ->
        db.execSQL("UPDATE tracking_session SET state = 'INTERRUPTED', error = ?, updated_at = ? WHERE trip_id = ? AND current_segment_id IS NULL AND state = 'STARTING' AND updated_at = ?",
            arrayOf<Any>(reason, System.currentTimeMillis(), tripId, requestToken))
    }

    fun interrupt(tripId: String, segmentId: String, reason: String) = withDatabase { db ->
        db.beginTransaction()
        try {
            val now = System.currentTimeMillis()
            db.execSQL("UPDATE tracking_segment SET end_reason = COALESCE(end_reason, 'INTERRUPTED') WHERE id = ?", arrayOf<Any>(segmentId))
            db.execSQL("UPDATE tracking_session SET state = 'INTERRUPTED', current_segment_id = NULL, error = ?, updated_at = ? WHERE trip_id = ? AND current_segment_id = ?", arrayOf<Any>(reason, now, tripId, segmentId))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }
}

internal data class TrackSample(val recordedAt: Long, val latitude: Double, val longitude: Double,
    val accuracy: Double, val coordinateSystem: String)
