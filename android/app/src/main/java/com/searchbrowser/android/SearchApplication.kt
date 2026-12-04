package com.searchbrowser.android

import android.app.Application
import com.searchbrowser.android.browser.Browser
import com.searchbrowser.android.data.Bookmarks
import com.searchbrowser.android.data.FolderSync
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.data.Sites
import com.searchbrowser.android.data.Store
import com.searchbrowser.android.data.Wallpaper
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.engine.Dusk
import com.searchbrowser.android.engine.Shield

class SearchApplication : Application() {
    lateinit var browser: Browser
        private set

    override fun onCreate() {
        super.onCreate()
        Store.init(this)
        Feel.init(this)
        Shield.init()
        Dusk.init()
        Prefs.init()
        Sites.init()
        Bookmarks.init()
        FolderSync.init()
        Wallpaper.init()

        browser = Browser(this)
    }
}
