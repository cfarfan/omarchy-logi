import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "cfarfan.logi"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  property bool connected: false
  property string deviceName: ""
  property int batteryPct: -1
  property bool batteryCharging: false
  property int dpi: 0
  property bool smartshiftRatchet: true
  property bool hasSmartshift: false
  property bool hasDpi: false
  property bool hasHaptic: false
  property int hapticLevel: 0
  property string activeProfile: "default"
  property var profiles: ["default"]
  property bool refreshQueued: false

  function close() {
    popupOpen = false
  }

  function sanitize(text) {
    return String(text || "").replace(/[<>]/g, "")
  }

  function applyResponse(raw) {
    var trimmed = String(raw || "").trim()
    if (!trimmed) return
    try {
      var parsed = JSON.parse(trimmed)
      if (!parsed || !parsed.status) return
      var st = parsed.status
      root.connected = !!st.connected
      root.activeProfile = st.active_profile ? String(st.active_profile) : "default"
      root.profiles = Array.isArray(st.profiles) && st.profiles.length > 0 ? st.profiles : ["default"]

      if (st.device) {
        var dev = st.device
        root.deviceName = dev.name ? String(dev.name) : "Logitech"
        root.batteryPct = (dev.battery_pct !== null && dev.battery_pct !== undefined) ? Number(dev.battery_pct) : -1
        root.batteryCharging = !!dev.battery_charging
        root.dpi = (dev.dpi !== null && dev.dpi !== undefined) ? Number(dev.dpi) : 0
        root.hasDpi = !!dev.has_dpi
        root.hasSmartshift = !!dev.has_smartshift
        root.smartshiftRatchet = dev.smartshift_ratchet !== false
        root.hasHaptic = !!dev.has_haptic
        root.hapticLevel = (dev.haptic_level !== null && dev.haptic_level !== undefined) ? Number(dev.haptic_level) : 0
      } else {
        root.deviceName = ""
        root.batteryPct = -1
        root.batteryCharging = false
        root.dpi = 0
        root.hasDpi = false
        root.hasSmartshift = false
        root.hasHaptic = false
        root.hapticLevel = 0
      }
    } catch (e) {
      // Ignore transient parse errors while daemon starts
    }
  }

  function refresh() {
    if (statusProc.running) {
      refreshQueued = true
      return
    }
    statusProc.running = true
  }

  function runAction(args) {
    if (actionProc.running) return
    actionProc.command = ["omarchy-logi"].concat(args)
    actionProc.running = true
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Process {
    id: statusProc
    command: ["omarchy-logi", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyResponse(text)
    }
    onExited: function() {
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
  }

  Process {
    id: actionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyResponse(text)
    }
  }

  Timer {
    id: pollTimer
    interval: root.popupOpen ? 2500 : 15000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  readonly property string barLabel: {
    if (!root.connected) return "\u{F037D}"
    if (root.batteryPct >= 0) return "\u{F037D} " + Commons.I18n.formatNumber(root.batteryPct) + "%"
    return "\u{F037D}"
  }

  readonly property string tipText: {
    if (!root.connected) return strings.t("tooltip.disconnected")
    var pct = root.batteryPct >= 0 ? Commons.I18n.formatNumber(root.batteryPct) : "?"
    return strings.t("tooltip.connected")
      .arg(root.sanitize(root.deviceName))
      .arg(pct)
      .arg(root.sanitize(root.activeProfile))
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    active: root.connected && root.batteryPct >= 0 && root.batteryPct <= 15
    tooltipText: root.tipText
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refresh()
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refresh()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(280))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      // Header
      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.connected ? root.deviceName : strings.t("title.disconnected")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        visible: !root.connected
        width: parent.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: strings.t("subtitle.disconnected")
        color: Commons.Color.popups.textMuted || Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      // Battery row
      Row {
        visible: root.connected && root.batteryPct >= 0
        width: parent.width
        spacing: Style.space(8)

        Text {
          width: parent.width * 0.45
          textFormat: Text.PlainText
          text: strings.t("label.battery")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Text {
          width: parent.width * 0.55 - Style.space(8)
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: root.batteryCharging
            ? strings.t("value.charging").arg(Commons.I18n.formatNumber(root.batteryPct))
            : strings.t("value.percent").arg(Commons.I18n.formatNumber(root.batteryPct))
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }

      // Profile row
      Row {
        visible: root.connected
        width: parent.width
        spacing: Style.space(8)

        Text {
          width: parent.width * 0.45
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("label.profile")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          width: parent.width * 0.55 - Style.space(8)
          height: Style.space(26)
          radius: Style.cornerRadius
          color: profileArea.containsMouse ? Commons.Color.popups.accent : "transparent"
          border.width: 1
          border.color: Commons.Color.popups.border || Commons.Color.popups.text

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.activeProfile
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          MouseArea {
            id: profileArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              var list = root.profiles
              if (!list || list.length === 0) return
              var idx = list.indexOf(root.activeProfile)
              var next = list[(idx + 1) % list.length]
              root.runAction(["set-profile", next])
            }
          }
        }
      }

      // DPI row
      Row {
        visible: root.connected && root.hasDpi
        width: parent.width
        spacing: Style.space(6)

        Text {
          width: parent.width * 0.38
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("label.dpi")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          width: Style.space(28)
          height: Style.space(26)
          radius: Style.cornerRadius
          color: dpiDownArea.containsMouse ? Commons.Color.popups.accent : "transparent"
          border.width: 1
          border.color: Commons.Color.popups.border || Commons.Color.popups.text

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "−"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          MouseArea {
            id: dpiDownArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runAction(["step-dpi", "-200"])
          }
        }

        Text {
          width: parent.width * 0.62 - Style.space(68)
          anchors.verticalCenter: parent.verticalCenter
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: Commons.I18n.formatNumber(root.dpi)
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Rectangle {
          width: Style.space(28)
          height: Style.space(26)
          radius: Style.cornerRadius
          color: dpiUpArea.containsMouse ? Commons.Color.popups.accent : "transparent"
          border.width: 1
          border.color: Commons.Color.popups.border || Commons.Color.popups.text

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "+"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          MouseArea {
            id: dpiUpArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runAction(["step-dpi", "200"])
          }
        }
      }

      // SmartShift row
      Row {
        visible: root.connected && root.hasSmartshift
        width: parent.width
        spacing: Style.space(8)

        Text {
          width: parent.width * 0.45
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("label.smartshift")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          width: parent.width * 0.55 - Style.space(8)
          height: Style.space(26)
          radius: Style.cornerRadius
          color: ssArea.containsMouse ? Commons.Color.popups.accent : "transparent"
          border.width: 1
          border.color: Commons.Color.popups.border || Commons.Color.popups.text

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.smartshiftRatchet ? strings.t("value.ratchet") : strings.t("value.freespin")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          MouseArea {
            id: ssArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runAction(["toggle-smartshift"])
          }
        }
      }

      // Haptic row
      Row {
        visible: root.connected && root.hasHaptic
        width: parent.width
        spacing: Style.space(6)

        Text {
          width: parent.width * 0.38
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("label.haptic")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          width: Style.space(28)
          height: Style.space(26)
          radius: Style.cornerRadius
          color: hapDownArea.containsMouse ? Commons.Color.popups.accent : "transparent"
          border.width: 1
          border.color: Commons.Color.popups.border || Commons.Color.popups.text

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "−"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          MouseArea {
            id: hapDownArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runAction(["step-haptic", "-20"])
          }
        }

        Text {
          width: parent.width * 0.62 - Style.space(68)
          anchors.verticalCenter: parent.verticalCenter
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.hapticLevel <= 0
            ? strings.t("value.off")
            : strings.t("value.percent").arg(Commons.I18n.formatNumber(root.hapticLevel))
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Rectangle {
          width: Style.space(28)
          height: Style.space(26)
          radius: Style.cornerRadius
          color: hapUpArea.containsMouse ? Commons.Color.popups.accent : "transparent"
          border.width: 1
          border.color: Commons.Color.popups.border || Commons.Color.popups.text

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "+"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          MouseArea {
            id: hapUpArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runAction(["step-haptic", "20"])
          }
        }
      }
    }
  }
}
