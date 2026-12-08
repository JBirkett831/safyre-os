# SafNet (Safyre Browser) — design

Date: 2026-12-08. Name: **SafNet** (owner). Design approved by the owner 2026-12-08. Owner request: "make a browser that fully replaces firefox
thats stylized to match the operating system"; why: "a custom browser thats
private and has no tracking and fits the theme". Decisions quoted or marked
**(owner)** are the owner's; everything marked **(C)** is Claude's call, open
to correction.

## Why

Firefox looks out of place in a drop (its square toolbar is clipped by the
oval: tabs and buttons vanish at the edges, see
`~/meniscus/docs/screenshots/m2/live-firefox.png`) and it is Mozilla's
product, with its telemetry, studies and accounts to switch off. Safyre wants
its own browser that is private by default and shaped for the drop.

## Goals

- **Private, no tracking (owner).** Nothing leaves the browser on its own except
  fetching the blocklists. No telemetry, no accounts, no sync, no remote search
  suggestions.
- **Fits the theme (owner):** controls shaped for the oval, glass and beads like
  the rest of Safyre.
- **Replaces Firefox** for everyday browsing on the owner's MacBook Pro 13" M2
  (Fedora Asahi 45, aarch64, meniscus session): becomes the default browser.

## Non-goals

- Writing a web engine. The engine is WebKit (below).
- A password manager **(owner: option 2)**. Logins stay signed in through
  cookies; typing passwords, or a separate app like Bitwarden, is the owner's
  way.
- Importing anything from Firefox **(owner)**.
- Extensions/add-ons, sync, reader mode, PDF annotation, printing beyond
  WebKit's own print dialog **(C)**.
- Protected video (Widevine/Netflix): WebKitGTK can't, and it's shaky on Asahi
  anyway. Accepted cost of the engine choice.

## Anti-goals

- Anything that phones home: crash reporters, update pings, remote search
  suggestions, favicon services, safe-browsing lookups.
- Blocking that can't be turned off for a page that breaks.
- Controls cut off by the oval.

## Approaches considered

1. **WebKit engine, own Rust shell (chosen by owner).** GTK4 + WebKitGTK 6
   (`webkitgtk6.0` 2.54, in Fedora) with the `webkit6`/`gtk4` Rust crates.
   WebKit ships tracking prevention (ITP) and native compiled content blockers.
   Costs: some sites (e.g. Google Meet) less compatible than Chromium; no
   Widevine.
2. Chromium engine via QtWebEngine (installed). Best compatibility, but the
   interface would be QML (a new toolkit here) and blocking is a request
   interceptor we'd write ourselves.
3. Restyled, locked-down Firefox (prefs + uBlock Origin + userChrome.css).
   Cheapest and strongest blocking, but still Firefox underneath and its
   layout stays Firefox-shaped.

## Look and controls

Mockup: `docs/superpowers/mockups/2026-12-08-safyre-browser-look.html`
(option **B**, owner's pick).

```
        .-~~~~~~~~~~~~~~~~~~~~-.
     .'                          '.
    /        the page, edge        \
   |         to edge in the         |
   |         whole drop             |
    \  ( ‹  🔒 duckduckgo.com  ●12 › )  /
     '.      o  ●  o  o  +       .'
        '-.____________________.-'
              ↑ hover = "Gmail"
```

- **The page fills the whole drop (owner).** No toolbar above it.
- **One glass bar floats near the bottom (owner)**, centred, sized to stay
  inside the oval at its height: back ‹, lock, address, blocked count, ☆,
  forward ›. Glass = translucent white, blurred page behind, thin light edge,
  matching meniscus beads and the Settings pills.
- **Tabs are glass beads along the bottom curve under the bar (owner).**
  Hovering a bead shows the tab's name above it (owner), in the same style as
  meniscus's put-away-bead names.
- **Ctrl+H hides the tab beads; Ctrl+H again brings them back (owner).** The bar
  stays. The choice is remembered across restarts **(C)**. While hidden,
  Ctrl+Tab / Ctrl+1..9 still switch tabs **(C)**.
- Bar behaviour **(C)**: tucks away (slides down and fades) when scrolling down
  a page; comes back on scrolling up, pointer near the bottom of the drop,
  Ctrl+L, or a page load. While the bar is away the beads go with it.
- Tab beads **(C)**: click = switch; the current tab's bead is tinted; `+`
  bead = new tab; middle-click or a small × on hover = close. Each bead is
  tinted with the site icon's main colour so tabs can be told apart. Past ~12
  tabs the beads pack closer, then the row scrolls sideways (wheel over it).
  A loading tab's bead shimmers.
- Blocked count **(C)**: a small green dot + number of requests blocked on this
  page. Clicking it opens a glass list above the bar: what was blocked (by
  host), and "Allow this site" / "Block on this site again".
- ☆ **(C)** saves/removes a bookmark.
- **New tab page (C):** bookmarks as beads with names, laid out in the drop;
  the bar's address field focused.
- **Private window (C):** Ctrl+Shift+P; nothing from it is saved; its bar is
  tinted dark so it's always obvious.
- Find in page **(C)**: Ctrl+F turns the bar's address field into a find field
  (match count, ↑/↓, Esc to leave).
- Dark/light follows the system **(C)**.

## Keys (C)

Ctrl+T new tab · Ctrl+W close tab · Ctrl+Shift+T reopen closed tab · Ctrl+L
address · Ctrl+Tab / Ctrl+Shift+Tab next/previous · Ctrl+1..9 tab n · Ctrl+R /
F5 reload · Alt+←/→ back/forward · Ctrl+F find · Ctrl+D bookmark · Ctrl+H
hide/show beads **(owner)** · Ctrl+Shift+P private window · Ctrl+= / Ctrl+- /
Ctrl+0 zoom · F11 full screen (fills the drop, as meniscus does for apps) ·
Ctrl+Shift+Delete forget everything.

## Privacy

- **What's remembered (owner: option 2, "remembers logins, forgets tracking").**
  - Third-party cookies are refused outright; WebKit's ITP stays on **(C)**.
  - **A site = its registrable domain** (eTLD+1: `mail.google.com` and
    `accounts.google.com` are both `google.com`) **(C)**. Sign-ins that span
    domains (Google → YouTube) or use no password field (Sign in with
    Google/Apple, passkeys, emailed links) are kept by hand with "Keep me
    signed in here" **(C)**.
  - **Kept sites:** a site becomes kept automatically when a form with a password
    field is submitted on it (= you signed in), or by hand from the blocked-list
    panel ("Keep me signed in here"). Kept sites can be un-kept there too **(C)**.
  - **On close**, all website data (cookies, local storage, caches, IndexedDB)
    for every site that isn't kept is deleted via WebKit's website data manager.
    Kept sites keep theirs.
  - History and bookmarks stay on this machine (in
    `~/.local/share/safnet/`). **"Forget everything"** (Ctrl+Shift+Delete,
    and a button in the blocked-list panel's menu) clears history and all site
    data, kept sites included, after one confirm **(C)**.
- **Blocking (C):** EasyList + EasyPrivacy, always on, compiled into WebKit
  content filters (`WebKitUserContentFilterStore`). Converting the ABP lists to
  WebKit's JSON format: Brave's `adblock` crate has a `content-blocking`
  converter; or a small in-repo converter. Lists are fetched weekly over HTTPS
  from their official URLs (the only automatic network traffic); a copy is
  shipped in the package so it works offline from the first run. Per-site
  allow list: "Allow this site" turns off blocking **and** lets that site's
  pages use third-party cookies (for embedded sign-ins and payment boxes that
  break otherwise) **(C)**.
- **Search (C):** DuckDuckGo by default, changeable (DuckDuckGo, Startpage,
  Brave Search, or a custom URL with `%s`). Address suggestions come only from
  local history and bookmarks.
- No DNS prefetch, no link prefetch, no hyperlink auditing (`ping=`), WebRTC
  limited to not leaking local IPs where WebKit allows **(C)**.
- User agent: WebKit's default (not spoofed) **(C)**.

## Downloads (C, following the Files spec §6)

- Every download asks where to save through the system file chooser, which is
  Safyre Files' picker (suggesting Downloads, or Applications for installers).
  Safyre Files' glow then marks it as new. GTK4's file dialog goes through the
  portal; the builder confirms it picks up the Safyre portal under meniscus.
- While downloading, a small progress bead sits at the right end of the tab
  beads; clicking it lists downloads (open / show in Files / cancel).

## No Firefox import; default browser

- **Nothing is brought over from Firefox (owner):** no bookmarks, passwords,
  history or cookies. The browser starts clean.
- First run **(C)** asks once "Make SafNet your default browser?" and, on yes,
  registers for `http`, `https`, `text/html` (xdg-mime / `mimeapps.list`).
  Firefox stays installed; removing it is the owner's choice later.
- safyre-os packaging: once the owner is happy, Safyre's defaults can make it
  the default for new users. Not part of this build.

## Build (C, following the other Safyre apps)

- Repo `~/safnet` (local git; a public GitHub repo
  JBirkett831/safnet needs the owner's OK). Rust, `unsafe_code =
  "deny"` except where the bindings require it, app id `safnet`,
  desktop file, icon.
- Stack: `gtk4` + `webkit6` crates. The chrome (bar, beads, hover names,
  panels) is drawn by us in a GTK overlay above the `WebView`, using GTK's
  snapshot API (rounded clips, blur of a paintable of the web view for glass)
  or a `GLArea` with shaders shared in spirit with Settings. Builder's pick, as
  long as it looks like the mockup.
- Structure like the other apps: a pure state module (tabs, bar visibility,
  kept sites, blocking decisions, history queries) with unit tests; thin GTK
  glue. SQLite (`rusqlite`, bundled) for history/bookmarks.
- Packaging: `packages/safnet` in safyre-os, COPR like the others,
  `Requires: webkitgtk6.0`. Shipping (push, COPR) only with the owner's OK.

## meniscus: shape channel (owner: option 1)

meniscus rounds small drops toward a circle cut from the middle of the app
(`model/drop.rs` `roundness`, `inner_half`) and squares big ones toward a soft
rectangle (`exponent`). It scales the app's picture without telling the app.
So the browser can't work out its own outline; meniscus tells it.

- Built on the battery's motion channel (battery spec §6.2,
  `$XDG_RUNTIME_DIR/meniscus-motion.sock`, peer pid via `SO_PEERCRED`) **(C)**:
  the socket also serves windows whose app asks for shape (any app, not only
  gadgets: an app's own outline is no secret). A connecting client says which
  it wants; the battery's existing lines are unchanged.
- For each of the client's windows, a line whenever the visible outline
  changes, in the **app's own surface pixels** (what the app draws in), at most
  once per frame **(C)**:
  `shape <window number> <half width> <half height> <exponent>`: the visible
  part is the superellipse `|x/a|^n + |y/b|^n ≤ 1` centred on the surface
  (`a`,`b` from `inner_half`, `n` from `exponent`, scaled back from page to
  surface pixels).
- The browser places the bar and beads inside that outline at their height
  with a margin, and animates when it changes. **Without the channel** (another
  compositor, old meniscus) it lays out for the inscribed circle, so nothing is
  ever clipped **(C)**.
- meniscus change = version bump, tests, shipped with the browser on the
  owner's OK.

## Left to the builder

- Exactly how the bar and beads fit the outline (sizes, margins, how far up
  they move on small drops).
- How the blocked count is gathered (WebKit content filters don't report
  blocks; a web-process extension or comparing loaded resources against the
  rules are options). If it can't be done reliably, show a "blocking on" shield
  without a number rather than a wrong number.
- Detecting password-form submits (a user script posting a message to the
  app is the expected route).
- Blocklist conversion details and filter compile caching.

## Done means

- The owner can browse daily in it on the Mac: tabs, back/forward, address and
  search, bookmarks, downloads through the Safyre picker, find, zoom, full
  screen, private window.
- Trackers/ads blocked on common sites; nothing from non-kept sites survives a
  restart; kept sites stay signed in.
- The bar and beads never get clipped by the drop at any drop size the owner
  uses; Ctrl+H hides/shows the beads; hovering a bead names the tab.
- Unit tests for the state module pass; clippy clean.
