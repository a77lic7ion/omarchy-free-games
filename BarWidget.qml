import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Owns the free-game list. The refresh script runs here (once, not per panel
// open) so the bar button, the panel and the notification watcher share one
// source of truth. The panel is loaded below and injected with `bar`/`anchorItem`.
BarWidget {
  id: root
  moduleName: "shaun.free-games"

  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace("file://", "")
  readonly property string refreshScript: pluginDir + "/scripts/refresh.sh"
  // Deliberately OUTSIDE the plugin directory: the shell hot-reloads plugin code
  // whenever a file under plugins/ changes, so writing settings there loops.
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/shaun.free-games"
  readonly property string settingsFile: stateDir + "/settings.json"
  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"

  property var games: []
  property bool loading: false
  property bool loaded: false
  property string error: ""
  property double lastRefresh: 0
  property bool notifyNew: true
  property bool notifyClosing: true
  property var seen: []
  property var warned: []
  property bool baselineSet: false
  property double nowTick: Date.now()

  readonly property int nowCount: {
    var n = 0
    for (var i = 0; i < games.length; i++) if (games[i].state === "now") n++
    return n
  }
  readonly property string tooltipText: {
    if (!root.loaded) return "Free Games — fetching…"
    if (root.games.length === 0) return "No free games found right now"
    return root.games.length + " free game" + (root.games.length === 1 ? "" : "s")
      + " · " + root.nowCount + " claimable now"
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }

  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
  }
  onBarChanged: injectPanel()

  function notify(headline, body) {
    Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-notification-send",
      "-g", "\uf0f3", headline, body])
  }

  // ---- settings -----------------------------------------------------------

  function applySettings(text) {
    try {
      var s = JSON.parse(String(text || "{}"))
      root.notifyNew = s.notifyNew !== false
      root.notifyClosing = s.notifyClosing !== false
      root.seen = Array.isArray(s.seen) ? s.seen : []
      root.warned = Array.isArray(s.warned) ? s.warned : []
      root.baselineSet = Array.isArray(s.seen)
    } catch (e) { }
  }

  function saveSettings() {
    var seen = []
    for (var i = 0; i < root.games.length; i++)
      seen.push(root.games[i].source + "|" + root.games[i].title)
    root.seen = seen

    var json = '{"notifyNew":' + (root.notifyNew ? "true" : "false")
      + ',"notifyClosing":' + (root.notifyClosing ? "true" : "false")
      + ',"seen":' + JSON.stringify(seen)
      + ',"warned":' + JSON.stringify(root.warned) + '}'
    Quickshell.execDetached(["sh", "-c",
      "mkdir -p \"$1\" && tmp=$(mktemp \"$1/.settings.XXXXXX\") && printf '%s' \"$2\" > \"$tmp\" && mv \"$tmp\" \"$3\"",
            "_", root.stateDir, json, root.settingsFile])
  }

  // ---- data ---------------------------------------------------------------

  function refresh(force) {
    if (refreshProc.running) return
    if (!force && root.lastRefresh > 0 && (Date.now() - root.lastRefresh) < 60000) return
    root.loading = true
    root.error = ""
    refreshProc.running = true
  }

  function applyResult(text) {
    var parsed = []
    try { parsed = JSON.parse(String(text || "[]")) } catch (e) { parsed = [] }
    if (!Array.isArray(parsed)) parsed = []

    root.games = parsed
    root.loaded = true
    root.loading = false
    root.lastRefresh = Date.now()
    root.error = parsed.length === 0 ? "No free games found right now" : ""

    // Baseline: the first successful fetch just records what already exists.
    if (!root.baselineSet) {
      root.baselineSet = true
      root.warned = []
      root.saveSettings()
      return
    }

    if (root.notifyNew) {
      for (var i = 0; i < parsed.length; i++) {
        var key = parsed[i].source + "|" + parsed[i].title
        if (root.seen.indexOf(key) === -1)
          root.notify("New free game", parsed[i].title + " is now listed")
      }
    }

    if (root.notifyClosing) {
      var soon = root.nowTick + 26 * 3600000
      for (var j = 0; j < parsed.length; j++) {
        var g = parsed[j]
        if (!g.end) continue
        var t = new Date(g.end).getTime()
        if (isNaN(t) || t < root.nowTick || t > soon) continue
        var wkey = g.source + "|" + g.title + "|" + g.end
        if (root.warned.indexOf(wkey) !== -1) continue
        root.warned.push(wkey)
        root.notify("Claim window closing", g.title + " — ends " + g.end)
      }
      if (root.warned.length > 80) root.warned = root.warned.slice(-40)
    }

    root.saveSettings()
  }

  Component.onCompleted: {
    root.nowTick = Date.now()
    root.refresh(true)
  }

  Process {
    id: refreshProc
    command: ["bash", root.refreshScript]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyResult(text)
    }
    onExited: function () { root.loading = false }
  }

  Process {
    id: settingsRead
    command: ["cat", root.settingsFile]
    running: true
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applySettings(text)
    }
  }

  // Hourly heartbeat. Refresh in the background so a new title can be noticed
  // even when the panel has not been opened.
  Timer {
    interval: 1800000
    running: true
    repeat: true
    onTriggered: {
      root.nowTick = Date.now()
      root.refresh(false)
    }
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf06b"
    slotSize: Style.bar.statusSlot
    fontSize: Style.font.caption
    active: root.nowCount > 0
    tooltipText: root.tooltipText
    onPressed: function (mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggle()
    }
  }
}
