import QtQuick
import qs.Commons
import qs.Ui

// Omnia in the bar: a bell with an unread count. Left click opens the center,
// right click toggles Do Not Disturb, middle click marks everything read.
BarWidget {
  id: root
  moduleName: "io.github.d4c.omnia"

  readonly property string pluginId: "io.github.d4c.omnia"

  // The service is our own plugin's backend, reached through the scoped shell
  // facade. It is null until the service has loaded or when it is disabled.
  property var service: null

  readonly property int unread: service ? Number(service.unreadCount) : 0
  readonly property bool dnd: service ? service.doNotDisturb === true : false
  readonly property string badgeStyle: setting("badgeStyle", "count")

  function refreshService() {
    var next = bar && bar.shell ? bar.shell.serviceFor(root.pluginId) : null
    if (next !== root.service) root.service = next
  }

  // The service has no shell.json entry of its own, so it takes this one's.
  // The bar's edge and thickness go with it, so heads-up cards hang clear of
  // the bar on the sides they touch.
  function handOver() {
    if (!service) return
    service.settings = root.settings || ({})
    service.barEdge = root.bar && root.bar.position ? String(root.bar.position) : "top"
    service.barThickness = Number(root.barSize) || 0
    service.panelOpen = root.opened
  }

  // Shape contract for shell.summon/hide/toggle routing: the bar-widget root
  // owns open/close/opened, even though the panel renders the card.
  readonly property bool opened: panel.opened

  function open() { panel.open() }
  function close() { panel.close() }
  function togglePanel() { panel.toggle() }

  readonly property bool popoutSwitchClosing: panel.popoutSwitchClosing

  function closeForPopoutSwitch() { panel.closeForPopoutSwitch() }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: refreshService()
  onServiceChanged: handOver()
  onSettingsChanged: handOver()
  onOpenedChanged: if (root.service) root.service.panelOpen = root.opened
  Component.onCompleted: refreshService()

  // Services load before widgets at shell startup, but a plugin enabled while
  // the shell is live can register later.
  Timer {
    interval: 1000
    repeat: true
    running: root.service === null
    onTriggered: root.refreshService()
  }

  ShellIpc {
    target: "omnia.panel"

    function open(): void { root.broadcast("open") }
    function close(): void { root.broadcast("close") }
    function show(): void { root.broadcast("open") }
    function hide(): void { root.broadcast("close") }
    function toggle(): void { root.broadcast("togglePanel") }
    function isOpen(): string { return root.opened ? "open" : "closed" }
  }

  // The panel root is cheap; its content is built lazily by KeyboardPanel the
  // first time it opens.
  OmniaPanel {
    id: panel
    visible: false
    bar: root.bar
    settings: root.settings
    anchorItem: button
    hostWidget: root
    service: root.service
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.dnd ? "\uf1f6" : "\uf0f3"
    active: root.unread > 0 && !root.dnd
    labelText: !root.vertical && root.badgeStyle === "count" && root.unread > 0
      ? (root.unread > 99 ? "99+" : String(root.unread))
      : ""
    tooltipText: {
      if (!root.service) return "Omnia: notification service is not running"
      if (root.dnd) return "Omnia: notifications muted" + (root.unread > 0 ? " · " + root.unread + " waiting" : "")
      if (root.unread > 0) return root.unread + " unread · click for Omnia"
      return "Omnia notifications"
    }

    onPressed: function(b) {
      if (!root.service) {
        root.refreshService()
        return
      }
      if (b === Qt.RightButton) root.service.toggleDoNotDisturb()
      else if (b === Qt.MiddleButton) root.service.markAllRead()
      else root.togglePanel()
    }
  }
}
