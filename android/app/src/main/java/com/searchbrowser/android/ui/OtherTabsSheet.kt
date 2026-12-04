package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.FolderSync
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Palette

@Composable
fun OtherTabsDialog(
    browser: Browser,
    onDismiss: () -> Unit,
) {
    val colors = Palette.current
    val devices = FolderSync.others.entries.sortedByDescending { it.value.at }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(color = colors.ground, modifier = Modifier.fillMaxSize()) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding(),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(54.dp)
                        .padding(horizontal = 16.dp),
                ) {
                    Text(
                        text = tr("Other devices"),
                        fontSize = 18.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.ink,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(onClick = { browser.refreshSync() }) {
                        Text("Refresh", color = colors.muted)
                    }
                    TextButton(onClick = onDismiss) {
                        Text(tr("Done"), color = colors.ink, fontWeight = FontWeight.Medium)
                    }
                }
                Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))

                if (devices.isEmpty()) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier.weight(1f).fillMaxWidth().padding(horizontal = 36.dp),
                    ) {
                        Text(
                            text = tr("Nothing open on your other devices, or they haven't synced yet."),
                            fontSize = 15.sp,
                            color = colors.muted,
                        )
                    }
                } else {
                    LazyColumn(
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.weight(1f).fillMaxWidth().padding(16.dp),
                    ) {
                        devices.forEach { (id, device) ->
                            item(key = "header_$id") {
                                val title = when {
                                    device.name.isNotBlank() -> "On ${device.name}"
                                    device.platform == "macos" -> "On your Mac"
                                    else -> "On another device"
                                }
                                Text(
                                    text = title.uppercase(),
                                    fontSize = 12.sp,
                                    color = colors.muted,
                                    modifier = Modifier.padding(start = 12.dp, top = 6.dp),
                                )
                            }
                            if (device.tabs.isEmpty()) {
                                item(key = "empty_$id") {
                                    Text(
                                        text = "No open tabs.",
                                        fontSize = 14.sp,
                                        color = colors.muted,
                                        modifier = Modifier.padding(horizontal = 12.dp),
                                    )
                                }
                            } else {
                                items(device.tabs, key = { "${id}_${it.url}" }) { page ->
                                    SheetCard {
                                        Column(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clickable {
                                                    Feel.tick()
                                                    browser.openExternal(page.url)
                                                    onDismiss()
                                                }
                                                .padding(horizontal = 16.dp, vertical = 12.dp),
                                        ) {
                                            Text(
                                                text = page.title.ifBlank { page.url },
                                                fontSize = 15.sp,
                                                color = colors.ink,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            Text(
                                                text = Address.host(page.url),
                                                fontSize = 12.5.sp,
                                                color = colors.muted,
                                                maxLines = 1,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
