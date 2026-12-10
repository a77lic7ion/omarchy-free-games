import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Ui

// Panel half of the Free Games widget. The BarWidget owns the data; this panel
// renders it, grouped by source, and forwards the two option toggles.
Panel {
  id: root
  moduleName: "shaun.free-games"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // Brighter than Color.muted (#707880), which reads as dim on this theme.
  readonly property color secondary: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.82)

  readonly property var games: root.hostWidget ? root.hostWidget.games : []
  readonly property bool loading: root.hostWidget ? root.hostWidget.loading : false
  readonly property string error: root.hostWidget ? root.hostWidget.error : ""
  readonly property bool notifyNew: root.hostWidget ? root.hostWidget.notifyNew : true
  readonly property bool notifyClosing: root.hostWidget ? root.hostWidget.notifyClosing : true

  readonly property var epicNow: {
    var out = []
    for (var i = 0; i < games.length; i++)
      if (games[i].source === "epic" && games[i].state === "now") out.push(games[i])
    return out
  }
  readonly property var epicNext: {
    var out = []
    for (var i = 0; i < games.length; i++)
      if (games[i].source === "epic" && games[i].state === "upcoming") out.push(games[i])
    return out
  }
  readonly property var primeNow: {
    var out = []
    for (var i = 0; i < games.length; i++)
      if (games[i].source === "prime") out.push(games[i])
    return out
  }

  readonly property string statusText: {
    if (root.loading && root.games.length === 0) return "Fetching the store feeds…"
    if (root.error !== "") return root.error
    if (root.games.length === 0) return "Nothing free right now"
    return root.games.length + " title" + (root.games.length === 1 ? "" : "s")
      + " · " + (root.epicNow.length + root.primeNow.length) + " claimable now"
  }

  function open() {
    controller.show()
    if (root.hostWidget) root.hostWidget.refresh(true)
    Qt.callLater(function () { catcher.forceActiveFocus() })
  }
  function close() { controller.hide() }

  function toggleNotifyNew() {
    if (!root.hostWidget) return
    root.hostWidget.notifyNew = !root.hostWidget.notifyNew
    root.hostWidget.saveSettings()
  }
  function toggleClosing() {
    if (!root.hostWidget) return
    root.hostWidget.notifyClosing = !root.hostWidget.notifyClosing
    root.hostWidget.saveSettings()
  }
  function safeStoreUrl(url) {
    if (!url) return ""
    var s = String(url).trim()
    if (!/^https:\/\//i.test(s)) return ""
    var m = s.match(/^https:\/\/([^\/?#]+)/i)
    if (!m) return ""
    var host = m[1].toLowerCase()
    if (host.indexOf(":") >= 0 || host.indexOf("@") >= 0) return ""
    if (host !== "store.epicgames.com" && host !== "gaming.amazon.com" && host !== "luna.amazon.com") return ""
    return s
  }

  function openLink(url) {
    var safe = root.safeStoreUrl(url)
    if (!safe) return
    Quickshell.execDetached(["xdg-open", safe])
  }

  function imgSrc(p) {
    if (!p) return ""
    return String(p).indexOf("file://") === 0 ? String(p) : "file://" + String(p)
  }

  function fmtUtc(s) {
    var d = new Date(String(s || ""))
    if (isNaN(d.getTime())) return ""
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                  "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    var hh = Math.floor(d.getUTCHours() / 10) + "" + (d.getUTCHours() % 10)
    var mm = Math.floor(d.getUTCMinutes() / 10) + "" + (d.getUTCMinutes() % 10)
    return d.getUTCDate() + " " + months[d.getUTCMonth()] + ", " + hh + ":" + mm + " UTC"
  }

  function metaFor(g) {
    if (g.source === "epic") {
      if (g.state === "now") return "Free now · ends " + root.fmtUtc(g.end)
      return "Free from " + root.fmtUtc(g.start)
    }
    return "Free with Prime · claim by " + root.fmtUtc(g.end)
  }

  function actionFor(g) {
    if (g.source === "prime") return "Claim"
    return g.state === "now" ? "Store" : "Preview"
  }

  KeyboardPanel {
    id: popout
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: catcher
    contentWidth: popout.fittedContentWidth(Style.space(430))
    contentHeight: popout.fittedContentHeight(body.implicitHeight, Style.space(900))

    PanelKeyCatcher {
      id: catcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTextKey: function (t) {
        if (t === "r" || t === "R") { if (root.hostWidget) root.hostWidget.refresh(true) }
      }

      Column {
        id: body
        width: parent.width
        spacing: Style.spacing.panelGap

        // ------------------------------------------------------------ header
        Row {
          width: parent.width
          spacing: Style.spacing.rowGap

          Column {
            width: parent.width - refreshButton.width - parent.spacing
            spacing: Style.space(2)

            Text {
              text: "Free Games"
              color: Color.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              width: parent.width
              text: root.statusText
              color: root.secondary
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          Button {
            id: refreshButton
            anchors.verticalCenter: parent.verticalCenter
            text: "Refresh"
            iconText: "\uf021"
            iconSpinning: root.loading
            enabled: !root.loading
            foreground: Color.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            tooltipText: "Re-fetch both feeds (r)"
            onClicked: { if (root.hostWidget) root.hostWidget.refresh(true) }
          }
        }

        PanelSeparator { foreground: Color.foreground }

        // ------------------------------------------------------ Epic section
        Text {
          text: "EPIC GAMES STORE"
          color: Color.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        ListView {
          id: epicList
          width: parent.width
          implicitHeight: Math.min(Style.space(230),
            Math.max(Style.space(40), (root.epicNow.length + root.epicNext.length) * Style.space(74)))
          model: root.epicNow.concat(root.epicNext)
          spacing: Style.spacing.xs
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          delegate: Item {
            required property var modelData
            width: epicList.width
            implicitHeight: row.implicitHeight + Style.space(10)

            Row {
              id: row
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.sm

              Image {
                width: Style.space(56)
                height: Style.space(56)
                source: root.imgSrc(modelData.image)
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                layer.enabled: true

                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(12)
                  color: "transparent"
                  border.width: 1
                  border.color: Qt.rgba(1, 1, 1, 0.08)
                }
              }

              Column {
                width: parent.width - parent.spacing * 2 - Style.space(56) - actionButton.width
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  width: parent.width
                  text: modelData.title
                  textFormat: Text.PlainText
                  color: Color.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  text: root.metaFor(modelData)
                  color: modelData.state === "now" ? Color.foreground : root.secondary
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              Button {
                id: actionButton
                anchors.verticalCenter: parent.verticalCenter
                text: root.actionFor(modelData)
                enabled: !!modelData.url
                foreground: Color.foreground
                accent: Color.accent
                fontFamily: root.fontFamily
                onClicked: root.openLink(modelData.url)
              }
            }
          }
        }

        // ----------------------------------------------------- Prime section
        Text {
          text: "PRIME GAMING / LUNA"
          color: Color.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        ListView {
          id: primeList
          width: parent.width
          implicitHeight: Math.min(Style.space(380),
            Math.max(Style.space(40), root.primeNow.length * Style.space(74)))
          model: root.primeNow
          spacing: Style.spacing.xs
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          delegate: Item {
            required property var modelData
            width: primeList.width
            implicitHeight: prow.implicitHeight + Style.space(10)

            Row {
              id: prow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.sm

              Image {
                width: Style.space(56)
                height: Style.space(56)
                source: root.imgSrc(modelData.image)
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                layer.enabled: true

                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(12)
                  color: "transparent"
                  border.width: 1
                  border.color: Qt.rgba(1, 1, 1, 0.08)
                }
              }

              Column {
                width: parent.width - parent.spacing * 2 - Style.space(56) - paction.width
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  width: parent.width
                  text: modelData.title
                  textFormat: Text.PlainText
                  color: Color.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  text: root.metaFor(modelData)
                  color: Color.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              Button {
                id: paction
                anchors.verticalCenter: parent.verticalCenter
                text: "Claim"
                enabled: !!modelData.url
                foreground: Color.foreground
                accent: Color.accent
                fontFamily: root.fontFamily
                onClicked: root.openLink(modelData.url)
              }
            }
          }
        }

        PanelSeparator { foreground: Color.foreground }

        // --------------------------------------------------------- options
        Row {
          width: parent.width
          spacing: Style.spacing.sm

          Text {
            width: parent.width - notifyToggle.width - parent.spacing
            text: "Notify when a new title appears"
            color: Color.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            anchors.verticalCenter: parent.verticalCenter
          }

          Button {
            id: notifyToggle
            anchors.verticalCenter: parent.verticalCenter
            text: root.notifyNew ? "On" : "Off"
            foreground: Color.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            onClicked: root.toggleNotifyNew()
          }
        }

        Row {
          width: parent.width
          spacing: Style.spacing.sm

          Text {
            width: parent.width - closingToggle.width - parent.spacing
            text: "Warn before a claim window closes"
            color: Color.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            anchors.verticalCenter: parent.verticalCenter
          }

          Button {
            id: closingToggle
            anchors.verticalCenter: parent.verticalCenter
            text: root.notifyClosing ? "On" : "Off"
            foreground: Color.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            onClicked: root.toggleClosing()
          }
        }

        Text {
          width: parent.width
          text: "Region: South Africa. Public store feeds only — no account, no key. "
            + "Cover art is cached locally and nothing is uploaded."
          color: root.secondary
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
