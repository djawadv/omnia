pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One heads-up card for a new arrival. It previews what the center will hold:
// plain-text summary and body, plus the sender's icon name looked up through
// the theme. Actions stay in the center; clicking the card opens it.
BorderSurface {
  id: root

  property var entry: ({})
  // Milliseconds on screen; 0 keeps the card until it is dismissed.
  property int duration: 8000

  signal activated()
  signal closed()

  readonly property bool critical: entry ? Number(entry.urgency) === 2 : false
  readonly property string appText: entry && entry.app ? String(entry.app) : "Notification"
  readonly property color foreground: Commons.Color.notifications.text
  readonly property color accent: Commons.Color.notifications.countdown
  readonly property color urgent: Commons.Color.urgent
  readonly property int paddingSize: Style.space(10)

  readonly property int fadeIn: Style.duration(180)
  readonly property int fadeOut: Style.duration(120)

  // Set only while the card is going away; the overlay drops it afterwards.
  property bool leaving: false

  function leave() {
    if (leaving) return
    leaving = true
    removal.start()
  }

  Timer {
    id: removal
    interval: root.fadeOut
    onTriggered: root.closed()
  }

  Timer {
    interval: root.duration
    running: root.duration > 0 && !root.leaving
    onTriggered: root.leave()
  }

  function darken(amount) {
    return Qt.darker(root.foreground, amount)
  }

  // A heads-up card floats over the desktop, so it gets a solid surface: the
  // theme's notification background with its alpha forced to 1. A translucent
  // card would let the wallpaper, and the compositor's blur behind it, show
  // through the text.
  readonly property color surfaceColor: {
    var base = Commons.Color.notifications.background
    return Qt.rgba(base.r, base.g, base.b, 1.0)
  }

  radius: Style.cornerRadius
  color: root.surfaceColor
  borderSpec: Border.surfaceSpec("notifications", "border", Commons.Color.notifications.border,
                                 Math.max(1, Style.space(2)))
  implicitWidth: Style.space(360)
  implicitHeight: content.implicitHeight + root.paddingSize * 2
  clip: true

  // Fades in once, and out again when it goes.
  property bool entered: false
  opacity: root.entered && !root.leaving ? 1 : 0
  Component.onCompleted: entered = true

  Behavior on opacity {
    NumberAnimation {
      duration: root.leaving ? root.fadeOut : root.fadeIn
      easing.type: Easing.OutCubic
    }
  }

  // The card lifts a few pixels as it goes, so a dismissal reads as motion
  // rather than a blink.
  transform: Translate {
    y: root.leaving ? -Style.space(4) : 0
    Behavior on y {
      NumberAnimation {
        duration: root.leaving ? root.fadeOut : root.fadeIn
        easing.type: Easing.OutCubic
      }
    }
  }

  HoverHandler { id: hover }

  // Hover feedback is a tint over the solid surface, not a replacement for it.
  Rectangle {
    anchors.fill: parent
    color: Style.hoverFillFor(root.foreground, root.accent, root.urgent)
    opacity: hover.hovered ? 1 : 0
    visible: opacity > 0
    Behavior on opacity {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
  }

  // Critical cards carry their urgency on the leading edge, as in the center.
  Rectangle {
    width: Math.max(2, Style.space(3))
    radius: width / 2
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.topMargin: root.paddingSize
    anchors.bottomMargin: root.paddingSize
    color: root.critical ? root.urgent : "transparent"
  }

  Column {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.leftMargin: root.paddingSize + (root.critical ? Style.space(5) : 0)
    anchors.rightMargin: root.paddingSize
    anchors.topMargin: root.paddingSize
    spacing: Style.space(4)

    Row {
      id: mainRow
      width: parent.width
      spacing: Style.space(9)

      Rectangle {
        id: iconSlot
        width: Style.space(26)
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
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: !appIcon.visible
          text: "\uf0f3"
          color: root.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Column {
        id: textColumn
        width: mainRow.width - iconSlot.width - mainRow.spacing
        spacing: Style.space(3)

        Item {
          id: header
          width: parent.width
          height: Math.max(appName.implicitHeight, closeButton.height)

          Text {
            id: appName
            anchors.left: parent.left
            anchors.right: closeButton.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            text: root.appText
            textFormat: Text.PlainText
            color: root.darken(1.5)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
            maximumLineCount: 1
          }

          PanelActionButton {
            id: closeButton
            anchors.right: parent.right
            anchors.top: parent.top
            iconText: "\uf00d"
            tooltipText: "Hide this card"
            size: Style.space(18)
            fontSize: Style.font.caption
            foreground: root.darken(1.3)
            hoverColor: root.urgent
            fontFamily: Style.font.family
            // Same exit as auto-expiry: fade and drift, then drop the card.
            onClicked: root.leave()
          }
        }

        Text {
          width: parent.width
          text: root.entry ? String(root.entry.summary || "") : ""
          textFormat: Text.PlainText
          color: root.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
          visible: text !== ""
        }

        Text {
          width: parent.width
          text: root.entry ? String(root.entry.body || "") : ""
          textFormat: Text.PlainText
          color: root.darken(1.35)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
          visible: text !== ""
        }
      }
    }
  }

  // Behind the content so the close button gets its clicks first.
  MouseArea {
    anchors.fill: parent
    z: -1
    cursorShape: Qt.PointingHandCursor
    onClicked: root.activated()   // Runs the app's default action, not the center.
  }
}
