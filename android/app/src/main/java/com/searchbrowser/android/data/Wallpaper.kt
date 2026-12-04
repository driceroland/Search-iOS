package com.searchbrowser.android.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Local wallpaper behind New Tab matching Wallpaper.swift.
 */
object Wallpaper {
    var image by mutableStateOf<Bitmap?>(null)
        private set

    private val file: File get() = Store.file("wallpaper.jpg")

    fun init() {
        val f = file
        if (!f.exists()) return
        Store.ioScope.launch {
            val bmp = BitmapFactory.decodeFile(f.absolutePath)
            withContext(Dispatchers.Main) { image = bmp }
        }
    }

    fun setFromUri(context: Context, uri: Uri) {
        Store.ioScope.launch {
            val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@launch
            val picked = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@launch
            val dm = context.resources.displayMetrics
            val longest = maxOf(dm.widthPixels, dm.heightPixels).coerceAtLeast(1440)
            val maxDim = maxOf(picked.width, picked.height)
            val scaled = if (maxDim > longest) {
                val ratio = longest.toFloat() / maxDim.toFloat()
                Bitmap.createScaledBitmap(
                    picked,
                    (picked.width * ratio).toInt().coerceAtLeast(1),
                    (picked.height * ratio).toInt().coerceAtLeast(1),
                    true,
                ).also { if (it !== picked) picked.recycle() }
            } else {
                picked
            }
            val baos = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 85, baos)
            Store.writeAtomic(file, baos.toByteArray())
            withContext(Dispatchers.Main) { image = scaled }
        }
    }

    fun remove() {
        image = null
        Store.ioScope.launch { file.delete() }
    }
}
