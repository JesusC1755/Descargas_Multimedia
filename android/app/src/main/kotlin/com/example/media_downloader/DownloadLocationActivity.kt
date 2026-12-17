package com.example.media_downloader

import android.app.Activity
import android.app.AlertDialog
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.core.content.FileProvider
import java.io.File

/** Abre el destino de una descarga de audio sin cargar la pantalla principal de Flutter. */
class DownloadLocationActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val displayPath = intent.getStringExtra(EXTRA_FILE_PATH)
        val audioUri = intent.getStringExtra(EXTRA_FILE_URI)?.let(Uri::parse)
        if (displayPath.isNullOrBlank() || audioUri == null) {
            finish()
            return
        }

        val folderOpened = MediaExporter.openFolder(
            this,
            intent.getStringExtra(EXTRA_TREE_URI),
            intent.getStringExtra(EXTRA_SUBDIR),
            exactDestination = true,
        )
        if (folderOpened) {
            finish()
            return
        }

        val dialog = AlertDialog.Builder(this)
            .setTitle(R.string.download_location_title)
            .setMessage(getString(R.string.download_location_message, displayPath))
            .setNegativeButton(R.string.download_location_close, null)
            .setPositiveButton(R.string.download_location_open_file, null)
            .create()
        dialog.setOnDismissListener { finish() }
        dialog.show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            if (openAudio(audioUri, displayPath)) {
                dialog.dismiss()
            } else {
                Toast.makeText(this, R.string.download_location_open_failed, Toast.LENGTH_SHORT).show()
            }
        }
    }

    private fun openAudio(audioUri: Uri, displayPath: String): Boolean {
        return try {
            val uri = when (audioUri.scheme) {
                ContentResolver.SCHEME_CONTENT -> audioUri
                ContentResolver.SCHEME_FILE -> {
                    // En Android 7–9 el escáner puede devolver una ruta local en lugar de una URI de MediaStore.
                    val file = audioUri.path?.let(::File)?.takeIf(File::isFile) ?: return false
                    FileProvider.getUriForFile(this, "$packageName.downloaded-audio", file)
                }
                else -> return false
            }
            val mimeType = MediaExporter.mimeTypeFor(File(displayPath)).takeIf { it.startsWith("audio/") } ?: "audio/*"
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, mimeType)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            )
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        } catch (_: IllegalArgumentException) {
            false
        }
    }

    companion object {
        private const val EXTRA_FILE_PATH = "filePath"
        private const val EXTRA_FILE_URI = "fileUri"
        private const val EXTRA_TREE_URI = "treeUri"
        private const val EXTRA_SUBDIR = "subdir"

        fun pendingIntent(
            context: Context,
            downloadId: String,
            exported: MediaExporter.Exported,
            treeUri: String?,
            subdir: String?,
        ): PendingIntent {
            val openLocation = Intent(context, DownloadLocationActivity::class.java).apply {
                data = Uri.Builder().scheme("mediadownloader").authority("audio-download").appendPath(downloadId).build()
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                putExtra(EXTRA_FILE_PATH, exported.displayPath)
                putExtra(EXTRA_FILE_URI, exported.uri.toString())
                putExtra(EXTRA_TREE_URI, treeUri)
                putExtra(EXTRA_SUBDIR, subdir)
            }
            return PendingIntent.getActivity(context, 0, openLocation, PendingIntent.FLAG_IMMUTABLE)
        }
    }
}

/** Comparte descargas antiguas cuya exportación devolvió una ruta local. */
class DownloadedAudioProvider : FileProvider()
