package com.searchbrowser.android.data

import android.content.Context
import android.net.Uri
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.documentfile.provider.DocumentFile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import java.util.UUID

@Serializable
data class PinDef(
    val id: String = UUID.randomUUID().toString(),
    val letter: String,
    val home: String,
    val title: String,
    val name: String? = null,
)

@Serializable
data class SpaceInfo(
    val id: String,
    val name: String,
    val icon: String? = null,
)

@Serializable
data class DevicePage(
    val url: String,
    val title: String,
)

@Serializable
data class DeviceTabs(
    val name: String,
    val platform: String = "android",
    val at: Double = (System.currentTimeMillis() / 1000.0) - 978_307_200.0,
    val tabs: List<DevicePage> = emptyList(),
)

@Serializable
data class SharedSettings(
    val engine: String? = null,
    val custom: String? = null,
    val suggest: String? = null,
    val look: String? = null,
)

/**
 * Folder-based Sync compatible with Search's SYNC.md JSON schema.
 * Works over any Android Storage Access Framework (SAF) folder — Syncthing,
 * Nextcloud, Google Drive, or a local synced folder shared with Search on Mac —
 * with zero proprietary server and zero telemetry.
 */
object FolderSync {
    const val FIRST_SPACE_ID = "00000000-0000-0000-0000-000000000001"

    var others by mutableStateOf<Map<String, DeviceTabs>>(emptyMap())
        private set

    var spaces by mutableStateOf<List<SpaceInfo>>(emptyList())
        private set

    var problem by mutableStateOf<String?>(null)
        private set

    var deviceId: String = ""
        private set

    var pinsClearedByHand: Boolean
        get() = Store.prefs.getBoolean("sync.pinsCleared", false)
        set(value) = Store.prefs.edit().putBoolean("sync.pinsCleared", value).apply()

    val pinSpace: String
        get() {
            val chosen = Prefs.syncSpace
            val ids = spaces.map { it.id }
            if (chosen != null && (ids.isEmpty() || ids.contains(chosen))) return chosen
            return ids.firstOrNull() ?: FIRST_SPACE_ID
        }

    fun init() {
        var id = Store.prefs.getString("sync.deviceId", null)
        if (id.isNullOrBlank()) {
            id = UUID.randomUUID().toString()
            Store.prefs.edit().putString("sync.deviceId", id).apply()
        }
        deviceId = id
    }

    val deviceName: String
        get() = Build.MODEL?.takeIf { it.isNotBlank() } ?: "Android"

    fun refresh(
        context: Context,
        onAdoptPins: (List<PinDef>) -> Unit,
    ) {
        if (!Prefs.sync) return
        val treeUriStr = Prefs.syncFolderUri ?: return
        Store.ioScope.launch {
            runCatching {
                val treeUri = Uri.parse(treeUriStr)
                val root = DocumentFile.fromTreeUri(context, treeUri)
                if (root == null || !root.exists() || !root.canRead()) {
                    withContext(Dispatchers.Main) { problem = "Sync folder isn't accessible. Pick it again." }
                    return@launch
                }

                val foundOthers = LinkedHashMap<String, DeviceTabs>()
                var foundSpaces: List<SpaceInfo>? = null
                var foundBookmarks: List<Bookmark>? = null
                var foundPins: List<PinDef>? = null
                var foundSettings: SharedSettings? = null

                for (doc in root.listFiles()) {
                    val name = doc.name ?: continue
                    if (!name.endsWith(".json")) continue
                    val raw = context.contentResolver.openInputStream(doc.uri)?.bufferedReader()?.use { it.readText() }
                        ?: continue
                    when {
                        name.startsWith("device.") && name != "device.$deviceId.json" -> {
                            runCatching { Store.json.decodeFromString<DeviceTabs>(raw) }.getOrNull()?.let {
                                foundOthers[name.removePrefix("device.").removeSuffix(".json")] = it
                            }
                        }
                        name == "spaces.json" -> {
                            foundSpaces = runCatching { Store.json.decodeFromString<List<SpaceInfo>>(raw) }.getOrNull()
                        }
                        name == "bookmarks.json" -> {
                            foundBookmarks = runCatching { Store.json.decodeFromString<List<Bookmark>>(raw) }.getOrNull()
                        }
                        name == "pins.$pinSpace.json" -> {
                            foundPins = runCatching { Store.json.decodeFromString<List<PinDef>>(raw) }.getOrNull()
                        }
                        name == "settings.json" -> {
                            foundSettings = runCatching { Store.json.decodeFromString<SharedSettings>(raw) }.getOrNull()
                        }
                    }
                }

                withContext(Dispatchers.Main) {
                    problem = null
                    others = foundOthers
                    foundSpaces?.let { spaces = it }
                    foundBookmarks?.let { incoming ->
                        if (incoming.isNotEmpty() || Bookmarks.emptiedByHand) {
                            Bookmarks.adopt(Bookmarks.union(incoming, Bookmarks.roots))
                        }
                    }
                    foundSettings?.let { Prefs.adopt(it) }
                    if (Prefs.syncPins && foundPins != null && foundPins.isNotEmpty()) {
                        onAdoptPins(foundPins)
                    }
                }
            }.onFailure { err ->
                withContext(Dispatchers.Main) {
                    problem = err.localizedMessage ?: "Couldn't read sync folder."
                }
            }
        }
    }

    fun publish(
        context: Context,
        deviceTabs: DeviceTabs,
        pinDefs: List<PinDef>,
    ) {
        if (!Prefs.sync) return
        val treeUriStr = Prefs.syncFolderUri ?: return
        Store.ioScope.launch {
            runCatching {
                val root = DocumentFile.fromTreeUri(context, Uri.parse(treeUriStr)) ?: return@launch
                if (!root.canWrite()) return@launch

                writeJson(context, root, "device.$deviceId.json", Store.json.encodeToString(deviceTabs))
                if (Prefs.syncPins && (pinDefs.isNotEmpty() || pinsClearedByHand)) {
                    writeJson(context, root, "pins.$pinSpace.json", Store.json.encodeToString(pinDefs))
                    pinsClearedByHand = false
                }
                if (Bookmarks.roots.isNotEmpty() || Bookmarks.emptiedByHand) {
                    writeJson(context, root, "bookmarks.json", Store.json.encodeToString(Bookmarks.roots))
                }
                writeJson(context, root, "settings.json", Store.json.encodeToString(Prefs.shared))
            }
        }
    }

    private fun writeJson(context: Context, dir: DocumentFile, fileName: String, content: String) {
        val existing = dir.findFile(fileName)
        val file = existing ?: dir.createFile("application/json", fileName) ?: return
        context.contentResolver.openOutputStream(file.uri, "wt")?.use { out ->
            out.write(content.toByteArray(Charsets.UTF_8))
        }
    }
}
