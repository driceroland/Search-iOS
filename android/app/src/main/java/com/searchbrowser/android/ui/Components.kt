package com.searchbrowser.android.ui

import android.graphics.Bitmap
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Favicons
import com.searchbrowser.android.design.LocalPapered
import com.searchbrowser.android.design.Palette

/**
 * Search's translucent glass surface (capsule, circle, rounded panel)
 * with subtle hairline stroke and soft elevation matching Glass in Pill.swift.
 */
@Composable
fun GlassSurface(
    shape: Shape,
    modifier: Modifier = Modifier,
    alpha: Float = 0.94f,
    elevation: Dp = 8.dp,
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = Palette.current
    Box(
        modifier = modifier
            .shadow(
                elevation = elevation,
                shape = shape,
                ambientColor = Color.Black.copy(alpha = if (colors.isDark) 0.35f else 0.10f),
                spotColor = Color.Black.copy(alpha = if (colors.isDark) 0.45f else 0.14f),
            )
            .clip(shape)
            .background(colors.ground.copy(alpha = alpha))
            .border(width = 0.75.dp, color = colors.hairline, shape = shape),
        content = content,
    )
}

/**
 * Turning open-ring spinner matching RingView in Views.swift.
 */
@Composable
fun LoadingRing(
    size: Dp = 13.dp,
    modifier: Modifier = Modifier,
) {
    val color = Palette.current.muted.copy(alpha = 0.75f)
    val transition = rememberInfiniteTransition(label = "ring")
    val angle by transition.animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 850, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "ringAngle",
    )
    Canvas(
        modifier = modifier
            .size(size)
            .graphicsLayer { rotationZ = angle },
    ) {
        drawArc(
            color = color,
            startAngle = -90f,
            sweepAngle = 280f,
            useCenter = false,
            style = Stroke(width = 1.6.dp.toPx(), cap = StrokeCap.Round),
        )
    }
}

/**
 * Site icon or faint rounded letter fallback matching Mark in Icons.swift.
 */
@Composable
fun SiteMark(
    icon: Bitmap?,
    letter: String,
    size: Dp = 18.dp,
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val shape = RoundedCornerShape(size * 0.22f)
    if (icon != null) {
        Image(
            bitmap = remember(icon) { icon.asImageBitmap() },
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = modifier
                .size(size)
                .clip(shape),
        )
    } else {
        Box(
            contentAlignment = Alignment.Center,
            modifier = modifier
                .size(size)
                .clip(shape)
                .background(colors.ink.copy(alpha = 0.06f)),
        ) {
            Text(
                text = letter,
                fontSize = (size.value * 0.56f).sp,
                fontWeight = FontWeight.Medium,
                color = colors.muted,
                maxLines = 1,
            )
        }
    }
}

/**
 * Self-fetching site icon for bookmarks, site search chips, and Held menu.
 */
@Composable
fun SiteIcon(
    url: String?,
    size: Dp = 24.dp,
    modifier: Modifier = Modifier,
) {
    val rev = Favicons.revision
    var bmp by remember(url, rev) { mutableStateOf(Favicons.cached(url)) }
    LaunchedEffect(url, rev) {
        val found = Favicons.cached(url)
        if (found != null) bmp = found else Favicons.prefetch(url)
    }
    val letter = remember(url) {
        url?.let { Address.host(it).firstOrNull()?.uppercase() } ?: ""
    }
    SiteMark(icon = bmp, letter = letter, size = size, modifier = modifier)
}

/**
 * Slow breathing glow behind the empty-tab Field matching Breath in Views.swift.
 */
@Composable
fun FieldBreath(
    modifier: Modifier = Modifier,
) {
    val colors = Palette.current
    val transition = rememberInfiniteTransition(label = "breath")
    val scale by transition.animateFloat(
        initialValue = 0.97f,
        targetValue = 1.03f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 2600),
            repeatMode = RepeatMode.Reverse,
        ),
        label = "breathScale",
    )
    val alpha by transition.animateFloat(
        initialValue = 0.04f,
        targetValue = 0.08f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 2600),
            repeatMode = RepeatMode.Reverse,
        ),
        label = "breathAlpha",
    )
    Box(
        modifier = modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(RoundedCornerShape(26.dp))
            .background(colors.ink.copy(alpha = alpha)),
    )
}

@Composable
fun overPaperColor(muted: Boolean = false): Color {
    val papered = LocalPapered.current
    val colors = Palette.current
    return if (papered) {
        Color.White.copy(alpha = if (muted) 0.85f else 1f)
    } else {
        if (muted) colors.muted else colors.ink
    }
}
