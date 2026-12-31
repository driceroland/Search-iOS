import SwiftUI
import WebKit

// A closed iPhone Duo's camera is over the page's top corner. The page keeps
// the whole width; only the header that would be under the camera, with a
// site's menu or its cart, ends short of it, and a bar that will stick there
// once the page is scrolled.

enum CameraRow {
    /// Where the camera is on the page, a little air around it included, and
    /// the page's width in the same points.
    struct Spot: Equatable {
        var frame: CGRect
        var width: CGFloat
    }

    static let world = WKContentWorld.world(name: "CameraRow")

    /// Any number of times, on any page; nil where there is no camera.
    @MainActor static func tell(_ web: WKWebView, _ spot: Spot?) {
        var js = "window.__camera && window.__camera(null)"
        if let spot {
            let f = spot.frame
            js = script + "({ l: \(f.minX), t: \(f.minY), r: \(f.maxX), b: \(f.maxY), w: \(spot.width) })"
        }
        web.evaluateJavaScript(js, in: nil, in: world)
    }

    private static let script = #"""
    (window.__camera = window.__camera || (function () {
      var spot = null, held = [], timer = 0, ran = 0, cost = 0, fresh = false, asked = false, laid = '', high = true, bars = new Set();
      var PRESS = 'a,button,input,select,textarea,summary,label,[aria-label],[role=button],[role=link],[role=tab]';

      function full() { return document.fullscreenElement || document.webkitFullscreenElement; }
      // The camera in the page's pixels, `k` of them to a point. Nothing new
      // while the page is pinched larger, nor in a view not on screen yet.
      function area() {
        var v = visualViewport, page = document.documentElement.clientWidth, k = v.width / spot.w;
        if (!page || v.width < page * 0.99) return null;
        return { left: spot.l * k, top: spot.t * k, right: spot.r * k, bottom: spot.b * k, end: (spot.l - 12) * k, page: page, k: k };
      }
      function up(e) { return e.assignedSlot || e.parentElement || e.getRootNode().host || null; }
      function within(e, box) { for (; e; e = up(e)) if (e === box) return true; return false; }
      function rect(e) { return e.getBoundingClientRect(); }
      function meets(r, z) { return r.width > 2 && r.height > 2 && r.left < z.right && r.right > z.left && r.top < z.bottom && r.bottom > z.top; }
      function small(r, z) { return r.height < 80 * z.k && r.width < z.page * 0.6; }

      function solid(c) { return !/^(transparent|rgba)/.test(c) && c.indexOf('/') < 0; }
      // The colours down a header's right edge, a button's there not counted.
      // None where it would cut something: a photo, a row that scrolls
      // sideways.
      function edge(r, b, z, item) {
        var out = [], cut = false;
        for (var y = Math.max(0, b.top) + 2; y < b.bottom; y += Math.max(8 * z.k, b.height / 8)) {
          out.push(ground(r, y, z, b.right, function (e) {
            var s = getComputedStyle(e);
            if (item && e !== r && within(e, r) && !within(item, e)
                && (/^(img|video|canvas)$/.test(e.localName) || /url/.test(s.backgroundImage) || sideways(e))) cut = true;
          }));
        }
        return cut ? null : out;
      }
      function ground(r, y, z, end, each) {
        var all = r.getRootNode().elementsFromPoint(Math.min(end || z.page, z.page) - 2, y);
        if (each) all.forEach(each);
        return all.filter(function (e) { return rect(e).width > z.page * 0.7; })
          .map(function (e) { return getComputedStyle(e).backgroundColor; }).filter(solid)[0];
      }

      function sideways(e) { return e.scrollWidth > e.clientWidth + 2 && /auto|scroll/.test(getComputedStyle(e).overflowX); }

      // What there is to read or press in a box, top layer first: words,
      // icons, buttons. Photos and grounds run on under the camera, and what
      // is being written is left alone. `but`: seen through.
      function under(z, but) {
        var out = [], seen = new Set(), by = 8 * z.k;
        for (var y = z.top + 1; y < z.bottom; y += by) for (var x = z.left + 1; x < z.right; x += by) at(document, x, y);
        return out;
        // Whether something solid is there.
        function at(root, x, y) {
          return root.elementsFromPoint(x, y).some(function (e) {
            if (but && within(e, but) || root !== document && e.getRootNode() !== root) return false;
            if (e.shadowRoot && e.shadowRoot !== root && at(e.shadowRoot, x, y)) return true;
            var s = getComputedStyle(e);
            if (s.opacity === '0') return false;
            if (!seen.has(e)) { seen.add(e); if (!e.isContentEditable && shows(e)) out.push(e); }
            return solid(s.backgroundColor);
          });
        }
        function shows(e) {
          var r = rect(e);
          if (meets(r, z) && !small(r, z) && field(e, r, z)) return true;
          if (meets(r, z) && (small(r, z) ? /^(img|svg|canvas)$/.test(e.localName) || e.matches(PRESS) : but && e.matches('input,textarea'))) return true;
          for (var n = e.firstChild; n; n = n.nextSibling) {
            if (n.nodeType !== 3 || !/\S/.test(n.data)) continue;
            var g = document.createRange(); g.selectNodeContents(n);
            if (Array.prototype.some.call(g.getClientRects(), function (r) { return meets(r, z); })) return true;
          }
          return false;
        }
      }
      // A search field, or what is made to look like one.
      function field(e, r, z) {
        var s = getComputedStyle(e);
        return r.height < 80 * z.k && r.width < z.page * 0.98 && parseFloat(s.borderTopRightRadius) >= 4 && (solid(s.backgroundColor) || parseFloat(s.borderTopWidth) > 0);
      }
      // What an item is on top of, itself aside.
      function touching(e, z) {
        var b = rect(e);
        return under({ left: b.left + 1, right: b.right - 1, top: b.top, bottom: b.bottom, page: z.page, k: z.k }, e);
      }

      // By an animation that stands still: nothing is written on the page,
      // so what the site sets meanwhile stays, and letting go leaves no
      // trace. It counts at once, whatever transitions the site has.
      function hold(e, style, add) {
        var a = e.animate([style, style], { duration: 1, fill: 'both', composite: add ? 'add' : 'replace' });
        a.pause();
        held.push({ e: e, a: a });
      }
      function letGo(which) {
        held = held.filter(function (h) { if (which && !which(h)) return true; h.a.cancel(); return false; });
      }

      // Where it is when nothing is scrolled, or a bar that stays there. What
      // is on its way past the camera goes on under it.
      function resting(e) {
        for (; e; e = up(e)) {
          if (/fixed|sticky/.test(getComputedStyle(e).position)) return true;
          if (e !== document.body && e !== document.documentElement && (e.scrollTop > 2 || e.scrollLeft > 2)) return false;
        }
        return atTop();
      }
      function atTop() { return (document.scrollingElement || document.documentElement).scrollTop <= 2; }

      // The header an item is in ends before the camera: the largest box about
      // as wide as the page that clears it so, and is no taller for it.
      function clear(item, z) {
        var rows = [];
        for (var r = item; r && r !== document.body && r !== document.documentElement; r = up(r)) {
          var b = rect(r);
          if (b.width < z.page * 0.7 || b.right <= z.end) continue;
          // A finger brings it out from under the camera.
          if (sideways(r)) return false;
          if (b.height > 200 * z.k) break;
          rows.push({ e: r, h: Math.round(b.height) });
        }
        // Of boxes as tall as each other, the innermost: the others may hold
        // more than the header (a line right below it).
        rows.sort(function (a, b) { return b.h - a.h; });
        // As wide as the page, its colour goes on under the camera; a box of
        // its own (a search field) is narrower as a whole, if it can be (a
        // table's cell can't).
        return rows.some(function (r) {
          var b = rect(r.e);
          return (b.width < z.page * 0.98 && shorten(r.e, b, z, false)) || shorten(r.e, b, z, true, item);
        }) || step(item, z);
      }
      function shorten(r, b, z, pad, item) {
        var s = getComputedStyle(r), over = b.right - z.end, width = parseFloat(s.width), first = held.length;
        var kids = Array.prototype.slice.call(r.children), were = kids.map(rect);
        var pins = [];
        if (pad) {
          var colours = edge(r, b, z, item);
          if (!colours) return false;
          // Pinned to the row's corner (a close button), they come along.
          under(z).forEach(function (e) {
            if (!within(e, r)) return;
            for (var pin = null; e !== r; e = up(e)) if (getComputedStyle(e).position === 'absolute' && rect(e).left >= over) pin = e;
            if (pin && !pins.some(function (p) { return p.e === pin; })) pins.push({ e: pin, on: touching(pin, z) });
          });
          hold(r, { paddingRight: (parseFloat(s.paddingRight) || 0) + over + 'px', width: width - (s.boxSizing === 'border-box' ? 0 : over) + 'px' });
          // What was in the row may have been its colour.
          var now = edge(r, b, z), gone = colours.filter(function (c, i) { return c && c !== now[i]; })[0];
          if (gone) hold(r, { backgroundColor: gone });
          pins = pins.filter(function (p) {
            if (!meets(rect(p.e), z)) return false;
            hold(p.e, { translate: -over + 'px' }, true);
            return true;
          });
        } else hold(r, { width: width - over + 'px', minWidth: '0px' });
        var c = rect(r);
        if (Math.abs(c.height - b.height) < 3 && Math.abs(c.left - b.left) < 1 && r.scrollWidth <= r.clientWidth + 2
            && !kids.some(function (k, i) { var n = rect(k); return n.height > were[i].height + 3 || n.left < Math.min(were[i].left, b.left) - 1; })
            // More colours than one: its rows have their own.
            && (!gone || edge(r, b, z).every(function (c, i) { return !colours[i] || c === colours[i]; }))
            && !under(z).some(function (e) { return within(e, r); })
            && !pins.some(function (p) { return touching(p.e, z).some(function (e) { return p.on.indexOf(e) < 0; }); })) {
          held[first].tall = c.height;
          if (pad) for (; r && rect(r).height <= 200 * z.k; r = up(r)) line(r, z);
          return true;
        }
        held.splice(first).forEach(function (h) { h.a.cancel(); });
        return false;
      }
      // A line along a header's edge ends with it, where it would run into
      // the camera: drawn as far as that, in place of the border.
      function line(r, z) {
        var s = getComputedStyle(r), b = rect(r);
        if (b.right <= z.end || s.backgroundImage !== 'none') return;
        ['Bottom', 'Top'].some(function (side) {
          var thick = parseFloat(s['border' + side + 'Width']), y = side === 'Top' ? b.top : b.bottom - thick, colour = s['border' + side + 'Color'];
          if (!thick || y + thick <= z.top || y >= z.bottom) return false;
          var style = { backgroundImage: 'linear-gradient(' + colour + ',' + colour + ')', backgroundSize: z.end - b.left + 'px ' + thick + 'px',
            backgroundPosition: side === 'Top' ? '0 0' : '0 100%', backgroundRepeat: 'no-repeat', backgroundOrigin: 'border-box' };
          style['border' + side + 'Color'] = 'transparent';
          hold(r, style);
          // What shows where it was is the header, not a notch in it.
          if (ground(r, y + thick / 2, z) !== ground(r, side === 'Top' ? y + thick + 2 : y - 2, z)) held.pop().a.cancel();
          return true;
        });
      }
      // A row with no room to spare: a small thing alone, and those it would
      // meet along with it, to where there is nothing.
      function step(item, z) {
        var by = rect(item).right - z.end, set = [item];
        for (var i = 0; i < set.length; i++) {
          var b = rect(set[i]);
          if (i > 5 || !small(b, z) || b.left - by < 4 || by <= 0) return false;
          whole(under({ left: b.left - by - 4, right: b.left, top: b.top, bottom: b.bottom, page: z.page, k: z.k }, set[i])).forEach(function (e) {
            if (!set.some(function (o) { return within(e, o); })) set.push(e);
          });
        }
        // Words in a line can't be moved, only given room.
        whole(set).forEach(function (e) {
          var s = getComputedStyle(e);
          if (s.display === 'inline' && !/^(img|svg|canvas)$/.test(e.localName))
            hold(e, { marginLeft: (parseFloat(s.marginLeft) || 0) - by + 'px', marginRight: (parseFloat(s.marginRight) || 0) + by + 'px' });
          else hold(e, { translate: -by + 'px' }, true);
        });
        return true;
      }
      // Without those inside another.
      function whole(list) {
        return list.filter(function (e) { return !list.some(function (o) { return o !== e && within(e, o); }); });
      }

      function look() {
        clearTimeout(timer); timer = 0;
        var t = performance.now();
        letGo(function (h) { return !h.e.isConnected || full(); });
        if (spot && document.body && !full()) tidy(area());
        ran = performance.now(); cost = ran - t;
      }
      function tidy(z) {
        if (!z) return;
        // Another width (unfolded, a preview grown into a page): all anew.
        var now = z.page + ' ' + z.k.toFixed(2);
        if (now !== laid) letGo();
        laid = now;
        // Laid out anew (a stylesheet is in, the page is all there): from the
        // start again, all before it is next drawn.
        if (fresh) letGo(function (h) { return resting(h.e); });
        fresh = false;
        // Grown or shrunk since: anew, it may be more than a header now.
        var other = held.filter(function (h) { return h.tall && Math.abs(rect(h.e).height - h.tall) > 3 && resting(h.e); });
        if (other.length) letGo(function (h) { return other.some(function (o) { return within(h.e, o.e); }); });
        sweep(z);
        // A bar further down that will stick under the camera once the page
        // is scrolled ends short of it from the start: it never jumps.
        if (atTop()) for (var y = z.bottom; y < 240 * z.k; y += 12 * z.k)
          document.elementsFromPoint(z.page / 2, y).forEach(function (e) { if (getComputedStyle(e).position === 'sticky') bars.add(e); });
        bars.forEach(function (e) {
          var b = rect(e), by = b.top - parseFloat(getComputedStyle(e).top);
          if (!e.isConnected) bars.delete(e);
          // The camera, as far from the bar as it will be then.
          else if (by > 0 && b.height < 120 * z.k && b.bottom + z.bottom < innerHeight)
            sweep({ left: z.left, right: z.right, top: z.top + by, bottom: z.bottom + by, end: z.end, page: z.page, k: z.k }, e);
        });
      }
      function sweep(z, bar) {
        var stuck = new Set(), again = new Set();
        for (var n = 0; n < 8; n++) {
          // The one at the end of its row first: the others come with it.
          var item = whole(under(z)).filter(function (e) { return !stuck.has(e) && (bar ? within(e, bar) : resting(e)); })
            .sort(function (a, b) { return rect(b).right - rect(a).right; })[0];
          if (!item) return;
          // New in a row that is short already: that row anew, with it.
          var rows = held.filter(function (h) { return !again.has(h.e) && within(item, h.e); });
          if (rows.length) {
            rows.forEach(function (h) { again.add(h.e); });
            letGo(function (h) { return rows.some(function (o) { return within(h.e, o.e); }); });
          // What was in the way of another has moved: that one again.
          } else if (clear(item, z)) stuck.clear(); else stuck.add(item);
        }
      }

      // Never more than a small part of the page's time, nor long after.
      function soon() { if (spot && !timer) timer = setTimeout(look, Math.max(0, Math.min(1000, Math.max(250, cost * 20)) - (performance.now() - ran))); }
      function anew() { fresh = true; soon(); }
      // Right before the page is next drawn: the row is seen in its place,
      // not moving there. Until it's first drawn there are no frames to wait
      // for: at once, or a moment after the last time.
      function now(e) {
        if (e) fresh = true;
        if (asked || !spot) return;
        if (!performance.getEntriesByName('first-contentful-paint').length) {
          var wait = Math.max(16, cost * 2) - (performance.now() - ran);
          if (e && styled() || wait <= 0) look(); else if (!timer) timer = setTimeout(look, wait);
          return;
        }
        asked = true;
        requestAnimationFrame(function () { asked = false; look(); });
      }
      function styled() {
        return Array.prototype.every.call(document.querySelectorAll('link[rel=stylesheet]'), function (l) { return l.sheet || l.disabled; });
      }
      function changed() {
        if (document.readyState === 'complete') soon(); else now();
      }

      new MutationObserver(changed).observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'style', 'hidden', 'open'] });
      ['readystatechange', 'DOMContentLoaded', 'fullscreenchange', 'webkitfullscreenchange'].forEach(function (n) { document.addEventListener(n, now); });
      // A stylesheet is in: the page waits for those before it is drawn.
      document.addEventListener('load', function (e) { if (e.target.localName === 'link') now(e); }, true);
      addEventListener('load', anew);
      matchMedia('(prefers-color-scheme: dark)').addEventListener('change', anew);
      addEventListener('resize', function () { if (spot) look(); });
      // Back at the top, before it is seen there.
      addEventListener('scroll', function () {
        var was = high; high = atTop();
        if (spot && high && !was) look(); else soon();
      }, { passive: true, capture: true });
      ['transitionend', 'animationend'].forEach(function (n) { addEventListener(n, soon, true); });
      visualViewport.addEventListener('resize', soon);

      return function (next) {
        if (JSON.stringify(next) === JSON.stringify(spot)) return;
        letGo(); spot = next; look();
      };
    })())
    """#
}

#if compiler(>=6.4)
/// Asks iOS where the camera is, and says when that changes (folded, unfolded).
@available(iOS 27.1, *)
struct CameraWatch: UIViewRepresentable {
    let changed: (CameraRow.Spot?) -> Void

    final class Watcher: UIView {
        var changed: ((CameraRow.Spot?) -> Void)?

        /// Asked here, UIKit lays the view out again when they change.
        override func layoutSubviews() {
            super.layoutSubviews()
            let taken = reservedRegions(kind: .occlusion).map(\.frame)
            // The camera's own spot at the top corner, not the column iOS keeps
            // around it; with this much air a row ends where that column starts.
            let camera = taken.first { $0.width < 60 && $0.midX > bounds.width * 0.75 && $0.midY < bounds.height * 0.25 }
            let spot = camera.map { CameraRow.Spot(frame: $0.insetBy(dx: -6, dy: -6), width: bounds.width) }
            DispatchQueue.main.async { [weak self] in self?.changed?(spot) }
        }
    }

    func makeUIView(context: Context) -> Watcher {
        let view = Watcher()
        view.changed = changed
        return view
    }

    func updateUIView(_ view: Watcher, context: Context) { view.changed = changed }
}
#endif
