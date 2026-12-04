package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.FolderSync
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Metrics
import com.searchbrowser.android.design.Motion
import com.searchbrowser.android.design.Palette
import com.searchbrowser.android.engine.Dusk
import kotlinx.coroutines.launch
import kotlin.math.abs

/**
 * Top-level responsive shell matching Shell + ContentView in App.swift + Sidebar.swift.
 */
@Composable
fun BrowserShell(
    browser: Browser,
) {
    val colors = Palette.current
    LaunchedEffect(colors.isDark) {
        Dusk.relook(colors.isDark)
        browser.redusk()
    }
    LaunchedEffect(browser.settings, browser.showingTabs, Dusk.revision) {
        if (!browser.settings && !browser.showingTabs && Dusk.active && Dusk.frameIsDark) {
            kotlinx.coroutines.delay(180L)
            browser.redusk()
        }
    }

    // Full-screen video player takeover
    val fsView = browser.fullscreenView
    if (fsView != null) {
        AndroidView(
            factory = { ctx ->
                FrameLayout(ctx).apply {
                    setBackgroundColor(android.graphics.Color.BLACK)
                }
            },
            update = { container ->
                if (container.childCount == 1 && container.getChildAt(0) === fsView) return@AndroidView
                container.removeAllViews()
                (fsView.parent as? ViewGroup)?.removeView(fsView)
                container.addView(
                    fsView,
                    FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT,
                    ),
                )
            },
            modifier = Modifier.fillMaxSize().background(Color.Black),
        )
        return
    }

    // First-launch Welcome onboarding
    if (!Prefs.welcomed) {
        WelcomeScreen(
            onDone = {
                Prefs.updateWelcomed(true)
                if (browser.active?.isBlank == true) {
                    browser.editing = true
                }
            },
        )
        return
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.backdrop),
    ) {
        val isRoomy = maxWidth >= 700.dp && maxHeight >= 500.dp
        LaunchedEffect(isRoomy) { browser.roomy = isRoomy }

        Row(modifier = Modifier.fillMaxSize()) {
            if (isRoomy && Prefs.sidebar) {
                BrowserSidebar(browser = browser)
            }
            BrowserContent(
                browser = browser,
                modifier = Modifier.weight(1f).fillMaxSize(),
            )
        }
    }
}

@Composable
private fun BrowserContent(
    browser: Browser,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val topInset = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val bottomInset = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()

    val walkAnim = remember { Animatable(0f) }
    var walking by remember { mutableStateOf(false) }
    var walkCrossed by remember { mutableStateOf(false) }

    val liftAnim = remember { Animatable(if (browser.showingTabs) 1f else 0f) }
    var lifting by remember { mutableStateOf(false) }
    var liftCrossed by remember { mutableStateOf(false) }
    val liftTravelPx = with(density) { 200.dp.toPx() }

    LaunchedEffect(browser.showingTabs) {
        if (!lifting) {
            liftAnim.animateTo(if (browser.showingTabs) 1f else 0f, Motion.landing)
        }
    }

    LaunchedEffect(browser.activeId) {
        browser.ensureActiveReady()
    }

    val othersOpen = Prefs.sync && !browser.privateView && FolderSync.others.values.any { it.tabs.isNotEmpty() }

    BoxWithConstraints(modifier = modifier.background(colors.backdrop)) {
        val widthPx = with(density) { maxWidth.toPx() }.coerceAtLeast(1f)
        val gapPx = with(density) { Metrics.gap.toPx() }
        val walkOffset = walkAnim.value
        val lift = liftAnim.value

        val heading: String? = remember(walkOffset, widthPx, browser.activeId, browser.tabs.size) {
            if (abs(walkOffset) <= widthPx * 0.33f) null
            else {
                val target = browser.neighbour(if (walkOffset < 0f) 1 else -1)
                target?.short ?: if (walkOffset < 0f) "New tab" else null
            }
        }

        // 1. Live Page + Side-by-side Tab Walk deck
        val reach = widthPx + gapPx
        val away = (minOf(abs(walkOffset), (reach - abs(walkOffset)).coerceAtLeast(0f)) / 180f).coerceIn(0f, 1f)
        val pageScale = 1f - 0.04f * away - 0.08f * lift
        val pageCorner = (36f * maxOf(away, lift)).dp

        Box(
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer {
                    scaleX = pageScale
                    scaleY = pageScale
                },
        ) {
            // Neighbour card while walking sideways
            if (walkOffset < -1f) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { translationX = widthPx + gapPx + walkOffset }
                        .clip(RoundedCornerShape(pageCorner)),
                ) {
                    TabSnapshotCard(tab = browser.neighbour(1))
                }
            }
            if (walkOffset > 1f) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { translationX = -(widthPx + gapPx) + walkOffset }
                        .clip(RoundedCornerShape(pageCorner)),
                ) {
                    TabSnapshotCard(tab = browser.neighbour(-1))
                }
            }

            // Active live page
            browser.active?.let { tab ->
                val f = browser.chrome.fold
                val targetFoot = when {
                    tab.isBlank -> 0.dp
                    browser.zapping != null -> bottomInset + 82.dp
                    browser.finding -> bottomInset + 72.dp
                    Prefs.hideBar && f > 0.5f -> bottomInset
                    // Constant open-pill inset prevents fixed bottom elements from jumping when folding (CHECKLIST #25 & #28)
                    else -> bottomInset + Metrics.pill + 12.dp
                }
                val bottomFoot by animateDpAsState(
                    targetValue = targetFoot,
                    animationSpec = spring(dampingRatio = 0.88f, stiffness = 420f),
                    label = "pageBottomFoot",
                )
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { translationX = walkOffset }
                        .clip(RoundedCornerShape(pageCorner)),
                ) {
                    PageView(
                        browser = browser,
                        tab = tab,
                        topInset = topInset,
                        bottomFoot = bottomFoot,
                    )
                    if (browser.locked && tab.isPrivate) {
                        LockedOverlay(browser = browser)
                    }
                }
            }
        }

        // 2. Tabs Sheet
        if (lift > 0.01f || browser.showingTabs) {
            TabsSheet(
                browser = browser,
                lift = lift,
                onDismissDrag = { dy ->
                    lifting = true
                    val frac = (1f - dy / liftTravelPx).coerceIn(0f, 1f)
                    scope.launch { liftAnim.snapTo(frac) }
                },
                onDismissDrop = { dy ->
                    lifting = false
                    val close = dy > liftTravelPx * 0.30f
                    if (close) {
                        browser.showingTabs = false
                        Feel.land()
                    }
                    scope.launch {
                        liftAnim.animateTo(if (close) 0f else 1f, Motion.landing)
                    }
                },
                modifier = Modifier.fillMaxSize(),
            )
        }

        // 4. Held menu scrim & floating panel
        AnimatedVisibility(
            visible = browser.holding,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.fillMaxSize(),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.16f))
                    .clickable(
                        interactionSource = null,
                        indication = null,
                        onClick = { browser.holding = false },
                    ),
            )
        }
        AnimatedVisibility(
            visible = browser.holding && browser.active != null,
            enter = fadeIn() + scaleIn(initialScale = 0.92f),
            exit = fadeOut() + scaleOut(targetScale = 0.92f),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = Metrics.pill + 18.dp),
        ) {
            browser.active?.let { tab ->
                HeldMenu(
                    browser = browser,
                    tab = tab,
                    onDismiss = { browser.holding = false },
                )
            }
        }

        // 5. Bottom Pill Bar (shared across page & Tabs Sheet!)
        val showPill = !browser.editing && !browser.finding && browser.zapping == null && browser.active != null
        if (showPill) {
            browser.active?.let { tab ->
                PillBar(
                    tab = tab,
                    chrome = browser.chrome,
                    tabCount = browser.tabs.size,
                    looseCount = browser.looseCount,
                    closedTabs = browser.closed,
                    heading = heading,
                    overTabs = browser.showingTabs,
                    newPrivate = browser.privateView,
                    hasOtherDevices = othersOpen,
                    onTapAddress = { browser.edit() },
                    onTapTabs = {
                        tab.capture(colors.isDark)
                        browser.showingTabs = true
                    },
                    onHoldPill = { browser.holding = true },
                    onWalk = { dx ->
                        if (!walking) {
                            walking = true
                            walkCrossed = false
                            tab.capture(colors.isDark)
                        }
                        val reachDir = if (dx < 0f) 1 else -1
                        val canGo = browser.neighbour(reachDir) != null || reachDir == 1
                        val next = if (canGo) dx else dx * 0.25f
                        val crossed = abs(next) > widthPx * 0.33f
                        if (crossed != walkCrossed) {
                            walkCrossed = crossed
                            Feel.cross()
                        }
                        scope.launch { walkAnim.snapTo(next) }
                    },
                    onWalked = { dx, speed ->
                        walking = false
                        val reachDir = if (dx < 0f) 1 else -1
                        val targetTab = browser.neighbour(reachDir)
                        val canGo = targetTab != null || reachDir == 1
                        val projected = dx + speed * 0.15f
                        val shouldSwitch = canGo && abs(projected) > widthPx * 0.42f && (projected < 0f) == (dx < 0f)
                        scope.launch {
                            if (shouldSwitch) {
                                val endX = -reachDir * (widthPx + gapPx)
                                walkAnim.animateTo(endX, Motion.glide)
                                if (targetTab != null) {
                                    browser.select(targetTab)
                                } else {
                                    browser.newTab()
                                }
                                Feel.land()
                                walkAnim.snapTo(0f)
                            } else {
                                walkAnim.animateTo(0f, Motion.settle)
                            }
                        }
                    },
                    onLift = { dy ->
                        if (!lifting) {
                            lifting = true
                            liftCrossed = false
                            tab.capture(colors.isDark)
                        }
                        val up = (-dy).coerceAtLeast(0f)
                        val frac = (up / liftTravelPx).coerceIn(0f, 1.15f)
                        val crossed = frac > 0.3f
                        if (crossed != liftCrossed) {
                            liftCrossed = crossed
                            Feel.cross()
                        }
                        scope.launch { liftAnim.snapTo(frac.coerceAtMost(1f)) }
                    },
                    onLifted = { dy, speed ->
                        lifting = false
                        val up = -dy - speed * 0.12f
                        val open = up > liftTravelPx * 0.32f
                        browser.showingTabs = open
                        scope.launch {
                            liftAnim.animateTo(if (open) 1f else 0f, Motion.landing)
                            Feel.land()
                        }
                    },
                    onNewTab = { browser.newTab(private = browser.privateView) },
                    onNewKind = { priv -> browser.newTab(private = priv) },
                    onReopenClosed = { entry -> browser.reopen(entry) },
                    onAskCloseAll = { browser.askingCloseAll = true },
                    onBookmarks = { browser.showingBookmarks = true },
                    onOthers = { browser.showingOthers = true },
                    onFire = { browser.askingFire = true },
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .navigationBarsPadding(),
                )
            }
        }

        // 6. Hide Elements (Zap) Bar
        AnimatedVisibility(
            visible = browser.zapping != null,
            enter = slideInVertically { it } + fadeIn(),
            exit = slideOutVertically { it } + fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding(),
        ) {
            browser.zapping?.let { zap ->
                ZapBar(browser = browser, zap = zap)
            }
        }

        // 7. Find on Page Bar
        AnimatedVisibility(
            visible = browser.finding,
            enter = slideInVertically { it } + fadeIn(),
            exit = slideOutVertically { it } + fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding(),
        ) {
            FindBar(browser = browser)
        }

        // 8. Download Floating Progress Button
        if (!browser.editing && !browser.showingTabs && !browser.holding && !browser.finding && browser.zapping == null) {
            DownloadFloatingButton(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .navigationBarsPadding()
                    .padding(end = 18.dp, bottom = Metrics.pill + 22.dp),
            )
        }

        // 9. Lifted Address Field + Start Page + Wallpaper
        AnimatedVisibility(
            visible = browser.editing,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.fillMaxSize(),
        ) {
            FieldOverlay(browser = browser)
        }

        // 10. Live Peek link preview
        browser.peek?.let { peek ->
            PeekOverlay(browser = browser, peek = peek)
        }

        // 11. Toast capsule above the Pill
        AnimatedVisibility(
            visible = browser.toast != null,
            enter = slideInVertically { it / 2 } + fadeIn(),
            exit = slideOutVertically { it / 2 } + fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = Metrics.pill + 22.dp),
        ) {
            browser.toast?.let { msg ->
                GlassSurface(
                    shape = CircleShape,
                    alpha = 0.94f,
                    modifier = Modifier.clickable(enabled = msg.action != null) { browser.takeToast() },
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp),
                    ) {
                        Text(msg.text, fontSize = 13.5.sp, color = colors.ink)
                        if (msg.actionLabel != null) {
                            Text(msg.actionLabel, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = colors.ink)
                        }
                    }
                }
            }
        }
    }

    // Modal Dialogs & Sheets
    if (browser.settings) {
        SettingsDialog(browser = browser, onDismiss = { browser.settings = false })
    }
    if (browser.showingBookmarks) {
        BookmarksDialog(browser = browser, onDismiss = { browser.showingBookmarks = false })
    }
    if (browser.showingOthers) {
        OtherTabsDialog(browser = browser, onDismiss = { browser.showingOthers = false })
    }
    if (browser.siteSheet) {
        browser.active?.let { tab ->
            SiteSettingsSheet(browser = browser, tab = tab, onDismiss = { browser.siteSheet = false })
        }
    }
    if (browser.askingCloseAll) {
        val loose = browser.looseCount
        AlertDialog(
            onDismissRequest = { browser.askingCloseAll = false },
            title = {
                Text(if (browser.pinnedCount > 0) "Close every tab but the pinned ones?" else "Close every tab?")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        browser.askingCloseAll = false
                        Feel.nudge()
                        browser.closeAll()
                    },
                ) {
                    Text(if (loose == 1) "Close 1 Tab" else "Close $loose Tabs", color = Color(0xFFD93025))
                }
            },
            dismissButton = {
                TextButton(onClick = { browser.askingCloseAll = false }) { Text("Cancel") }
            },
        )
    }
    if (browser.askingFire) {
        AlertDialog(
            onDismissRequest = { browser.askingFire = false },
            title = { Text("Clear Everything?") },
            text = {
                Text(tr("Close every tab and clear history and website data? Pins stay. You'll be signed out of every site."))
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        browser.askingFire = false
                        Feel.done()
                        browser.burn()
                        browser.say("Everything cleared")
                    },
                ) {
                    Text(tr("Clear Everything"), color = Color(0xFFD93025))
                }
            },
            dismissButton = {
                TextButton(onClick = { browser.askingFire = false }) { Text("Cancel") }
            },
        )
    }
}

@Composable
private fun LockedOverlay(browser: Browser) {
    val colors = Palette.current
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .fillMaxSize()
            .background(colors.ground.copy(alpha = 0.96f)),
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Icon(
                imageVector = Icons.Rounded.VisibilityOff,
                contentDescription = null,
                tint = colors.muted,
                modifier = Modifier.size(28.dp),
            )
            Text(
                text = tr("Private tabs are locked"),
                fontSize = 16.sp,
                color = colors.ink,
            )
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.wash)
                    .clickable { browser.onRequestBiometricUnlock?.invoke() }
                    .padding(horizontal = 24.dp, vertical = 10.dp),
            ) {
                Text(
                    text = tr("Unlock"),
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    color = colors.ink,
                )
            }
        }
    }
}
