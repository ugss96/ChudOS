//@ pragma UseQApplication
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Layouts

Scope {
  id: root
  property string pos: "top"
  property bool edge: true
  property var activeWs: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.activeWorkspace : null
  property string activeTitle: Hyprland.activeToplevel ? (Hyprland.activeToplevel.title || "") : ""
  function isAllowedPlayer(p) {
    if (!p) return false;
    var id = ((p.identity || "") + " " + (p.desktopEntry || "") + " " + (p.dbusName || "")).toLowerCase();
    return id.indexOf("spotify") !== -1 || id.indexOf("soundcloud") !== -1 || id.indexOf("better") !== -1;
  }
  property var player: {
    var vals = Mpris.players.values;
    for (var i = 0; i < vals.length; i++) if (isAllowedPlayer(vals[i])) return vals[i];
    return null;
  }
  property bool showMusic: !!(player && ((player.trackTitle||"").trim().length > 0 || (player.trackArtist||"").trim().length > 0))
  property string track: {
    if (!player) return ""
    var a=(player.trackArtist||"").trim(), t=(player.trackTitle||"").trim();
    return (a&&t) ? (a+"  •  "+t) : (t||a)
  }
  property bool vertical: pos === "left" || pos === "right"

  Timer { interval: 1500; running: true; repeat: true; onTriggered: { readBar.running=false; readBar.running=true } }
  Process {
    id: readBar
    command: ["sh","-lc","cat ~/.config/chudos/bar.json 2>/dev/null || echo '{\"position\":\"top\",\"edge\":true}'"]
    stdout: SplitParser { onRead: data => { try { var j=JSON.parse(data); if(j.position) root.pos=j.position; if(j.edge!==undefined) root.edge=!!j.edge } catch(e){} } }
    Component.onCompleted: running = true
  }

  // update indicator
  property string updText: ""
  property string updClass: ""
  Process {
    id: updPoll
    command: ["sh","-lc","~/.local/bin/chudos-update-indicator --check 2>/dev/null || chudos-update-indicator --check 2>/dev/null || echo ''"]
    stdout: SplitParser {
      onRead: data => {
        try { var j=JSON.parse(data); root.updText=j.text||""; root.updClass=j.class||"" } catch(e) { root.updText=""; root.updClass="" }
      }
    }
    Component.onCompleted: running = true
  }
  Timer { interval: 60000; running: true; repeat: true; onTriggered: { updPoll.running=false; updPoll.running=true } }

  function runDetached(cmd) { launcher.command=["sh","-lc",cmd+" >/dev/null 2>&1 &"]; launcher.running=true }
  Process { id: launcher; onExited: running=false }

  function goWs(n) {
    try { Hyprland.dispatch("hl.dsp.focus({ workspace = " + n + " })") }
    catch(e) { runDetached("hyprctl eval 'hl.dsp.focus({ workspace = " + n + " })'") }
  }

  Variants {
    model: Quickshell.screens
    PanelWindow {
      id: bar
      required property var modelData
      screen: modelData
      color: "transparent"
      exclusionMode: ExclusionMode.Auto
      anchors {
        top: root.pos==="top"||root.pos==="left"||root.pos==="right"
        bottom: root.pos==="bottom"||root.pos==="left"||root.pos==="right"
        left: root.pos==="left"||root.pos==="top"||root.pos==="bottom"
        right: root.pos==="right"||root.pos==="top"||root.pos==="bottom"
      }
      margins { top: root.edge?(root.pos==="bottom"?0:0):10; bottom: root.edge?(root.pos==="top"?0:0):10; left: root.edge?(root.pos==="right"?0:0):14; right: root.edge?(root.pos==="left"?0:0):14 }
      implicitHeight: root.vertical ? 0 : 40
      implicitWidth: root.vertical ? 56 : 0

      Rectangle {
        id: frame
        anchors.fill: parent
        radius: root.edge ? 0 : 20
        color: "#7810161c"
        border.width: 1
        border.color: "#38ffffff"

        // frosted layers
        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: root.edge ? 0 : 19; color: "#2dffffff"; border.width: 0 }
        Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 1; height: 1; color: "#52ffffff"; visible: !root.edge }
        Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 1; height: 1; color: "#22000000"; visible: !root.edge }

        Rectangle {
          id: musicPill
          visible: root.showMusic && !root.vertical
          enabled: visible
          opacity: visible ? 1 : 0
          z: 20
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          height: 28
          width: visible ? Math.min(parent.width - 260, musicText.implicitWidth + 34) : 0
          radius: 14
          color: musicMa.containsMouse ? "#36ffffff" : "#1affffff"
          border.width: 1; border.color: musicMa.containsMouse ? "#40ffffff" : "#24ffffff"
          Behavior on opacity { NumberAnimation { duration: 180 } }
          Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
          Behavior on color { ColorAnimation { duration: 140 } }
          Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "󰎈"; color: "#f2f7fa"; font.pixelSize: 12; font.family: "JetBrainsMono Nerd Font" }
          Text { id: musicText; anchors.centerIn: parent; anchors.horizontalCenterOffset: 6; width: Math.max(0, parent.width - 36); horizontalAlignment: Text.AlignHCenter; text: root.track
            color: "#f5f8fa"; font.pixelSize: 12; font.family: "JetBrainsMono Nerd Font"; font.bold: true; elide: Text.ElideNone; maximumLineCount: 1 }
          MouseArea { id: musicMa; anchors.fill: parent; enabled: musicPill.visible; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("chudos-music --toggle") }
        }

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: 14; anchors.rightMargin: 14; anchors.topMargin: 5; anchors.bottomMargin: 5
          spacing: 10
          visible: !root.vertical

          // left
          Rectangle {
            width: 30; height: 28; radius: 10
            color: actMa.containsMouse ? "#38ffffff" : "#14ffffff"
            border.width: 1; border.color: actMa.containsMouse ? "#4affffff" : "#1fffffff"
            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on border.color { ColorAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: "☰"; color: "#f4f8fa"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: actMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton|Qt.RightButton
              onClicked: (m)=> m.button===Qt.RightButton ? runDetached("chudos-menu") : runDetached("chudos-actions") }
          }


          RowLayout {
            spacing: 6
            Repeater {
              model: [1,2,3,4,5,6,7,8,9]
              delegate: Rectangle {
                id: wsItem
                required property int modelData
                property bool active: root.activeWs && root.activeWs.id === modelData
                Layout.preferredWidth: active ? 30 : 10
                Layout.preferredHeight: 10
                radius: 5
                color: active ? "#f0f4f7" : (wsMa.containsMouse ? "#8fffffff" : "#40ffffff")
                border.width: 0
                scale: wsMa.pressed ? 0.9 : 1.0
                Behavior on Layout.preferredWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 140 } }
                Behavior on scale { NumberAnimation { duration: 90 } }
                MouseArea {
                  id: wsMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  acceptedButtons: Qt.LeftButton
                  onClicked: root.goWs(wsItem.modelData)
                }
              }
            }
          }

          Text { Layout.fillWidth: true; Layout.maximumWidth: 320; text: root.activeTitle; color: "#a9c3ccd2"; font.pixelSize: 11; font.family: "JetBrainsMono Nerd Font"; elide: Text.ElideRight; maximumLineCount: 1
            opacity: root.activeTitle.length > 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } } }

          Item { Layout.fillWidth: true }
          Item { Layout.preferredWidth: root.showMusic ? Math.min(bar.width - 520, musicText.implicitWidth + 28) : 0; Layout.preferredHeight: 26 }
          Item { Layout.fillWidth: true }

          // tray (background apps)
          Row {
            spacing: 4
            Repeater {
              model: SystemTray.items
              delegate: Rectangle {
                id: trayItem
                required property SystemTrayItem modelData
                width: 24; height: 24; radius: 8
                color: trayMa.containsMouse ? "#2effffff" : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
                Image {
                  anchors.centerIn: parent
                  width: 16; height: 16
                  source: trayItem.modelData.icon
                  sourceSize.width: 16; sourceSize.height: 16
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  asynchronous: true
                }
                QsMenuAnchor {
                  id: trayMenu
                  menu: trayItem.modelData.menu
                  anchor.window: bar
                  anchor.rect.x: trayItem.mapToItem(frame, trayItem.width / 2, 0).x
                  anchor.rect.y: trayItem.mapToItem(frame, 0, trayItem.height).y
                  anchor.rect.width: 1
                  anchor.rect.height: 1
                }
                MouseArea {
                  id: trayMa
                  anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                  onClicked: (m) => {
                    if (m.button === Qt.LeftButton) trayItem.modelData.activate()
                    else if (m.button === Qt.RightButton) {
                      if (trayItem.modelData.menu) trayMenu.open()
                      else trayItem.modelData.secondaryActivate()
                    } else trayItem.modelData.secondaryActivate()
                  }
                }
              }
            }
          }

          // updater (like waybar)
          Rectangle {
            visible: root.updText !== ""
            width: visible ? (updLabel.implicitWidth + 18) : 0
            height: 24; radius: 10
            color: updMa.containsMouse ? "#38ffffff" : "#14ffffff"
            border.width: 1; border.color: root.updClass === "available" ? "#55ffffff" : "#20ffffff"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { id: updLabel; anchors.centerIn: parent; text: root.updText; color: "#eef3f6"; font.pixelSize: 11; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: updMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("chudos-update-indicator --update") }
          }

          // wallpaper
          Rectangle {
            width: 28; height: 26; radius: 10
            color: wallMa.containsMouse ? "#2affffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: "󰸉"; color: wallMa.containsMouse ? "#ffffff" : "#dde7ec"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: wallMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("waypaper") }
          }

          // stats
          Rectangle {
            width: 28; height: 26; radius: 10
            color: statsMa.containsMouse ? "#2affffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: "󰄨"; color: statsMa.containsMouse ? "#ffffff" : "#dde7ec"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: statsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("chudos-stats --toggle") }
          }

          // volume
          Rectangle {
            id: volBtn
            width: 28; height: 26; radius: 10
            color: volMa.containsMouse ? "#2affffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: "󰕾"; color: volMa.containsMouse ? "#ffffff" : "#dde7ec"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: volMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              onClicked: (m) => {
                if (m.button === Qt.RightButton) runDetached("pavucontrol")
                else runDetached("QT_STYLE_OVERRIDE=Fusion QT_QUICK_CONTROLS_STYLE=org.kde.desktop kcmshell6 kcm_pulseaudio || pavucontrol")
              }
            }
          }

          // network
          Rectangle {
            width: 28; height: 26; radius: 10
            color: netMa.containsMouse ? "#2affffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: "󰖩"; color: netMa.containsMouse ? "#ffffff" : "#dde7ec"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: netMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("nm-connection-editor") }
          }

          Rectangle {
            width: 108; height: 26; radius: 10
            color: clockMa.containsMouse ? "#26ffffff" : "#10ffffff"
            border.width: 1; border.color: clockMa.containsMouse ? "#34ffffff" : "#14ffffff"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { id: clock; anchors.centerIn: parent; color: "#f6f9fb"; font.pixelSize: 11; font.family: "JetBrainsMono Nerd Font"; font.bold: true
              text: Qt.formatDateTime(new Date(), "ddd  hh:mm") }
            Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.text = Qt.formatDateTime(new Date(), "ddd  hh:mm") }
            MouseArea { id: clockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("chudos-actions") }
          }

          Rectangle {
            width: 28; height: 26; radius: 10
            color: pwrMa.containsMouse ? "#eef2f5" : "transparent"
            border.width: 1; border.color: pwrMa.containsMouse ? "#eef2f5" : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: "⏻"; color: pwrMa.containsMouse ? "#111111" : "#e8edef"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font" }
            MouseArea { id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: runDetached("wlogout") }
          }
        }
      }
    }
  }
}
