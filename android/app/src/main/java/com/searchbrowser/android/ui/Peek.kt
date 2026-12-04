package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AddToPhotos
import androidx.compose.material.icons.rounded.FilterNone
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.browser.PeekState
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.Palette

/**
 * Live scrollable link preview card over softened backdrop matching Peek.swift.
 * Tap the card to promote it to a full tab; or pick an action from the menu below.
 */
@Composable
fun PeekOverlay(
    browser: Browser,
    peek: PeekState,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val tab = peek.tab

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.45f))
            .clickable(
                interactionSource = null,
                indication = null,
                onClick = { browser.dropPeek() },
            )
            .statusBarsPadding()
            .padding(horizontal = 14.dp, vertical = 10.dp),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.widthIn(max = 520.dp).fillMaxWidth(),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.padding(horizontal = 6.dp),
            ) {
                if (tab.loading) {
                    LoadingRing(size = 12.dp)
                } else {
                    SiteMark(icon = tab.icon, letter = tab.letter, size = 16.dp)
                }
                Text(
                    text = tab.title.ifBlank { Address.host(peek.url) },
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            // Live scrollable preview card
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .shadow(18.dp, RoundedCornerShape(24.dp))
                    .clip(RoundedCornerShape(24.dp))
                    .background(colors.ground)
                    .border(0.75.dp, colors.faint.copy(alpha = 0.35f), RoundedCornerShape(24.dp)),
            ) {
                WebStage(
                    webView = tab.webView,
                    modifier = Modifier.fillMaxSize(),
                )
            }

            // Compact action menu below preview
            GlassSurface(
                shape = RoundedCornerShape(20.dp),
                alpha = 0.96f,
                modifier = Modifier.widthIn(max = 290.dp).fillMaxWidth(),
            ) {
                Column {
                    PeekMenuRow(tr("Open in New Tab"), Icons.Rounded.AddToPhotos) {
                        Feel.tick()
                        browser.keepPeek(behind = false)
                    }
                    Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))
                    PeekMenuRow(tr("Open Behind"), Icons.Rounded.FilterNone) {
                        Feel.tick()
                        browser.keepPeek(behind = true)
                    }
                    Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))
                    PeekMenuRow(tr("Copy Link"), Icons.Rounded.Link) {
                        Feel.tick()
                        browser.copyText(peek.url)
                        browser.say("Link copied")
                        browser.dropPeek()
                    }
                    Box(Modifier.fillMaxWidth().height(0.75.dp).background(colors.hairline))
                    PeekMenuRow(tr("Share…"), Icons.Rounded.Share) {
                        Feel.tick()
                        val url = peek.url
                        browser.dropPeek()
                        browser.onShareUrl?.invoke(url, tab.title.takeIf { it.isNotBlank() })
                    }
                }
            }
            Spacer(Modifier.height(14.dp))
        }
    }
}

@Composable
private fun PeekMenuRow(
    title: String,
    icon: ImageVector,
    onClick: () -> Unit,
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .height(44.dp)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp),
    ) {
        Text(
            text = title,
            fontSize = 15.sp,
            color = colors.ink,
            modifier = Modifier.weight(1f),
        )
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = colors.ink,
            modifier = Modifier.size(18.dp),
        )
    }
}
