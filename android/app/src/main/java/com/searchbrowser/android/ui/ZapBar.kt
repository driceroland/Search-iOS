package com.searchbrowser.android.ui

import com.searchbrowser.android.design.tr

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CloseFullscreen
import androidx.compose.material.icons.rounded.OpenInFull
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.Zapping
import com.searchbrowser.android.design.Metrics
import com.searchbrowser.android.design.Palette

/**
 * Interactive Hide Elements (Zap) bottom bar matching ZapBar in Site.swift:
 * Undo | [Label & dimensions | Narrower | Wider | Hide] | Done
 */
@Composable
fun ZapBar(
    browser: Browser,
    zap: Zapping,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 8.dp),
    ) {
        // Undo
        val canUndo = zap.taken.isNotEmpty()
        GlassSurface(
            shape = CircleShape,
            modifier = Modifier
                .size(Metrics.pill)
                .clickable(enabled = canUndo) { browser.zapUndo() },
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.Undo,
                contentDescription = "Undo",
                tint = colors.ink.copy(alpha = if (canUndo) 1f else 0.35f),
                modifier = Modifier.size(20.dp).align(Alignment.Center),
            )
        }

        // Center capsule
        GlassSurface(
            shape = CircleShape,
            modifier = Modifier
                .weight(1f)
                .height(Metrics.pill),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().height(Metrics.pill).padding(start = 16.dp, end = 6.dp),
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = zap.label ?: "Tap what to hide",
                        fontSize = 14.sp,
                        fontWeight = if (zap.label != null) FontWeight.Medium else FontWeight.Normal,
                        color = if (zap.label != null) colors.ink else colors.muted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    zap.note?.let { note ->
                        Text(
                            text = note,
                            fontSize = 11.sp,
                            color = colors.muted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                if (zap.label != null) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .clickable(enabled = zap.narrower) { browser.zapNarrower() },
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.CloseFullscreen,
                            contentDescription = "Narrower",
                            tint = colors.ink.copy(alpha = if (zap.narrower) 1f else 0.3f),
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .clickable(enabled = zap.wider) { browser.zapWider() },
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.OpenInFull,
                            contentDescription = "Wider",
                            tint = colors.ink.copy(alpha = if (zap.wider) 1f else 0.3f),
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .padding(start = 4.dp)
                            .height(34.dp)
                            .clip(CircleShape)
                            .background(colors.ink)
                            .clickable { browser.zapHide() }
                            .padding(horizontal = 14.dp),
                    ) {
                        Text(
                            text = tr("Hide"),
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.ground,
                        )
                    }
                }
            }
        }

        // Done
        GlassSurface(
            shape = CircleShape,
            modifier = Modifier
                .size(Metrics.pill)
                .clickable { browser.stopZap() },
        ) {
            Icon(
                imageVector = Icons.Rounded.Check,
                contentDescription = "Done",
                tint = colors.ink,
                modifier = Modifier.size(20.dp).align(Alignment.Center),
            )
        }
    }
}
