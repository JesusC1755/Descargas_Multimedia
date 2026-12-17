package com.example.media_downloader

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection

class AppUpdateInstaller(private val activity: Activity) {
    private val packageManager get() = activity.packageManager
    private val directory get() = File(activity.cacheDir, "updates")
    private val cachedApk get() = File(directory, "media-downloader.apk")

    private var progress: EventChannel.EventSink? = null
    private var installing = false

    fun register(messenger: BinaryMessenger, scope: CoroutineScope) {
        EventChannel(messenger, "com.example.media_downloader/app_update_progress").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progress = events
                }

                override fun onCancel(arguments: Any?) {
                    progress = null
                }
            }
        )
        MethodChannel(messenger, "com.example.media_downloader/app_update").setMethodCallHandler { call, result ->
            when (call.method) {
                "deviceInfo" -> result.success(
                    mapOf("version" to installedPackage().versionName, "abis" to Build.SUPPORTED_ABIS.toList())
                )
                "install" -> {
                    val version = call.argument<String>("version").orEmpty()
                    val tag = call.argument<String>("tag").orEmpty()
                    val apkName = call.argument<String>("apkName").orEmpty()
                    val sha256 = call.argument<String>("sha256").orEmpty()
                    if (!TAG_PATTERN.matches(tag) || !VERSION_PATTERN.matches(version) ||
                        !APK_PATTERN.matches(apkName) || !apkName.startsWith("MediaDownloader-$version-") ||
                        !SHA256_PATTERN.matches(sha256)
                    ) {
                        result.error("UPDATE_ERROR", "Los datos de la actualización no son válidos.", null)
                    } else if (installing) {
                        result.error("UPDATE_ERROR", "Ya se está preparando una actualización.", null)
                    } else {
                        installing = true
                        scope.launch {
                            try {
                                withContext(Dispatchers.IO) { prepare(version, tag, apkName, sha256) }
                                result.success(openInstaller())
                            } catch (error: CancellationException) {
                                throw error
                            } catch (error: Exception) {
                                Log.w("AppUpdateInstaller", "Error al preparar o instalar la actualización", error)
                                result.error(
                                    "UPDATE_ERROR",
                                    if (error is UpdateFailure) error.message else "No se pudo descargar o abrir la actualización.",
                                    null,
                                )
                            } finally {
                                installing = false
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private suspend fun prepare(version: String, tag: String, name: String, expectedHash: String) {
        if (!directory.mkdirs() && !directory.isDirectory) throw UpdateFailure("No se pudo preparar la caché del APK.")
        if (cachedApk.isFile && checksum(cachedApk).equals(expectedHash, ignoreCase = true)) {
            verifyPackage(cachedApk, version)
            return
        }

        val partial = File(directory, "download.part.apk")
        try {
            val actualHash = download(tag, name, partial)
            if (!actualHash.equals(expectedHash, ignoreCase = true)) {
                throw UpdateFailure("El APK descargado está dañado. La suma SHA-256 no coincide.")
            }
            verifyPackage(partial, version)
            if (!partial.renameTo(cachedApk)) throw UpdateFailure("No se pudo guardar el APK verificado.")
        } finally {
            partial.delete()
        }
    }

    private suspend fun download(tag: String, name: String, destination: File): String {
        val url = "https://github.com/JesusC1755/Descargas_Multimedia/releases/download/$tag/$name"
        val connection = URL(url).openConnection() as HttpsURLConnection
        val digest = MessageDigest.getInstance("SHA-256")
        try {
            connection.connectTimeout = 10_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("User-Agent", "MediaDownloader")
            val status = connection.responseCode
            if (status != HttpsURLConnection.HTTP_OK) throw UpdateFailure("GitHub no pudo entregar el APK (HTTP $status).")
            val total = connection.contentLengthLong
            var received = 0L
            var lastPercent = 0
            connection.inputStream.use { input ->
                destination.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val count = input.read(buffer)
                        if (count == -1) break
                        output.write(buffer, 0, count)
                        digest.update(buffer, 0, count)
                        received += count
                        val percent = if (total > 0) (received * 100 / total).toInt().coerceAtMost(100) else 0
                        if (percent != lastPercent) {
                            lastPercent = percent
                            withContext(Dispatchers.Main) { progress?.success(percent) }
                        }
                    }
                }
            }
            return digest.digest().toHex()
        } finally {
            connection.disconnect()
        }
    }

    private fun checksum(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { stream ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(buffer)
                if (count == -1) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().toHex()
    }

    private fun ByteArray.toHex() = joinToString("") { "%02x".format(it) }

    private fun verifyPackage(file: File, version: String) {
        val archive = packageManager.getPackageArchiveInfo(file.path, signingFlags())
            ?: throw UpdateFailure("El archivo descargado no es un APK válido.")
        val installed = installedPackage(signingFlags())
        if (archive.packageName != installed.packageName) {
            throw UpdateFailure("El APK es de una aplicación diferente.")
        }
        val installedSigners = signersOf(installed)
        if (installedSigners.isEmpty() || signersOf(archive) != installedSigners) {
            throw UpdateFailure("El APK tiene una firma distinta a la aplicación instalada.")
        }
        if (archive.versionName != version || PackageInfoCompat.getLongVersionCode(archive) <=
            PackageInfoCompat.getLongVersionCode(installed)
        ) {
            throw UpdateFailure("El APK no corresponde a una versión posterior de ${activity.getString(R.string.app_name)}.")
        }
    }

    private fun openInstaller(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            activity.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
            )
            return "permissionRequired"
        }
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", cachedApk)
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        )
        return "installerOpened"
    }

    @Suppress("DEPRECATION")
    private fun installedPackage(flags: Int = 0): PackageInfo = packageManager.getPackageInfo(activity.packageName, flags)

    @Suppress("DEPRECATION")
    @SuppressLint("PackageManagerGetSignatures")
    private fun signingFlags() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        PackageManager.GET_SIGNING_CERTIFICATES
    } else {
        PackageManager.GET_SIGNATURES
    }

    @Suppress("DEPRECATION")
    private fun signersOf(info: PackageInfo) =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.signingInfo?.apkContentsSigners else info.signatures)
            ?.toSet().orEmpty()

    private class UpdateFailure(override val message: String) : IOException(message)

    companion object {
        private val TAG_PATTERN = Regex("[A-Za-z0-9][A-Za-z0-9._-]*")
        private val VERSION_PATTERN = Regex("\\d+\\.\\d+\\.\\d+")
        private val APK_PATTERN = Regex("MediaDownloader-\\d+\\.\\d+\\.\\d+-Android-[A-Za-z0-9_-]+\\.apk")
        private val SHA256_PATTERN = Regex("[0-9a-fA-F]{64}")
    }
}
