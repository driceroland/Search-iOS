package com.searchbrowser.android.design

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Search's exact monochrome palette from Design.swift.
 * Every colour is a light/dark pair resolved against the current Look.
 */
@Immutable
data class SearchColors(
    val ground: Color,
    val ink: Color,
    val muted: Color,
    val faint: Color,
    val off: Color,
    val hairline: Color,
    val wash: Color,
    val pinLive: Color,
    val hover: Color,
    val backdrop: Color,
    val isDark: Boolean,
)

private fun gray(white: Float): Color = Color(white, white, white, 1f)

val LightSearchColors = SearchColors(
    ground = gray(1.00f),
    ink = gray(0.09f),
    muted = gray(0.55f),
    faint = gray(0.83f),
    off = gray(0.58f),
    hairline = gray(0.91f),
    wash = gray(0.937f),
    pinLive = gray(0.90f),
    hover = gray(0.965f),
    backdrop = gray(0.86f),
    isDark = false,
)

val DarkSearchColors = SearchColors(
    ground = gray(0.11f),
    ink = gray(0.93f),
    muted = gray(0.58f),
    faint = gray(0.32f),
    off = gray(0.44f),
    hairline = gray(0.20f),
    wash = gray(0.175f),
    pinLive = gray(0.21f),
    hover = gray(0.15f),
    backdrop = gray(0.04f),
    isDark = true,
)

private val LightMonoMaterial = lightColorScheme(
    primary = LightSearchColors.ink,
    onPrimary = LightSearchColors.ground,
    primaryContainer = LightSearchColors.wash,
    onPrimaryContainer = LightSearchColors.ink,
    secondary = LightSearchColors.muted,
    onSecondary = LightSearchColors.ground,
    secondaryContainer = LightSearchColors.wash,
    onSecondaryContainer = LightSearchColors.ink,
    background = LightSearchColors.ground,
    onBackground = LightSearchColors.ink,
    surface = LightSearchColors.ground,
    onSurface = LightSearchColors.ink,
    surfaceVariant = LightSearchColors.wash,
    onSurfaceVariant = LightSearchColors.muted,
    surfaceContainerLowest = LightSearchColors.ground,
    surfaceContainerLow = LightSearchColors.ground,
    surfaceContainer = LightSearchColors.ground,
    surfaceContainerHigh = LightSearchColors.hover,
    surfaceContainerHighest = LightSearchColors.wash,
    outline = LightSearchColors.hairline,
    outlineVariant = LightSearchColors.hairline,
)

private val DarkMonoMaterial = darkColorScheme(
    primary = DarkSearchColors.ink,
    onPrimary = DarkSearchColors.ground,
    primaryContainer = DarkSearchColors.wash,
    onPrimaryContainer = DarkSearchColors.ink,
    secondary = DarkSearchColors.muted,
    onSecondary = DarkSearchColors.ground,
    secondaryContainer = DarkSearchColors.wash,
    onSecondaryContainer = DarkSearchColors.ink,
    background = DarkSearchColors.ground,
    onBackground = DarkSearchColors.ink,
    surface = DarkSearchColors.ground,
    onSurface = DarkSearchColors.ink,
    surfaceVariant = DarkSearchColors.wash,
    onSurfaceVariant = DarkSearchColors.muted,
    surfaceContainerLowest = DarkSearchColors.ground,
    surfaceContainerLow = DarkSearchColors.ground,
    surfaceContainer = DarkSearchColors.ground,
    surfaceContainerHigh = DarkSearchColors.hover,
    surfaceContainerHighest = DarkSearchColors.wash,
    outline = DarkSearchColors.hairline,
    outlineVariant = DarkSearchColors.hairline,
)

val LocalSearchColors = staticCompositionLocalOf { LightSearchColors }
val LocalPapered = staticCompositionLocalOf { false }

object Palette {
    val current: SearchColors
        @Composable get() = LocalSearchColors.current
}

object Metrics {
    val pill: Dp = 48.dp
    val pillFolded: Dp = 30.dp
    val pillRoom: Dp = 64.dp
    val gap: Dp = 12.dp
    val sidebarWidth: Dp = 264.dp
    val pullReach: Dp = 80.dp
}

object Motion {
    val glide: AnimationSpec<Float> = spring(
        dampingRatio = 0.82f,
        stiffness = 380f,
    )
    val settle: AnimationSpec<Float> = spring(
        dampingRatio = 0.86f,
        stiffness = 440f,
    )
    val bouncy: AnimationSpec<Float> = spring(
        dampingRatio = 0.74f,
        stiffness = 320f,
    )
    val landing: AnimationSpec<Float> = spring(
        dampingRatio = Spring.DampingRatioNoBouncy,
        stiffness = 320f,
    )
    val quick: AnimationSpec<Float> = tween(durationMillis = 140, easing = FastOutSlowInEasing)
}

enum class Look(val rawValue: String, private val englishTitle: String) {
    SYSTEM("system", "Same as device"),
    LIGHT("light", "Light"),
    DARK("dark", "Dark");

    val title: String get() = tr(englishTitle)

    /**
     * Propagates Look to AppCompatDelegate so Android WebView's CSS
     * `prefers-color-scheme` and Dusk follow Search's Light/Dark setting immediately.
     */
    fun applyNightMode() {
        val mode = when (this) {
            SYSTEM -> AppCompatDelegate.MODE_NIGHT_FOLLOW_SYSTEM
            LIGHT -> AppCompatDelegate.MODE_NIGHT_NO
            DARK -> AppCompatDelegate.MODE_NIGHT_YES
        }
        if (AppCompatDelegate.getDefaultNightMode() != mode) {
            AppCompatDelegate.setDefaultNightMode(mode)
        }
    }

    companion object {
        fun fromRaw(raw: String?): Look = entries.firstOrNull { it.rawValue == raw } ?: SYSTEM
    }
}

@Composable
fun SearchTheme(
    look: Look,
    content: @Composable () -> Unit,
) {
    val dark = when (look) {
        Look.SYSTEM -> isSystemInDarkTheme()
        Look.LIGHT -> false
        Look.DARK -> true
    }
    val colors = if (dark) DarkSearchColors else LightSearchColors
    val materialColors = if (dark) DarkMonoMaterial else LightMonoMaterial
    CompositionLocalProvider(LocalSearchColors provides colors) {
        MaterialTheme(colorScheme = materialColors) {
            content()
        }
    }
}

/**
 * Tactile haptics matching Feel in Views.swift.
 */
object Feel {
    private var appContext: Context? = null

    fun init(context: Context) {
        appContext = context.applicationContext
    }

    private fun vibrator(): Vibrator? {
        val ctx = appContext ?: return null
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    private fun pulse(durationMs: Long, amplitude: Int) {
        val v = vibrator() ?: return
        if (!v.hasVibrator()) return
        try {
            v.vibrate(VibrationEffect.createOneShot(durationMs, amplitude.coerceIn(1, 255)))
        } catch (_: Throwable) {
        }
    }

    fun tick(view: View? = null) {
        if (view != null) {
            view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                vibrator()?.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK))
                return
            } catch (_: Throwable) {
            }
        }
        pulse(10, 60)
    }

    fun nudge(view: View? = null) {
        if (view != null) {
            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                vibrator()?.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK))
                return
            } catch (_: Throwable) {
            }
        }
        pulse(18, 120)
    }

    fun done() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                vibrator()?.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_DOUBLE_CLICK))
                return
            } catch (_: Throwable) {
            }
        }
        pulse(22, 140)
    }

    fun land() {
        pulse(12, 80)
    }

    fun cross() {
        tick()
    }

    fun refuse() {
        val v = vibrator() ?: return
        if (!v.hasVibrator()) return
        try {
            v.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 24, 40, 24), intArrayOf(0, 150, 0, 150), -1))
        } catch (_: Throwable) {
        }
    }
}
