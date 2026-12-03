pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Commons
import qs.Commons as Commons

import "Model.js" as Model

// Omnia's notification backend. It lives inside the long-lived omarchy-shell
// process and owns org.freedesktop.Notifications only when no other daemon
// does, so enabling Omnia beside omarchy.notifications cannot leave the bus
// name half-registered. The center is fed from here; the bar widget never
// talks to D-Bus itself.
Item {
  id: service
  visible: false

  // Injected by omarchy-shell for an installed plugin.
  property var shell: null
  // Handed over by BarWidget.qml so the store follows the widget settings even
  // when the panel has never been opened.
  property var settings: ({})

  readonly property string pluginId: "io.github.d4c.omnia"

  // ---- daemon lifecycle ---------------------------------------------------

  property bool serverReady: false
  property bool daemonBlocked: false
  property bool serverError: false
  property int attempts: 0
  readonly property int maxAttempts: 40

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function startServer() {
    if (serverReady || daemonLoader.active) return
    daemonLoader.active = true
  }

  // busctl exits 0 only while some process owns the notification name. Our own
  // server is never checked again; a foreign owner is reported rather than
  // fought over.
  function checkDaemon() {
    if (serverReady || busCheck.running) return
    if (daemonLoader.active) return
    if (attempts >= maxAttempts) return
    attempts += 1
    busCheck.running = true
  }

  function retryDaemon() {
    attempts = 0
    daemonBlocked = false
    serverError = false
    checkDaemon()
  }

  function daemonLabel() {
    if (serverReady) return "active"
    if (daemonBlocked) return "blocked"
    if (serverError) return "error"
    return "starting"
  }

  // Give the built-in daemon a moment to claim the name at shell startup before
  // deciding the bus is free.
  Timer {
    id: startupTimer
    interval: 1200
    repeat: false
    onTriggered: service.checkDaemon()
  }

  Timer {
    id: retryTimer
    interval: 4000
    repeat: true
    running: !service.serverReady && service.attempts < service.maxAttempts
    onTriggered: service.checkDaemon()
  }

  Process {
    id: busCheck
    command: ["busctl", "--user", "status", "org.freedesktop.Notifications"]
    onExited: function(code) {
      if (service.serverReady) return
      if (code === 0) {
        service.daemonBlocked = true
      } else {
        service.daemonBlocked = false
        service.startServer()
      }
    }
  }

  Loader {
    id: daemonLoader
    active: false

    sourceComponent: Component {
      NotificationServer {
        id: server
        keepOnReload: false
        imageSupported: false
        actionsSupported: true
        actionIconsSupported: false
        bodySupported: true
        // Plain bodies only: the center draws Text.PlainText and never
        // interprets sender markup or links.
        bodyMarkupSupported: false
        bodyHyperlinksSupported: false
        bodyImagesSupported: false
        persistenceSupported: false
        inlineReplySupported: false

        onNotification: function(notification) { service.handleNotification(notification) }
      }
    }

    onLoaded: {
      service.serverReady = true
      service.daemonBlocked = false
      service.serverError = false
      service.attempts = 0
    }

    onStatusChanged: {
      if (status === Loader.Error) {
        service.serverError = true
        console.warn("omnia: notification server failed to load")
      }
    }
  }

  // ---- store --------------------------------------------------------------

  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/omarchy/omnia"
  property bool storeReady: false
  property bool loaded: false
  property bool dirty: false

  property var items: []
  property bool doNotDisturb: false
  property bool dndTouched: false
  property int historyLimit: 100

  readonly property int unreadCount: Model.unreadCount(items)
  readonly property int totalCount: items.length

  // ---- heads-up cards -------------------------------------------------------

  // Newest first, at most toastLimit. A card is a snapshot of its arrival: a
  // replacement of the same notification updates the store, not the card.
  property var toasts: []
  property bool toastEnabled: true
  // Set by the bar widget: an open center already shows the arrival, so no
  // card is needed.
  property bool panelOpen: false
  // The bar's edge and thickness, handed over by the widget so cards clear the
  // bar on the edges they touch.
  property string barEdge: "top"
  property int barThickness: 0
  readonly property int toastLimit: 4

  // The center shows everything a card would, and the cards would sit on top of
  // it, so opening the center takes the heads-up layer down.
  onPanelOpenChanged: if (panelOpen) clearToasts()

  function announce(key, notification) {
    if (!toastEnabled || doNotDisturb || panelOpen) return
    var item = Model.snapshot(notification, key, Date.now())
    if (!item) return
    var card = {
      key: key,
      item: item,
      duration: Model.toastDuration(notification.urgency, notification.expireTimeout)
    }
    var next = [card]
    for (var i = 0; i < toasts.length && next.length < toastLimit; i++) {
      if (toasts[i] && toasts[i].key !== key) next.push(toasts[i])
    }
    toasts = next
  }

  function dropToast(key) {
    var next = []
    for (var i = 0; i < toasts.length; i++) {
      if (toasts[i] && toasts[i].key !== key) next.push(toasts[i])
    }
    if (next.length !== toasts.length) toasts = next
  }

  function clearToasts() {
    if (toasts.length > 0) toasts = []
  }

  // A click on a notification, in a card or in the center, means "do the thing
  // it is about": senders declare that with a "default" action.
  function activate(id) {
    var notification = refs[id]
    var identifier = ""
    if (notification && notification.actions) {
      for (var i = 0; i < notification.actions.length; i++) {
        var action = notification.actions[i]
        if (action && String(action.identifier) === "default") {
          identifier = "default"
          break
        }
      }
    }
    if (identifier === "") {
      // Nothing safe to launch: take the card down, keep the entry.
      dropToast(id)
      return false
    }
    invokeAction(id, identifier)
    return true
  }

  // Live Notification objects, by stored id. Held because Quickshell destroys
  // an untracked notification as soon as the handler returns.
  property var refs: ({})
  property var liveKeys: ({})
  property int keySeed: 0

  function liveCount() {
    var count = 0
    for (var key in refs) count++
    return count
  }

  // Retained objects are bounded by the same limit as the rows they serve:
  // once a row is evicted or trimmed its sender object is released, so a bus
  // client that keeps sending can never grow refs past the history limit.
  function pruneRefs() {
    var keep = ({})
    for (var i = 0; i < items.length; i++) keep[items[i].id] = true
    for (var key in refs) {
      if (keep[key]) continue
      var notification = refs[key]
      delete refs[key]
      delete liveKeys[key]
      if (notification) {
        try { notification.tracked = false } catch (error) {}
      }
    }
  }

  function handleNotification(notification) {
    if (!notification) return

    var rawId = Number(notification.id) || 0
    var key = rawId > 0 ? "n" + rawId : "x" + (++service.keySeed)
    // A replacement carries the same id and must not be announced twice.
    var isNew = !refs[key]
    // At the cap, make room by dropping the oldest row and releasing its
    // sender object. Refusing the arrival instead would freeze the inbox once
    // the limit has been reached.
    while (isNew && liveCount() >= historyLimit && items.length > 0) {
      items = Model.remove(items, items[items.length - 1].id)
      pruneRefs()
      scheduleSave()
    }
    if (isNew && liveCount() >= historyLimit) {
      notification.tracked = false
      return
    }
    var previous = refs[key]

    // A replacement mutates the same object in newer Quickshell builds and
    // arrives as a new object in older ones. Keep the newest object alive.
    notification.tracked = true
    refs[key] = notification
    if (previous && previous !== notification) {
      try { previous.tracked = false } catch (error) {}
    }

    if (!liveKeys[key]) {
      liveKeys[key] = true
      notification.closed.connect(function() { service.handleClosed(key, notification) })
      var refreshNow = function() { service.refresh(key, notification) }
      notification.summaryChanged.connect(refreshNow)
      notification.bodyChanged.connect(refreshNow)
      notification.appNameChanged.connect(refreshNow)
      notification.appIconChanged.connect(refreshNow)
      notification.urgencyChanged.connect(refreshNow)
      notification.actionsChanged.connect(refreshNow)
      // A replacement can turn a stored notification transient; the row has to
      // be rewritten so the copy on disk stops counting as keepable.
      notification.transientChanged.connect(refreshNow)
    }

    refresh(key, notification)
    if (isNew) announce(key, notification)
  }

  function refresh(key, notification) {
    if (refs[key] !== notification) return
    var item = Model.snapshot(notification, key, Date.now())
    if (!item) return
    items = Model.upsert(items, item, historyLimit)
    pruneRefs()
    scheduleSave()
  }

  function handleClosed(key, notification) {
    if (refs[key] !== notification) return
    delete refs[key]
    delete liveKeys[key]
    dropToast(key)
  }

  function dismiss(id) {
    var notification = refs[id]
    delete refs[id]
    delete liveKeys[id]
    // dismiss() both closes and destroys the retained object; setting tracked
    // afterwards would be a second close on a destroyed notification.
    if (notification) {
      try { notification.dismiss() } catch (error) {}
    }
    items = Model.remove(items, id)
    dropToast(id)
    scheduleSave()
  }

  function clear() {
    for (var key in refs) {
      var notification = refs[key]
      if (!notification) continue
      try { notification.dismiss() } catch (error) {}
    }
    refs = ({})
    liveKeys = ({})
    items = []
    clearToasts()
    scheduleSave()
  }

  function markAllRead() {
    // Count from the list, not the bound property: this runs from the
    // itemsChanged handler, where the unreadCount binding may still be stale.
    if (Model.unreadCount(items) === 0) return
    var next = []
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      next.push({
        id: item.id,
        app: item.app,
        icon: item.icon,
        summary: item.summary,
        body: item.body,
        urgency: item.urgency,
        ts: item.ts,
        read: true,
        transient: item.transient === true,
        actions: item.actions
      })
    }
    items = next
    scheduleSave()
  }

  function invokeAction(id, identifier) {
    var notification = refs[id]
    var actionId = String(identifier || "")
    if (notification && notification.actions) {
      for (var i = 0; i < notification.actions.length; i++) {
        var action = notification.actions[i]
        if (action && String(action.identifier) === actionId) {
          try { action.invoke() } catch (error) {}
          break
        }
      }
    }
    dismiss(id)
  }

  function setDoNotDisturb(value) {
    var next = !!value
    if (doNotDisturb === next) return
    dndTouched = true
    doNotDisturb = next
    // Muting also takes down whatever is on screen.
    if (next) clearToasts()
    scheduleSave()
  }

  function toggleDoNotDisturb() {
    setDoNotDisturb(!doNotDisturb)
  }

  function setHistoryLimit(value) {
    var limit = Number(value)
    if (!isFinite(limit)) limit = 100
    limit = Math.max(20, Math.min(500, Math.round(limit)))
    historyLimit = limit
    var next = Model.trim(items, historyLimit)
    if (next.length !== items.length) {
      items = next
      pruneRefs()
      scheduleSave()
    }
  }

  function scheduleSave() {
    dirty = true
    if (!saveTimer.running) saveTimer.start()
  }

  Timer {
    id: saveTimer
    interval: 250
    onTriggered: service.flush()
  }

  function flush() {
    if (!dirty || !loaded || !storeReady) return
    dirty = false
    dataFile.setText(Model.serialise(items, doNotDisturb))
  }

  function load(raw) {
    if (loaded) return
    var state = Model.parseState(raw)
    // Anything that arrived while the file was being read is newer than what
    // was on disk and must not be dropped by the load.
    var merged = state.items
    for (var i = items.length - 1; i >= 0; i--) merged = Model.upsert(merged, items[i], historyLimit)
    items = merged
    pruneRefs()
    if (!dndTouched) doNotDisturb = state.doNotDisturb
    loaded = true
    applySettings()
    // Rows from a store written before the transient flag existed are only
    // shown; one save rewrites the file without them.
    if (state.legacy > 0) scheduleSave()
    if (dirty) scheduleSave()
  }

  function applySettings() {
    setHistoryLimit(setting("maxHistory", 100))
    toastEnabled = setting("toasts", true) !== false
    if (!toastEnabled) clearToasts()
  }

  onSettingsChanged: applySettings()

  FileView {
    id: dataFile
    path: service.storeReady ? service.stateDir + "/data.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.load(text())
    onLoadFailed: service.load("")
  }

  // A private state directory. Symlinks are removed rather than followed, the
  // directory is 0700, and the store is 0600; no PID or temporary files.
  Process {
    id: prepareStore
    command: ["bash", "-c",
      "umask 077\n" +
      "dir=$1\n" +
      "mkdir -p -- \"$dir\" && chmod 700 -- \"$dir\" || exit 1\n" +
      "file=$dir/data.json\n" +
      "if [[ -L $file ]]; then rm -f -- \"$file\"; fi\n" +
      "if [[ -f $file ]]; then chmod 600 -- \"$file\"; elif [[ ! -e $file ]]; then : >\"$file\"; fi\n",
      "omnia-state", service.stateDir]
    onExited: function(code) {
      if (code === 0) service.storeReady = true
      else console.warn("omnia: could not prepare state directory")
    }
  }

  Component.onCompleted: {
    prepareStore.running = true
    startupTimer.start()
  }

  // Heads-up cards for new arrivals, one overlay per output.
  Toasts {
    id: toastOverlay
    service: service
  }

  // ---- IPC ----------------------------------------------------------------

  ShellIpc {
    id: ipcHandler
    target: "omnia"

    function ping(): string { return "ok" }

    function status(): string { return service.daemonLabel() }

    function dnd(): string { return service.doNotDisturb ? "on" : "off" }

    function toggleDnd(): string {
      service.toggleDoNotDisturb()
      return dnd()
    }

    function setDnd(value: string): string {
      var text = String(value || "").toLowerCase()
      service.setDoNotDisturb(text === "true" || text === "1" || text === "on" || text === "yes")
      return dnd()
    }

    function unread(): string { return String(service.unreadCount) }

    function clear(): string {
      service.clear()
      return "ok"
    }

    function retry(): string {
      service.retryDaemon()
      return service.daemonLabel()
    }
  }
}
