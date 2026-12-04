package com.searchbrowser.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.searchbrowser.android.design.tr
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import org.json.JSONObject

@Serializable
enum class Choice(private val englishTitle: String) {
    ASK("Ask"),
    ALLOW("Allow"),
    DENY("Deny");

    val title: String get() = tr(englishTitle)
}

@Serializable
data class Veil(
    val selector: String,
    val label: String,
    val note: String? = null,
    val dateMs: Long = System.currentTimeMillis(),
)

@Serializable
data class SitePrefs(
    var zoom: Double? = null,
    var desktop: Boolean? = null,
    var camera: Choice? = null,
    var microphone: Choice? = null,
    var veils: List<Veil>? = null,
) {
    val isEmpty: Boolean
        get() = zoom == null && desktop == null && camera == null && microphone == null && veils.isNullOrEmpty()

    val allVeils: List<Veil> get() = veils ?: emptyList()

    fun withVeils(list: List<Veil>): SitePrefs = copy(veils = list.ifEmpty { null })
}

/**
 * Per-site preferences: text zoom, desktop mode, camera/mic permissions, and Hide Elements (veils).
 * Faithful port of Site.swift.
 */
object Sites {
    val zooms = listOf(0.5, 0.75, 0.85, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0, 3.0)

    private val all = LinkedHashMap<String, SitePrefs>()
    var revision by mutableIntStateOf(0)
        private set

    fun init() {
        val file = Store.file("sites.json")
        if (!file.exists()) return
        runCatching {
            val saved = Store.json.decodeFromString<Map<String, SitePrefs>>(file.readText())
            all.clear()
            all.putAll(saved)
        }
    }

    fun key(url: String?): String? {
        val host = Address.hostOrNull(url) ?: return null
        return if (host.startsWith("www.")) host.removePrefix("www.") else host
    }

    fun prefs(url: String?): SitePrefs = key(url)?.let { all[it] } ?: SitePrefs()

    fun change(url: String?, edit: (SitePrefs) -> SitePrefs) {
        val k = key(url) ?: return
        val next = edit(all[k] ?: SitePrefs())
        if (next.isEmpty) all.remove(k) else all[k] = next
        revision++
        save()
    }

    fun forget() {
        all.clear()
        revision++
        save()
    }

    private fun save() {
        val snapshot = HashMap(all)
        Store.writeAtomicAsync(Store.file("sites.json")) {
            Store.json.encodeToString(snapshot).toByteArray(Charsets.UTF_8)
        }
    }
}

data class Zapping(
    val tabId: String,
    val label: String? = null,
    val note: String? = null,
    val wider: Boolean = false,
    val narrower: Boolean = false,
    val taken: List<String> = emptyList(),
)

/**
 * Hide Elements (Zap) JS engine, faithfully ported from Site.swift and bridged to Android via
 * window.SearchZapBridge.postMessage(JSON.stringify(...)).
 */
object Zap {
    fun rule(selector: String): String =
        ":is($selector):not(#search-veiled):not(#search-veiled):not(#search-veiled) { display: none !important; }"

    private val sheetsHelper = """
        if (!window.__searchSheet) window.__searchSheet = function (id, css) {
          var all = window.__searchSheets || (window.__searchSheets = {});
          try {
            var made = all[id] || (all[id] = new CSSStyleSheet());
            made.replaceSync(css);
            var adopted = document.adoptedStyleSheets;
            if (adopted.indexOf(made) < 0) document.adoptedStyleSheets = adopted.concat([made]);
            return;
          } catch (e) {}
          var s = document.getElementById(id);
          if (!s) { s = document.createElement('style'); s.id = id; (document.head || document.documentElement).appendChild(s); }
          s.textContent = css;
        };
    """.trimIndent()

    fun sheetScript(id: String, css: String): String =
        "(function(){\n$sheetsHelper\nwindow.__searchSheet(${JSONObject.quote(id)}, ${JSONObject.quote(css)});\n})();"

    fun peekScript(css: String, selector: String): String = sheetScript("search-hidden", css) + """
        (function(){
          var old = window.__searchPeek; if (old) old.stop();
          var el = null;
          try { el = document.querySelector(${JSONObject.quote(selector)}); } catch (e) {}
          if (!el) return;
          var frame = document.createElement('div');
          frame.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;box-sizing:border-box;' +
            'border:3px solid #0a84ff;background:rgba(10,132,255,.10);border-radius:6px;' +
            'box-shadow:0 0 0 1px rgba(255,255,255,.75)';
          document.documentElement.appendChild(frame);
          function place() {
            var r = el.getBoundingClientRect();
            frame.style.left = (r.left - 3) + 'px'; frame.style.top = (r.top - 3) + 'px';
            frame.style.width = (r.width + 6) + 'px'; frame.style.height = (r.height + 6) + 'px';
          }
          place();
          window.addEventListener('scroll', place, true);
          window.__searchPeek = { stop: function () {
            window.removeEventListener('scroll', place, true);
            frame.remove();
            window.__searchPeek = null;
          } };
          var r = el.getBoundingClientRect();
          window.scrollTo({ top: window.scrollY + r.top - window.innerHeight * 0.12, behavior: 'smooth' });
        })();
    """.trimIndent()

    const val UNPEEK = "window.__searchPeek && window.__searchPeek.stop();"

    fun showsScript(selector: String): String =
        "(function(){try{var e=document.querySelector(${JSONObject.quote(selector)});return !!(e&&e.getClientRects().length);}catch(x){return false;}})()"

    val pickerScript: String = """
        (function () {
          if (window.__searchZap) return;
          $sheetsHelper
          var known = {nav:'Navigation',header:'Header',footer:'Footer',aside:'Sidebar',form:'Form',dialog:'Dialog',video:'Video',img:'Image',button:'Button',iframe:'Embed',figure:'Figure',table:'Table'};
          var words = {top:'top',middle:'middle',bottom:'bottom'};
          var frame = null, target = null, trail = [], live = false, down = null;

          function say(m) { try { window.SearchZapBridge && window.SearchZapBridge.postMessage(JSON.stringify(m)); } catch (e) {} }

          function chrome() {
            if (frame) return frame;
            frame = document.createElement('div');
            frame.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;box-sizing:border-box;' +
              'border:2px solid #0a84ff;background:rgba(10,132,255,.12);border-radius:6px;' +
              'box-shadow:0 0 0 1px rgba(255,255,255,.75);transition:all .12s ease-out;display:none';
            document.documentElement.appendChild(frame);
            return frame;
          }

          function place() {
            if (!target) { if (frame) frame.style.display = 'none'; return; }
            var box = chrome(), r = target.getBoundingClientRect();
            box.style.display = 'block';
            box.style.left = (r.left - 2) + 'px';
            box.style.top = (r.top - 2) + 'px';
            box.style.width = (r.width + 4) + 'px';
            box.style.height = (r.height + 4) + 'px';
          }

          function clip(text, n) { return text.length > n ? text.slice(0, n) + '…' : text; }

          function name(el) {
            var said = el.getAttribute && (el.getAttribute('aria-label') || el.getAttribute('title') || el.getAttribute('alt'));
            if (said && said.trim()) return clip(said.trim(), 40);
            var tagName = el.tagName.toLowerCase();
            if (known[tagName]) return known[tagName];
            var role = el.getAttribute && el.getAttribute('role');
            if (role) return role.charAt(0).toUpperCase() + role.slice(1);
            var text = (el.innerText || '').trim().replace(/\s+/g, ' ');
            return text ? clip(text, 40) : tagName;
          }

          function shape(el) {
            var r = el.getBoundingClientRect(), cy = r.top + r.height / 2;
            var band = cy < innerHeight / 3 ? words.top : (cy > innerHeight * 2 / 3 ? words.bottom : words.middle);
            return Math.round(r.width) + ' × ' + Math.round(r.height) + ' · ' + band;
          }

          function steady(c) {
            return /^[a-zA-Z][\w-]{2,29}$/.test(c) && !/\d{3,}/.test(c) &&
                   !/^(css|sc|jsx|emotion|svelte|styles?)-/.test(c);
          }

          function unique(sel) {
            try { return document.querySelectorAll(sel).length === 1; } catch (e) { return false; }
          }

          function selectorFor(el) {
            if (el.id && unique('#' + CSS.escape(el.id))) return '#' + CSS.escape(el.id);
            var hooks = ['data-testid', 'data-test', 'data-qa', 'data-cy', 'aria-label', 'name', 'role'];
            for (var i = 0; i < hooks.length; i++) {
              var v = el.getAttribute && el.getAttribute(hooks[i]);
              if (v) {
                var s = el.tagName.toLowerCase() + '[' + hooks[i] + '="' + CSS.escape(v) + '"]';
                if (unique(s)) return s;
              }
            }
            var classes = (el.className && typeof el.className === 'string')
              ? el.className.trim().split(/\s+/).filter(steady) : [];
            if (classes.length) {
              var byClass = el.tagName.toLowerCase() + '.' + classes.map(CSS.escape).join('.');
              if (unique(byClass)) return byClass;
            }
            var parts = [], node = el;
            while (node && node.nodeType === 1 && node !== document.documentElement) {
              if (node.id && unique('#' + CSS.escape(node.id))) { parts.unshift('#' + CSS.escape(node.id)); break; }
              var tagName = node.tagName.toLowerCase(), parent = node.parentElement;
              if (!parent) { parts.unshift(tagName); break; }
              var kin = Array.prototype.filter.call(parent.children, function (c) { return c.tagName === node.tagName; });
              parts.unshift(kin.length > 1 ? tagName + ':nth-of-type(' + (kin.indexOf(node) + 1) + ')' : tagName);
              node = parent;
            }
            return parts.join(' > ');
          }

          function usable(el) {
            return el && el.nodeType === 1 && el !== frame && el !== document.documentElement && el !== document.body;
          }

          function tell() {
            if (!target) return;
            say({ picked: { label: name(target), note: shape(target),
                            wider: !!usable(target.parentElement), narrower: trail.length > 0 } });
          }

          function swallow(e) {
            if (!live) return;
            e.preventDefault(); e.stopPropagation(); e.stopImmediatePropagation();
          }
          function hush(e) {
            if (!live) return;
            e.stopPropagation(); e.stopImmediatePropagation();
          }
          function onDown(e) { swallow(e); down = { x: e.clientX, y: e.clientY, t: Date.now() }; }
          function onUp(e) {
            swallow(e);
            if (!down) return;
            var still = Math.abs(e.clientX - down.x) < 10 && Math.abs(e.clientY - down.y) < 10 && Date.now() - down.t < 700;
            down = null;
            if (!still) return;
            var el = document.elementFromPoint(e.clientX, e.clientY);
            if (!usable(el)) return;
            target = el; trail = [];
            place(); tell();
          }
          function onScroll() { if (live && target) place(); }
          function onCancel() { down = null; }

          var swallowed = ['mousedown', 'mouseup', 'click', 'dblclick', 'contextmenu', 'auxclick'];
          var hushed = ['touchstart', 'touchmove', 'touchend'];

          function off(quiet) {
            if (!live) return;
            live = false; target = null; trail = []; down = null;
            place();
            window.__searchSheet('search-zapping', '');
            document.removeEventListener('pointerdown', onDown, true);
            document.removeEventListener('pointerup', onUp, true);
            document.removeEventListener('pointercancel', onCancel, true);
            swallowed.forEach(function (k) { document.removeEventListener(k, swallow, true); });
            hushed.forEach(function (k) { document.removeEventListener(k, hush, { capture: true, passive: true }); });
            window.removeEventListener('scroll', onScroll, true);
            window.removeEventListener('resize', onScroll);
            window.removeEventListener('pagehide', gone);
            if (quiet !== true) say({ off: true });
          }
          function gone() { off(false); }

          window.__searchZap = {
            on: function () {
              if (live) return;
              live = true;
              chrome();
              window.__searchSheet('search-zapping',
                '* { -webkit-user-select: none !important; user-select: none !important; -webkit-touch-callout: none !important; -webkit-tap-highlight-color: transparent !important; }');
              document.addEventListener('pointerdown', onDown, true);
              document.addEventListener('pointerup', onUp, true);
              document.addEventListener('pointercancel', onCancel, true);
              swallowed.forEach(function (k) { document.addEventListener(k, swallow, true); });
              hushed.forEach(function (k) { document.addEventListener(k, hush, { capture: true, passive: true }); });
              window.addEventListener('scroll', onScroll, true);
              window.addEventListener('resize', onScroll);
              window.addEventListener('pagehide', gone);
            },
            off: off,
            wider: function () {
              if (!target || !usable(target.parentElement)) return;
              trail.push(target); target = target.parentElement;
              place(); tell();
            },
            narrower: function () {
              if (!trail.length) return;
              target = trail.pop();
              place(); tell();
            },
            hide: function () {
              if (!target) return;
              var el = target;
              var said = { selector: selectorFor(el), label: name(el), note: shape(el) };
              target = null; trail = [];
              place();
              say(said);
            }
          };
        })();
    """.trimIndent()
}
