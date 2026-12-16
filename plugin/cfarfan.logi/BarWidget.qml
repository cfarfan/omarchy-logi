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
  property string editingButtonId: ""
  property string editingButtonLabel: ""
  property string draftAction: ""
  property bool recordingKeys: false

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
    { slug: "back", name: "Back" },
    { slug: "forward", name: "Forward" },
    { slug: "gesture", name: "Gesture" },
    { slug: "haptic", name: "Haptic" },
    { slug: "middle", name: "Middle" }
  ]

  readonly property var quickActions: [
    { label: "Native", value: "native" },
    { label: "Screenshot", value: "exec:omarchy-capture-screenshot" },
    { label: "Workspace ←", value: "exec:hyprctl dispatch \"hl.dsp.focus({ workspace = 'r-1' })\"" },
    { label: "Workspace →", value: "exec:hyprctl dispatch \"hl.dsp.focus({ workspace = 'r+1' })\"" },
    { label: "Omarchy Menu", value: "exec:omarchy-menu toggle root" },
    { label: "Play / Pause", value: "PlayPause" },
    { label: "Next Track", value: "NextSong" },
    { label: "Mute Audio", value: "Mute" },
    { label: "Copy", value: "Ctrl+C" },
    { label: "Paste", value: "Ctrl+V" },
    { label: "Prev Tab", value: "Ctrl+Shift+Tab" },
    { label: "Next Tab", value: "Ctrl+Tab" },
    { label: "Close Win", value: "Super+W" },
    { label: "Fullscreen", value: "Super+F" }
  ]

  function close() {
    popupOpen = false
    editingButtonId = ""
    recordingKeys = false
  }

  function sanitize(text) {
    return String(text || "").replace(/[<>]/g, "")
  }

  function buttonLabel(btnId) {
    var val = root.buttonMap && root.buttonMap[btnId] ? String(root.buttonMap[btnId]) : ""
    if (!val) return strings.t("value.native")
    for (var i = 0; i < root.quickActions.length; i++) {
      if (root.quickActions[i].value === val) return root.quickActions[i].label
    }
    return val.indexOf("exec:") === 0 ? val.slice(5) : val
  }

  function openEditor(btnId, label) {
    root.editingButtonId = btnId
    root.editingButtonLabel = label
    var cur = root.buttonMap && root.buttonMap[btnId] ? String(root.buttonMap[btnId]) : ""
    root.draftAction = cur
    root.recordingKeys = false
  }

  function saveButtonAction(val) {
    var cleaned = String(val || "").trim()
    if (!cleaned) cleaned = "native"
    root.runAction(["set-button", root.activeProfile, root.editingButtonId, cleaned])
    root.recordingKeys = false
    root.editingButtonId = ""
  }

  function keyEventToCombo(event) {
    var k = event.key
    if (k === Qt.Key_Control || k === Qt.Key_Shift || k === Qt.Key_Alt || k === Qt.Key_Meta || k === Qt.Key_Super_L || k === Qt.Key_Super_R) {
      return ""
    }
    var parts = []
    if (event.modifiers & Qt.MetaModifier) parts.push("Super")
    if (event.modifiers & Qt.ControlModifier) parts.push("Ctrl")
    if (event.modifiers & Qt.AltModifier) parts.push("Alt")
    if (event.modifiers & Qt.ShiftModifier) parts.push("Shift")

    var special = {}
    special[Qt.Key_Escape] = "Esc"
    special[Qt.Key_Return] = "Enter"
    special[Qt.Key_Enter] = "Enter"
    special[Qt.Key_Tab] = "Tab"
    special[Qt.Key_Backtab] = "Tab"
    special[Qt.Key_Backspace] = "Backspace"
    special[Qt.Key_Space] = "Space"
    special[Qt.Key_Left] = "Left"
    special[Qt.Key_Right] = "Right"
    special[Qt.Key_Up] = "Up"
    special[Qt.Key_Down] = "Down"
    special[Qt.Key_Home] = "Home"
    special[Qt.Key_End] = "End"
    special[Qt.Key_PageUp] = "PageUp"
    special[Qt.Key_PageDown] = "PageDown"
    special[Qt.Key_Insert] = "Insert"
    special[Qt.Key_Delete] = "Delete"
    special[Qt.Key_Period] = "Period"
    special[Qt.Key_Comma] = "Comma"
    special[Qt.Key_Slash] = "Slash"
    special[Qt.Key_Backslash] = "Backslash"
    special[Qt.Key_Minus] = "Minus"
    special[Qt.Key_Equal] = "Equal"
    special[Qt.Key_F1] = "F1"
    special[Qt.Key_F2] = "F2"
    special[Qt.Key_F3] = "F3"
    special[Qt.Key_F4] = "F4"
    special[Qt.Key_F5] = "F5"
    special[Qt.Key_F6] = "F6"
    special[Qt.Key_F7] = "F7"
    special[Qt.Key_F8] = "F8"
    special[Qt.Key_F9] = "F9"
    special[Qt.Key_F10] = "F10"
    special[Qt.Key_F11] = "F11"
    special[Qt.Key_F12] = "F12"

    var keyName = ""
    if (special[k]) {
      keyName = special[k]
    } else if (k >= Qt.Key_A && k <= Qt.Key_Z) {
      keyName = String.fromCharCode(65 + (k - Qt.Key_A))
    } else if (k >= Qt.Key_0 && k <= Qt.Key_9) {
      keyName = String.fromCharCode(48 + (k - Qt.Key_0))
    }
    if (!keyName) return ""
    parts.push(keyName)
    return parts.join("+")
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
        if (!root.popupOpen) {
          root.editingButtonId = ""
          root.recordingKeys = false
        } else {
          root.runAction(["status"])
        }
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

      readonly property real labelWidth: Math.round(width * 0.40)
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

      // ================= MAIN VIEW =================
      Column {
        visible: root.editingButtonId === ""
        width: parent.width
        spacing: Style.space(10)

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

        // Profile row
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

          // Natural Scroll row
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

        // --- TAB 1: BUTTONS LIST ---
        Column {
          visible: root.connected && root.activeTab === 1
          width: parent.width
          spacing: Style.space(8)

          Repeater {
            model: root.deviceControls.length > 0 ? root.deviceControls : root.buttonSlots

            Row {
              width: column.width
              spacing: column.colGap

              readonly property string slotId: String(modelData.slug)
              readonly property string slotLabel: String(modelData.name)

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
                    var slabel = parent.parent.slotLabel
                    if (mouse.button === Qt.RightButton) {
                      root.runAction(["set-button", root.activeProfile, sid, "native"])
                      return
                    }
                    root.openEditor(sid, slabel)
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
        }
      }

      // ================= INLINE BUTTON EDITOR VIEW =================
      Column {
        visible: root.editingButtonId !== ""
        width: parent.width
        spacing: Style.space(8)

        // Editor header: Back + Button Name
        Row {
          width: parent.width
          spacing: Style.space(8)

          Rectangle {
            width: Style.space(66)
            height: Style.space(26)
            radius: Style.cornerRadius
            color: backBtnArea.containsMouse ? column.hoverFill : "transparent"
            border.width: 1
            border.color: backBtnArea.containsMouse ? Commons.Color.popups.accent : column.subtleBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("editor.back")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            MouseArea {
              id: backBtnArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.recordingKeys = false
                root.editingButtonId = ""
              }
            }
          }

          Text {
            width: parent.width - Style.space(74)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.editingButtonLabel + " (" + root.activeProfile + ")"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }
        }

        // Custom Shortcut / Command Input + Record + Save
        Rectangle {
          width: parent.width
          height: Style.space(30)
          radius: Style.cornerRadius
          color: "transparent"
          border.width: 1
          border.color: (actionInput.activeFocus || root.recordingKeys) ? Commons.Color.popups.accent : column.subtleBorder

          TextInput {
            id: actionInput
            anchors.fill: parent
            anchors.margins: Style.space(6)
            verticalAlignment: TextInput.AlignVCenter
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            clip: true
            text: root.draftAction
            onTextEdited: root.draftAction = text
            Keys.onReturnPressed: root.saveButtonAction(root.draftAction)
            Keys.onEnterPressed: root.saveButtonAction(root.draftAction)
            Keys.onPressed: function(event) {
              if (!root.recordingKeys) return
              var combo = root.keyEventToCombo(event)
              event.accepted = true
              if (combo) {
                root.draftAction = combo
                root.recordingKeys = false
              }
            }
          }

          Text {
            visible: actionInput.text.length === 0 && !actionInput.activeFocus
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(6)
            textFormat: Text.PlainText
            text: strings.t("editor.placeholder")
            color: Commons.Color.popups.textMuted || Commons.Color.popups.text
            opacity: 0.55
            font.family: Style.font.family
            font.pixelSize: Math.max(10, Style.font.body - 1)
          }
        }

        // Record & Save buttons
        Row {
          width: parent.width
          spacing: Style.space(6)

          Rectangle {
            width: (parent.width - Style.space(6)) / 2
            height: Style.space(26)
            radius: Style.cornerRadius
            color: root.recordingKeys ? column.activeTabFill : (recArea.containsMouse ? column.hoverFill : "transparent")
            border.width: 1
            border.color: (root.recordingKeys || recArea.containsMouse) ? Commons.Color.popups.accent : column.subtleBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.recordingKeys ? strings.t("editor.recording") : strings.t("editor.record")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: root.recordingKeys
            }

            MouseArea {
              id: recArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.recordingKeys = !root.recordingKeys
                if (root.recordingKeys) actionInput.forceActiveFocus()
              }
            }
          }

          Rectangle {
            width: (parent.width - Style.space(6)) / 2
            height: Style.space(26)
            radius: Style.cornerRadius
            color: saveArea.containsMouse ? column.activeTabFill : column.hoverFill
            border.width: 1
            border.color: Commons.Color.popups.accent

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("editor.save")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            MouseArea {
              id: saveArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.saveButtonAction(root.draftAction)
            }
          }
        }

        // Quick Actions section label
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("editor.quickActions")
          color: Commons.Color.popups.textMuted || Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Math.max(10, Style.font.body - 1)
          font.bold: true
        }

        // 2-column grid of Quick Actions
        Grid {
          width: parent.width
          columns: 2
          spacing: Style.space(6)

          Repeater {
            model: root.quickActions

            Rectangle {
              width: (column.width - Style.space(6)) / 2
              height: Style.space(26)
              radius: Style.cornerRadius
              readonly property bool isSelected: (root.draftAction === modelData.value) || (modelData.value === "native" && root.draftAction === "")
              color: isSelected ? column.activeTabFill : (qaArea.containsMouse ? column.hoverFill : "transparent")
              border.width: 1
              border.color: (isSelected || qaArea.containsMouse) ? Commons.Color.popups.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(8)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: modelData.label
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Math.max(11, Style.font.body - 1)
                font.bold: parent.isSelected
              }

              MouseArea {
                id: qaArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.saveButtonAction(modelData.value)
              }
            }
          }
        }
      }
    }
  }
}
