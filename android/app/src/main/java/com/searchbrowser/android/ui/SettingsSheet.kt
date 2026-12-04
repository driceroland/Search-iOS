package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import android.app.role.RoleManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.searchbrowser.android.BuildConfig
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.AutoClose
import com.searchbrowser.android.data.Engine
import com.searchbrowser.android.data.Favicons
import com.searchbrowser.android.data.FolderSync
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.data.Wallpaper
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Look
import com.searchbrowser.android.design.Palette
import java.util.Calendar

/**
 * Full Settings screen matching Settings.swift, with native Android equivalents:
 * - Default browser app via RoleManager.ROLE_BROWSER
 * - Search engine (+ custom %s) & Search suggestions
 * - On New tab: Bookmarks, Often visited, Swipe left for all bookmarks, Photo Picker Wallpaper
 * - Close tabs auto-close & Biometric Lock private tabs
 * - Block ads and trackers (Shield)
 * - Folder Sync (SYNC.md JSON via Android SAF) & Space selector
 * - Appearance (Same as device / Light / Dark)
 * - Reload button, Hide bar while scrolling, Swipe anywhere to go back, Dark pages (Dusk), Sidebar
 * - Clear History by period (last hour / today / today & yesterday / all time), Clear Cookies & Site Data, Fire button
 * - About
 */
@Composable
fun SettingsDialog(
    browser: Browser,
    onDismiss: () -> Unit,
) {
    val colors = Palette.current
    val context = LocalContext.current

    var askingHistory by remember { mutableStateOf(false) }
    var askingData by remember { mutableStateOf(false) }

    val roleLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { }

    val wallpaperPicker = rememberLauncherForActivityResult(
        ActivityResultContracts.PickVisualMedia(),
    ) { uri ->
        if (uri != null) Wallpaper.setFromUri(context, uri)
    }

    val folderPicker = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocumentTree(),
    ) { uri ->
        if (uri != null) {
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                )
            }
            Prefs.updateSyncFolderUri(uri.toString())
            Prefs.updateSync(true)
            browser.refreshSync()
            browser.publishSync()
            browser.say("Sync folder connected")
        }
    }

    val isDefaultBrowser = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            (context.getSystemService(RoleManager::class.java))?.isRoleHeld(RoleManager.ROLE_BROWSER) ?: false
        } else false
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            color = colors.ground,
            modifier = Modifier.fillMaxSize(),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding(),
            ) {
                // Top bar
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(54.dp)
                        .padding(horizontal = 16.dp),
                ) {
                    Text(
                        text = tr("Settings"),
                        fontSize = 18.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.ink,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(onClick = onDismiss) {
                        Text(tr("Done"), color = colors.ink, fontWeight = FontWeight.Medium)
                    }
                }
                Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))

                Column(
                    verticalArrangement = Arrangement.spacedBy(18.dp),
                    modifier = Modifier
                        .weight(1f)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 16.dp),
                ) {
                    // Default browser
                    SectionBlock(
                        footer = if (isDefaultBrowser) "Links you tap in other apps open here."
                        else "Make Search your default browser so links from other apps open here.",
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(50.dp)
                                .clickable {
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                        val rm = context.getSystemService(RoleManager::class.java)
                                        if (rm != null && rm.isRoleAvailable(RoleManager.ROLE_BROWSER)) {
                                            roleLauncher.launch(rm.createRequestRoleIntent(RoleManager.ROLE_BROWSER))
                                            return@clickable
                                        }
                                    }
                                    runCatching {
                                        context.startActivity(Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
                                    }
                                }
                                .padding(horizontal = 16.dp),
                        ) {
                            Text("Default browser app", fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                            Text(if (isDefaultBrowser) "Search" else "Another app", fontSize = 14.5.sp, color = colors.muted)
                            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = colors.faint, modifier = Modifier.size(18.dp))
                        }
                    }

                    // Search engine
                    SectionBlock(
                        footer = if (Prefs.engineSuggestions) {
                            "Suggestions come from ${Prefs.engine.displayName(Prefs.customEngine)} as you type. Never in private tabs."
                        } else {
                            "Nothing you type leaves your phone until you press Go."
                        },
                    ) {
                        var engineMenu by remember { mutableStateOf(false) }
                        Box {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp)
                                    .clickable { engineMenu = true }
                                    .padding(horizontal = 16.dp),
                            ) {
                                Text(tr("Search with"), fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                                Text(Prefs.engine.title, fontSize = 15.sp, color = colors.muted)
                            }
                            DropdownMenu(expanded = engineMenu, onDismissRequest = { engineMenu = false }) {
                                Engine.entries.forEach { eng ->
                                    DropdownMenuItem(
                                        text = { Text(eng.title) },
                                        onClick = {
                                            engineMenu = false
                                            Prefs.updateEngine(eng)
                                        },
                                    )
                                }
                            }
                        }
                        if (Prefs.engine == Engine.CUSTOM) {
                            SheetDivider()
                            val valid = Engine.accepts(Prefs.customEngine) || Prefs.customEngine.isEmpty()
                            Box(
                                contentAlignment = Alignment.CenterStart,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(48.dp)
                                    .padding(horizontal = 16.dp),
                            ) {
                                if (Prefs.customEngine.isEmpty()) {
                                    Text("https://example.com/search?q=%s", fontSize = 14.5.sp, color = colors.faint)
                                }
                                BasicTextField(
                                    value = Prefs.customEngine,
                                    onValueChange = { Prefs.updateCustomEngine(it) },
                                    singleLine = true,
                                    textStyle = TextStyle(fontSize = 14.5.sp, color = if (valid) colors.ink else Color(0xFFD93025)),
                                    cursorBrush = SolidColor(colors.ink),
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                        }
                        SheetDivider()
                        SiteToggleRow(
                            title = tr("Search suggestions"),
                            checked = Prefs.engineSuggestions,
                            onCheckedChange = { Prefs.updateEngineSuggestions(it) },
                        )
                    }

                    // On New tab
                    SectionBlock(header = "ON NEW TAB") {
                        SiteToggleRow("Bookmarks", Prefs.startBookmarks) { Prefs.updateStartBookmarks(it) }
                        SheetDivider()
                        SiteToggleRow("Often visited", Prefs.startOften) { Prefs.updateStartOften(it) }
                        SheetDivider()
                        SiteToggleRow("Swipe left for all bookmarks", Prefs.startPages) { Prefs.updateStartPages(it) }
                        SheetDivider()
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(52.dp)
                                .clickable {
                                    wallpaperPicker.launch(
                                        PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly),
                                    )
                                }
                                .padding(horizontal = 16.dp),
                        ) {
                            Text(
                                text = if (Wallpaper.image == null) "Choose a Wallpaper…" else "Change Wallpaper…",
                                fontSize = 15.5.sp,
                                color = colors.ink,
                                modifier = Modifier.weight(1f),
                            )
                            Wallpaper.image?.let { bmp ->
                                Image(
                                    bitmap = remember(bmp) { bmp.asImageBitmap() },
                                    contentDescription = null,
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier
                                        .size(width = 28.dp, height = 38.dp)
                                        .clip(RoundedCornerShape(5.dp)),
                                )
                            }
                        }
                        if (Wallpaper.image != null) {
                            SheetDivider()
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(48.dp)
                                    .clickable { Wallpaper.remove() }
                                    .padding(horizontal = 16.dp),
                            ) {
                                Text(tr("Remove Wallpaper"), fontSize = 15.5.sp, color = Color(0xFFD93025))
                            }
                        }
                    }

                    // Tabs & Private Lock
                    SectionBlock(footer = "Pinned tabs never close by themselves.") {
                        var closeMenu by remember { mutableStateOf(false) }
                        Box {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(50.dp)
                                    .clickable { closeMenu = true }
                                    .padding(horizontal = 16.dp),
                            ) {
                                Text(tr("Close tabs"), fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                                Text(Prefs.autoClose.title, fontSize = 15.sp, color = colors.muted)
                            }
                            DropdownMenu(expanded = closeMenu, onDismissRequest = { closeMenu = false }) {
                                AutoClose.entries.forEach { ac ->
                                    DropdownMenuItem(
                                        text = { Text(ac.title) },
                                        onClick = { closeMenu = false; Prefs.updateAutoClose(ac) },
                                    )
                                }
                            }
                        }
                        SheetDivider()
                        SiteToggleRow("Lock private tabs", Prefs.lockPrivate) { Prefs.updateLockPrivate(it) }
                    }

                    // Shield
                    SectionBlock(footer = "If a site breaks, hold the pill to allow ads there.") {
                        SiteToggleRow(
                            title = tr("Block ads and trackers"),
                            checked = Prefs.shield,
                            onCheckedChange = {
                                Prefs.updateShield(it)
                                browser.applyShieldToAllTabs()
                            },
                        )
                    }

                    // Folder Sync (SYNC.md compatible)
                    SectionBlock(
                        header = "SYNC",
                        footer = "Syncs tabs, pins, bookmarks and settings using Search's open JSON format in a folder you choose (Syncthing, Nextcloud, Drive). No server of ours; never private tabs.",
                    ) {
                        SiteToggleRow(
                            title = "Sync through a folder",
                            checked = Prefs.sync,
                            onCheckedChange = { on ->
                                if (on && Prefs.syncFolderUri == null) {
                                    folderPicker.launch(null)
                                } else {
                                    Prefs.updateSync(on)
                                    if (on) browser.refreshSync()
                                }
                            },
                        )
                        SheetDivider()
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(50.dp)
                                .clickable { folderPicker.launch(null) }
                                .padding(horizontal = 16.dp),
                        ) {
                            Text(
                                text = if (Prefs.syncFolderUri == null) "Choose Sync Folder…" else "Change Sync Folder…",
                                fontSize = 15.5.sp,
                                color = colors.ink,
                                modifier = Modifier.weight(1f),
                            )
                            if (Prefs.syncFolderUri != null) {
                                Text("Connected", fontSize = 13.5.sp, color = colors.muted)
                            }
                        }
                        if (Prefs.sync) {
                            SheetDivider()
                            SiteToggleRow("Sync pins", Prefs.syncPins) { on ->
                                Prefs.updateSyncPins(on)
                                if (on) browser.refreshSync() else browser.adoptPins(emptyList(), dropping = true)
                            }
                            FolderSync.problem?.let { err ->
                                SheetDivider()
                                Text(
                                    text = err,
                                    fontSize = 13.sp,
                                    color = colors.muted,
                                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                                )
                            }
                        }
                    }

                    // Appearance
                    SectionBlock(header = "APPEARANCE") {
                        Look.entries.forEachIndexed { idx, look ->
                            if (idx > 0) SheetDivider()
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(48.dp)
                                    .clickable {
                                        Feel.tick()
                                        Prefs.updateLook(look)
                                    }
                                    .padding(horizontal = 16.dp),
                            ) {
                                Text(look.title, fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                                if (Prefs.look == look) {
                                    Icon(Icons.Rounded.Check, null, tint = colors.ink, modifier = Modifier.size(18.dp))
                                }
                            }
                        }
                    }

                    // Navigation & Dark Pages
                    SectionBlock(
                        footer = "Swipe anywhere: right for back, left for forward, from anywhere on the page. Dark pages: light sites go dark with Search.",
                    ) {
                        SiteToggleRow("Reload button", Prefs.reloadButton) { Prefs.updateReloadButton(it) }
                        SheetDivider()
                        SiteToggleRow("Hide the bar while scrolling", Prefs.hideBar) { Prefs.updateHideBar(it) }
                        SheetDivider()
                        SiteToggleRow("Swipe anywhere to go back", Prefs.swipeAnywhere) { Prefs.updateSwipeAnywhere(it) }
                        SheetDivider()
                        SiteToggleRow("Dark pages", Prefs.darkPages) {
                            Prefs.updateDarkPages(it)
                            browser.redusk()
                        }
                    }

                    if (browser.roomy) {
                        SectionBlock {
                            SiteToggleRow("Sidebar", Prefs.sidebar) { Prefs.updateSidebar(it) }
                        }
                    }

                    // Privacy / Data / Fire button
                    SectionBlock(
                        footer = "History and site data stay on this device. Fire button: a flame in the pill closes every tab but your pins and clears history and website data in one tap.",
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .clickable { askingHistory = true }
                                .padding(horizontal = 16.dp),
                        ) {
                            Text(tr("Clear History…"), fontSize = 15.5.sp, color = colors.ink)
                        }
                        SheetDivider()
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .clickable { askingData = true }
                                .padding(horizontal = 16.dp),
                        ) {
                            Text(tr("Clear Cookies and Website Data"), fontSize = 15.5.sp, color = Color(0xFFD93025))
                        }
                        SheetDivider()
                        SiteToggleRow("Fire button", Prefs.fireButton) { Prefs.updateFireButton(it) }
                    }

                    // About
                    SectionBlock(footer = "Built native for Android with full Search-iOS parity. No telemetry, no analytics.") {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .clickable {
                                    onDismiss()
                                    browser.openExternal("https://github.com/driceroland/Search-iOS")
                                }
                                .padding(horizontal = 16.dp),
                        ) {
                            Text("Search-iOS reference", fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = colors.faint, modifier = Modifier.size(18.dp))
                        }
                        SheetDivider()
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .padding(horizontal = 16.dp),
                        ) {
                            Text(tr("Version"), fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                            Text(BuildConfig.VERSION_NAME, fontSize = 15.sp, color = colors.muted)
                        }
                    }

                    Spacer(Modifier.height(16.dp))
                }
            }
        }
    }

    if (askingHistory) {
        val clear: (Long?) -> Unit = { since ->
            askingHistory = false
            if (since != null) {
                browser.history.forgetSince(since)
            } else {
                browser.history.forget()
                Favicons.forgetAll()
            }
            browser.forgetClosed()
            Feel.tick()
            browser.say("History cleared")
        }
        val startOfToday = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        AlertDialog(
            onDismissRequest = { askingHistory = false },
            title = { Text(tr("Clear the history of…")) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    TextButton(onClick = { clear(System.currentTimeMillis() - 3_600_000L) }, modifier = Modifier.fillMaxWidth()) {
                        Text(tr("The last hour"), color = colors.ink)
                    }
                    TextButton(onClick = { clear(startOfToday) }, modifier = Modifier.fillMaxWidth()) {
                        Text(tr("Today"), color = colors.ink)
                    }
                    TextButton(onClick = { clear(startOfToday - 86_400_000L) }, modifier = Modifier.fillMaxWidth()) {
                        Text(tr("Today and yesterday"), color = colors.ink)
                    }
                    TextButton(onClick = { clear(null) }, modifier = Modifier.fillMaxWidth()) {
                        Text(tr("All time"), color = Color(0xFFD93025))
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { askingHistory = false }) { Text("Cancel") }
            },
        )
    }

    if (askingData) {
        AlertDialog(
            onDismissRequest = { askingData = false },
            title = { Text(tr("Clear Cookies and Website Data")) },
            text = { Text(tr("Every site you're signed in to will sign you out.")) },
            confirmButton = {
                TextButton(
                    onClick = {
                        askingData = false
                        browser.clearWebsiteData()
                        Feel.tick()
                        browser.say("Website data cleared")
                    },
                ) {
                    Text("Clear", color = Color(0xFFD93025))
                }
            },
            dismissButton = {
                TextButton(onClick = { askingData = false }) { Text("Cancel") }
            },
        )
    }
}

@Composable
private fun SectionBlock(
    header: String? = null,
    footer: String? = null,
    content: @Composable () -> Unit,
) {
    val colors = Palette.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (header != null) {
            Text(
                text = header,
                fontSize = 12.sp,
                color = colors.muted,
                modifier = Modifier.padding(start = 12.dp),
            )
        }
        SheetCard { content() }
        if (footer != null) {
            Text(
                text = footer,
                fontSize = 12.5.sp,
                color = colors.muted,
                modifier = Modifier.padding(horizontal = 12.dp),
            )
        }
    }
}
