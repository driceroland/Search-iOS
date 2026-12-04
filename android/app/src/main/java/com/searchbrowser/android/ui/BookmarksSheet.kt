package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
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
import com.searchbrowser.android.data.Bookmarks
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Palette

@Composable
fun BookmarksDialog(
    browser: Browser,
    onDismiss: () -> Unit,
) {
    val colors = Palette.current
    val path = remember {
        mutableStateListOf<String>().apply {
            browser.bookmarkFolderId?.let { add(it) }
            browser.bookmarkFolderId = null
        }
    }
    val currentFolder = path.lastOrNull()?.let { Bookmarks.findById(it) }
    val nodes = currentFolder?.children ?: Bookmarks.roots
    val active = browser.active
    val activeUrl = active?.address
    val canAddCurrent = active != null && activeUrl != null && !active.isPrivate && !Bookmarks.contains(activeUrl)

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
                        .padding(horizontal = 8.dp),
                ) {
                    if (path.isNotEmpty()) {
                        IconButton(onClick = { path.removeAt(path.lastIndex) }) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = colors.ink)
                        }
                    } else {
                        Spacer(Modifier.size(12.dp))
                    }
                    Text(
                        text = currentFolder?.title ?: "Bookmarks",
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
                Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))

                if (nodes.isEmpty()) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier.weight(1f).fillMaxWidth().padding(horizontal = 36.dp),
                    ) {
                        Text(
                            text = if (Prefs.sync) {
                                "No bookmarks yet. Add the page you're on; bookmarks from your sync folder show here too."
                            } else {
                                "No bookmarks yet. Add the page you're on, or turn on folder sync in Settings."
                            },
                            fontSize = 15.sp,
                            color = colors.muted,
                        )
                    }
                } else {
                    LazyColumn(modifier = Modifier.weight(1f).fillMaxWidth()) {
                        items(nodes, key = { it.id }) { node ->
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        Feel.tick()
                                        if (node.isFolder) {
                                            path.add(node.id)
                                        } else if (node.url != null) {
                                            browser.openExternal(node.url)
                                            onDismiss()
                                        }
                                    }
                                    .padding(horizontal = 16.dp, vertical = 12.dp),
                            ) {
                                if (node.isFolder) {
                                    Icon(Icons.Rounded.Folder, null, tint = colors.ink, modifier = Modifier.size(24.dp))
                                    Text(
                                        text = node.title,
                                        fontSize = 15.5.sp,
                                        color = colors.ink,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f),
                                    )
                                    Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = colors.faint)
                                } else {
                                    SiteIcon(url = node.url, size = 24.dp)
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = node.title,
                                            fontSize = 15.sp,
                                            color = colors.ink,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        node.url?.let { u ->
                                            Text(
                                                text = Address.host(u),
                                                fontSize = 12.5.sp,
                                                color = colors.muted,
                                                maxLines = 1,
                                            )
                                        }
                                    }
                                    IconButton(
                                        onClick = { Feel.tick(); Bookmarks.remove(node.id) },
                                        modifier = Modifier.size(34.dp),
                                    ) {
                                        Icon(Icons.Rounded.DeleteOutline, "Remove", tint = colors.muted, modifier = Modifier.size(18.dp))
                                    }
                                }
                            }
                            Box(Modifier.fillMaxWidth().padding(start = 52.dp).height(0.5.dp).background(colors.hairline))
                        }
                    }
                }

                if (canAddCurrent) {
                    Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.Center,
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(52.dp)
                            .clickable {
                                Feel.tick()
                                Bookmarks.add(activeUrl, active.title)
                                browser.say("Added to Bookmarks")
                            },
                    ) {
                        Icon(Icons.Rounded.Add, null, tint = colors.ink, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.size(6.dp))
                        Text(tr("Add this page"), fontSize = 15.sp, fontWeight = FontWeight.Medium, color = colors.ink)
                    }
                }
            }
        }
    }
}
