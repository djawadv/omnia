pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "Model.js" as Model

// The Omnia center: a themed popup anchored to the bar icon. All state lives
// in Service.qml; this file only reads it and asks it to change.
Panel {
  id: root
  moduleName: "io.github.d4c.omnia"
  // The bar widget owns the omnia.panel IPC target so a command reaches every
  // monitor's center rather than only the first instance to register.
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null
  property string query: ""
  property double nowTick: Date.now()

  readonly property bool groupedByApp: setting("groupByApp", true) === true
  readonly property bool compact: setting("density", "comfortable") === "compact"
  readonly property string timeFormat: setting("timeFormat", "auto")
  readonly property int panelWidth: Math.max(320, Math.min(560, Number(setting("panelWidth", 420)) || 420))

  readonly property var allItems: service ? (service.items || []) : []
  readonly property var visibleItems: Model.filterItems(allItems, query)
  readonly property var groupModel: Model.groups(visibleItems, groupedByApp)
  readonly property int total: allItems.length
  readonly property int unread: service ? Number(service.unreadCount) : 0
  readonly property bool dnd: service ? service.doNotDisturb === true : false

  readonly property color contentForeground: Commons.Color.popups.text
  readonly property color contentAccent: Commons.Color.accent
  readonly property color contentUrgent: Commons.Color.urgent

  function open() {
    root.controller.show()
    root.nowTick = Date.now()
    // A center is an inbox: opening it is reading it.
    if (root.service) root.service.markAllRead()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]

    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.service) root.service.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function toggleGrouping() {
    root.persistSettings({ groupByApp: !root.groupedByApp })
  }

  function toggleDensity() {
    root.persistSettings({ density: root.compact ? "comfortable" : "compact" })
  }

  // Clearing plays the list out first, then drops it, so rows do not vanish
  // under the pointer. The store is emptied once they are already gone.
  readonly property int clearOutDuration: Style.duration(140)
  property bool clearing: false

  function clearAll() {
    if (!root.service || root.clearing || root.total === 0) return
    root.clearing = true
    clearTimer.restart()
  }

  Timer {
    id: clearTimer
    interval: root.clearOutDuration
    onTriggered: {
      root.clearing = false
      if (root.service) root.service.clear()
    }
  }

  onOpenedChanged: if (root.opened) root.nowTick = Date.now()

  Timer {
    interval: 30000
    repeat: true
    running: root.opened
    onTriggered: root.nowTick = Date.now()
  }

  // The center is an inbox: something arriving while it is on screen is
  // already being read, so opening it again should not leave a badge behind.
  Connections {
    target: root.service
    function onItemsChanged() {
      if (!root.opened || !root.service) return
      Qt.callLater(function() {
        if (root.opened && root.service) root.service.markAllRead()
      })
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(root.panelWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: Component {
      PanelKeyCatcher {
        id: catcher
        implicitHeight: layoutColumn.implicitHeight
        blocked: searchInput.activeFocus

        onCloseRequested: root.close()
        onTextKey: function(text) {
          if (text === "/") {
            searchInput.forceActiveFocus()
          } else if (text === "d" || text === "D") {
            if (root.service) root.service.toggleDoNotDisturb()
          } else if (text === "c" || text === "C") {
            root.clearAll()
          }
        }

        Column {
          id: layoutColumn
          width: parent.width
          spacing: Style.space(9)

          // ---- header ---------------------------------------------------
          Item {
            width: parent.width
            height: Math.max(titleColumn.implicitHeight, headerActions.implicitHeight)

            Column {
              id: titleColumn
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - headerActions.width - Style.space(8)
              spacing: Style.space(2)

              Text {
                text: "OMNIA"
                textFormat: Text.PlainText
                color: root.contentForeground
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                font.bold: true
                font.letterSpacing: 2
              }

              Text {
                width: parent.width
                text: {
                  var parts = []
                  parts.push(root.total === 1 ? "1 notification" : root.total + " notifications")
                  if (root.unread > 0) parts.push(root.unread + " unread")
                  if (root.dnd) parts.push("muted")
                  return parts.join(" · ")
                }
                textFormat: Text.PlainText
                color: Qt.darker(root.contentForeground, 1.45)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                maximumLineCount: 1
              }
            }

            Row {
              id: headerActions
              anchors.right: parent.right
              anchors.top: parent.top
              spacing: Style.space(2)

              PanelActionButton {
                iconText: root.dnd ? "\uf1f6" : "\uf0f3"
                tooltipText: root.dnd ? "Turn Do Not Disturb off" : "Turn Do Not Disturb on"
                foreground: root.dnd ? root.contentUrgent : root.contentForeground
                hoverColor: root.dnd ? root.contentForeground : root.contentAccent
                fontFamily: Style.font.family
                enabled: root.service !== null
                onClicked: if (root.service) root.service.toggleDoNotDisturb()
              }

              PanelActionButton {
                iconText: "\uf1f8"
                tooltipText: "Clear all notifications"
                foreground: root.contentForeground
                hoverColor: root.contentUrgent
                fontFamily: Style.font.family
                enabled: root.service !== null && root.total > 0
                onClicked: root.clearAll()
              }
            }
          }

          // ---- daemon status -------------------------------------------
          BorderSurface {
            width: parent.width
            height: statusColumn.implicitHeight + Style.space(16)
            visible: !root.service || !root.service.serverReady
            radius: Style.cornerRadius
            color: Style.normalFillFor(root.contentForeground, root.contentAccent, root.contentUrgent)
            borderSpec: Border.controlSpec("normal", root.contentForeground, root.contentAccent)

            Column {
              id: statusColumn
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(8)
              spacing: Style.space(4)

              Text {
                width: parent.width
                text: {
                  if (!root.service) return "Omnia's service is not running."
                  if (root.service.serverError) return "The notification daemon could not start."
                  if (root.service.daemonBlocked) return "Another notification daemon owns the bus."
                  return "Starting the notification daemon…"
                }
                textFormat: Text.PlainText
                color: root.contentForeground
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                wrapMode: Text.WordWrap
              }

              Text {
                width: parent.width
                text: {
                  if (!root.service) return "Enable io.github.d4c.omnia, then reload omarchy-shell."
                  if (root.service.daemonBlocked) return "Disable omarchy.notifications, then retry. Omnia will take over the notification bus."
                  if (root.service.serverError) return "Check the omarchy-shell log, then retry."
                  return "Notifications sent now may not be delivered until it is ready."
                }
                textFormat: Text.PlainText
                color: Qt.darker(root.contentForeground, 1.4)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }

              Button {
                text: "Retry"
                bordered: true
                visible: root.service !== null && (root.service.daemonBlocked || root.service.serverError)
                fontSize: Style.font.bodySmall
                foreground: root.contentForeground
                accent: root.contentAccent
                fontFamily: Style.font.family
                onClicked: if (root.service) root.service.retryDaemon()
              }
            }
          }

          // ---- search ---------------------------------------------------
          TextField {
            id: searchInput
            width: parent.width
            placeholderText: "Search notifications"
            visible: root.service !== null
            foreground: root.contentForeground
            accent: root.contentAccent
            font.family: Style.font.family
            onTextChanged: root.query = text
            Keys.onEscapePressed: function(event) {
              if (searchInput.text !== "") searchInput.text = ""
              else root.close()
              event.accepted = true
            }
          }

          // ---- list -----------------------------------------------------
          Flickable {
            id: list
            width: parent.width
            height: Math.min(listColumn.implicitHeight, Style.space(360))
            contentWidth: width
            contentHeight: listColumn.implicitHeight
            clip: true
            visible: listColumn.implicitHeight > 0
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            // The list keeps its offset while the panel is hidden, which can
            // leave the newest arrival above the fold on the next open.
            Connections {
              target: root
              function onOpenedChanged() {
                if (root.opened) list.contentY = 0
              }
            }

            // Clear-all: the list sinks a little and fades before it is emptied.
            opacity: root.clearing ? 0 : 1
            Behavior on opacity {
              NumberAnimation { duration: root.clearOutDuration; easing.type: Easing.OutCubic }
            }

            transform: Translate {
              y: root.clearing ? -Style.space(6) : 0
              Behavior on y {
                NumberAnimation { duration: root.clearOutDuration; easing.type: Easing.OutCubic }
              }
            }

            Column {
              id: listColumn
              width: list.width
              spacing: Style.space(6)

              Repeater {
                model: root.groupModel

                delegate: Column {
                  id: groupColumn
                  required property var modelData
                  width: listColumn.width
                  spacing: Style.space(4)

                  Item {
                    width: parent.width
                    height: groupHeader.visible ? groupHeader.implicitHeight + Style.space(5) : 0
                    visible: groupColumn.modelData.header === true

                    Text {
                      id: groupHeader
                      anchors.left: parent.left
                      anchors.bottom: parent.bottom
                      text: {
                        var name = String(groupColumn.modelData.app || "Other")
                        var count = groupColumn.modelData.entries.length
                        return name.toUpperCase() + "  ·  " + count
                      }
                      textFormat: Text.PlainText
                      color: Qt.darker(root.contentForeground, 1.5)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      font.letterSpacing: 1
                    }
                  }

                  Repeater {
                    model: groupColumn.modelData.entries

                    delegate: NotificationRow {
                      required property var modelData
                      width: groupColumn.width
                      entry: modelData
                      compact: root.compact
                      foreground: root.contentForeground
                      accent: root.contentAccent
                      urgent: root.contentUrgent
                      fontFamily: Style.font.family
                      timeFormat: root.timeFormat
                      nowTick: root.nowTick
                      onDismissRequested: if (root.service) root.service.dismiss(modelData.id)
                      onActivated: if (root.service) root.service.activate(modelData.id)
                      onActionRequested: function(identifier) {
                        if (root.service) root.service.invokeAction(modelData.id, identifier)
                      }
                    }
                  }
                }
              }
            }
          }

          // ---- empty state ----------------------------------------------
          Column {
            width: parent.width
            visible: root.visibleItems.length === 0
            spacing: Style.space(5)
            topPadding: Style.space(12)
            bottomPadding: Style.space(12)

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: root.query !== "" ? "\uf002" : (root.dnd ? "\uf1f6" : "\uf0f3")
              textFormat: Text.PlainText
              color: Qt.darker(root.contentForeground, 1.7)
              font.family: Style.font.family
              font.pixelSize: Style.font.display
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: {
                if (root.query !== "") return "No matches"
                if (!root.service || !root.service.serverReady) return "No notifications yet"
                return root.dnd ? "Do Not Disturb is on" : "All clear"
              }
              textFormat: Text.PlainText
              color: root.contentForeground
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: {
                if (root.query !== "") return "Try a different word."
                if (!root.service || !root.service.serverReady) return "They will appear here once the notification daemon is active."
                return root.dnd ? "Notifications still collect here while they are muted." : "New notifications will collect here."
              }
              textFormat: Text.PlainText
              color: Qt.darker(root.contentForeground, 1.4)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }
          }

          // ---- footer ---------------------------------------------------
          Item {
            width: parent.width
            height: Math.max(footerActions.implicitHeight, keptLabel.implicitHeight)

            Row {
              id: footerActions
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)

              Button {
                text: root.groupedByApp ? "Grouped" : "Flat"
                tooltipText: "Group notifications by application"
                bordered: true
                fontSize: Style.font.caption
                horizontalPadding: Style.space(7)
                verticalPadding: Style.space(2)
                foreground: root.contentForeground
                accent: root.contentAccent
                fontFamily: Style.font.family
                onClicked: root.toggleGrouping()
              }

              Button {
                text: root.compact ? "Compact" : "Comfortable"
                tooltipText: "Row density"
                bordered: true
                fontSize: Style.font.caption
                horizontalPadding: Style.space(7)
                verticalPadding: Style.space(2)
                foreground: root.contentForeground
                accent: root.contentAccent
                fontFamily: Style.font.family
                onClicked: root.toggleDensity()
              }
            }

            Text {
              id: keptLabel
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.total === 1 ? "1 kept" : root.total + " kept"
              textFormat: Text.PlainText
              color: Qt.darker(root.contentForeground, 1.6)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }
}
