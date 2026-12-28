import AppKit
import Foundation
import WebKit

struct EmbeddedPlayerState {
    let isActive: Bool
    let isPlaying: Bool
    let isAd: Bool
    let positionSec: Double
    let durationSec: Double
    let ended: Bool
}

final class YouTubePlayerEngine: NSObject, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    var onStateUpdate: ((EmbeddedPlayerState) -> Void)?
    var onAuthStateChanged: ((Bool) -> Void)?
    var onHistorySynced: (([YTMTrack], [YTMTrack]) -> Void)?

    private(set) var webView: WKWebView!
    private var hostWindow: NSWindow!
    private(set) var currentTrack: YTMTrack?
    private(set) var isLoaded = false
    private(set) var isCurrentlyPlaying = false
    private(set) var isSignedIn = false
    private var isFlipSleeping = false

    private var signInWindow: NSWindow?
    private var syncWebView: WKWebView?
    private var lastEndedVideoId: String?

    private static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let historyFetchJS = """
    (async function() {
      function getCookie(name) {
        const parts = ('; ' + document.cookie).split('; ' + name + '=');
        return parts.length >= 2 ? parts.pop().split(';').shift() : null;
      }
      async function sha1Hex(str) {
        const buf = new TextEncoder().encode(str);
        const hash = await crypto.subtle.digest('SHA-1', buf);
        return Array.from(new Uint8Array(hash)).map(b => b.toString(16).padStart(2, '0')).join('');
      }
      try {
        const sapisid = getCookie('SAPISID') || getCookie('__Secure-3PAPISID') || getCookie('__Secure-1PAPISID');
        if (!sapisid) {
          window.webkit.messageHandlers.ytplayer.postMessage({ type: 'historyError', reason: 'not_signed_in' });
          return;
        }
        const ts = Math.floor(Date.now() / 1000);
        const origin = 'https://music.youtube.com';
        const digest = await sha1Hex(ts + ' ' + sapisid + ' ' + origin);
        const auth = 'SAPISIDHASH ' + ts + '_' + digest;
        const clientVer = (window.ytcfg && window.ytcfg.get && window.ytcfg.get('INNERTUBE_CLIENT_VERSION')) || '1.20250101.01.00';

        async function browse(browseId) {
          const resp = await fetch('/youtubei/v1/browse?prettyPrint=false', {
            method: 'POST',
            credentials: 'include',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': auth,
              'X-Origin': origin,
              'X-Youtube-Client-Name': '67',
              'X-Youtube-Client-Version': clientVer
            },
            body: JSON.stringify({
              context: { client: { clientName: 'WEB_REMIX', clientVersion: clientVer, hl: 'en' } },
              browseId: browseId
            })
          });
          return await resp.text();
        }

        let txt = await browse('FEmusic_home');
        if (!txt || txt.indexOf('musicTwoRowItemRenderer') === -1) {
          txt = await browse('FEmusic_history');
        }
        window.webkit.messageHandlers.ytplayer.postMessage({ type: 'historyData', json: txt });
      } catch (e) {
        window.webkit.messageHandlers.ytplayer.postMessage({ type: 'historyError', reason: String(e) });
      }
    })();
    """

    override init() {
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []

        let hideVideoCSS = """
        (function() {
          const style = document.createElement('style');
          style.textContent = 'video, canvas, .html5-video-player, ytmusic-player { visibility: hidden !important; opacity: 0 !important; }';
          (document.head || document.documentElement).appendChild(style);
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: hideVideoCSS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )

        let bridgeJS = """
        (function() {
          if (window.__agyYTMInstalled) return;
          window.__agyYTMInstalled = true;
          window.__agyUserPaused = false;
          window.__agyLastQualityVid = '';

          function getVideo() {
            return document.querySelector('video.html5-main-video') || document.querySelector('video');
          }
          function getMP() {
            return document.querySelector('#movie_player');
          }

          function enforceAudioOnly(mp) {
            try {
              // 1. Prefer YouTube Music's native Song (audio-only) mode whenever a Song toggle exists
              const songBtn = document.querySelector('ytmusic-av-toggle .song-button[aria-pressed="false"], ytmusic-av-toggle tp-yt-paper-button.song-button');
              if (songBtn && songBtn.getAttribute('aria-pressed') === 'false') {
                songBtn.click();
              }
              // 2. For video-only uploads, force minimum video quality ('tiny' = 144p) — audio stays full quality on DASH!
              if (mp && mp.setPlaybackQualityRange) {
                const vid = (mp.getVideoData && mp.getVideoData().video_id) || '';
                const curQ = mp.getPlaybackQuality ? mp.getPlaybackQuality() : '';
                if (vid !== window.__agyLastQualityVid || (curQ && curQ !== 'tiny' && curQ !== 'unknown')) {
                  window.__agyLastQualityVid = vid;
                  const levels = mp.getAvailableQualityLevels ? mp.getAvailableQualityLevels() : [];
                  const lowest = levels.filter(function(x){ return x !== 'auto'; }).pop() || 'tiny';
                  mp.setPlaybackQualityRange(lowest, lowest);
                  if (mp.setPlaybackQuality) mp.setPlaybackQuality(lowest);
                }
              }
            } catch (_) {}
          }

          function ensureAudible(v, mp) {
            try {
              if (v) {
                if (v.muted) v.muted = false;
                if (v.volume < 0.99) v.volume = 1.0;
              }
              if (mp && mp.unMute && mp.isMuted && mp.isMuted()) mp.unMute();
              if (mp && mp.setVolume) mp.setVolume(100);
            } catch (_) {}
          }

          window.__agyUiAsleep = false;
          let tickTimer = null;
          let hookedVideo = null;

          function syncTickTimer(v) {
            const shouldTick = !window.__agyUiAsleep && v && !v.paused && !v.ended;
            if (shouldTick && !tickTimer) {
              tickTimer = setInterval(postState, 1000);
            } else if (!shouldTick && tickTimer) {
              clearInterval(tickTimer);
              tickTimer = null;
            }
          }

          function hookVideoEvents(v) {
            if (!v || v === hookedVideo) return;
            hookedVideo = v;
            ['play', 'playing', 'pause', 'ended', 'seeked', 'durationchange', 'loadedmetadata'].forEach(function(evt) {
              v.addEventListener(evt, function() {
                syncTickTimer(v);
                postState();
              });
            });
          }

          window.__agySetSleep = function(asleep) {
            window.__agyUiAsleep = !!asleep;
            const v = getVideo();
            syncTickTimer(v);
            if (!asleep) postState();
          };

          function postState() {
            const v = getVideo();
            const mp = getMP();
            const isAd = !!document.querySelector('.ad-showing');
            if (!v) return;
            hookVideoEvents(v);
            enforceAudioOnly(mp);

            if (!window.__agyUserPaused) {
              ensureAudible(v, mp);
              if (v.paused && !v.ended && v.readyState >= 2 && v.currentTime < 2.0) {
                try { if (mp && mp.playVideo) mp.playVideo(); } catch (_) {}
                v.play().catch(function(){});
              }
            }

            syncTickTimer(v);

            // When UI is flipped asleep, only emit on ended/pause/play transitions so Up Next still auto-advances at 0% UI cost
            if (window.__agyUiAsleep && !v.ended) return;

            try {
              window.webkit.messageHandlers.ytplayer.postMessage({
                type: 'state',
                playing: !v.paused && !v.ended,
                isAd: isAd,
                positionSec: isFinite(v.currentTime) ? v.currentTime : 0,
                durationSec: isFinite(v.duration) ? v.duration : 0,
                ended: !!v.ended && !isAd
              });
            } catch (_) {}
          }

          window.__agyLoadVideo = function(vid) {
            const mp = getMP();
            const v = getVideo();
            if (mp && mp.loadVideoById) {
              window.__agyUserPaused = false;
              window.__agyLastQualityVid = '';
              ensureAudible(v, mp);
              mp.loadVideoById({ videoId: vid, suggestedQuality: 'tiny' });
              enforceAudioOnly(mp);
              setTimeout(postState, 220);
              return true;
            }
            return false;
          };

          window.__agyTogglePlay = function() {
            const v = getVideo();
            const mp = getMP();
            if (!v) return;
            if (v.paused) {
              window.__agyUserPaused = false;
              ensureAudible(v, mp);
              v.play().catch(function(){});
              try { if (mp && mp.playVideo) mp.playVideo(); } catch (_) {}
            } else {
              window.__agyUserPaused = true;
              v.pause();
              try { if (mp && mp.pauseVideo) mp.pauseVideo(); } catch (_) {}
            }
            postState();
          };

          window.__agySeekFraction = function(frac) {
            const v = getVideo();
            const mp = getMP();
            if (!v || !isFinite(v.duration) || v.duration <= 0) return;
            const target = Math.max(0, Math.min(v.duration - 0.25, frac * v.duration));
            try { if (mp && mp.seekTo) mp.seekTo(target, true); } catch (_) {}
            v.currentTime = target;
            setTimeout(postState, 120);
          };

          window.__agyPause = function() {
            const v = getVideo();
            const mp = getMP();
            if (!v) return;
            window.__agyUserPaused = true;
            try { if (mp && mp.pauseVideo) mp.pauseVideo(); } catch (_) {}
            v.pause();
            setTimeout(postState, 120);
          };

          // One-time bootstrap observer to hook <video> as soon as YouTube Music mounts it, then zero idle polling!
          const bootObs = new MutationObserver(function() {
            const v = getVideo();
            if (v) {
              hookVideoEvents(v);
              postState();
            }
          });
          bootObs.observe(document.documentElement, { childList: true, subtree: true });
          setTimeout(postState, 600);
          setTimeout(postState, 1600);
        })();
        """

        let script = WKUserScript(source: bridgeJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(script)
        config.userContentController.add(self, name: "ytplayer")

        // Dedicated tiny invisible backing window (320x200) with video layers hidden from GPU compositing
        let backingRect = NSRect(x: 624, y: 500, width: 320, height: 200)
        hostWindow = NSWindow(
            contentRect: backingRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.isOpaque = false
        hostWindow.backgroundColor = .clear
        hostWindow.alphaValue = 0.005
        hostWindow.hasShadow = false
        hostWindow.ignoresMouseEvents = true
        hostWindow.isReleasedWhenClosed = false
        hostWindow.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
        hostWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        webView = WKWebView(frame: NSRect(origin: .zero, size: backingRect.size), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.customUserAgent = Self.safariUA
        webView.navigationDelegate = self
        hostWindow.contentView = webView
    }

    // MARK: - Auth Check & Account History Sync

    func checkAuthAndSyncIfSignedIn() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self else { return }
            let signedIn = cookies.contains { c in
                c.domain.contains("youtube.com") &&
                (c.name == "SAPISID" || c.name == "__Secure-3PAPISID" || c.name == "__Secure-1PAPISID") &&
                !c.value.isEmpty
            }
            DispatchQueue.main.async {
                self.isSignedIn = signedIn
                self.onAuthStateChanged?(signedIn)
                if signedIn {
                    self.syncAccountHistory()
                }
            }
        }
    }

    func syncAccountHistory() {
        if isLoaded, let host = webView.url?.host, host.contains("music.youtube.com") {
            webView.evaluateJavaScript(Self.historyFetchJS, completionHandler: nil)
            return
        }

        teardownSyncWebView()
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.userContentController.add(self, name: "ytplayer")

        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 10, height: 10), configuration: cfg)
        wv.customUserAgent = Self.safariUA
        wv.navigationDelegate = self
        syncWebView = wv
        if let url = URL(string: "https://music.youtube.com") {
            wv.load(URLRequest(url: url))
        }
    }

    private func teardownSyncWebView() {
        if let wv = syncWebView {
            wv.stopLoading()
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "ytplayer")
            wv.navigationDelegate = nil
            syncWebView = nil
        }
    }

    // MARK: - Playback Controls

    func play(track: YTMTrack) {
        currentTrack = track
        let wasLoaded = isLoaded
        isLoaded = true
        isCurrentlyPlaying = true
        lastEndedVideoId = nil

        if !hostWindow.isVisible {
            hostWindow.orderBack(nil)
        }

        // Fast SPA path (~0.6s): if music.youtube.com is already warm, switch tracks via
        // #movie_player.loadVideoById() with ZERO page reload!
        let safeId = track.videoId.replacingOccurrences(of: "'", with: "")
        if wasLoaded, let host = webView.url?.host, host.contains("music.youtube.com") {
            webView.evaluateJavaScript("window.__agyLoadVideo && window.__agyLoadVideo('\(safeId)')") { [weak self] res, err in
                if err != nil || (res as? Bool) != true {
                    if let url = URL(string: "https://music.youtube.com/watch?v=\(safeId)") {
                        self?.webView.load(URLRequest(url: url))
                    }
                }
            }
            return
        }

        if let url = URL(string: "https://music.youtube.com/watch?v=\(safeId)") {
            webView.load(URLRequest(url: url))
        }
    }

    func togglePlayPause() {
        guard isLoaded else { return }
        webView.evaluateJavaScript("window.__agyTogglePlay && window.__agyTogglePlay()", completionHandler: nil)
    }

    func pause() {
        guard isLoaded else { return }
        webView.evaluateJavaScript("window.__agyPause && window.__agyPause()", completionHandler: nil)
    }

    func seek(fraction: Double) {
        guard isLoaded else { return }
        let clamped = min(max(fraction, 0.0), 1.0)
        webView.evaluateJavaScript("window.__agySeekFraction && window.__agySeekFraction(\(clamped))", completionHandler: nil)
    }

    func stopAndUnload() {
        isLoaded = false
        isCurrentlyPlaying = false
        currentTrack = nil
        lastEndedVideoId = nil
        webView.loadHTMLString("", baseURL: nil)
        hostWindow.orderOut(nil)
    }

    /// Option+W smart sleep:
    /// - If music IS playing: keep audio playing uninterrupted (with UI progress ticks silenced).
    /// - If NO music is playing: unload the hidden WebView completely for 0.00% CPU & 0 RAM overhead.
    func setFlipSleeping(_ sleeping: Bool) {
        isFlipSleeping = sleeping
        guard isLoaded else { return }
        if sleeping {
            if !isCurrentlyPlaying {
                stopAndUnload()
            } else {
                webView.evaluateJavaScript("window.__agySetSleep && window.__agySetSleep(true)", completionHandler: nil)
            }
        } else {
            webView.evaluateJavaScript("window.__agySetSleep && window.__agySetSleep(false)", completionHandler: nil)
        }
    }

    func openSignInWindow() {
        if let existing = signInWindow, existing.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let authWeb = WKWebView(frame: NSRect(x: 0, y: 0, width: 920, height: 680), configuration: cfg)
        authWeb.customUserAgent = Self.safariUA
        authWeb.autoresizingMask = [.width, .height]
        if let url = URL(string: "https://music.youtube.com") {
            authWeb.load(URLRequest(url: url))
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 680),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "YouTube Music — Sign In (Close window when done)"
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = authWeb
        signInWindow = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === signInWindow {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.checkAuthAndSyncIfSignedIn()
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === syncWebView, let host = webView.url?.host, host.contains("music.youtube.com") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak webView] in
                guard let self = self, let wv = webView, wv === self.syncWebView else { return }
                wv.evaluateJavaScript(Self.historyFetchJS, completionHandler: nil)
            }
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "ytplayer",
              let dict = message.body as? [String: Any] else { return }

        let msgType = (dict["type"] as? String) ?? "state"

        if msgType == "historyData" {
            teardownSyncWebView()
            if let jsonStr = dict["json"] as? String,
               let data = jsonStr.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let shelves = YouTubeMusicService.parseHomeShelves(root)
                if !shelves.listenAgain.isEmpty || !shelves.quickPicks.isEmpty {
                    onHistorySynced?(shelves.listenAgain, shelves.quickPicks)
                }
            }
            return
        }

        if msgType == "historyError" {
            teardownSyncWebView()
            return
        }

        guard isLoaded else { return }
        let playing = (dict["playing"] as? Bool) ?? false
        isCurrentlyPlaying = playing
        let isAd = (dict["isAd"] as? Bool) ?? false
        let pos = (dict["positionSec"] as? Double) ?? 0
        let dur = (dict["durationSec"] as? Double) ?? 0
        let rawEnded = (dict["ended"] as? Bool) ?? false

        var triggerEnded = false
        if rawEnded, let vid = currentTrack?.videoId, lastEndedVideoId != vid {
            lastEndedVideoId = vid
            triggerEnded = true
        }

        let st = EmbeddedPlayerState(
            isActive: true,
            isPlaying: playing,
            isAd: isAd,
            positionSec: pos,
            durationSec: dur,
            ended: triggerEnded
        )
        onStateUpdate?(st)
    }
}
