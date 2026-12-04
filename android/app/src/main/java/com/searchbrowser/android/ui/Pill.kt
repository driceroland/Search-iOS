package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Article
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.automirrored.rounded.ViewSidebar
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Bookmark
import androidx.compose.material.icons.rounded.BookmarkBorder
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.FilterNone
import androidx.compose.material.icons.rounded.FindInPage
import androidx.compose.material.icons.rounded.FormatSize
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.Print
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.browser.ChromeState
import com.searchbrowser.android.browser.SessionEntry
import com.searchbrowser.android.browser.Tab
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Bookmarks
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Metrics
import com.searchbrowser.android.design.Motion
import com.searchbrowser.android.design.Palette
import kotlin.math.abs

private enum class PillDragAxis { NONE, WALK, LIFT, IGNORED }

/**
 * Search's signature bottom Pill bar matching Pill.swift:
 * - Left glass circle: Back (on page) / Bookmarks (over Tabs)
 * - Center capsule: site icon/loading ring + domain (on page) / New tab (over Tabs)
 *   - Tap: open Field (or unfold if folded, or New Tab over Tabs)
 *   - Drag sideways: walk tabs (past last tab -> New tab)
 *   - Drag up: lift Tabs sheet
 *   - Long press: rise Held page menu
 * - Right glass circle: Tabs count button (long press -> New Private Tab) / Other Devices over Tabs
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PillBar(
    tab: Tab,
    chrome: ChromeState,
    tabCount: Int,
    looseCount: Int,
    closedTabs: List<SessionEntry>,
    heading: String?,
    overTabs: Boolean,
    newPrivate: Boolean,
    hasOtherDevices: Boolean,
    onTapAddress: () -> Unit,
    onTapTabs: () -> Unit,
    onHoldPill: () -> Unit,
    onWalk: (Float) -> Unit,
    onWalked: (Float, Float) -> Unit,
    onLift: (Float) -> Unit,
    onLifted: (Float, Float) -> Unit,
    onNewTab: () -> Unit,
    onNewKind: (Boolean) -> Unit,
    onReopenClosed: (SessionEntry) -> Unit,
    onAskCloseAll: () -> Unit,
    onBookmarks: () -> Unit,
    onOthers: () -> Unit,
    onFire: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val f = if (overTabs) 0f else chrome.fold
    val tucked = f > 0.5f
    val hideAll = Prefs.hideBar && !overTabs

    val height by animateDpAsState(
        targetValue = Metrics.pill - (Metrics.pill - Metrics.pillFolded) * f,
        animationSpec = androidx.compose.animation.core.spring(dampingRatio = 0.86f, stiffness = 440f),
        label = "pillHeight",
    )
    val slideOutY by animateFloatAsState(
        targetValue = if (hideAll && tucked) 140f else 0f,
        animationSpec = Motion.settle,
        label = "pillHideY",
    )

    var axis by remember { mutableStateOf(PillDragAxis.NONE) }
    var totalDx by remember { mutableFloatStateOf(0f) }
    var totalDy by remember { mutableFloatStateOf(0f) }
    var lastDx by remember { mutableFloatStateOf(0f) }
    var lastDy by remember { mutableFloatStateOf(0f) }

    val otherKindPrivate = if (overTabs) !newPrivate else !tab.isPrivate
    val showReload = Prefs.reloadButton && !tab.isBlank && heading == null && !overTabs && !tucked
    val showFire = Prefs.fireButton && heading == null && !overTabs && !tucked
    var newTabMenuOpen by remember { mutableStateOf(false) }
    var tabsMenuOpen by remember { mutableStateOf(false) }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .graphicsLayer {
                translationY = slideOutY
                alpha = if (hideAll && tucked) 0f else 1f
            }
            .padding(horizontal = 16.dp)
            .padding(bottom = (8f - 4f * f).dp)
            .height(Metrics.pill),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth(),
        ) {
            // Left button: Back (on page, long-press -> Back history) / Bookmarks (over Tabs)
            if (!tucked) {
                val backEnabled = overTabs || tab.canGoBack
                var pillBackHistoryOpen by remember { mutableStateOf(false) }
                Box {
                    GlassSurface(
                        shape = CircleShape,
                        modifier = Modifier
                            .size(Metrics.pill)
                            .graphicsLayer {
                                val s = 1f - 0.14f * f
                                scaleX = s
                                scaleY = s
                                alpha = (1f - f * 2f).coerceIn(0f, 1f)
                                translationX = -24f * f
                            }
                            .combinedClickable(
                                onClick = {
                                    if (overTabs) {
                                        Feel.tick()
                                        onBookmarks()
                                    } else if (tab.canGoBack) {
                                        Feel.tick()
                                        tab.back()
                                    }
                                },
                                onLongClick = {
                                    if (!overTabs && tab.canGoBack) {
                                        Feel.nudge()
                                        pillBackHistoryOpen = true
                                    }
                                },
                            ),
                    ) {
                        Icon(
                            imageVector = if (overTabs) Icons.AutoMirrored.Rounded.MenuBook else Icons.AutoMirrored.Rounded.KeyboardArrowLeft,
                            contentDescription = if (overTabs) "Bookmarks" else "Back",
                            tint = colors.ink.copy(alpha = if (backEnabled) 1f else 0.35f),
                            modifier = Modifier
                                .size(if (overTabs) 20.dp else 24.dp)
                                .align(Alignment.Center),
                        )
                    }
                    DropdownMenu(
                        expanded = pillBackHistoryOpen,
                        onDismissRequest = { pillBackHistoryOpen = false },
                    ) {
                        tab.backList().forEach { (steps, pair) ->
                            DropdownMenuItem(
                                text = { Text(pair.first, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                onClick = {
                                    pillBackHistoryOpen = false
                                    Feel.tick()
                                    tab.goSteps(steps)
                                },
                            )
                        }
                    }
                }
            } else {
                Spacer(Modifier.weight(0.22f))
            }

            // Center Pill Capsule
            Box(modifier = Modifier.weight(1f)) {
                GlassSurface(
                    shape = CircleShape,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(height)
                        .pointerInput(overTabs, tucked) {
                            detectDragGestures(
                                onDragStart = {
                                    axis = PillDragAxis.NONE
                                    totalDx = 0f
                                    totalDy = 0f
                                    lastDx = 0f
                                    lastDy = 0f
                                    if (chrome.fold > 0f) chrome.unfold()
                                },
                                onDragEnd = {
                                    when (axis) {
                                        PillDragAxis.WALK -> onWalked(totalDx, lastDx * 30f)
                                        PillDragAxis.LIFT -> onLifted(totalDy, lastDy * 30f)
                                        else -> Unit
                                    }
                                    axis = PillDragAxis.NONE
                                },
                                onDragCancel = {
                                    when (axis) {
                                        PillDragAxis.WALK -> onWalked(0f, 0f)
                                        PillDragAxis.LIFT -> onLifted(0f, 0f)
                                        else -> Unit
                                    }
                                    axis = PillDragAxis.NONE
                                },
                                onDrag = { change, dragAmount ->
                                    totalDx += dragAmount.x
                                    totalDy += dragAmount.y
                                    lastDx = dragAmount.x
                                    lastDy = dragAmount.y
                                    if (axis == PillDragAxis.NONE && maxOf(abs(totalDx), abs(totalDy)) > 8f) {
                                        axis = if (overTabs) {
                                            PillDragAxis.IGNORED
                                        } else if (abs(totalDx) > abs(totalDy)) {
                                            PillDragAxis.WALK
                                        } else if (totalDy < 0f) {
                                            PillDragAxis.LIFT
                                        } else {
                                            PillDragAxis.IGNORED
                                        }
                                    }
                                    when (axis) {
                                        PillDragAxis.WALK -> {
                                            change.consume()
                                            onWalk(totalDx)
                                        }
                                        PillDragAxis.LIFT -> {
                                            change.consume()
                                            onLift(totalDy)
                                        }
                                        else -> Unit
                                    }
                                },
                            )
                        }
                        .combinedClickable(
                            onClick = {
                                if (overTabs) {
                                    Feel.tick()
                                    onNewTab()
                                } else if (tucked) {
                                    chrome.unfold()
                                } else {
                                    onTapAddress()
                                }
                            },
                            onLongClick = {
                                Feel.nudge()
                                if (overTabs) {
                                    newTabMenuOpen = true
                                } else {
                                    if (tucked) chrome.unfold()
                                    onHoldPill()
                                }
                            },
                        ),
                ) {
                Box(modifier = Modifier.fillMaxSize()) {
                    // Optional Fire button on left inside pill
                    if (showFire) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .align(Alignment.CenterStart)
                                .padding(start = 6.dp)
                                .size(36.dp)
                                .clip(CircleShape)
                                .clickable {
                                    Feel.tick()
                                    onFire()
                                },
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.LocalFireDepartment,
                                contentDescription = "Fire button",
                                tint = colors.muted,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }

                    // Center label: either New Tab (over Tabs) or site host / private / loading
                    if (overTabs) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            modifier = Modifier.align(Alignment.Center),
                        ) {
                            Icon(
                                imageVector = if (newPrivate) Icons.Rounded.VisibilityOff else Icons.Rounded.Add,
                                contentDescription = null,
                                tint = colors.ink,
                                modifier = Modifier.size(18.dp),
                            )
                            Text(
                                text = tr(if (newPrivate) "New private tab" else "New tab"),
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Medium,
                                color = colors.ink,
                                maxLines = 1,
                            )
                        }
                    } else {
                        val sidePad = if (showReload || showFire) 42.dp else 14.dp
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            modifier = Modifier
                                .align(Alignment.Center)
                                .padding(horizontal = sidePad),
                        ) {
                            if (!tucked && heading == null && tab.isPrivate) {
                                Icon(
                                    imageVector = Icons.Rounded.VisibilityOff,
                                    contentDescription = "Private",
                                    tint = colors.muted,
                                    modifier = Modifier.size(14.dp),
                                )
                            }
                            if (!tucked && heading == null && !tab.isBlank) {
                                if (tab.loading) {
                                    LoadingRing(size = 13.dp)
                                } else {
                                    SiteMark(icon = tab.icon, letter = tab.letter, size = 16.dp)
                                }
                            }
                            if (!tucked && heading == null && tab.isInsecureHttp) {
                                Text(
                                    text = tr("Not secure"),
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = colors.muted,
                                    maxLines = 1,
                                )
                            }
                            Text(
                                text = heading ?: tab.short,
                                fontSize = (15.5f - 3f * f).sp,
                                color = if (tab.isBlank && heading == null) colors.muted else colors.ink,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }

                    // Optional Reload/Stop button on right inside pill
                    if (showReload) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .align(Alignment.CenterEnd)
                                .padding(end = 6.dp)
                                .size(36.dp)
                                .clip(CircleShape)
                                .clickable {
                                    Feel.tick()
                                    if (tab.loading) tab.stop() else tab.reload()
                                },
                        ) {
                            Icon(
                                imageVector = if (tab.loading) Icons.Rounded.Close else Icons.Rounded.Refresh,
                                contentDescription = if (tab.loading) "Stop" else "Reload",
                                tint = colors.muted,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }

                    // Bottom loading progress hairline inside capsule
                    if (!overTabs && tab.loading) {
                        val animProgress by animateFloatAsState(
                            targetValue = tab.progress.coerceIn(0.05f, 1f),
                            label = "pillLoadProgress",
                        )
                        Box(
                            modifier = Modifier
                                .align(Alignment.BottomStart)
                                .fillMaxWidth(animProgress)
                                .height(2.dp)
                                .background(colors.ink.copy(alpha = 0.55f)),
                        )
                    }
                }
                }
                // Long-press "New tab" over Tabs Sheet: New Private/Normal Tab + Recently Closed (CHECKLIST #37)
                DropdownMenu(
                    expanded = newTabMenuOpen,
                    onDismissRequest = { newTabMenuOpen = false },
                ) {
                    DropdownMenuItem(
                        text = { Text(tr(if (otherKindPrivate) "New Private Tab" else "New Tab")) },
                        onClick = {
                            newTabMenuOpen = false
                            Feel.tick()
                            onNewKind(otherKindPrivate)
                        },
                    )
                    if (closedTabs.isNotEmpty()) {
                        HorizontalDivider()
                        closedTabs.take(12).forEach { entry ->
                            val host = Address.host(entry.url)
                            DropdownMenuItem(
                                text = {
                                    Column {
                                        Text(entry.title.ifBlank { host }, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        Text(host, fontSize = 12.sp, color = colors.muted, maxLines = 1)
                                    }
                                },
                                onClick = {
                                    newTabMenuOpen = false
                                    Feel.tick()
                                    onReopenClosed(entry)
                                },
                            )
                        }
                    }
                }
            }

            // Right button: Tabs (on page, long-press -> New Tab / New Private / Close All) / Other Devices (over Tabs)
            if (!tucked && (!overTabs || hasOtherDevices)) {
                Box {
                    GlassSurface(
                        shape = CircleShape,
                        modifier = Modifier
                            .size(Metrics.pill)
                            .graphicsLayer {
                                val s = 1f - 0.14f * f
                                scaleX = s
                                scaleY = s
                                alpha = (1f - f * 2f).coerceIn(0f, 1f)
                                translationX = 24f * f
                            }
                            .combinedClickable(
                                onClick = {
                                    Feel.tick()
                                    if (overTabs) onOthers() else onTapTabs()
                                },
                                onLongClick = {
                                    if (!overTabs) {
                                        Feel.nudge()
                                        tabsMenuOpen = true
                                    }
                                },
                            ),
                    ) {
                        if (overTabs) {
                            Icon(
                                imageVector = Icons.Rounded.Devices,
                                contentDescription = "Other devices",
                                tint = colors.ink,
                                modifier = Modifier.size(20.dp).align(Alignment.Center),
                            )
                        } else {
                            Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                                Icon(
                                    imageVector = Icons.Rounded.FilterNone,
                                    contentDescription = "Tabs ($tabCount)",
                                    tint = colors.ink,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                    }
                    // Long-press Tabs button: New Tab, New Private Tab, Close All Tabs (CHECKLIST #45)
                    DropdownMenu(
                        expanded = tabsMenuOpen,
                        onDismissRequest = { tabsMenuOpen = false },
                    ) {
                        DropdownMenuItem(
                            text = { Text(tr("New Tab")) },
                            onClick = {
                                tabsMenuOpen = false
                                Feel.tick()
                                onNewKind(false)
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(tr("New Private Tab")) },
                            onClick = {
                                tabsMenuOpen = false
                                Feel.tick()
                                onNewKind(true)
                            },
                        )
                        if (looseCount > 0) {
                            HorizontalDivider()
                            DropdownMenuItem(
                                text = {
                                    Text(
                                        if (looseCount == 1) tr("Close 1 Tab") else tr("Close All %d Tabs", looseCount),
                                        color = Color(0xFFD93025),
                                    )
                                },
                                onClick = {
                                    tabsMenuOpen = false
                                    Feel.nudge()
                                    onAskCloseAll()
                                },
                            )
                        }
                    }
                }
            } else if (tucked) {
                Spacer(Modifier.weight(0.22f))
            }
        }
    }
}

/**
 * Held page menu rising from the Pill matching Held in Pill.swift.
 */
@Composable
fun HeldMenu(
    browser: Browser,
    tab: Tab,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val bookmarked = Bookmarks.contains(tab.address)
    val hasClipboard = remember(browser.holding) { browser.hasClipboardText() }

    var showBackHistory by remember { mutableStateOf(false) }
    var showForwardHistory by remember { mutableStateOf(false) }

    GlassSurface(
        shape = RoundedCornerShape(30.dp),
        alpha = 0.96f,
        elevation = 20.dp,
        modifier = modifier
            .widthIn(max = 440.dp)
            .fillMaxWidth()
            .padding(horizontal = 12.dp)
            .heightIn(max = 620.dp),
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(10.dp),
        ) {
            // 1. Address card + Back / Forward / Copy / Reload row
            HeldCard {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            Feel.tick()
                            onDismiss()
                            browser.edit()
                        }
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                ) {
                    SiteIcon(url = tab.address, size = 28.dp)
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = tab.address?.let { Address.host(it) } ?: "New Tab",
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.ink,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (tab.title.isNotEmpty()) {
                            Text(
                                text = tab.title,
                                fontSize = 13.sp,
                                color = colors.muted,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
                Box(Modifier.fillMaxWidth().height(1.dp).background(colors.hairline))
                Row(modifier = Modifier.fillMaxWidth()) {
                    // Back (long-press for tab back history)
                    Box(modifier = Modifier.weight(1f)) {
                        HeldActionIcon(
                            icon = Icons.AutoMirrored.Rounded.KeyboardArrowLeft,
                            label = tr("Back"),
                            enabled = tab.canGoBack,
                            onClick = { Feel.tick(); tab.back(); onDismiss() },
                            onLongClick = { if (tab.canGoBack) { Feel.nudge(); showBackHistory = true } },
                        )
                        DropdownMenu(
                            expanded = showBackHistory,
                            onDismissRequest = { showBackHistory = false },
                        ) {
                            tab.backList().forEach { (steps, pair) ->
                                DropdownMenuItem(
                                    text = { Text(pair.first, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                    onClick = {
                                        showBackHistory = false
                                        tab.goSteps(steps)
                                        onDismiss()
                                    },
                                )
                            }
                        }
                    }

                    // Forward (long-press for tab forward history)
                    Box(modifier = Modifier.weight(1f)) {
                        HeldActionIcon(
                            icon = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                            label = tr("Forward"),
                            enabled = tab.canGoForward,
                            onClick = { Feel.tick(); tab.forward(); onDismiss() },
                            onLongClick = { if (tab.canGoForward) { Feel.nudge(); showForwardHistory = true } },
                        )
                        DropdownMenu(
                            expanded = showForwardHistory,
                            onDismissRequest = { showForwardHistory = false },
                        ) {
                            tab.forwardList().forEach { (steps, pair) ->
                                DropdownMenuItem(
                                    text = { Text(pair.first, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                    onClick = {
                                        showForwardHistory = false
                                        tab.goSteps(steps)
                                        onDismiss()
                                    },
                                )
                            }
                        }
                    }

                    // Copy address
                    Box(modifier = Modifier.weight(1f)) {
                        HeldActionIcon(
                            icon = Icons.Rounded.ContentCopy,
                            label = tr("Copy address"),
                            enabled = !tab.isBlank,
                            onClick = { Feel.tick(); browser.copyAddress(tab); onDismiss() },
                        )
                    }

                    // Reload / Stop
                    Box(modifier = Modifier.weight(1f)) {
                        HeldActionIcon(
                            icon = if (tab.loading) Icons.Rounded.Close else Icons.Rounded.Refresh,
                            label = tr(if (tab.loading) "Stop" else "Reload"),
                            enabled = !tab.isBlank,
                            onClick = {
                                Feel.tick()
                                if (tab.loading) tab.stop() else tab.reload()
                                onDismiss()
                            },
                        )
                    }
                }
            }

            // 2. Four primary tiles: Share, Pin, Bookmark, Find
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                HeldTile(
                    icon = Icons.Rounded.Share,
                    title = tr("Share"),
                    enabled = !tab.isBlank,
                    onClick = { Feel.tick(); browser.share(tab); onDismiss() },
                    modifier = Modifier.weight(1f),
                )
                HeldTile(
                    icon = Icons.Rounded.PushPin,
                    title = tr(if (tab.pin != null) "Unpin" else "Pin"),
                    enabled = !tab.isBlank,
                    onClick = { Feel.tick(); browser.pin(tab); onDismiss() },
                    modifier = Modifier.weight(1f),
                )
                HeldTile(
                    icon = if (bookmarked) Icons.Rounded.Bookmark else Icons.Rounded.BookmarkBorder,
                    title = tr(if (bookmarked) "Bookmarked" else "Bookmark"),
                    enabled = !tab.isBlank && !tab.isPrivate,
                    onClick = {
                        Feel.tick()
                        val url = tab.address
                        if (url != null) {
                            if (bookmarked) {
                                browser.showingBookmarks = true
                            } else {
                                Bookmarks.add(url, tab.title)
                                browser.say("Added to Bookmarks")
                            }
                        }
                        onDismiss()
                    },
                    modifier = Modifier.weight(1f),
                )
                HeldTile(
                    icon = Icons.Rounded.FindInPage,
                    title = tr("Find"),
                    enabled = !tab.isBlank,
                    onClick = { Feel.tick(); onDismiss(); browser.startFind() },
                    modifier = Modifier.weight(1f),
                )
            }

            // 3. Page tools card
            HeldCard {
                HeldRow(
                    icon = Icons.AutoMirrored.Rounded.Article,
                    title = tr(if (tab.reading) "Leave Reader" else "Reader"),
                    onClick = { Feel.tick(); browser.read(tab); onDismiss() },
                )
                if (!tab.isBlank) {
                    HeldDivider()
                    HeldRow(
                        icon = Icons.Rounded.VisibilityOff,
                        title = tr("Hide Elements"),
                        onClick = { Feel.tick(); onDismiss(); browser.startZap(tab) },
                    )
                    HeldDivider()
                    // Text size row: A | 100 % | A
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(48.dp)
                            .padding(start = 18.dp, end = 8.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.FormatSize,
                            contentDescription = null,
                            tint = colors.ink,
                            modifier = Modifier.size(20.dp),
                        )
                        Spacer(Modifier.width(14.dp))
                        Text(
                            text = tr("Text size"),
                            fontSize = 16.sp,
                            color = colors.ink,
                            modifier = Modifier.weight(1f),
                        )
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(width = 40.dp, height = 44.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .clickable { Feel.tick(); browser.zoom(tab, -1) },
                        ) {
                            Text("A", fontSize = 13.sp, color = colors.ink)
                        }
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(width = 56.dp, height = 44.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .clickable { Feel.tick(); browser.zoom(tab, 0) },
                        ) {
                            Text("${(tab.textZoom * 100).toInt()} %", fontSize = 14.sp, color = colors.muted)
                        }
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(width = 40.dp, height = 44.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .clickable { Feel.tick(); browser.zoom(tab, 1) },
                        ) {
                            Text("A", fontSize = 19.sp, color = colors.ink)
                        }
                    }
                }
                if (hasClipboard) {
                    HeldDivider()
                    HeldRow(
                        icon = Icons.Rounded.ContentPasteGo,
                        title = tr("Paste and go"),
                        onClick = { Feel.tick(); browser.pasteAndGo(); onDismiss() },
                    )
                }
                if (browser.roomy && !Prefs.sidebar) {
                    HeldDivider()
                    HeldRow(
                        icon = Icons.AutoMirrored.Rounded.ViewSidebar,
                        title = tr("Show Sidebar"),
                        onClick = { Feel.tick(); Prefs.updateSidebar(true); onDismiss() },
                    )
                }
            }

            // 4. Site settings + Print/PDF + Close Tab card
            HeldCard {
                if (!tab.isBlank) {
                    HeldRow(
                        icon = Icons.Rounded.Tune,
                        title = tr("Site settings"),
                        onClick = { Feel.tick(); onDismiss(); browser.siteSheet = true },
                    )
                    HeldDivider()
                    HeldRow(
                        icon = Icons.Rounded.Print,
                        title = tr("Print / Save as PDF"),
                        onClick = { Feel.tick(); onDismiss(); browser.printOrPdf(tab) },
                    )
                    HeldDivider()
                }
                HeldRow(
                    icon = Icons.Rounded.Close,
                    title = tr("Close Tab"),
                    onClick = { Feel.tick(); onDismiss(); browser.close(tab) },
                )
            }
        }
    }
}

@Composable
private fun HeldCard(content: @Composable () -> Unit) {
    val colors = Palette.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(20.dp))
            .background(colors.ink.copy(alpha = 0.065f)),
    ) {
        content()
    }
}

@Composable
private fun HeldDivider() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 52.dp)
            .height(0.75.dp)
            .background(Palette.current.hairline),
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun HeldActionIcon(
    icon: ImageVector,
    label: String,
    enabled: Boolean,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null,
) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .fillMaxWidth()
            .height(48.dp)
            .combinedClickable(
                enabled = enabled,
                onClick = onClick,
                onLongClick = onLongClick,
            ),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = if (enabled) colors.ink else colors.off,
            modifier = Modifier.size(20.dp),
        )
    }
}

@Composable
private fun HeldTile(
    icon: ImageVector,
    title: String,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
        modifier = modifier
            .height(72.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(colors.ink.copy(alpha = 0.065f))
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 4.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = title,
            tint = if (enabled) colors.ink else colors.off,
            modifier = Modifier.size(22.dp),
        )
        Spacer(Modifier.height(6.dp))
        Text(
            text = title,
            fontSize = 12.sp,
            color = if (enabled) colors.ink else colors.off,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun HeldRow(
    icon: ImageVector,
    title: String,
    onClick: () -> Unit,
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier
            .fillMaxWidth()
            .height(48.dp)
            .clickable(onClick = onClick)
            .padding(horizontal = 18.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = colors.ink,
            modifier = Modifier.size(20.dp),
        )
        Text(
            text = title,
            fontSize = 16.sp,
            color = colors.ink,
            maxLines = 1,
        )
    }
}
