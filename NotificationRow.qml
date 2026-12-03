pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "Model.js" as Model

// One stored notification. The card never trusts its sender for anything but
// text and an icon name: bodies are plain text, icons are looked up through the
// theme, and actions are fixed buttons.
BorderSurface {
  id: root

  property var entry: ({})
  property bool compact: false
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property string fontFamily: Style.font.family
  property string timeFormat: "auto"
  property int nowTick: Date.now()

  signal dismissRequested()
  signal actionRequested(string identifier)
  signal activated()

  readonly property var actions: entry && entry.actions ? entry.actions : []
  readonly property bool critical: entry ? Number(entry.urgency) === 2 : false
  readonly property string appText: entry && entry.app ? entry.app : "Notification"
  readonly property string timeText: entry ? Model.relativeTime(entry.ts, nowTick, timeFormat) : ""
  readonly property real paddingSize: compact ? Style.space(8) : Style.space(10)

  padding: paddingSize
  radius: Style.cornerRadius
  color: hover.hovered
    ? Style.hoverFillFor(foreground, accent, urgent)
    : Style.normalFillFor(foreground, accent, urgent)
  borderSpec: Border.none()
  implicitWidth: 200
  implicitHeight: contentColumn.implicitHeight + padding * 2
  clip: true

  HoverHandler { id: hover }

  // Clicking the row itself runs the sender's default action, the way the
  // notification would behave; its buttons sit above this and still win.
  MouseArea {
    anchors.fill: parent
    z: -1
    cursorShape: Qt.PointingHandCursor
    onClicked: root.activated()
  }

  Rectangle {
    width: Math.max(2, Style.space(3))
    radius: width / 2
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.topMargin: root.padding
    anchors.bottomMargin: root.padding
    color: root.critical ? root.urgent : "transparent"
  }

  Column {
    id: contentColumn
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.leftMargin: root.padding + (root.critical ? Style.space(5) : 0)
    anchors.rightMargin: root.padding
    anchors.topMargin: root.padding
    spacing: Style.space(5)

    Row {
      id: mainRow
      width: parent.width
      spacing: Style.space(9)

      Rectangle {
        id: iconSlot
        width: root.compact ? Style.space(26) : Style.space(30)
        height: width
        radius: Style.cornerRadius
        color: Style.normalFillFor(root.foreground, root.accent, root.urgent)

        Image {
          id: appIcon
          anchors.fill: parent
          anchors.margins: Style.space(5)
          visible: status === Image.Ready
          asynchronous: true
          smooth: true
          fillMode: Image.PreserveAspectFit
          source: root.entry && root.entry.icon ? Quickshell.iconPath(root.entry.icon, true) : ""
        }

        Text {
          anchors.centerIn: parent
          visible: !appIcon.visible
          text: "\uf0f3"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }

      Column {
        id: textColumn
        width: mainRow.width - iconSlot.width - mainRow.spacing
        spacing: Style.space(3)

        Item {
          id: header
          width: parent.width
          height: Math.max(appName.implicitHeight, timeLabel.implicitHeight, closeButton.implicitHeight)

          Text {
            id: appName
            anchors.left: parent.left
            anchors.right: timeLabel.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            text: root.appText
            textFormat: Text.PlainText
            color: Qt.darker(root.foreground, 1.5)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
            maximumLineCount: 1
          }

          Text {
            id: timeLabel
            anchors.right: closeButton.left
            anchors.rightMargin: Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            text: root.timeText
            textFormat: Text.PlainText
            color: Qt.darker(root.foreground, 1.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          PanelActionButton {
            id: closeButton
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: (parent.height - height) / 2
            iconText: "\uf00d"
            tooltipText: "Dismiss"
            size: root.compact ? Style.space(18) : Style.space(20)
            fontSize: Style.font.caption
            foreground: Qt.darker(root.foreground, 1.3)
            hoverColor: root.urgent
            fontFamily: root.fontFamily
            onClicked: root.dismissRequested()
          }
        }

        Text {
          width: parent.width
          text: root.entry ? String(root.entry.summary || "") : ""
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          wrapMode: Text.WordWrap
          maximumLineCount: root.compact ? 1 : 2
          elide: Text.ElideRight
          visible: text !== ""
        }

        Text {
          width: parent.width
          text: root.entry ? String(root.entry.body || "") : ""
          textFormat: Text.PlainText
          color: Qt.darker(root.foreground, 1.35)
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
          maximumLineCount: root.compact ? 1 : 4
          elide: Text.ElideRight
          visible: text !== ""
        }

        Flow {
          width: parent.width
          spacing: Style.space(5)
          visible: root.actions.length > 0

          Repeater {
            model: root.actions

            delegate: Button {
              required property var modelData
              text: String(modelData.text || "")
              bordered: true
              fontSize: Style.font.bodySmall
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(2)
              foreground: root.foreground
              accent: root.accent
              tooltipText: text
              onClicked: root.actionRequested(String(modelData.id || ""))
            }
          }
        }
      }
    }
  }
}
