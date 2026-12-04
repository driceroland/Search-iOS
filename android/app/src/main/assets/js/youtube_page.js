(function () {
  'use strict';
  if (["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com"].indexOf(location.hostname) < 0) return;
  // Taken now, before the page runs: what the page puts in their
  // place later is never what this calls.
  var apply = Reflect.apply, owns = Object.prototype.hasOwnProperty,
      define = Object.defineProperty, isArray = Array.isArray;
  var ads = ['adPlacements', 'adSlots', 'playerAds', 'adBreakHeartbeatParams'];
  var marks = ['responseContext', 'playabilityStatus', 'streamingData', 'videoDetails'];
  function plain(o) { return o !== null && typeof o === 'object' && !isArray(o); }
  function youtubes(o) {
    for (var i = 0; i < marks.length; i++) if (apply(owns, o, [marks[i]])) return true;
    return false;
  }
  // Whether it took anything out.
  function strip(o) {
    if (!plain(o) || !youtubes(o)) return false;
    var cut = false;
    for (var i = 0; i < ads.length; i++) if (apply(owns, o, [ads[i]])) { delete o[ads[i]]; cut = true; }
    return cut;
  }
  // The wall, written over an answer that said OK: the answer keeps
  // its status and its video. Any other status is taken as written.
  var wall = 'bkaEnforcementMessageViewModel';
  function walled(v) {
    return plain(v) && plain(v.errorScreen) && apply(owns, v.errorScreen, ['enforcementMessageViewModel']);
  }
  function hold(o) {
    var aux = o.auxiliaryUi, shown = plain(aux) && plain(aux.messageRenderers) && aux.messageRenderers;
    if (!shown || !apply(owns, shown, [wall]) || !apply(owns, o, ['playabilityStatus'])) return;
    var status = o.playabilityStatus, details = o.videoDetails, refused = false;
    define(o, 'playabilityStatus', {
      get: function () { return status; },
      set: function (v) { if (walled(v)) refused = true; else status = v; },
      enumerable: true, configurable: true
    });
    define(o, 'videoDetails', {
      get: function () { return details; },
      set: function (v) { if (v !== undefined || !refused) details = v; },
      enumerable: true, configurable: true
    });
  }
  // The video an answer is for, if it says; never a live one, whose
  // start a reload would move.
  function videoOf(o) {
    var d = plain(o) && o.videoDetails;
    if (!plain(d) || d.isLive === true || d.isLiveContent === true) return null;
    return typeof d.videoId === 'string' ? d.videoId : null;
  }
  function one(o) {
    if (!plain(o)) return;
    var cut = strip(o), id = videoOf(o);
    if (youtubes(o)) hold(o);
    if (apply(owns, o, ['playerResponse']) && plain(o.playerResponse)) {
      if (strip(o.playerResponse)) cut = true;
      id = id || videoOf(o.playerResponse);
      if (youtubes(o.playerResponse)) hold(o.playerResponse);
    }
    if (cut && id) later(id);
  }
  // Whatever happens in here, the page gets back what it asked for.
  function prune(value) {
    try {
      if (isArray(value)) {
        for (var i = 0; i < value.length && i < 8; i++) one(value[i]);
      } else {
        one(value);
      }
    } catch (e) {}
    return value;
  }
  try {
    var parse = JSON.parse;
    if (typeof parse === 'function') {
      define(JSON, 'parse', {
        value: ({ parse(text, reviver) { return prune(apply(parse, JSON, arguments)); } }).parse,
        writable: true, enumerable: false, configurable: true
      });
    }
  } catch (e) {}
  try {
    var json = typeof Response === 'function' && Response.prototype.json;
    var then = Promise.prototype.then;
    if (typeof json === 'function') {
      define(Response.prototype, 'json', {
        value: ({ json() { return apply(then, apply(json, this, []), [prune]); } }).json,
        writable: true, enumerable: true, configurable: true
      });
    }
  } catch (e) {}
  // The ad id and the ad reports Shield blocks, answered here with
  // an empty 200 instead of failing: YouTube counts a failure as a
  // blocker. Nothing is sent.
  var tested = /^https?:\/\/(?:googleads\.g\.doubleclick\.net\/pagead\/id|(?:[^\/]+\.)?youtube\.com(?:\/api\/stats\/ads|\/pagead\/|\/ptracking|\/api\/stats\/qoe\?.*adformat=))/;
  function answered(u) {
    try { return tested.test(String(new URL(u, location.href))); } catch (e) { return false; }
  }
  try {
    var fetch = window.fetch;
    if (typeof fetch === 'function') {
      window.fetch = ({ fetch(input, init) {
        var u = typeof input === 'string' || input instanceof URL ? input : input && input.url;
        if (u && answered(u)) return Promise.resolve(new Response('', { status: 200, statusText: 'OK' }));
        return apply(fetch, this, arguments);
      } }).fetch;
    }
  } catch (e) {}
  try {
    var X = XMLHttpRequest.prototype, open = X.open, send = X.send, asked = new WeakMap();
    X.open = ({ open(method, u) {
      if (answered(u)) asked.set(this, String(new URL(u, location.href))); else asked.delete(this);
      return apply(open, this, arguments);
    } }).open;
    X.send = ({ send() {
      var u = asked.get(this);
      if (!u) return apply(send, this, arguments);
      var request = this;
      define(request, 'readyState', { value: 4 });
      define(request, 'status', { value: 200 });
      define(request, 'statusText', { value: 'OK' });
      define(request, 'responseText', { value: '' });
      define(request, 'response', { value: '' });
      define(request, 'responseURL', { value: u });
      setTimeout(function () {
        request.dispatchEvent(new Event('readystatechange'));
        request.dispatchEvent(new ProgressEvent('load'));
        request.dispatchEvent(new ProgressEvent('loadend'));
      }, 0);
    } }).send;
  } catch (e) {}
  try {
    var beacon = navigator.sendBeacon;
    if (typeof beacon === 'function') {
      navigator.sendBeacon = ({ sendBeacon(u) {
        return answered(u) ? true : apply(beacon, this, arguments);
      } }).sendBeacon;
    }
  } catch (e) {}
  // YouTube's player can be told, by an experiment flag, to count
  // a pre-roll the server streams (SABR) as a blocker when the
  // player's data has no pre-roll in its schedule — which is what
  // taking the schedule out above leaves (b485e332 base.js: the
  // m.p_ check under html5_enable_t1_enf_on_sabr). The flag is
  // turned off where YouTube's own config holds it, so the player
  // skips that check rather than failing it. Nothing else in the
  // config is touched.
  var sabr = 'html5_enable_t1_enf_on_sabr';
  function quiet(d) {
    try {
      var configs = plain(d) && d.WEB_PLAYER_CONTEXT_CONFIGS;
      if (plain(configs)) {
        for (var k in configs) {
          var c = configs[k];
          if (plain(c) && typeof c.serializedExperimentFlags === 'string' && c.serializedExperimentFlags.indexOf(sabr + '=true') >= 0)
            c.serializedExperimentFlags = c.serializedExperimentFlags.split(sabr + '=true').join(sabr + '=false');
        }
      }
      var flags = plain(d) && d.EXPERIMENT_FLAGS;
      if (plain(flags) && flags[sabr] === true) flags[sabr] = false;
    } catch (e) {}
  }
  // The page's `var ytcfg = {d, get, set}` goes through this setter;
  // its set() is wrapped so each value set is looked at once set.
  try {
    if (!apply(owns, window, ['ytcfg'])) {
      var cfg;
      define(window, 'ytcfg', {
        get: function () { return cfg; },
        set: function (value) {
          cfg = value;
          try {
            if (plain(value) && typeof value.set === 'function' && typeof value.d === 'function') {
              var set = value.set, d = value.d;
              value.set = ({ set() {
                var result = apply(set, this, arguments);
                try { quiet(apply(d, value, [])); } catch (e) {}
                return result;
              } }).set;
            }
          } catch (e) {}
        },
        enumerable: true, configurable: true
      });
    }
  } catch (e) {}
  // The first page's data is a script's `var ytInitial… = {…}`: a
  // setter already there is what that assignment goes through.
  var cutFirst = false;
  ['ytInitialPlayerResponse', 'ytInitialData'].forEach(function (name) {
    try {
      if (apply(owns, window, [name])) return;
      var held;
      define(window, name, {
        get: function () { return held; },
        set: function (value) {
          if (name === 'ytInitialPlayerResponse') {
            try { if (strip(value)) cutFirst = true; } catch (e) {}
          }
          held = prune(value);
        },
        enumerable: true, configurable: true
      });
    } catch (e) {}
  });
  // A watch page's video, held at 0:00 for its missing pre-roll,
  // started again by the player itself: once per video, and not
  // again for a minute (when, and which video, it last was).
  var kicked = Object.create(null), watching = Object.create(null);
  function kickedLately(id) { return kicked[id] && Date.now() - kicked[id] < 60000; }
  function seconds(t) {
    if (!t) return 0;
    if (/^\d+$/.test(t)) return +t;
    var m = /^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$/.exec(t);
    return m ? (+(m[1] || 0)) * 3600 + (+(m[2] || 0)) * 60 + (+(m[3] || 0)) : 0;
  }
  try {
    document.addEventListener('DOMContentLoaded', function () {
      try {
        if (!cutFirst || location.pathname !== '/watch' || location.hostname.indexOf('music.') === 0) return;
        var query = new URLSearchParams(location.search), id = query.get('v');
        if (!id || query.get('list')) return;
        var at = seconds(query.get('t') || query.get('start')), href = location.href;
        var until = Date.now() + 10000;
        (function look() {
          if (location.href !== href || Date.now() > until || kickedLately(id)) return;
          var player = document.getElementById('movie_player');
          if (player && typeof player.loadVideoById === 'function') {
            // Already playing: nothing held.
            var video = player.querySelector('video');
            if (video && !video.paused && video.currentTime > 0) return;
            kicked[id] = Date.now();
            try { player.loadVideoById(id, at); } catch (e) {}
            return;
          }
          setTimeout(look, 100);
        })();
      } catch (e) {}
    }, { once: true });
  } catch (e) {}
  // The videos opened inside the page after the first: a video
  // clicked in the results, beside a video or on the home page. The
  // player asks /youtubei/v1/player for it, and its pre-roll taken
  // out of that answer, the stream still holds the video for the
  // ad's length, 5 seconds to well past 20, black with a spinner
  // (idea 1487). Once the page is that video's watch page and the
  // player has it, a video still not playing is started again the
  // same way. Within 15 seconds of the answer, and a video started
  // again isn't for a minute: the player's own second answer for it
  // is left alone.
  function later(id) {
    if (kickedLately(id) || watching[id]) return;
    // Shorts and the next video fetched ahead never get a watch page.
    if (location.pathname.indexOf('/shorts') === 0) return;
    if (Object.keys(watching).length >= 3) return;
    watching[id] = true;
    var until = Date.now() + 15000, since = 0;
    (function look() {
      try {
        if (kickedLately(id) || Date.now() > until) { delete watching[id]; return; }
        var query = new URLSearchParams(location.search);
        var player = document.getElementById('movie_player');
        var data = player && typeof player.getVideoData === 'function' ? player.getVideoData() : null;
        if (location.pathname === '/watch' && query.get('v') === id && data && data.video_id === id
            && typeof player.loadVideoById === 'function') {
          if (query.get('list') || location.hostname.indexOf('music.') === 0) { delete watching[id]; return; }
          var video = player.querySelector('video');
          // Playing this video: nothing held.
          if (video && !video.paused && video.readyState >= 2 && video.currentTime > 0) { delete watching[id]; return; }
          // A video starts within a second of the player having it;
          // one held stays black for 5 or more. Only one still not
          // playing a second after the player has it is started again, at
          // the page's own t if it has one, else where YouTube
          // would start it.
          if (!since) since = Date.now();
          if (Date.now() - since >= 1000) {
            delete watching[id];
            kicked[id] = Date.now();
            var t = query.get('t') || query.get('start');
            if (t) player.loadVideoById(id, seconds(t)); else player.loadVideoById({ videoId: id });
            return;
          }
        }
      } catch (e) {}
      setTimeout(look, 100);
    })();
  }
})();
