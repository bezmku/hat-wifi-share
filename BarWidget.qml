import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "hat.wifi-share"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  property bool statusReady: false
  property bool pending: false
  property bool showPassword: false
  property bool editingCredentials: false
  property bool savePending: false
  property bool restoringCredentials: false
  property bool statusMessageSuccess: false
  property string serviceState: "unknown"
  property string pendingTarget: ""
  property string statusMessage: ""
  property string hotspotSsid: ""
  property string hotspotPassword: ""
  property string editSsid: ""
  property string editPassword: ""

  readonly property bool sharingActive: serviceState === "active"
  readonly property bool requestedSharingActive: pending ? pendingTarget === "active" : sharingActive
  readonly property bool credentialsReady: hotspotSsid.length > 0 && hotspotPassword.length >= 8
  readonly property string statusLabel: pending
    ? (pendingTarget === "active" ? strings.t("panel.starting") : strings.t("panel.stopping"))
    : !statusReady ? strings.t("panel.checking")
    : sharingActive ? strings.t("panel.on")
    : serviceState === "failed" ? strings.t("panel.failed") : strings.t("panel.off")
  readonly property color statusColor: pending ? "#ffc166"
    : sharingActive ? "#69d8c0"
    : serviceState === "failed" ? "#ff7187"
    : Commons.Util.alpha(root.bar ? root.bar.foreground : Commons.Color.popups.text, 0.68)

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function close() {
    popupOpen = false
  }

  function refreshStatus() {
    if (!statusProcess.running) statusProcess.running = true
  }

  function acceptStatus(text) {
    var nextState = String(text || "").trim()
    if (nextState !== "active" && nextState !== "inactive" && nextState !== "failed" && nextState !== "activating" && nextState !== "deactivating")
      nextState = "unknown"
    serviceState = nextState
    statusReady = nextState !== "unknown"

    if (pending && nextState === pendingTarget) {
      pending = false
      statusMessage = ""
      toggleTimeout.stop()
    } else if (pending && nextState === "failed") {
      pending = false
      statusMessage = strings.t("panel.failure")
      statusMessageSuccess = false
      toggleTimeout.stop()
    }
  }

  function loadCredentials(text) {
    if (!text) return
    try {
      var data = JSON.parse(text)
      if (!data || typeof data.ssid !== "string" || data.ssid.length < 1 || data.ssid.length > 32)
        return
      if (typeof data.passphrase !== "string" || data.passphrase.length < 8 || data.passphrase.length > 63)
        return
      hotspotSsid = data.ssid
      hotspotPassword = data.passphrase
    } catch (e) {
      hotspotSsid = ""
      hotspotPassword = ""
    }
  }

  function beginCredentialEdit() {
    editSsid = hotspotSsid
    editPassword = hotspotPassword
    statusMessage = ""
    statusMessageSuccess = false
    editingCredentials = true
  }

  function utf8Length(value) {
    try {
      return encodeURIComponent(value).replace(/%[0-9A-F]{2}/gi, "x").length
    } catch (e) {
      return Number.MAX_VALUE
    }
  }

  function saveCredentials() {
    if (utf8Length(editSsid) < 1 || utf8Length(editSsid) > 32 || /[\u0000-\u001f\u007f]/.test(editSsid)) {
      statusMessage = strings.t("panel.invalidSsid")
      statusMessageSuccess = false
      return
    }
    if (editPassword.length < 8 || editPassword.length > 63 || /[^\x20-\x7e]/.test(editPassword)) {
      statusMessage = strings.t("panel.invalidPassword")
      statusMessageSuccess = false
      return
    }

    savePending = true
    statusMessage = ""
    statusMessageSuccess = false
    credentialsFile.setText(JSON.stringify({ ssid: editSsid, passphrase: editPassword }, null, 2) + "\n")
  }

  function finishCredentialSave(exitCode) {
    savePending = false
    if (exitCode === 0) {
      hotspotSsid = editSsid
      hotspotPassword = editPassword
      editingCredentials = false
      showPassword = false
      statusMessage = sharingActive ? strings.t("panel.savedRestart") : strings.t("panel.saved")
      statusMessageSuccess = true
      return
    }

    statusMessage = strings.t("panel.saveFailure")
    statusMessageSuccess = false
    restoringCredentials = true
    credentialsFile.setText(JSON.stringify({ ssid: hotspotSsid, passphrase: hotspotPassword }, null, 2) + "\n")
  }

  function toggleShare() {
    if (!statusReady || pending) return
    pendingTarget = sharingActive ? "inactive" : "active"
    pending = true
    statusMessage = ""
    statusMessageSuccess = false
    toggleTimeout.restart()
    root.bar.run("/home/hat/.local/bin/omarchy-wifi-share-toggle")
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      showPassword = false
      refreshStatus()
    }
  }

  Component.onCompleted: refreshStatus()

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.sharingActive ? "󱔸" : "󰀃"
    fontSize: Style.font.body * 1.15
    tooltipText: strings.t("bar.tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.toggleShare()
      else root.popupOpen = !root.popupOpen
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(panel.implicitHeight)

    Column {
      id: panel
      width: parent.width
      spacing: Style.space(12)

      Row {
        width: parent.width
        spacing: Style.space(8)

        Column {
          width: parent.width - statusText.implicitWidth - Style.space(8)
          spacing: Style.space(2)

          Text {
            textFormat: Text.PlainText
            text: strings.t("panel.title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("panel.subtitle")
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.68)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }

        Text {
          id: statusText
          textFormat: Text.PlainText
          text: root.statusLabel
          color: root.statusColor
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Rectangle {
        width: parent.width
        height: Style.space(1)
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.12)
      }

      Column {
        width: parent.width
        spacing: Style.space(4)
        visible: !root.editingCredentials

        Text {
          textFormat: Text.PlainText
          text: strings.t("panel.network")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.64)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.credentialsReady ? root.hotspotSsid : strings.t("panel.unavailable")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
      }

      Button {
        visible: root.credentialsReady && !root.editingCredentials
        enabled: !root.savePending
        text: strings.t("panel.edit")
        foreground: root.bar ? root.bar.foreground : Commons.Color.popups.text
        accent: "#69d8c0"
        horizontalPadding: Style.spacing.controlPaddingX
        verticalPadding: Style.spacing.controlPaddingY
        fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
        onClicked: root.beginCredentialEdit()
      }

      Column {
        width: parent.width
        spacing: Style.space(4)
        visible: root.credentialsReady && !root.editingCredentials

        Text {
          textFormat: Text.PlainText
          text: strings.t("panel.password")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.64)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Row {
          width: parent.width
          spacing: Style.space(8)

          Text {
            width: parent.width - revealButton.implicitWidth - copyButton.implicitWidth - Style.space(16)
            textFormat: Text.PlainText
            text: root.showPassword ? root.hotspotPassword : "••••••••"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
          }

          Button {
            id: revealButton
            text: root.showPassword ? strings.t("panel.hide") : strings.t("panel.show")
            foreground: root.bar ? root.bar.foreground : Commons.Color.popups.text
            accent: "#69d8c0"
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
            onClicked: root.showPassword = !root.showPassword
          }

          Button {
            id: copyButton
            text: strings.t("panel.copy")
            foreground: root.bar ? root.bar.foreground : Commons.Color.popups.text
            accent: "#69d8c0"
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
            onClicked: root.bar.run("/home/hat/.local/bin/omarchy-wifi-share-copy-password")
          }
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(8)
        visible: root.editingCredentials

        Text {
          textFormat: Text.PlainText
          text: strings.t("panel.network")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.64)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        TextField {
          id: ssidInput
          width: parent.width
          text: root.editSsid
          onTextEdited: root.editSsid = text
          selectByMouse: true
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          horizontalAlignment: TextInput.AlignLeft
          padding: Style.space(8)
          background: Rectangle {
            radius: Style.space(4)
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.06)
            border.width: Style.space(1)
            border.color: ssidInput.activeFocus ? "#69d8c0" : Commons.Util.alpha(Commons.Color.popups.text, 0.16)
          }
        }

        Text {
          textFormat: Text.PlainText
          text: strings.t("panel.password")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.64)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        TextField {
          id: passwordInput
          width: parent.width
          text: root.editPassword
          onTextEdited: root.editPassword = text
          echoMode: TextInput.Password
          selectByMouse: true
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          padding: Style.space(8)
          background: Rectangle {
            radius: Style.space(4)
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.06)
            border.width: Style.space(1)
            border.color: passwordInput.activeFocus ? "#69d8c0" : Commons.Util.alpha(Commons.Color.popups.text, 0.16)
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("panel.credentialRequirements")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.58)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        Row {
          width: parent.width
          spacing: Style.space(8)

          Button {
            text: strings.t("panel.cancel")
            foreground: root.bar ? root.bar.foreground : Commons.Color.popups.text
            accent: Commons.Util.alpha(Commons.Color.popups.text, 0.5)
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY
            fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
            enabled: !root.savePending
            onClicked: {
              root.editingCredentials = false
              root.statusMessage = ""
              root.statusMessageSuccess = false
            }
          }

          Button {
            text: root.savePending ? strings.t("panel.saving") : strings.t("panel.save")
            foreground: root.bar ? root.bar.foreground : Commons.Color.popups.text
            accent: "#69d8c0"
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY
            fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
            enabled: !root.savePending
            onClicked: root.saveCredentials()
          }
        }
      }

      Switch {
        id: sharingSwitch
        width: parent.width
        visible: !root.editingCredentials
        text: root.pending ? strings.t("panel.pending")
          : root.sharingActive ? strings.t("panel.stop") : strings.t("panel.start")
        checked: root.requestedSharingActive
        enabled: root.statusReady && !root.pending && !root.savePending && !root.editingCredentials && root.serviceState !== "activating" && root.serviceState !== "deactivating"
        opacity: enabled ? 1.0 : 0.5
        spacing: Style.space(10)
        onToggled: {
          root.toggleShare()
          checked = Qt.binding(function() { return root.requestedSharingActive })
        }

        contentItem: Text {
          x: sharingSwitch.mirrored ? switchTrack.width + sharingSwitch.spacing : 0
          width: sharingSwitch.width - switchTrack.width - sharingSwitch.spacing
          height: implicitHeight
          text: sharingSwitch.text
          color: Commons.Color.popups.text
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          verticalAlignment: Text.AlignVCenter
          horizontalAlignment: sharingSwitch.mirrored ? Text.AlignRight : Text.AlignLeft
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }

        indicator: Rectangle {
          id: switchTrack
          x: sharingSwitch.mirrored ? 0 : sharingSwitch.width - width
          y: (sharingSwitch.height - height) / 2
          implicitWidth: Style.space(42)
          implicitHeight: Style.space(24)
          radius: height / 2
          color: sharingSwitch.checked ? "#69d8c0" : Commons.Util.alpha(Commons.Color.popups.text, 0.24)

          Rectangle {
            width: Style.space(18)
            height: width
            radius: width / 2
            x: sharingSwitch.checked ? parent.width - width - Style.space(3) : Style.space(3)
            y: (parent.height - height) / 2
            color: Commons.Color.popups.text
          }
        }
      }

      Text {
        visible: root.statusMessage !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.statusMessage
        color: root.statusMessageSuccess ? "#69d8c0" : "#ff7187"
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: strings.t("panel.footer")
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.58)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }

  Process {
    id: statusProcess
    command: ["/usr/bin/systemctl", "is-active", "omarchy-wifi-share.service"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.acceptStatus(text)
    }
  }

  FileView {
    id: credentialsFile
    path: Qt.resolvedUrl("credentials.json")
    printErrors: false
    onLoaded: root.loadCredentials(text())
    onLoadFailed: root.loadCredentials("")
    onSaved: {
      if (root.restoringCredentials) {
        root.restoringCredentials = false
        return
      }
      if (root.savePending) credentialApplyProcess.running = true
    }
    onSaveFailed: {
      if (root.restoringCredentials) {
        root.restoringCredentials = false
        return
      }
      root.savePending = false
      root.statusMessage = strings.t("panel.saveFailure")
      root.statusMessageSuccess = false
    }
  }

  Process {
    id: credentialApplyProcess
    command: ["pkexec", "/usr/local/libexec/omarchy-wifi-share-configure"]
    onExited: function(exitCode, exitStatus) { root.finishCredentialSave(exitCode) }
  }

  Timer {
    interval: 1800
    repeat: true
    running: root.popupOpen
    onTriggered: root.refreshStatus()
  }

  Timer {
    id: toggleTimeout
    interval: 30000
    repeat: false
    onTriggered: {
      root.pending = false
      root.statusMessage = strings.t("panel.timeout")
      root.statusMessageSuccess = false
      root.refreshStatus()
    }
  }
}