package com.yixing.app

import android.app.Activity
import android.content.Intent
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

// 系统文档保存只处理应用生成的备份，不读取任意外部路径或申请存储权限
class BackupDocumentBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.yixing.app/backup")
    private var pending: MethodChannel.Result? = null
    private var source: File? = null
    private var expectedHash = ""
    private val requestCode = 7416

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "save") {
                result.notImplemented()
            } else if (pending != null) {
                result.error("backup_busy", "备份保存正在进行", null)
            } else {
                try {
                    val file = File(call.argument<String>("path") ?: "").canonicalFile
                    val root = File(activity.filesDir, "backup-operations").canonicalFile
                    val hash = call.argument<String>("sha256") ?: ""
                    require(file.isFile && file.path.startsWith(root.path + File.separator))
                    require(hash.matches(Regex("[0-9a-f]{64}")))
                    source = file
                    expectedHash = hash
                    pending = result
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/octet-stream"
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "yixing.yxb")
                    }
                    activity.startActivityForResult(intent, requestCode)
                } catch (_: Exception) {
                    pending = null
                    source = null
                    result.error("backup_save_failed", "系统保存未能启动", null)
                }
            }
        }
    }

    fun onActivityResult(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != requestCode) return false
        val result = pending ?: return true
        if (resultCode != Activity.RESULT_OK) {
            pending = null
            source = null
            result.success(null)
            return true
        }
        val uri = data?.data
        val file = source
        val hash = expectedHash
        if (uri == null || uri.scheme != "content" || file == null) {
            pending = null
            result.error("backup_save_failed", "系统未返回有效保存位置", null)
            return true
        }
        // 大文件复制和目标重读放在后台，未确认完整性前不能返回成功
        Thread {
            try {
                val resolver = activity.contentResolver
                resolver.openOutputStream(uri, "wt")?.use { output ->
                    file.inputStream().use { it.copyTo(output, 65536) }
                    output.flush()
                } ?: error("保存位置不可写")
                val digest = MessageDigest.getInstance("SHA-256")
                var bytes = 0L
                resolver.openInputStream(uri)?.use { input ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        bytes += read
                        digest.update(buffer, 0, read)
                    }
                } ?: error("保存位置无法校验")
                val actual = digest.digest().joinToString("") { "%02x".format(it) }
                check(bytes == file.length() && actual == hash)
                activity.runOnUiThread {
                    if (pending === result) {
                        pending = null
                        source = null
                        result.success(uri.toString())
                    }
                }
            } catch (_: Exception) {
                try { DocumentsContract.deleteDocument(activity.contentResolver, uri) } catch (_: Exception) { }
                activity.runOnUiThread {
                    if (pending === result) {
                        pending = null
                        source = null
                        result.error("backup_save_failed", "保存或校验失败，请检查目标位置，可能存在不完整文件", null)
                    }
                }
            }
        }.start()
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending?.error("backup_interrupted", "保存被中断，请检查目标位置后重试", null)
        pending = null
        source = null
    }
}
