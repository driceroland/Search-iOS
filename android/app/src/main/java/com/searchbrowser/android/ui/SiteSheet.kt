package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.browser.Tab
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Choice
import com.searchbrowser.android.data.Sites
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Palette
import com.searchbrowser.android.engine.Shield

/**
 * Per-site settings modal ("This site") matching SiteSheet in Site.swift:
 * Desktop version, Text size, Dark page, Block ads, Hidden elements (tap to peek, Show / Show All),
 * Camera / Microphone / Location permissions.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SiteSettingsSheet(
    browser: Browser,
    tab: Tab,
    onDismiss: () -> Unit,
) {
    val colors = Palette.current
    val context = LocalContext.current
    val _sitesRev = Sites.revision
    val prefs = remember(tab.address, _sitesRev) { Sites.prefs(tab.address) }
    val host = tab.address?.let(Address::host) ?: "This site"
    val hostLower = tab.address?.let(Address::hostOrNull)
    val blocking = Shield.enabled && !Shield.isPaused(hostLower)
    val veils = browser.veils(tab)

    DisposableEffect(Unit) {
        onDispose {
            if (browser.peekedVeil != null) {
                browser.peekedVeil = null
                browser.unpeekVeil(tab)
            }
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.ground,
        contentColor = colors.ink,
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(horizontal = 16.dp)
                .padding(bottom = 40.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(
                    text = host,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = onDismiss) {
                    Text(tr("Done"), color = colors.ink, fontWeight = FontWeight.Medium)
                }
            }

            // Display & Shield section
            SheetCard {
                SiteToggleRow(
                    title = tr("Desktop version"),
                    checked = prefs.desktop == true,
                    onCheckedChange = { browser.toggleDesktop(tab) },
                )
                SheetDivider()
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(50.dp)
                        .padding(horizontal = 16.dp),
                ) {
                    Text(tr("Text size"), fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            "A",
                            fontSize = 13.sp,
                            color = colors.ink,
                            modifier = Modifier.clickable { Feel.tick(); browser.zoom(tab, -1) }.padding(6.dp),
                        )
                        Text(
                            "${(tab.textZoom * 100).toInt()} %",
                            fontSize = 14.sp,
                            color = colors.muted,
                            modifier = Modifier.clickable { Feel.tick(); browser.zoom(tab, 0) }.padding(6.dp),
                        )
                        Text(
                            "A",
                            fontSize = 19.sp,
                            color = colors.ink,
                            modifier = Modifier.clickable { Feel.tick(); browser.zoom(tab, 1) }.padding(6.dp),
                        )
                    }
                }
                if (browser.canDusk(tab)) {
                    SheetDivider()
                    SiteToggleRow(
                        title = tr("Dark page"),
                        checked = tab.dusked,
                        onCheckedChange = { browser.setDusk(it, tab) },
                    )
                }
                if (Shield.enabled) {
                    SheetDivider()
                    SiteToggleRow(
                        title = tr("Block ads"),
                        checked = blocking,
                        onCheckedChange = { browser.toggleShieldForSite(tab) },
                    )
                }
            }

            // Hidden elements section
            if (veils.isNotEmpty()) {
                Text(
                    text = "HIDDEN ON THIS SITE",
                    fontSize = 12.sp,
                    color = colors.muted,
                    modifier = Modifier.padding(start = 12.dp),
                )
            }
            SheetCard {
                veils.forEachIndexed { idx, veil ->
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { browser.peekVeil(veil, tab) }
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(veil.label, fontSize = 15.sp, color = colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            veil.note?.let { n ->
                                Text(n, fontSize = 12.sp, color = colors.muted, maxLines = 1)
                            }
                        }
                        if (browser.peekedVeil == veil.selector) {
                            Icon(Icons.Rounded.Visibility, null, tint = colors.muted, modifier = Modifier.size(16.dp))
                        }
                        Text(
                            text = tr("Show"),
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            color = colors.ink,
                            modifier = Modifier
                                .clip(RoundedCornerShape(8.dp))
                                .clickable { browser.restoreVeil(veil, tab) }
                                .padding(horizontal = 8.dp, vertical = 4.dp),
                        )
                    }
                    SheetDivider()
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .clickable { browser.startZap(tab) }
                        .padding(horizontal = 16.dp),
                ) {
                    Text(tr("Hide Elements"), fontSize = 15.5.sp, color = colors.ink)
                }
                if (veils.size > 1) {
                    SheetDivider()
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(48.dp)
                            .clickable { browser.restoreAllVeils(tab) }
                            .padding(horizontal = 16.dp),
                    ) {
                        Text(tr("Show All"), fontSize = 15.5.sp, color = colors.ink)
                    }
                }
            }
            if (veils.isNotEmpty()) {
                Text(
                    text = "Tap a line to highlight it on the page.",
                    fontSize = 12.5.sp,
                    color = colors.muted,
                    modifier = Modifier.padding(start = 12.dp),
                )
            }

            // Permissions section
            SheetCard {
                ChoicePickerRow(
                    title = tr("Camera"),
                    current = prefs.camera ?: Choice.ASK,
                    onChoose = { c ->
                        Sites.change(tab.address) { it.copy(camera = if (c == Choice.ASK) null else c) }
                    },
                )
                SheetDivider()
                ChoicePickerRow(
                    title = tr("Microphone"),
                    current = prefs.microphone ?: Choice.ASK,
                    onChoose = { c ->
                        Sites.change(tab.address) { it.copy(microphone = if (c == Choice.ASK) null else c) }
                    },
                )
                SheetDivider()
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .clickable {
                            runCatching {
                                context.startActivity(
                                    Intent(
                                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                        Uri.fromParts("package", context.packageName, null),
                                    ),
                                )
                            }
                        }
                        .padding(horizontal = 16.dp),
                ) {
                    Text(tr("Location"), fontSize = 15.5.sp, color = colors.ink)
                }
            }
        }
    }
}

@Composable
internal fun SheetCard(content: @Composable () -> Unit) {
    val colors = Palette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(colors.wash),
    ) {
        content()
    }
}

@Composable
internal fun SheetDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp)
            .height(0.75.dp)
            .background(Palette.current.hairline),
    )
}

@Composable
internal fun SiteToggleRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .height(50.dp)
            .clickable { onCheckedChange(!checked) }
            .padding(horizontal = 16.dp),
    ) {
        Text(title, fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = Color(0xFF34C759),
                uncheckedThumbColor = Color.White,
                uncheckedTrackColor = colors.faint.copy(alpha = 0.65f),
                uncheckedBorderColor = Color.Transparent,
            ),
        )
    }
}

@Composable
private fun ChoicePickerRow(
    title: String,
    current: Choice,
    onChoose: (Choice) -> Unit,
) {
    val colors = Palette.current
    var expanded by remember { mutableStateOf(false) }
    Box {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .height(50.dp)
                .clickable { expanded = true }
                .padding(horizontal = 16.dp),
        ) {
            Text(title, fontSize = 15.5.sp, color = colors.ink, modifier = Modifier.weight(1f))
            Text(current.title, fontSize = 15.sp, color = colors.muted)
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            Choice.entries.forEach { choice ->
                DropdownMenuItem(
                    text = { Text(choice.title) },
                    onClick = {
                        expanded = false
                        onChoose(choice)
                    },
                )
            }
        }
    }
}
