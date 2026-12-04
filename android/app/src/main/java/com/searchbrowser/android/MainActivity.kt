package com.searchbrowser.android

import com.searchbrowser.android.design.tr

import android.app.PictureInPictureParams
import android.app.SearchManager
import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.KeyEvent
import android.webkit.ValueCallback
import androidx.activity.OnBackPressedCallback
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.design.Palette
import com.searchbrowser.android.design.SearchTheme
import com.searchbrowser.android.ui.BrowserShell

class MainActivity : AppCompatActivity() {

    private val browser: Browser
        get() = (application as SearchApplication).browser

    private var fileUploadCallback: ValueCallback<Array<Uri>>? = null

    private val fileChooserLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { result ->
        val cb = fileUploadCallback
        fileUploadCallback = null
        if (cb == null) return@registerForActivityResult
        val data = result.data
        val uris = when {
            result.resultCode != RESULT_OK || data == null -> null
            data.clipData != null -> {
                val clip = data.clipData!!
                Array(clip.itemCount) { i -> clip.getItemAt(i).uri }
            }
            data.data != null -> arrayOf(data.data!!)
            else -> null
        }
        cb.onReceiveValue(uris)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        wireActivityCallbacks()
        registerBackNavigation()
        handleIntent(intent)

        setContent {
            LaunchedEffect(Prefs.look) {
                Prefs.look.applyNightMode()
            }
            SearchTheme(look = Prefs.look) {
                val colors = Palette.current
                val onPage = !browser.editing && !browser.showingTabs &&
                    !browser.settings && !browser.showingBookmarks && !browser.showingOthers
                val edge = browser.active?.edgeColor
                val bottomEdge = browser.active?.bottomEdgeColor
                val statusDarkIcons = when {
                    browser.peek != null -> false
                    onPage && edge != null -> {
                        val r = android.graphics.Color.red(edge) / 255f
                        val g = android.graphics.Color.green(edge) / 255f
                        val b = android.graphics.Color.blue(edge) / 255f
                        (0.2126f * r + 0.7152f * g + 0.0722f * b) >= 0.55f
                    }
                    else -> !colors.isDark
                }
                val navDarkIcons = when {
                    browser.peek != null -> false
                    onPage && !browser.holding && bottomEdge != null -> {
                        val r = android.graphics.Color.red(bottomEdge) / 255f
                        val g = android.graphics.Color.green(bottomEdge) / 255f
                        val b = android.graphics.Color.blue(bottomEdge) / 255f
                        (0.2126f * r + 0.7152f * g + 0.0722f * b) >= 0.55f
                    }
                    else -> !colors.isDark
                }
                SideEffect {
                    val controller = WindowCompat.getInsetsController(window, window.decorView)
                    controller.isAppearanceLightStatusBars = statusDarkIcons
                    controller.isAppearanceLightNavigationBars = navDarkIcons
                }
                BrowserShell(browser = browser)
            }
        }
    }

    private fun wireActivityCallbacks() {
        browser.onRequestFileChooser = { callback, intent ->
            fileUploadCallback?.onReceiveValue(null)
            fileUploadCallback = callback
            runCatching { fileChooserLauncher.launch(intent) }.onFailure {
                fileUploadCallback?.onReceiveValue(null)
                fileUploadCallback = null
            }
        }
        browser.onRequestBiometricUnlock = { promptBiometricUnlock() }
        browser.onFullscreenChanged = { entering ->
            requestedOrientation = if (entering) {
                ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            } else {
                ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            }
        }
        browser.onShareUrl = { url, title ->
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, url)
                if (!title.isNullOrBlank()) putExtra(Intent.EXTRA_SUBJECT, title)
            }
            startActivity(Intent.createChooser(shareIntent, title ?: url))
        }
        browser.onPrintTab = { tab ->
            Browser.printWebView(this, tab)
        }
    }

    private fun registerBackNavigation() {
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                when {
                    browser.exitFullscreen() -> Unit
                    browser.peek != null -> browser.dropPeek()
                    browser.zapping != null -> browser.stopZap()
                    browser.finding -> browser.stopFind()
                    browser.holding -> browser.holding = false
                    browser.editing -> browser.dismissField()
                    browser.showingTabs -> browser.showingTabs = false
                    browser.active?.canGoBack == true -> browser.active?.back()
                    else -> {
                        isEnabled = false
                        onBackPressedDispatcher.onBackPressed()
                        isEnabled = true
                    }
                }
            }
        })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        intent ?: return
        when (intent.action) {
            ACTION_NEW_TAB -> {
                Prefs.updateWelcomed(true)
                browser.newTab(private = false)
            }
            ACTION_NEW_PRIVATE_TAB -> {
                Prefs.updateWelcomed(true)
                browser.newTab(private = true)
            }
            Intent.ACTION_VIEW -> {
                val url = intent.dataString
                if (!url.isNullOrBlank()) {
                    Prefs.updateWelcomed(true)
                    browser.openExternal(url)
                }
            }
            Intent.ACTION_WEB_SEARCH -> {
                val query = intent.getStringExtra(SearchManager.QUERY)
                if (!query.isNullOrBlank()) {
                    Prefs.updateWelcomed(true)
                    Address.destination(query)?.let { browser.openExternal(it) }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        Prefs.look.applyNightMode()
        browser.active?.webView?.let { wv ->
            wv.onResume()
            wv.resumeTimers()
        }
        browser.askToUnlockIfNeeded()
        browser.refreshSync()
    }

    override fun onPause() {
        super.onPause()
        browser.rest()
        browser.lockPrivateIfNeeded()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (browser.fullscreenView != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            runCatching {
                val params = PictureInPictureParams.Builder()
                    .setAspectRatio(Rational(16, 9))
                    .build()
                enterPictureInPictureMode(params)
            }
        }
    }

    private fun promptBiometricUnlock() {
        val bm = BiometricManager.from(this)
        val authenticators = BiometricManager.Authenticators.BIOMETRIC_WEAK or
            BiometricManager.Authenticators.DEVICE_CREDENTIAL
        if (bm.canAuthenticate(authenticators) != BiometricManager.BIOMETRIC_SUCCESS) {
            browser.unlockPrivate()
            return
        }
        val executor = ContextCompat.getMainExecutor(this)
        val prompt = BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    browser.unlockPrivate()
                }
            },
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(tr("Unlock Private Tabs"))
            .setSubtitle(tr("Authenticate to view your private tabs"))
            .setAllowedAuthenticators(authenticators)
            .build()
        prompt.authenticate(info)
    }

    /**
     * Hardware keyboard shortcuts matching Keys.swift (Ctrl or Meta/Command).
     */
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val mod = event.isCtrlPressed || event.isMetaPressed
        if (mod) {
            val shift = event.isShiftPressed
            when (keyCode) {
                KeyEvent.KEYCODE_T -> {
                    if (shift) browser.reopen() else browser.newTab()
                    return true
                }
                KeyEvent.KEYCODE_N -> {
                    if (shift) { browser.newTab(private = true); return true }
                }
                KeyEvent.KEYCODE_W -> {
                    browser.active?.let { browser.close(it) }
                    return true
                }
                KeyEvent.KEYCODE_L -> {
                    browser.edit()
                    return true
                }
                KeyEvent.KEYCODE_R -> {
                    browser.active?.reload()
                    return true
                }
                KeyEvent.KEYCODE_PERIOD -> {
                    browser.active?.stop()
                    return true
                }
                KeyEvent.KEYCODE_LEFT_BRACKET -> {
                    browser.active?.back()
                    return true
                }
                KeyEvent.KEYCODE_RIGHT_BRACKET -> {
                    browser.active?.forward()
                    return true
                }
                KeyEvent.KEYCODE_F -> {
                    browser.startFind()
                    return true
                }
                KeyEvent.KEYCODE_BACKSLASH -> {
                    if (shift) { browser.showingTabs = !browser.showingTabs; return true }
                }
                KeyEvent.KEYCODE_TAB -> {
                    browser.stepTab(if (shift) -1 else 1)
                    return true
                }
                KeyEvent.KEYCODE_EQUALS, KeyEvent.KEYCODE_PLUS -> {
                    browser.active?.let { browser.zoom(it, 1) }
                    return true
                }
                KeyEvent.KEYCODE_MINUS -> {
                    browser.active?.let { browser.zoom(it, -1) }
                    return true
                }
                KeyEvent.KEYCODE_0 -> {
                    browser.active?.let { browser.zoom(it, 0) }
                    return true
                }
                KeyEvent.KEYCODE_D -> {
                    browser.active?.let { tab ->
                        if (shift) {
                            if (browser.canDusk(tab)) browser.setDusk(!tab.dusked, tab)
                        } else {
                            browser.pin(tab)
                        }
                    }
                    return true
                }
                in KeyEvent.KEYCODE_1..KeyEvent.KEYCODE_9 -> {
                    browser.selectTabNumber(keyCode - KeyEvent.KEYCODE_0)
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    companion object {
        const val ACTION_NEW_TAB = "com.searchbrowser.android.ACTION_NEW_TAB"
        const val ACTION_NEW_PRIVATE_TAB = "com.searchbrowser.android.ACTION_NEW_PRIVATE_TAB"
    }
}
