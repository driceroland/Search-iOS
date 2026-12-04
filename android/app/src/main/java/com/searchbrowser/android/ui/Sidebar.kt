package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.automirrored.rounded.ViewSidebar
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Metrics
import com.searchbrowser.android.design.Palette

/**
 * Adaptive tablet / unfolded foldable Sidebar matching Sidebar.swift
 * (activates automatically when screen width >= 700dp and height >= 500dp).
 */
@Composable
fun BrowserSidebar(
    browser: Browser,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val pinned = browser.tabs.filter { it.pin != null }
    val loose = browser.tabs.filter { it.pin == null && it.isPrivate == browser.privateView }

    Row(modifier = modifier.fillMaxHeight()) {
        Column(
            modifier = Modifier
                .width(Metrics.sidebarWidth)
                .fillMaxHeight()
                .background(colors.wash)
                .statusBarsPadding()
                .navigationBarsPadding(),
        ) {
            // Header: Hide Sidebar + Private toggle
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            ) {
                SidebarIconButton(
                    icon = Icons.AutoMirrored.Rounded.ViewSidebar,
                    label = tr("Hide Sidebar"),
                    onClick = { Prefs.updateSidebar(false) },
                )
                Spacer(Modifier.weight(1f))
                SidebarIconButton(
                    icon = if (browser.privateView) Icons.Rounded.Visibility else Icons.Rounded.VisibilityOff,
                    label = if (browser.privateView) "Tabs" else "Private",
                    onClick = { browser.privateView = !browser.privateView },
                )
            }

            // Pins + Tabs + New Tab
            LazyColumn(
                verticalArrangement = Arrangement.spacedBy(2.dp),
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp),
            ) {
                if (pinned.isNotEmpty()) {
                    item(key = "sidebar_pins") {
                        PinnedRows(
                            browser = browser,
                            pinned = pinned,
                            side = true,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 4.dp, bottom = 10.dp),
                        )
                    }
                }
                items(loose, key = { it.id }) { tab ->
                    SwipeableTabLine(
                        browser = browser,
                        tab = tab,
                        live = tab.id == browser.activeId,
                        hidden = browser.locked && tab.isPrivate,
                        side = true,
                        onPick = {
                            Feel.tick()
                            browser.pickBeside(tab)
                        },
                    )
                }
                item(key = "sidebar_new_tab") {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .clickable {
                                Feel.tick()
                                browser.newTab(private = browser.privateView)
                            }
                            .padding(horizontal = 14.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = null,
                            tint = colors.muted,
                            modifier = Modifier.size(18.dp),
                        )
                        Text(
                            text = if (browser.privateView) "New private tab" else "New tab",
                            fontSize = 15.sp,
                            color = colors.muted,
                        )
                    }
                }
            }

            // Foot: Bookmarks & Settings
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            ) {
                SidebarIconButton(
                    icon = Icons.AutoMirrored.Rounded.MenuBook,
                    label = tr("Bookmarks"),
                    onClick = { browser.showingBookmarks = true },
                )
                SidebarIconButton(
                    icon = Icons.Rounded.Settings,
                    label = tr("Settings"),
                    onClick = { browser.settings = true },
                )
            }
        }

        // Hairline separator
        Box(
            modifier = Modifier
                .width(0.75.dp)
                .fillMaxHeight()
                .background(colors.hairline),
        )
    }
}

@Composable
private fun SidebarIconButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    onClick: () -> Unit,
) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(40.dp)
            .clip(CircleShape)
            .clickable {
                Feel.tick()
                onClick()
            },
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = colors.muted,
            modifier = Modifier.size(20.dp),
        )
    }
}
