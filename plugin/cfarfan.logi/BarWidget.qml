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
  property int activeTab: 0
  property bool connected: false
  property string deviceName: ""
  property int batteryPct: -1
  property bool batteryCharging: false
  property int dpi: 0
  property bool smartshiftRatchet: true
  property bool hasSmartshift: false
  property bool hasDpi: false
  property bool hasScrollInvert: false
  property bool scrollInvert: false
  property bool hasHaptic: false
  property bool hasReprog: false
  property int hapticLevel: 0
  property string activeProfile: "default"
  property var profiles: ["default"]
  property var buttonMap: ({})
  property var deviceControls: []
  property var hosts: []

  readonly property var buttonSlots: [
    { id: "back", labelKey: "btn.back" },
    { id: "forward", labelKey: "btn.forward" },
    { id: "gesture", labelKey: "btn.gesture" },
    { id: "haptic", labelKey: "btn.haptic" },
    { id: "middle", labelKey: "btn.middle" }
  ]

  readonly property var comboPresets: [
    "native",
    "Super+Space",
    "Ctrl+Tab",
    "Ctrl+Shift+Tab",
    "Alt+Left",
    "Alt+Right",
    "H",
    "Period",
    "Space",
    "PlayPause"
  ]

  function close() {
    popupOpen = false
  }

  function sanitize(text) {
    return String(text || "").replace(/[<>]/g, "")
  }

  function buttonLabel(btnId) {
    var val = root.buttonMap && root.buttonMap[btnId] ? String(root.buttonMap[btnId]) : ""
    return val.length > 0 ? val : strings.t("value.native")
  }

  function cycleButton(btnId, reset) {
    if (reset) {
      root.runAction(["set-button", root.activeProfile, btnId, "native"])
      return
    }
    var cur = root.buttonMap && root.buttonMap[btnId] ? String(root.buttonMap[btnId]) : "native"
    var idx = root.comboPresets.indexOf(cur)
    var next = root.comboPresets[(idx + 1) % root.comboPresets.length]
    root.runAction(["set-button", root.activeProfile, btnId, next])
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
      root.buttonMap = st.buttons ? st.buttons : ({})

      if (st.device) {
        var dev = st.device
        root.deviceName = dev.name ? String(dev.name) : "Logitech"
        root.batteryPct = (dev.battery_pct !== null && dev.battery_pct !== undefined) ? Number(dev.battery_pct) : -1
        root.batteryCharging = !!dev.battery_charging
        root.dpi = (dev.dpi !== null && dev.dpi !== undefined) ? Number(dev.dpi) : 0
        root.hasDpi = !!dev.has_dpi
        root.hasSmartshift = !!dev.has_smartshift
        root.smartshiftRatchet = dev.smartshift_ratchet !== false
        root.hasScrollInvert = !!dev.has_scroll_invert
        root.scrollInvert = !!dev.scroll_invert
        root.hasHaptic = !!dev.has_haptic
        root.hasReprog = !!dev.has_reprog
        root.hapticLevel = (dev.haptic_level !== null && dev.haptic_level !== undefined) ? Number(dev.haptic_level) : 0
        root.deviceControls = Array.isArray(dev.controls) ? dev.controls : []
        root.hosts = Array.isArray(dev.hosts) ? dev.hosts : []
      } else {
        root.deviceName = ""
        root.batteryPct = -1
        root.batteryCharging = false
        root.dpi = 0
        root.hasDpi = false
        root.hasSmartshift = false
        root.hasScrollInvert = false
        root.scrollInvert = false
        root.hasHaptic = false
        root.hasReprog = false
        root.hapticLevel = 0
        root.deviceControls = []
        root.hosts = []
      }
    } catch (e) {
      // Ignore transient parse errors
    }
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

  // Real-time event stream from omarchy-logi daemon (zero polling)
  Process {
    id: watchProc
    command: ["omarchy-logi", "watch"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        root.applyResponse(line)
      }
    }
    onExited: function() {
      reconnectTimer.restart()
    }
  }

  Timer {
    id: reconnectTimer
    interval: 2000
    repeat: false
    onTriggered: watchProc.running = true
  }

  Process {
    id: actionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyResponse(text)
    }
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
        root.runAction(["status"])
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.runAction(["status"])
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      readonly property real labelWidth: Math.round(width * 0.38)
      readonly property real colGap: Style.space(8)
      readonly property real controlWidth: width - labelWidth - colGap
      readonly property real controlHeight: Style.space(28)
      readonly property real stepBtnWidth: Style.space(28)
      readonly property color subtleBorder: Qt.rgba(
        Commons.Color.popups.text.r,
        Commons.Color.popups.text.g,
        Commons.Color.popups.text.b,
        0.22
      )
      readonly property color hoverFill: Qt.rgba(
        Commons.Color.popups.accent.r,
        Commons.Color.popups.accent.g,
        Commons.Color.popups.accent.b,
        0.25
      )
      readonly property color activeTabFill: Qt.rgba(
        Commons.Color.popups.accent.r,
        Commons.Color.popups.accent.g,
        Commons.Color.popups.accent.b,
        0.35
      )

      // Header row: device name + battery %
      Row {
        width: parent.width
        spacing: column.colGap

        Text {
          width: root.connected && root.batteryPct >= 0 ? parent.width * 0.65 : parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: root.connected ? root.deviceName : strings.t("title.disconnected")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          visible: root.connected && root.batteryPct >= 0
          width: parent.width * 0.35 - column.colGap
          anchors.verticalCenter: parent.verticalCenter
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

      // Tabs: Controls | Buttons
      Row {
        visible: root.connected
        width: parent.width
        spacing: Style.space(6)

        Rectangle {
          width: (parent.width - Style.space(6)) / 2
          height: Style.space(26)
          radius: Style.cornerRadius
          color: root.activeTab === 0 ? column.activeTabFill : (tab0Area.containsMouse ? column.hoverFill : "transparent")
          border.width: 1
          border.color: root.activeTab === 0 ? Commons.Color.popups.accent : column.subtleBorder

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("tab.controls")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: root.activeTab === 0
          }

          MouseArea {
            id: tab0Area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activeTab = 0
          }
        }

        Rectangle {
          width: (parent.width - Style.space(6)) / 2
          height: Style.space(26)
          radius: Style.cornerRadius
          color: root.activeTab === 1 ? column.activeTabFill : (tab1Area.containsMouse ? column.hoverFill : "transparent")
          border.width: 1
          border.color: root.activeTab === 1 ? Commons.Color.popups.accent : column.subtleBorder

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("tab.buttons")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: root.activeTab === 1
          }

          MouseArea {
            id: tab1Area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activeTab = 1
          }
        }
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

      // Profile row (shown on both tabs)
      Row {
        visible: root.connected
        width: parent.width
        spacing: column.colGap

        Text {
          width: column.labelWidth
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("label.profile")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Rectangle {
          width: column.controlWidth
          height: column.controlHeight
          radius: Style.cornerRadius
          color: profileArea.containsMouse ? column.hoverFill : "transparent"
          border.width: 1
          border.color: profileArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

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
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              if (mouse.button === Qt.RightButton) {
                root.runAction(["set-profile", "auto"])
                return
              }
              var list = root.profiles
              if (!list || list.length === 0) return
              var idx = list.indexOf(root.activeProfile)
              var next = list[(idx + 1) % list.length]
              root.runAction(["set-profile", next])
            }
          }
        }
      }

      // --- TAB 0: CONTROLS ---
      Column {
        visible: root.connected && root.activeTab === 0
        width: parent.width
        spacing: Style.space(10)

        // DPI row
        Row {
          visible: root.hasDpi
          width: parent.width
          spacing: column.colGap

          Text {
            width: column.labelWidth
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("label.dpi")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Row {
            width: column.controlWidth
            height: column.controlHeight
            spacing: Style.space(6)

            Rectangle {
              width: column.stepBtnWidth
              height: column.controlHeight
              radius: Style.cornerRadius
              color: dpiDownArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: dpiDownArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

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
              width: parent.width - (column.stepBtnWidth * 2) - (Style.space(6) * 2)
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
              width: column.stepBtnWidth
              height: column.controlHeight
              radius: Style.cornerRadius
              color: dpiUpArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: dpiUpArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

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
        }

        // SmartShift row
        Row {
          visible: root.hasSmartshift
          width: parent.width
          spacing: column.colGap

          Text {
            width: column.labelWidth
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("label.smartshift")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Rectangle {
            width: column.controlWidth
            height: column.controlHeight
            radius: Style.cornerRadius
            color: ssArea.containsMouse ? column.hoverFill : "transparent"
            border.width: 1
            border.color: ssArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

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

        // Natural / Inverted Scroll row
        Row {
          visible: root.hasScrollInvert
          width: parent.width
          spacing: column.colGap

          Text {
            width: column.labelWidth
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("label.scrollInvert")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Rectangle {
            width: column.controlWidth
            height: column.controlHeight
            radius: Style.cornerRadius
            color: scArea.containsMouse ? column.hoverFill : "transparent"
            border.width: 1
            border.color: scArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.scrollInvert ? strings.t("value.on") : strings.t("value.off")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            MouseArea {
              id: scArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.runAction(["toggle-scroll-invert"])
            }
          }
        }

        // Haptic row
        Row {
          visible: root.hasHaptic
          width: parent.width
          spacing: column.colGap

          Text {
            width: column.labelWidth
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("label.haptic")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Row {
            width: column.controlWidth
            height: column.controlHeight
            spacing: Style.space(6)

            Rectangle {
              width: column.stepBtnWidth
              height: column.controlHeight
              radius: Style.cornerRadius
              color: hapDownArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: hapDownArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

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
              width: parent.width - (column.stepBtnWidth * 2) - (Style.space(6) * 2)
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
              width: column.stepBtnWidth
              height: column.controlHeight
              radius: Style.cornerRadius
              color: hapUpArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: hapUpArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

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

      // --- TAB 1: BUTTONS ---
      Column {
        visible: root.connected && root.activeTab === 1
        width: parent.width
        spacing: Style.space(8)

        Repeater {
          model: root.deviceControls.length > 0 ? root.deviceControls : root.buttonSlots

          Row {
            width: column.width
            spacing: column.colGap

            readonly property string slotId: modelData.slug ? String(modelData.slug) : String(modelData.id)
            readonly property string slotLabel: modelData.name ? String(modelData.name) : strings.t(modelData.labelKey)

            Text {
              width: column.labelWidth
              anchors.verticalCenter: parent.verticalCenter
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: parent.slotLabel
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            Rectangle {
              width: column.controlWidth
              height: column.controlHeight
              radius: Style.cornerRadius
              color: btnArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: btnArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(10)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.buttonLabel(parent.parent.slotId)
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: !!(root.buttonMap && root.buttonMap[parent.parent.slotId])
              }

              MouseArea {
                id: btnArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                  var sid = parent.parent.slotId
                  if (mouse.button === Qt.RightButton) {
                    root.cycleButton(sid, true)
                    return
                  }
                  root.close()
                  if (root.bar) {
                    root.bar.run("omarchy-logi-gui --profile " + JSON.stringify(root.activeProfile) + " --button " + JSON.stringify(sid))
                  }
                }
              }
            }
          }
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: strings.t("hint.buttons")
          color: Commons.Color.popups.textMuted || Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Math.max(10, Style.font.body - 2)
        }

        Rectangle {
          width: parent.width
          height: column.controlHeight
          radius: Style.cornerRadius
          color: editCfgArea.containsMouse ? column.hoverFill : "transparent"
          border.width: 1
          border.color: editCfgArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("action.editConfig")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          MouseArea {
            id: editCfgArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.close()
              if (root.bar) root.bar.run("omarchy-logi-gui --profile " + JSON.stringify(root.activeProfile))
            }
          }
        }
      }
    }
  }
}
