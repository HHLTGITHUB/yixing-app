package com.yixing.app

import android.app.Instrumentation
import android.app.Activity
import android.content.ContextWrapper
import android.database.sqlite.SQLiteDatabase
import android.os.Bundle
import java.io.File

// 独立临时库验证原生连接与事务，不读写用户的 yixing.db
class TrackingInstrumentation : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        val result = Bundle()
        try {
            verifyStartReservation()
            verifyStore()
            result.putString("stream", "TrackingStore 原生 SQLite 测试通过\n")
            finish(Activity.RESULT_OK, result)
        } catch (error: Throwable) {
            result.putString("stream", "TrackingStore 原生 SQLite 测试失败：${error.stackTraceToString()}\n")
            finish(Activity.RESULT_CANCELED, result)
        }
    }

    private fun verifyStartReservation() {
        check(TrackingService.processingTripId() == null)
        check(TrackingService.reserveStart("synthetic-trip", 1L))
        check(TrackingService.processingTripId() == "synthetic-trip")
        check(!TrackingService.reserveStart("other-trip", 2L))
        TrackingService.releaseStart(2L)
        check(TrackingService.processingTripId() == "synthetic-trip")
        TrackingService.releaseStart(1L)
        check(TrackingService.processingTripId() == null)
    }

    private fun verifyStore() {
        val folder = File(targetContext.cacheDir, "tracking_test_${System.nanoTime()}")
        require(folder.mkdirs())
        val file = File(folder, "yixing.db")
        val testContext = object : ContextWrapper(targetContext) {
            override fun getDatabasePath(name: String): File = file
        }
        try {
            SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
                db.execSQL("PRAGMA user_version = 4")
                db.execSQL("PRAGMA foreign_keys = ON")
                db.execSQL("CREATE TABLE trip(id TEXT PRIMARY KEY, status TEXT NOT NULL, started_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER)")
                db.execSQL("CREATE TABLE tracking_session(trip_id TEXT PRIMARY KEY REFERENCES trip(id), enabled INTEGER NOT NULL, state TEXT NOT NULL, current_segment_id TEXT, error TEXT, updated_at INTEGER NOT NULL)")
                db.execSQL("CREATE TABLE tracking_segment(id TEXT PRIMARY KEY, trip_id TEXT NOT NULL REFERENCES trip(id), started_at INTEGER NOT NULL, ended_at INTEGER, end_reason TEXT)")
                db.execSQL("CREATE TABLE track_point(id TEXT PRIMARY KEY, trip_id TEXT NOT NULL REFERENCES trip(id), recorded_at INTEGER NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL, accuracy_meters REAL NOT NULL, coordinate_system TEXT NOT NULL, segment_id TEXT REFERENCES tracking_segment(id))")
                db.execSQL("INSERT INTO trip VALUES('trip', 'ACTIVE', 1, 1, NULL)")
                db.execSQL("INSERT INTO tracking_session VALUES('trip', 0, 'STARTING', NULL, NULL, 1)")
            }
            val store = TrackingStore(testContext, file.path)
            store.checkStart("trip")
            val segment = store.start("trip", 1)
            val sample = TrackSample(System.currentTimeMillis(), 30.0, 120.0, 5.0, "GCJ02")
            check(store.save("trip", segment, sample) == true)
            check(store.save("trip", segment, sample) == null)
            check(store.save("trip", segment, sample.copy(recordedAt = 1)) == null)
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                db.execSQL("PRAGMA foreign_keys = ON")
                check(db.rawQuery("SELECT COUNT(*) FROM track_point", null).use { it.moveToFirst(); it.getInt(0) } == 1)
                db.execSQL("UPDATE trip SET status = 'PAUSED' WHERE id = 'trip'")
            }
            check(store.save("trip", segment, sample.copy(recordedAt = sample.recordedAt + 1)) == false)
            // 合成残留段：旧点保留，恢复请求在原生事务中封存旧段并建立新段
            val recoveryToken = System.currentTimeMillis() + 1
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                db.execSQL("UPDATE trip SET status = 'ACTIVE' WHERE id = 'trip'")
                db.execSQL("UPDATE tracking_session SET enabled = 1, state = 'STARTING', updated_at = ? WHERE trip_id = 'trip'", arrayOf<Any>(recoveryToken))
            }
            val recovered = store.start("trip", recoveryToken, segment)
            check(recovered != segment)
            check(store.save("trip", segment, sample.copy(recordedAt = sample.recordedAt + 2)) == false)
            check(store.save("trip", recovered, sample.copy(recordedAt = System.currentTimeMillis())) == true)
            store.markRecoveryFailure("trip", segment, recoveryToken, "迟到失败")
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                check(db.rawQuery("SELECT COUNT(*) FROM track_point WHERE segment_id = ?", arrayOf(segment)).use { it.moveToFirst(); it.getInt(0) } == 1)
                check(db.rawQuery("SELECT COUNT(*) FROM track_point WHERE segment_id = ?", arrayOf(recovered)).use { it.moveToFirst(); it.getInt(0) } == 1)
                check(db.rawQuery("SELECT end_reason, ended_at FROM tracking_segment WHERE id = ?", arrayOf(segment)).use {
                    it.moveToFirst() && it.getString(0) == "INTERRUPTED" && it.isNull(1)
                })
                check(db.rawQuery("SELECT current_segment_id, state FROM tracking_session WHERE trip_id = 'trip'", null).use {
                    it.moveToFirst() && it.getString(0) == recovered && it.getString(1) == "RECORDING"
                })
                check(db.rawQuery("PRAGMA foreign_key_check", null).use { !it.moveToFirst() })
            }
        } finally {
            file.delete()
            File(folder, "yixing.db-journal").delete()
            File(folder, "yixing.db-wal").delete()
            File(folder, "yixing.db-shm").delete()
            folder.delete()
        }
    }
}
