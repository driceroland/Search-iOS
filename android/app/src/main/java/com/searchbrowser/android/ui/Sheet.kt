package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ViewList
import androidx.compose.material.icons.automirrored.rounded.ViewSidebar
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.FilterNone
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.ViewAgenda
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.browser.Tab
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Bookmarks
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Metrics
import com.searchbrowser.android.design.Motion
import com.searchbrowser.android.design.Palette
import kotlin.math.abs

/**
 * Full-screen Tabs Sheet matching Sheet.swift:
 * - Three modes: Cards (2-col adaptive grid), Large Cards (horizontal deck), List (1-line rows)
 * - Balanced Pinned Tabs rows at the bottom above New Tab (max 4 per row, fuller rows first: 5 -> 3+2)
 * - Top controls: Close All, Tabs/Private segmented switcher, More menu (view picker, Other devices, Recently Closed, Sidebar, Settings)
 */
@Composable
fun TabsSheet(
    browser: Browser,
    lift: Float,
    onDismissDrag: (Float) -> Unit = {},
    onDismissDrop: (Float) -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val shown = lift.coerceIn(0f, 1f)
    val pinned = browser.tabs.filter { it.pin != null }
    val loose = browser.tabs.filter { it.pin == null && it.isPrivate == browser.privateView }
    var dismissDy by remember { mutableFloatStateOf(0f) }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.ground.copy(alpha = (shown * 1.4f).coerceIn(0f, 1f)))
            .graphicsLayer { alpha = shown },
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding(),
        ) {
            // Top bar: Close All | Tabs/Private switch | More menu (drag down to dismiss Tabs Sheet)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .pointerInput(Unit) {
                        detectVerticalDragGestures(
                            onDragStart = { dismissDy = 0f },
                            onDragEnd = {
                                onDismissDrop(dismissDy)
                                dismissDy = 0f
                            },
                            onDragCancel = {
                                onDismissDrop(0f)
                                dismissDy = 0f
                            },
                            onVerticalDrag = { _, dragAmount ->
                                dismissDy = (dismissDy + dragAmount).coerceAtLeast(0f)
                                onDismissDrag(dismissDy)
                            },
                        )
                    },
            ) {
                TabsHeader(browser = browser, looseEmpty = loose.isEmpty())
            }

            // Main content area: Cards / Large Cards / List
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            ) {
                if (loose.isEmpty()) {
                    Text(
                        text = tr(if (browser.privateView) "No private tabs" else "No tabs"),
                        fontSize = 15.sp,
                        color = colors.muted,
                        modifier = Modifier.align(Alignment.Center),
                    )
                } else {
                    when {
                        !Prefs.tabCards -> TabListMode(browser = browser, loose = loose)
                        Prefs.tabDeck -> TabDeckMode(browser = browser, loose = loose)
                        else -> TabCardsGridMode(browser = browser, loose = loose)
                    }
                }
            }

            // Bottom Pinned Tabs + room for Pill (drag down from foot dismisses Tabs Sheet, CHECKLIST #15)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(colors.ground)
                    .pointerInput(Unit) {
                        var footDy = 0f
                        detectVerticalDragGestures(
                            onDragStart = { footDy = 0f },
                            onDragEnd = {
                                onDismissDrop(footDy)
                                footDy = 0f
                            },
                            onDragCancel = {
                                onDismissDrop(0f)
                                footDy = 0f
                            },
                            onVerticalDrag = { _, dragAmount ->
                                footDy = (footDy + dragAmount).coerceAtLeast(0f)
                                onDismissDrag(footDy)
                            },
                        )
                    },
            ) {
                if (pinned.isNotEmpty()) {
                    PinnedRows(
                        browser = browser,
                        pinned = pinned,
                        side = false,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                    )
                }
                Spacer(Modifier.height(Metrics.pill + 18.dp))
            }
        }
    }
}

@Composable
private fun TabsHeader(
    browser: Browser,
    looseEmpty: Boolean,
) {
    val colors = Palette.current
    var moreOpen by remember { mutableStateOf(false) }
    var recentlyClosedOpen by remember { mutableStateOf(false) }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 8.dp),
    ) {
        // Close All
        GlassSurface(
            shape = CircleShape,
            modifier = Modifier
                .size(40.dp)
                .clickable(enabled = !looseEmpty) {
                    Feel.nudge()
                    browser.askingCloseAll = true
                },
        ) {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = "Close All",
                tint = if (looseEmpty) colors.off else colors.ink,
                modifier = Modifier.size(18.dp).align(Alignment.Center),
            )
        }

        // Tabs / Private segmented pill
        GlassSurface(shape = CircleShape) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(2.dp),
                modifier = Modifier.padding(3.dp),
            ) {
                SegmentButton(
                    icon = Icons.Rounded.FilterNone,
                    label = tr("Tabs"),
                    selected = !browser.privateView,
                    onClick = { Feel.tick(); browser.privateView = false },
                )
                SegmentButton(
                    icon = Icons.Rounded.VisibilityOff,
                    label = tr("Private"),
                    selected = browser.privateView,
                    onClick = { Feel.tick(); browser.privateView = true },
                )
            }
        }

        // More menu (...)
        Box {
            GlassSurface(
                shape = CircleShape,
                modifier = Modifier
                    .size(40.dp)
                    .clickable {
                        Feel.tick()
                        moreOpen = true
                    },
            ) {
                Icon(
                    imageVector = Icons.Rounded.MoreHoriz,
                    contentDescription = "More",
                    tint = colors.ink,
                    modifier = Modifier.size(20.dp).align(Alignment.Center),
                )
            }

            DropdownMenu(expanded = moreOpen, onDismissRequest = { moreOpen = false }) {
                val mode = if (!Prefs.tabCards) 2 else if (Prefs.tabDeck) 1 else 0
                DropdownMenuItem(
                    text = { Text(tr("Cards")) },
                    leadingIcon = { Icon(Icons.Rounded.GridView, null, modifier = Modifier.size(18.dp)) },
                    trailingIcon = { if (mode == 0) Icon(Icons.Rounded.Check, null, modifier = Modifier.size(16.dp)) },
                    onClick = {
                        moreOpen = false
                        Prefs.updateTabCards(true)
                        Prefs.updateTabDeck(false)
                    },
                )
                DropdownMenuItem(
                    text = { Text(tr("Large Cards")) },
                    leadingIcon = { Icon(Icons.Rounded.ViewAgenda, null, modifier = Modifier.size(18.dp)) },
                    trailingIcon = { if (mode == 1) Icon(Icons.Rounded.Check, null, modifier = Modifier.size(16.dp)) },
                    onClick = {
                        moreOpen = false
                        Prefs.updateTabCards(true)
                        Prefs.updateTabDeck(true)
                    },
                )
                DropdownMenuItem(
                    text = { Text(tr("List")) },
                    leadingIcon = { Icon(Icons.AutoMirrored.Rounded.ViewList, null, modifier = Modifier.size(18.dp)) },
                    trailingIcon = { if (mode == 2) Icon(Icons.Rounded.Check, null, modifier = Modifier.size(16.dp)) },
                    onClick = {
                        moreOpen = false
                        Prefs.updateTabCards(false)
                        Prefs.updateTabDeck(false)
                    },
                )
                HorizontalDivider()
                if (Prefs.sync) {
                    DropdownMenuItem(
                        text = { Text(tr("Other devices")) },
                        leadingIcon = { Icon(Icons.Rounded.Devices, null, modifier = Modifier.size(18.dp)) },
                        onClick = {
                            moreOpen = false
                            browser.showingOthers = true
                        },
                    )
                }
                DropdownMenuItem(
                    text = { Text(tr("Recently Closed (%d)", browser.closed.size)) },
                    leadingIcon = { Icon(Icons.Rounded.History, null, modifier = Modifier.size(18.dp)) },
                    onClick = {
                        moreOpen = false
                        if (browser.closed.isEmpty()) {
                            browser.say("Nothing closed lately")
                        } else {
                            recentlyClosedOpen = true
                        }
                    },
                )
                if (browser.roomy) {
                    DropdownMenuItem(
                        text = { Text(if (Prefs.sidebar) "Hide Sidebar" else "Show Sidebar") },
                        leadingIcon = { Icon(Icons.AutoMirrored.Rounded.ViewSidebar, null, modifier = Modifier.size(18.dp)) },
                        onClick = {
                            moreOpen = false
                            Prefs.updateSidebar(!Prefs.sidebar)
                        },
                    )
                }
                HorizontalDivider()
                DropdownMenuItem(
                    text = { Text(tr("Settings")) },
                    leadingIcon = { Icon(Icons.Rounded.Settings, null, modifier = Modifier.size(18.dp)) },
                    onClick = {
                        moreOpen = false
                        browser.settings = true
                    },
                )
            }

            DropdownMenu(expanded = recentlyClosedOpen, onDismissRequest = { recentlyClosedOpen = false }) {
                browser.closed.take(12).forEach { entry ->
                    val host = Address.host(entry.url)
                    DropdownMenuItem(
                        text = {
                            Column {
                                Text(entry.title.ifBlank { host }, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(host, fontSize = 12.sp, color = colors.muted, maxLines = 1)
                            }
                        },
                        onClick = {
                            recentlyClosedOpen = false
                            browser.reopen(entry)
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun SegmentButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(width = 44.dp, height = 34.dp)
            .clip(CircleShape)
            .background(if (selected) colors.ink.copy(alpha = 0.10f) else Color.Transparent)
            .clickable(onClick = onClick),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = if (selected) colors.ink else colors.muted,
            modifier = Modifier.size(18.dp),
        )
    }
}

// MARK: - Mode 1: Cards Grid

@Composable
private fun TabCardsGridMode(
    browser: Browser,
    loose: List<Tab>,
) {
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val cols = maxOf(2, ((maxWidth.value - 28f + 12f) / 182f).toInt())
        val cardWidth = ((maxWidth.value - 28f - 12f * (cols - 1)) / cols).coerceAtLeast(110f)
        val pictureHeight = (cardWidth * 1.25f).dp

        LazyVerticalGrid(
            columns = GridCells.Fixed(cols),
            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            items(loose, key = { it.id }) { tab ->
                TabGridCard(
                    browser = browser,
                    tab = tab,
                    live = tab.id == browser.activeId,
                    hidden = browser.locked && tab.isPrivate,
                    pictureHeight = pictureHeight,
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TabGridCard(
    browser: Browser,
    tab: Tab,
    live: Boolean,
    hidden: Boolean,
    pictureHeight: Dp,
) {
    val colors = Palette.current
    var shiftX by remember { mutableFloatStateOf(0f) }
    var menuOpen by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .graphicsLayer { translationX = shiftX }
            .pointerInput(tab.id) {
                detectHorizontalDragGestures(
                    onDragEnd = {
                        if (shiftX < -160f) {
                            Feel.tick()
                            browser.close(tab)
                        }
                        shiftX = 0f
                    },
                    onDragCancel = { shiftX = 0f },
                    onHorizontalDrag = { _, dragAmount ->
                        val next = shiftX + dragAmount
                        shiftX = if (next < 0f) next else next * 0.15f
                    },
                )
            },
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(7.dp),
            modifier = Modifier
                .fillMaxWidth()
                .combinedClickable(
                    onClick = {
                        Feel.tick()
                        browser.select(tab)
                    },
                    onLongClick = {
                        Feel.nudge()
                        menuOpen = true
                    },
                ),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(pictureHeight)
                    .shadow(if (live) 10.dp else 4.dp, RoundedCornerShape(18.dp))
                    .clip(RoundedCornerShape(18.dp))
                    .background(colors.ground)
                    .border(
                        width = 0.6.dp,
                        color = colors.faint.copy(alpha = if (live) 0.45f else 0.30f),
                        shape = RoundedCornerShape(18.dp),
                    ),
            ) {
                CardThumbnail(tab = tab, hidden = hidden)

                // Close button top-right (40dp hit target with crisp 24dp frosted badge)
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .size(40.dp)
                        .clickable {
                            Feel.tick()
                            browser.close(tab)
                        },
                ) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(24.dp)
                            .clip(CircleShape)
                            .background(colors.ground.copy(alpha = 0.90f))
                            .border(0.5.dp, colors.hairline, CircleShape),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = "Close Tab",
                            tint = colors.ink.copy(alpha = 0.78f),
                            modifier = Modifier.size(13.dp),
                        )
                    }
                }
            }

            CardNameRow(tab = tab, live = live, hidden = hidden)
        }

        TabContextMenu(browser = browser, tab = tab, expanded = menuOpen, onDismiss = { menuOpen = false })
    }
}

// MARK: - Mode 2: Large Cards Deck

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TabDeckMode(
    browser: Browser,
    loose: List<Tab>,
) {
    val colors = Palette.current
    val initialPage = loose.indexOfFirst { it.id == browser.activeId }.coerceAtLeast(0)
    val pagerState = rememberPagerState(initialPage = initialPage, pageCount = { loose.size })

    HorizontalPager(
        state = pagerState,
        contentPadding = PaddingValues(horizontal = 56.dp),
        pageSpacing = 14.dp,
        modifier = Modifier.fillMaxSize(),
    ) { index ->
        val tab = loose[index]
        val live = tab.id == browser.activeId
        val hidden = browser.locked && tab.isPrivate
        var liftY by remember { mutableFloatStateOf(0f) }
        var menuOpen by remember { mutableStateOf(false) }

        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxSize()
                .padding(vertical = 18.dp)
                .graphicsLayer {
                    translationY = liftY
                    alpha = (1f + (liftY / 700f).coerceAtMost(0f)).coerceIn(0.2f, 1f)
                }
                .pointerInput(tab.id) {
                    detectVerticalDragGestures(
                        onDragEnd = {
                            if (liftY < -180f) {
                                Feel.tick()
                                browser.close(tab)
                            }
                            liftY = 0f
                        },
                        onDragCancel = { liftY = 0f },
                        onVerticalDrag = { _, dragAmount ->
                            val next = liftY + dragAmount
                            liftY = if (next < 0f) next else next * 0.1f
                        },
                    )
                },
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxSize()
                    .combinedClickable(
                        onClick = { Feel.tick(); browser.select(tab) },
                        onLongClick = { Feel.nudge(); menuOpen = true },
                    ),
            ) {
                CardNameRow(tab = tab, live = true, hidden = hidden)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .shadow(14.dp, RoundedCornerShape(22.dp))
                        .clip(RoundedCornerShape(22.dp))
                        .background(colors.ground)
                        .border(0.75.dp, colors.faint.copy(alpha = 0.35f), RoundedCornerShape(22.dp)),
                ) {
                    CardThumbnail(tab = tab, hidden = hidden)
                }
            }
            TabContextMenu(browser = browser, tab = tab, expanded = menuOpen, onDismiss = { menuOpen = false })
        }
    }
}

// MARK: - Mode 3: Compact List (swipe left to close, swipe right to pin)

@Composable
private fun TabListMode(
    browser: Browser,
    loose: List<Tab>,
) {
    LazyColumn(
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        items(loose, key = { it.id }) { tab ->
            SwipeableTabLine(
                browser = browser,
                tab = tab,
                live = tab.id == browser.activeId,
                hidden = browser.locked && tab.isPrivate,
                side = false,
                onPick = { Feel.tick(); browser.select(tab) },
            )
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SwipeableTabLine(
    browser: Browser,
    tab: Tab,
    live: Boolean,
    hidden: Boolean,
    side: Boolean,
    onPick: () -> Unit,
) {
    val colors = Palette.current
    var shiftX by remember { mutableFloatStateOf(0f) }
    var draggingReorder by remember { mutableStateOf(false) }
    var reorderAccumY by remember { mutableFloatStateOf(0f) }
    var movedDuringLongPress by remember { mutableStateOf(false) }
    var menuOpen by remember { mutableStateOf(false) }
    val reach = 180f
    val rowStepPx = 120f

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(if (side) 42.dp else 48.dp)
            .graphicsLayer {
                if (draggingReorder) {
                    scaleX = 1.03f
                    scaleY = 1.03f
                }
            }
            .pointerInput(tab.id) {
                detectHorizontalDragGestures(
                    onDragEnd = {
                        if (shiftX < -reach) {
                            Feel.tick()
                            browser.close(tab)
                        } else if (shiftX > reach) {
                            Feel.nudge()
                            browser.pin(tab)
                        }
                        shiftX = 0f
                    },
                    onDragCancel = { shiftX = 0f },
                    onHorizontalDrag = { _, dragAmount ->
                        if (!draggingReorder) shiftX += dragAmount
                    },
                )
            }
            .pointerInput(tab.id) {
                detectDragGesturesAfterLongPress(
                    onDragStart = {
                        draggingReorder = true
                        reorderAccumY = 0f
                        movedDuringLongPress = false
                        Feel.nudge()
                    },
                    onDragEnd = {
                        val wasMoved = movedDuringLongPress
                        draggingReorder = false
                        reorderAccumY = 0f
                        if (!wasMoved) menuOpen = true
                    },
                    onDragCancel = {
                        draggingReorder = false
                        reorderAccumY = 0f
                    },
                    onDrag = { change, dragAmount ->
                        change.consume()
                        reorderAccumY += dragAmount.y
                        if (reorderAccumY > rowStepPx && browser.canMoveTab(tab, 1)) {
                            browser.moveTab(tab, 1)
                            Feel.cross()
                            reorderAccumY -= rowStepPx
                            movedDuringLongPress = true
                        } else if (reorderAccumY < -rowStepPx && browser.canMoveTab(tab, -1)) {
                            browser.moveTab(tab, -1)
                            Feel.cross()
                            reorderAccumY += rowStepPx
                            movedDuringLongPress = true
                        }
                    },
                )
            },
    ) {
        // Underlay hint: Pin (right) / Close (left)
        if (abs(shiftX) > 10f) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 18.dp),
            ) {
                if (shiftX > 0f) {
                    Icon(
                        imageVector = Icons.Rounded.PushPin,
                        contentDescription = null,
                        tint = if (shiftX > reach) colors.ink else colors.muted,
                        modifier = Modifier.size(16.dp),
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(tr("Pin"), fontSize = 13.sp, color = if (shiftX > reach) colors.ink else colors.muted)
                    Spacer(Modifier.weight(1f))
                } else {
                    Spacer(Modifier.weight(1f))
                    Text(tr("Close"), fontSize = 13.sp, color = if (-shiftX > reach) colors.ink else colors.muted)
                    Spacer(Modifier.width(6.dp))
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = null,
                        tint = if (-shiftX > reach) colors.ink else colors.muted,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }

        // Foreground row
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer { translationX = shiftX }
                .clip(RoundedCornerShape(12.dp))
                .background(
                    when {
                        live && side -> colors.ground
                        live -> colors.wash
                        else -> Color.Transparent
                    },
                )
                .clickable(onClick = onPick)
                .padding(horizontal = 14.dp),
        ) {
            Box(contentAlignment = Alignment.Center, modifier = Modifier.size(18.dp)) {
                if (tab.loading) {
                    LoadingRing(size = 12.dp)
                } else if (!tab.isBlank && !hidden) {
                    SiteMark(icon = tab.icon, letter = tab.letter, size = 18.dp)
                }
            }
            Text(
                text = if (hidden) "Private tab" else tab.label,
                fontSize = 15.sp,
                color = if (live) colors.ink else colors.muted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            if (tab.isPrivate) {
                Icon(
                    imageVector = Icons.Rounded.VisibilityOff,
                    contentDescription = null,
                    tint = colors.muted,
                    modifier = Modifier.size(13.dp),
                )
            }
            val url = tab.address
            if (url != null && !hidden && !side) {
                Text(
                    text = Address.host(url),
                    fontSize = 12.5.sp,
                    color = colors.faint,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        TabContextMenu(browser = browser, tab = tab, expanded = menuOpen, onDismiss = { menuOpen = false })
    }
}

// MARK: - Balanced Pinned Tabs Rows (max 4 per row, fuller rows first: 5 -> 3 + 2)

fun balancedPinRows(tabs: List<Tab>): List<List<Tab>> {
    if (tabs.isEmpty()) return emptyList()
    val count = (tabs.size + 3) / 4
    val base = tabs.size / count
    val extra = tabs.size % count
    val out = mutableListOf<List<Tab>>()
    var start = 0
    for (index in 0 until count) {
        val size = base + if (index < extra) 1 else 0
        out.add(tabs.subList(start, start + size))
        start += size
    }
    return out
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PinnedRows(
    browser: Browser,
    pinned: List<Tab>,
    side: Boolean,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val rows = remember(pinned.map { it.id }) { balancedPinRows(pinned) }

    Column(
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier.verticalScroll(rememberScrollState()),
    ) {
        rows.forEach { row ->
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                row.forEach { tab ->
                    val live = tab.id == browser.activeId
                    var pinMenu by remember { mutableStateOf(false) }
                    var pinDragging by remember { mutableStateOf(false) }
                    var pinAccumX by remember { mutableFloatStateOf(0f) }
                    var pinMoved by remember { mutableStateOf(false) }
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .weight(1f)
                            .height(50.dp)
                            .graphicsLayer {
                                if (pinDragging) {
                                    scaleX = 1.06f
                                    scaleY = 1.06f
                                }
                            }
                            .clip(RoundedCornerShape(13.dp))
                            .background(
                                when {
                                    side -> colors.ground.copy(alpha = if (live) 1f else 0.55f)
                                    live -> colors.pinLive
                                    else -> colors.wash.copy(alpha = 0.6f)
                                },
                            )
                            .clickable {
                                Feel.tick()
                                if (side) browser.pickBeside(tab) else browser.select(tab)
                            }
                            .pointerInput(tab.id) {
                                val stepPx = 140f
                                detectDragGesturesAfterLongPress(
                                    onDragStart = {
                                        pinDragging = true
                                        pinAccumX = 0f
                                        pinMoved = false
                                        Feel.nudge()
                                    },
                                    onDragEnd = {
                                        val wasMoved = pinMoved
                                        pinDragging = false
                                        pinAccumX = 0f
                                        if (!wasMoved) pinMenu = true
                                    },
                                    onDragCancel = {
                                        pinDragging = false
                                        pinAccumX = 0f
                                    },
                                    onDrag = { change, dragAmount ->
                                        change.consume()
                                        pinAccumX += dragAmount.x
                                        if (pinAccumX > stepPx && browser.canMoveTab(tab, 1)) {
                                            browser.moveTab(tab, 1)
                                            Feel.cross()
                                            pinAccumX -= stepPx
                                            pinMoved = true
                                        } else if (pinAccumX < -stepPx && browser.canMoveTab(tab, -1)) {
                                            browser.moveTab(tab, -1)
                                            Feel.cross()
                                            pinAccumX += stepPx
                                            pinMoved = true
                                        }
                                    },
                                )
                            },
                    ) {
                        val icon = tab.icon
                        if (icon != null) {
                            Image(
                                bitmap = remember(icon) { icon.asImageBitmap() },
                                contentDescription = tab.label,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .size(22.dp)
                                    .clip(RoundedCornerShape(5.dp))
                                    .graphicsLayer { alpha = if (live) 1f else 0.8f },
                            )
                        } else {
                            Text(
                                text = tab.pin ?: "",
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (live) colors.ink else colors.muted,
                            )
                        }
                        if (tab.loading) {
                            LoadingRing(
                                size = 9.dp,
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .padding(bottom = 4.dp),
                            )
                        }
                        DropdownMenu(expanded = pinMenu, onDismissRequest = { pinMenu = false }) {
                            DropdownMenuItem(
                                text = { Text(tr("Unpin")) },
                                onClick = {
                                    pinMenu = false
                                    Feel.nudge()
                                    browser.pin(tab)
                                },
                            )
                            val home = tab.pinHome ?: tab.address
                            if (home != null) {
                                DropdownMenuItem(
                                    text = { Text(tr("Copy Link")) },
                                    onClick = {
                                        pinMenu = false
                                        browser.copyText(home)
                                        browser.say("Link copied")
                                    },
                                )
                            }
                        }
                    }
                }
                if (pinned.size < 3) {
                    repeat(3 - pinned.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable
private fun CardThumbnail(tab: Tab, hidden: Boolean) {
    val colors = Palette.current
    val snap = tab.snapshot
    when {
        hidden -> {
            Box(Modifier.fillMaxSize().background(colors.wash), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Lock, null, tint = colors.muted, modifier = Modifier.size(24.dp))
            }
        }
        snap != null && !tab.isBlank -> {
            Image(
                bitmap = remember(snap) { snap.asImageBitmap() },
                contentDescription = null,
                contentScale = ContentScale.FillWidth,
                alignment = Alignment.TopCenter,
                modifier = Modifier.fillMaxSize(),
            )
        }
        tab.isBlank -> {
            Box(Modifier.fillMaxSize().background(colors.wash), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Add, null, tint = colors.muted, modifier = Modifier.size(24.dp))
            }
        }
        else -> {
            Box(Modifier.fillMaxSize().background(colors.wash), contentAlignment = Alignment.Center) {
                SiteMark(icon = tab.icon, letter = tab.letter, size = 34.dp)
            }
        }
    }
}

@Composable
private fun CardNameRow(tab: Tab, live: Boolean, hidden: Boolean) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.padding(horizontal = 4.dp),
    ) {
        if (tab.loading) {
            LoadingRing(size = 10.dp)
        } else if (!tab.isBlank && !hidden) {
            SiteMark(icon = tab.icon, letter = tab.letter, size = 14.dp)
        }
        if (tab.isPrivate) {
            Icon(Icons.Rounded.VisibilityOff, null, tint = colors.muted, modifier = Modifier.size(11.dp))
        }
        Text(
            text = if (hidden) "Private tab" else tab.label,
            fontSize = 12.5.sp,
            fontWeight = if (live) FontWeight.SemiBold else FontWeight.Normal,
            color = if (live) colors.ink else colors.muted,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun TabContextMenu(
    browser: Browser,
    tab: Tab,
    expanded: Boolean,
    onDismiss: () -> Unit,
) {
    DropdownMenu(expanded = expanded, onDismissRequest = onDismiss) {
        DropdownMenuItem(
            text = { Text(tr(if (tab.pin != null) "Unpin" else "Pin")) },
            onClick = { onDismiss(); browser.pin(tab) },
        )
        if (browser.canMoveTab(tab, -1)) {
            DropdownMenuItem(
                text = { Text(tr("Move Earlier")) },
                onClick = { onDismiss(); Feel.tick(); browser.moveTab(tab, -1) },
            )
        }
        if (browser.canMoveTab(tab, 1)) {
            DropdownMenuItem(
                text = { Text(tr("Move Later")) },
                onClick = { onDismiss(); Feel.tick(); browser.moveTab(tab, 1) },
            )
        }
        val url = tab.address
        if (url != null && !tab.isPrivate) {
            DropdownMenuItem(
                text = { Text(tr("Add to Bookmarks")) },
                onClick = {
                    onDismiss()
                    Bookmarks.add(url, tab.title)
                    browser.say("Added to Bookmarks")
                },
            )
            DropdownMenuItem(
                text = { Text(tr("Copy Link")) },
                onClick = {
                    onDismiss()
                    browser.copyText(url)
                    browser.say("Link copied")
                },
            )
            DropdownMenuItem(
                text = { Text(tr("Share")) },
                onClick = { onDismiss(); browser.share(tab) },
            )
        }
        DropdownMenuItem(
            text = { Text(tr("Close Tab"), color = Color(0xFFD93025)) },
            onClick = { onDismiss(); browser.close(tab) },
        )
    }
}
