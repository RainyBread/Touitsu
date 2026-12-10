package com.touitsu.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * File-access bridge for Touitsu.
 *
 * Read-only in-place access is preferred (MANAGE_EXTERNAL_STORAGE). When it
 * is not granted, the app can pick a SAF tree, enumerate it, and copy the
 * selected files into app-private storage. No source file is ever modified.
 */
class StorageBridge(
    private val activity: Activity,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val REQ_PICK_TREE = 4101
        private const val REQ_SAVE_FILE = 4102
        private const val MAX_TREE_ENTRIES = 20000
        private const val MAX_DEPTH = 12
    }

    private val executor = Executors.newSingleThreadExecutor()
    private var pendingTreeResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null

    fun attach() {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "isAllFilesAccess" -> result.success(hasAllFilesAccess())
                "openAllFilesSettings" -> {
                    openAllFilesSettings()
                    result.success(true)
                }
                "requestLegacyStorage" -> {
                    if (Build.VERSION.SDK_INT <= 32 &&
                        activity.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        activity.requestPermissions(
                            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                            REQ_PICK_TREE + 10,
                        )
                    }
                    result.success(true)
                }
                "storageRoots" -> {
                    val roots = ArrayList<String>()
                    Environment.getExternalStorageDirectory()?.absolutePath?.let { roots.add(it) }
                    result.success(roots)
                }
                "pickTree" -> {
                    pendingTreeResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                    }
                    activity.startActivityForResult(intent, REQ_PICK_TREE)
                }
                "listTree" -> {
                    val uri = call.argument<String>("uri")
                    if (uri.isNullOrEmpty()) {
                        result.success(emptyList<Map<String, Any?>>())
                        return
                    }
                    executor.execute {
                        val entries = try {
                            listTree(Uri.parse(uri))
                        } catch (error: Exception) {
                            val out = ArrayList<Map<String, Any?>>()
                            out.add(mapOf("error" to (error.message ?: error.toString())))
                            out
                        }
                        activity.runOnUiThread { result.success(entries) }
                    }
                }
                "copyDocuments" -> {
                    val uris = call.argument<List<String>>("uris") ?: emptyList()
                    val dest = call.argument<String>("dest") ?: ""
                    executor.execute {
                        val copied = try {
                            copyDocuments(uris, dest)
                        } catch (error: Exception) {
                            emptyList<Map<String, Any?>>()
                        }
                        activity.runOnUiThread { result.success(copied) }
                    }
                }
                "copyTree" -> {
                    val uri = call.argument<String>("uri") ?: ""
                    val dest = call.argument<String>("dest") ?: ""
                    executor.execute {
                        val copied = try {
                            copyTree(Uri.parse(uri), dest)
                        } catch (error: Exception) {
                            emptyList<Map<String, Any?>>()
                        }
                        activity.runOnUiThread { result.success(copied) }
                    }
                }
                "saveFile" -> {
                    val name = call.argument<String>("name") ?: "touitsu-export"
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    pendingSaveResult = result
                    pendingSaveBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = mime
                        putExtra(Intent.EXTRA_TITLE, name)
                    }
                    activity.startActivityForResult(intent, REQ_SAVE_FILE)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("storage_error", error.message ?: error.toString(), null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            REQ_PICK_TREE -> {
                val result = pendingTreeResult
                pendingTreeResult = null
                if (resultCode == Activity.RESULT_OK && data?.data != null) {
                    val uri = data.data!!
                    try {
                        activity.contentResolver.takePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: Exception) {
                    }
                    result?.success(uri.toString())
                } else {
                    result?.success(null)
                }
                return true
            }
            REQ_SAVE_FILE -> {
                val result = pendingSaveResult
                val bytes = pendingSaveBytes
                pendingSaveResult = null
                pendingSaveBytes = null
                if (resultCode == Activity.RESULT_OK && data?.data != null && bytes != null) {
                    try {
                        activity.contentResolver.openOutputStream(data.data!!)?.use { out ->
                            out.write(bytes)
                        }
                        result?.success(data.data.toString())
                    } catch (error: Exception) {
                        result?.error("save_failed", error.message, null)
                    }
                } else {
                    result?.success(null)
                }
                return true
            }
            else -> return false
        }
    }

    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            activity.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }
    }

    private fun openAllFilesSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:${activity.packageName}"),
            )
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${activity.packageName}"),
            )
        }
        try {
            activity.startActivity(intent)
        } catch (_: Exception) {
            val fallback = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:${activity.packageName}")
                }
            }
            activity.startActivity(fallback)
        }
    }

    private fun listTree(treeUri: Uri): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val visited = HashSet<String>()
        fun walk(docId: String, path: String, depth: Int) {
            if (depth > MAX_DEPTH || out.size >= MAX_TREE_ENTRIES) return
            if (!visited.add(docId)) return
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, docId)
            activity.contentResolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                    DocumentsContract.Document.COLUMN_SIZE,
                ),
                null,
                null,
                null,
            )?.use { cursor ->
                while (cursor.moveToNext() && out.size < MAX_TREE_ENTRIES) {
                    val childId = cursor.getString(0)
                    val name = cursor.getString(1) ?: ""
                    val mime = cursor.getString(2) ?: ""
                    val size = if (cursor.isNull(3)) 0L else cursor.getLong(3)
                    val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                    val childUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, childId)
                    val childPath = if (path.isEmpty()) name else "$path/$name"
                    out.add(
                        mapOf(
                            "name" to name,
                            "uri" to childUri.toString(),
                            "isDir" to isDir,
                            "size" to size,
                            "path" to childPath,
                        ),
                    )
                    if (isDir) walk(childId, childPath, depth + 1)
                }
            }
        }
        val rootId = DocumentsContract.getTreeDocumentId(treeUri)
        walk(rootId, "", 0)
        return out
    }

    private fun copyDocuments(uris: List<String>, destDir: String): List<Map<String, Any?>> {
        val dest = File(destDir)
        dest.mkdirs()
        val copied = ArrayList<Map<String, Any?>>()
        for (uriText in uris) {
            val uri = Uri.parse(uriText)
            val name = queryName(uri) ?: continue
            val safeName = name.replace('/', '_').replace('\\', '_').replace("..", "_")
            if (safeName.isBlank()) continue
            val target = File(dest, safeName)
            writeDocument(uri, target)
            copied.add(mapOf("name" to safeName, "path" to target.absolutePath))
        }
        return copied
    }

    private fun copyTree(treeUri: Uri, destDir: String): List<Map<String, Any?>> {
        val dest = File(destDir)
        dest.mkdirs()
        val entries = listTree(treeUri)
        val copied = ArrayList<Map<String, Any?>>()
        for (entry in entries) {
            if (entry["error"] != null) continue
            if (entry["isDir"] == true) continue
            val uriText = entry["uri"] as? String ?: continue
            val rel = entry["path"] as? String ?: continue
            val safeParts = rel.split('/').filter {
                it.isNotEmpty() && it != "." && it != ".." && !it.startsWith(".")
            }
            if (safeParts.isEmpty()) continue
            val target = File(dest, safeParts.joinToString(File.separator))
            if (!target.canonicalPath.startsWith(dest.canonicalPath + File.separator)) continue
            target.parentFile?.mkdirs()
            writeDocument(Uri.parse(uriText), target)
            copied.add(mapOf("name" to safeParts.last(), "path" to target.absolutePath))
        }
        return copied
    }

    private fun writeDocument(uri: Uri, target: File) {
        val temp = File(target.parentFile, ".${target.name}.part")
        activity.contentResolver.openInputStream(uri)?.use { input ->
            temp.outputStream().use { output -> input.copyTo(output) }
        } ?: return
        if (target.exists()) target.delete()
        temp.renameTo(target)
    }

    private fun queryName(uri: Uri): String? {
        activity.contentResolver.query(
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) return cursor.getString(0)
        }
        return uri.lastPathSegment
    }
}
