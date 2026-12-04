package com.searchbrowser.android.ui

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
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.LinearScale
import androidx.compose.material.icons.rounded.Swipe
import androidx.compose.material.icons.rounded.ViewCarousel
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Palette
import kotlinx.coroutines.launch

private data class WelcomeStep(
    val icon: ImageVector,
    val title: String,
    val body: String,
)

/**
 * 4-screen gesture onboarding matching Welcome.swift.
 */
@Composable
fun WelcomeScreen(
    onDone: () -> Unit,
) {
    val colors = Palette.current
    val steps = listOf(
        WelcomeStep(
            Icons.Rounded.LinearScale,
            "One pill",
            "Tap it to search or type an address. Hold it for the page's menu: back, share, find, reader, hide elements, text size, pin.",
        ),
        WelcomeStep(
            Icons.Rounded.Swipe,
            "Slide it",
            "Sideways to walk from tab to tab, past the last for a new one. Up to see every tab.",
        ),
        WelcomeStep(
            Icons.Rounded.ViewCarousel,
            "Your tabs",
            "Swipe a tab left to close it. Hold it to pin, bookmark, or share. Switch between Cards, Large Cards, or List.",
        ),
        WelcomeStep(
            Icons.Rounded.Devices,
            "Quiet & native",
            "Ads and trackers are blocked before they load. No account, no telemetry — and optional folder sync compatible with Search on Mac.",
        ),
    )

    val pagerState = rememberPagerState(pageCount = { steps.size })
    val scope = rememberCoroutineScope()

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.ground)
            .statusBarsPadding()
            .navigationBarsPadding(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        HorizontalPager(
            state = pagerState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
        ) { idx ->
            val step = steps[idx]
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
                modifier = Modifier.fillMaxSize().padding(horizontal = 36.dp),
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(120.dp)
                        .clip(CircleShape)
                        .background(colors.wash),
                ) {
                    Icon(
                        imageVector = step.icon,
                        contentDescription = null,
                        tint = colors.ink,
                        modifier = Modifier.size(46.dp),
                    )
                }
                Spacer(Modifier.height(24.dp))
                Text(
                    text = step.title,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.ink,
                )
                Spacer(Modifier.height(14.dp))
                Text(
                    text = step.body,
                    fontSize = 16.sp,
                    color = colors.muted,
                    textAlign = TextAlign.Center,
                    lineHeight = 23.sp,
                )
            }
        }

        // Page indicator dots
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.padding(bottom = 24.dp),
        ) {
            repeat(steps.size) { idx ->
                val active = pagerState.currentPage == idx
                Box(
                    modifier = Modifier
                        .size(7.dp)
                        .clip(CircleShape)
                        .background(if (active) colors.ink else colors.faint),
                )
            }
        }

        // Next / Start browsing pill button
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .padding(bottom = 24.dp)
                .height(52.dp)
                .clip(CircleShape)
                .background(colors.wash)
                .clickable {
                    Feel.tick()
                    if (pagerState.currentPage < steps.lastIndex) {
                        scope.launch { pagerState.animateScrollToPage(pagerState.currentPage + 1) }
                    } else {
                        onDone()
                    }
                },
        ) {
            Text(
                text = if (pagerState.currentPage < steps.lastIndex) "Next" else "Start browsing",
                fontSize = 16.sp,
                fontWeight = FontWeight.Medium,
                color = colors.ink,
            )
        }
    }
}
