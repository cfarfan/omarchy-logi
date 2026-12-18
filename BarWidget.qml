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
  property bool managingProfiles: false
  property string editingButtonId: ""
  property string editingButtonLabel: ""
  property string draftAction: ""
  property int editorMode: 0 // 0 = Quick Actions, 1 = Combo Builder
  property bool modSuper: false
  property bool modCtrl: false
  property bool modAlt: false
  property bool modShift: false
  property var pickedKeys: []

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
  // False while a profile is pinned for editing; per-app switching is paused until the popup closes.
  property bool autoSwitch: true
  property var profiles: ["default"]
  property var openWindows: []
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

  readonly property var comboKeys: [
    "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
    "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
    "1", "2", "3", "4", "5", "6", "7", "8", "9", "0",
    "Tab", "Space", "Enter", "Esc", "Left", "Right", "Up", "Down",
    "Period", "Comma", "F1", "F2", "F3", "F4", "F5", "F6"
  ]

  // Picking a profile in the popup pins it so its buttons can be edited. Closing the popup hands
  // control back to per-app switching; otherwise the pin would silently disable every app profile.
  onPopupOpenChanged: {
    if (!popupOpen && !autoSwitch) releaseProc.running = true
  }

  function close() {
    popupOpen = false
    editingButtonId = ""
    managingProfiles = false
  }

  function sanitize(text) {
    return String(text || "").replace(/[<>]/g, "")
  }

  function buildCombo() {
    var parts = []
    if (root.modSuper) parts.push("Super")
    if (root.modCtrl) parts.push("Ctrl")
    if (root.modAlt) parts.push("Alt")
    if (root.modShift) parts.push("Shift")
    if (Array.isArray(root.pickedKeys)) {
      for (var i = 0; i < root.pickedKeys.length; i++) {
        parts.push(root.pickedKeys[i])
      }
    }
    return parts.join("+")
  }

  function hasCombo() {
    return root.buildCombo().length > 0
  }

  function togglePickedKey(k) {
    var arr = Array.isArray(root.pickedKeys) ? root.pickedKeys.slice() : []
    var idx = arr.indexOf(k)
    if (idx >= 0) arr.splice(idx, 1)
    else arr.push(k)
    root.pickedKeys = arr
  }

  function clearCombo() {
    root.modSuper = false
    root.modCtrl = false
    root.modAlt = false
    root.modShift = false
    root.pickedKeys = []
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
    root.modSuper = false
    root.modCtrl = false
    root.modAlt = false
    root.modShift = false
    root.pickedKeys = []

    var isQuick = (cur === "")
    for (var i = 0; i < root.quickActions.length; i++) {
      if (root.quickActions[i].value === cur) { isQuick = true; break }
    }
    if (!isQuick && cur.indexOf("exec:") !== 0) {
      root.editorMode = 1
      var tokens = cur.split("+")
      var loadedKeys = []
      for (var j = 0; j < tokens.length; j++) {
        var t = tokens[j].trim()
        var tl = t.toLowerCase()
        if (tl === "super") root.modSuper = true
        else if (tl === "ctrl") root.modCtrl = true
        else if (tl === "alt") root.modAlt = true
        else if (tl === "shift") root.modShift = true
        else if (t.length > 0) loadedKeys.push(t)
      }
      root.pickedKeys = loadedKeys
    } else {
      root.editorMode = 0
    }
  }

  function saveButtonAction(val) {
    var cleaned = String(val || "").trim()
    if (!cleaned) cleaned = "native"
    root.runAction(["set-button", root.activeProfile, root.editingButtonId, cleaned])
    root.editingButtonId = ""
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
      root.autoSwitch = st.auto_switch !== false
      root.profiles = Array.isArray(st.profiles) && st.profiles.length > 0 ? st.profiles : ["default"]
      root.openWindows = Array.isArray(st.open_windows) ? st.open_windows : []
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
    id: releaseProc
    command: ["omarchy-logi", "set-profile", "auto"]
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
        root.toggle()
      }
    }
  }

  function toggle() {
    root.popupOpen = !root.popupOpen
    if (!root.popupOpen) {
      root.editingButtonId = ""
      root.managingProfiles = false
    } else {
      root.runAction(["status"])
    }
  }

  // omarchy-shell cfarfan.logi toggle, for a key binding.
  ShellIpc {
    target: "cfarfan.logi"

    function toggle(): void { root.toggle() }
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
        Commons.Color.accent.r,
        Commons.Color.accent.g,
        Commons.Color.accent.b,
        0.25
      )
      readonly property color activeTabFill: Qt.rgba(
        Commons.Color.accent.r,
        Commons.Color.accent.g,
        Commons.Color.accent.b,
        0.35
      )

      // ================= MAIN VIEW =================
      Column {
        visible: root.editingButtonId === "" && !root.managingProfiles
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
            border.color: root.activeTab === 0 ? Commons.Color.accent : column.subtleBorder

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
            border.color: root.activeTab === 1 ? Commons.Color.accent : column.subtleBorder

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

          Row {
            width: column.controlWidth
            height: column.controlHeight
            spacing: Style.space(4)

            Rectangle {
              width: parent.width - column.stepBtnWidth - Style.space(4)
              height: column.controlHeight
              radius: Style.cornerRadius
              color: profileArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: profileArea.containsMouse ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(8)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.autoSwitch ? strings.t("profile.auto").arg(root.activeProfile) : strings.t("profile.editing").arg(root.activeProfile)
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

            Rectangle {
              width: column.stepBtnWidth
              height: column.controlHeight
              radius: Style.cornerRadius
              color: manageProfArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: manageProfArea.containsMouse ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "⚙"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              MouseArea {
                id: manageProfArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.runAction(["status"])
                  root.managingProfiles = true
                }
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
                border.color: dpiDownArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
                border.color: dpiUpArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
              border.color: ssArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
              border.color: scArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
                border.color: hapDownArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
                border.color: hapUpArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
                border.color: btnArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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

      // ================= INLINE PROFILES MANAGER VIEW =================
      Column {
        visible: root.managingProfiles && root.editingButtonId === ""
        width: parent.width
        spacing: Style.space(8)

        // Header: Back + Title + "+ New"
        Row {
          width: parent.width
          spacing: Style.space(6)

          Rectangle {
            width: Style.space(64)
            height: Style.space(26)
            radius: Style.cornerRadius
            color: profBackArea.containsMouse ? column.hoverFill : "transparent"
            border.width: 1
            border.color: profBackArea.containsMouse ? Commons.Color.accent : column.subtleBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("editor.back")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            MouseArea {
              id: profBackArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.managingProfiles = false
            }
          }

          Text {
            width: parent.width - Style.space(132)
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: strings.t("profiles.title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Rectangle {
            width: Style.space(56)
            height: Style.space(26)
            radius: Style.cornerRadius
            color: newProfArea.containsMouse ? column.activeTabFill : column.hoverFill
            border.width: 1
            border.color: Commons.Color.accent

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("profiles.new")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            MouseArea {
              id: newProfArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.close()
                if (root.bar) root.bar.run("omarchy-logi-prompt create")
              }
            }
          }
        }

        // Existing profiles list
        Repeater {
          model: root.profiles

          Row {
            width: column.width
            spacing: Style.space(4)

            readonly property bool isDefault: String(modelData).toLowerCase() === "default"
            readonly property bool isActive: String(modelData) === root.activeProfile

            Rectangle {
              width: parent.isDefault ? parent.width : (parent.width - Style.space(64))
              height: column.controlHeight
              radius: Style.cornerRadius
              color: parent.isActive ? column.activeTabFill : (selProfArea.containsMouse ? column.hoverFill : "transparent")
              border.width: 1
              border.color: (parent.isActive || selProfArea.containsMouse) ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.right: parent.right
                anchors.rightMargin: Style.space(8)
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: String(modelData)
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: parent.parent.isActive
              }

              MouseArea {
                id: selProfArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.runAction(["set-profile", String(modelData)])
                  root.managingProfiles = false
                }
              }
            }

            // Rename button
            Rectangle {
              visible: !parent.isDefault
              width: Style.space(28)
              height: column.controlHeight
              radius: Style.cornerRadius
              color: renProfArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: renProfArea.containsMouse ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "✎"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              MouseArea {
                id: renProfArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var pName = String(modelData)
                  root.close()
                  if (root.bar) root.bar.run("omarchy-logi-prompt rename " + JSON.stringify(pName))
                }
              }
            }

            // Delete button
            Rectangle {
              visible: !parent.isDefault
              width: Style.space(28)
              height: column.controlHeight
              radius: Style.cornerRadius
              color: delProfArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: delProfArea.containsMouse ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "✕"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              MouseArea {
                id: delProfArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runAction(["delete-profile", String(modelData)])
              }
            }
          }
        }

        // Quick Add from Open Apps
        Text {
          visible: root.openWindows.length > 0
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("profiles.openApps")
          color: Commons.Color.popups.textMuted || Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Math.max(10, Style.font.body - 1)
          font.bold: true
        }

        Grid {
          visible: root.openWindows.length > 0
          width: parent.width
          columns: 2
          spacing: Style.space(4)

          Repeater {
            model: root.openWindows.slice(0, 6)

            Rectangle {
              width: (column.width - Style.space(4)) / 2
              height: Style.space(24)
              radius: Style.cornerRadius
              color: addAppArea.containsMouse ? column.hoverFill : "transparent"
              border.width: 1
              border.color: addAppArea.containsMouse ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(8)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: "+ " + String(modelData)
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Math.max(10, Style.font.body - 2)
              }

              MouseArea {
                id: addAppArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var cls = String(modelData)
                  root.runAction(["create-profile", cls, "(?i)" + cls])
                  root.managingProfiles = false
                }
              }
            }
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
            border.color: backBtnArea.containsMouse ? Commons.Color.accent : column.subtleBorder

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
              onClicked: root.editingButtonId = ""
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

        // Mode sub-tabs: Actions | Combo
        Row {
          width: parent.width
          spacing: Style.space(6)

          Rectangle {
            width: (parent.width - Style.space(6)) / 2
            height: Style.space(26)
            radius: Style.cornerRadius
            color: root.editorMode === 0 ? column.activeTabFill : (em0Area.containsMouse ? column.hoverFill : "transparent")
            border.width: 1
            border.color: root.editorMode === 0 ? Commons.Color.accent : column.subtleBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("editor.modeQuick")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: root.editorMode === 0
            }

            MouseArea {
              id: em0Area
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.editorMode = 0
            }
          }

          Rectangle {
            width: (parent.width - Style.space(6)) / 2
            height: Style.space(26)
            radius: Style.cornerRadius
            color: root.editorMode === 1 ? column.activeTabFill : (em1Area.containsMouse ? column.hoverFill : "transparent")
            border.width: 1
            border.color: root.editorMode === 1 ? Commons.Color.accent : column.subtleBorder

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("editor.modeCombo")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: root.editorMode === 1
            }

            MouseArea {
              id: em1Area
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.editorMode = 1
            }
          }
        }

        // --- QUICK ACTIONS GRID ---
        Grid {
          visible: root.editorMode === 0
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
              border.color: (isSelected || qaArea.containsMouse) ? Commons.Color.accent : column.subtleBorder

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

        // --- CLICKABLE COMBO BUILDER ---
        Column {
          visible: root.editorMode === 1
          width: parent.width
          spacing: Style.space(8)

          // Live preview + Clear + Save
          Row {
            width: parent.width
            spacing: Style.space(4)

            Rectangle {
              width: parent.width - Style.space(96)
              height: Style.space(28)
              radius: Style.cornerRadius
              color: "transparent"
              border.width: 1
              border.color: root.hasCombo() ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(8)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.hasCombo() ? root.buildCombo() : strings.t("editor.noneSelected")
                color: Commons.Color.popups.text
                opacity: root.hasCombo() ? 1.0 : 0.6
                font.family: Style.font.family
                font.pixelSize: Math.max(11, Style.font.body - 1)
                font.bold: root.hasCombo()
              }
            }

            Rectangle {
              width: Style.space(34)
              height: Style.space(28)
              radius: Style.cornerRadius
              opacity: root.hasCombo() ? 1.0 : 0.4
              color: clrComboArea.containsMouse && root.hasCombo() ? column.hoverFill : "transparent"
              border.width: 1
              border.color: clrComboArea.containsMouse && root.hasCombo() ? Commons.Color.accent : column.subtleBorder

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "✕"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              MouseArea {
                id: clrComboArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: root.hasCombo() ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (root.hasCombo()) root.clearCombo()
              }
            }

            Rectangle {
              width: Style.space(54)
              height: Style.space(28)
              radius: Style.cornerRadius
              opacity: root.hasCombo() ? 1.0 : 0.45
              color: saveComboArea.containsMouse && root.hasCombo() ? column.activeTabFill : column.hoverFill
              border.width: 1
              border.color: Commons.Color.accent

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
                id: saveComboArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: root.hasCombo() ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (root.hasCombo()) root.saveButtonAction(root.buildCombo())
              }
            }
          }

          // Modifier toggle pills: Super | Ctrl | Alt | Shift
          Row {
            width: parent.width
            spacing: Style.space(4)

            Repeater {
              model: [
                { id: "super", label: "Super" },
                { id: "ctrl", label: "Ctrl" },
                { id: "alt", label: "Alt" },
                { id: "shift", label: "Shift" }
              ]

              Rectangle {
                width: (column.width - Style.space(12)) / 4
                height: Style.space(26)
                radius: Style.cornerRadius
                readonly property bool isOn: (modelData.id === "super" && root.modSuper)
                  || (modelData.id === "ctrl" && root.modCtrl)
                  || (modelData.id === "alt" && root.modAlt)
                  || (modelData.id === "shift" && root.modShift)
                color: isOn ? column.activeTabFill : (modArea.containsMouse ? column.hoverFill : "transparent")
                border.width: 1
                border.color: (isOn || modArea.containsMouse) ? Commons.Color.accent : column.subtleBorder

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(11, Style.font.body - 1)
                  font.bold: parent.isOn
                }

                MouseArea {
                  id: modArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (modelData.id === "super") root.modSuper = !root.modSuper
                    else if (modelData.id === "ctrl") root.modCtrl = !root.modCtrl
                    else if (modelData.id === "alt") root.modAlt = !root.modAlt
                    else if (modelData.id === "shift") root.modShift = !root.modShift
                  }
                }
              }
            }
          }

          // Compact key picker grid (6 columns)
          Grid {
            width: parent.width
            columns: 6
            spacing: Style.space(4)

            Repeater {
              model: root.comboKeys

              Rectangle {
                width: (column.width - Style.space(20)) / 6
                height: Style.space(24)
                radius: Style.cornerRadius
                readonly property bool isPicked: Array.isArray(root.pickedKeys) && root.pickedKeys.indexOf(modelData) >= 0
                color: isPicked ? column.activeTabFill : (keyArea.containsMouse ? column.hoverFill : "transparent")
                border.width: 1
                border.color: (isPicked || keyArea.containsMouse) ? Commons.Color.accent : column.subtleBorder

                Text {
                  anchors.centerIn: parent
                  width: parent.width - Style.space(4)
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: modelData
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Math.max(10, Style.font.body - 2)
                  font.bold: parent.isPicked
                }

                MouseArea {
                  id: keyArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.togglePickedKey(modelData)
                }
              }
            }
          }
        }
      }
    }
  }
}
