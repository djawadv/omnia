// Pure data helpers for Omnia: snapshot a sender's notification, persist the
// copy defensively, regroup and format it for the center.
.pragma library

var MAX_ITEMS = 500
var MAX_SUMMARY = 200
var MAX_BODY = 2000
var MAX_APP = 100
var MAX_ICON = 128
var MAX_ACTIONS = 4
var MAX_ACTION_TEXT = 60
var MAX_ACTION_ID = 80

function bounded(value, max) {
  if (value === undefined || value === null) return ""
  var text = String(value)
  if (text.length > max) text = text.slice(0, max)
  return text
}

// Sender-supplied icon names become a QML image source, so only plain icon
// names survive. Absolute paths are deliberately not accepted: the center
// never opens a file a notification names.
function iconName(value) {
  var text = bounded(value, MAX_ICON).replace(/^\s+|\s+$/g, "")
  return /^[A-Za-z0-9_+.-]{1,128}$/.test(text) ? text : ""
}

function actionList(actions) {
  var out = []
  if (!actions) return out
  var count = Math.min(Number(actions.length) || 0, MAX_ACTIONS)
  for (var i = 0; i < count; i++) {
    var action = actions[i]
    if (!action) continue
    var identifier = bounded(action.identifier, MAX_ACTION_ID)
    var text = bounded(action.text, MAX_ACTION_TEXT)
    if (identifier === "" || text === "") continue
    // "default" is what clicking the notification does, so it gets no button.
    if (identifier === "default") continue
    out.push({ id: identifier, text: text })
  }
  return out
}

function normaliseAction(action) {
  if (!action || typeof action !== "object") return null
  var identifier = bounded(action.id, MAX_ACTION_ID)
  var text = bounded(action.text, MAX_ACTION_TEXT)
  if (identifier === "" || text === "" || identifier === "default") return null
  return { id: identifier, text: text }
}

function normalise(row) {
  var source = row && typeof row === "object" ? row : {}
  var id = bounded(source.id, 64)
  if (id === "") return null
  var urgency = Number(source.urgency)
  if (!isFinite(urgency)) urgency = 1
  urgency = Math.max(0, Math.min(2, Math.round(urgency)))
  var ts = Number(source.ts)
  if (!isFinite(ts) || ts <= 0) ts = Date.now()
  var actions = []
  if (Array.isArray(source.actions)) {
    for (var i = 0; i < source.actions.length && actions.length < MAX_ACTIONS; i++) {
      var action = normaliseAction(source.actions[i])
      if (action) actions.push(action)
    }
  }
  return {
    id: id,
    app: bounded(source.app, MAX_APP),
    icon: iconName(source.icon),
    summary: bounded(source.summary, MAX_SUMMARY),
    body: bounded(source.body, MAX_BODY),
    urgency: urgency,
    ts: ts,
    read: source.read === true,
    // The sender asked for this to stay ephemeral: never written to disk.
    transient: source.transient === true,
    actions: actions
  }
}

// Read the live Notification QObject this center is watching. Urgency is the
// numeric Quickshell notification urgency (0 low, 1 normal, 2 critical).
function snapshot(notification, id, now) {
  return normalise({
    id: id,
    app: notification.appName,
    icon: notification.appIcon,
    summary: notification.summary,
    body: notification.body,
    urgency: notification.urgency,
    ts: now,
    read: false,
    transient: notification.transient === true,
    actions: actionList(notification.actions)
  })
}

// How long a heads-up card stays. Critical waits for you (0), everything else
// gets its urgency's minimum, stretched up to 30s when the sender asks longer.
function toastDuration(urgency, requested) {
  var level = Number(urgency)
  if (level === 2) return 0
  var base = level === 0 ? 5000 : 8000
  var ask = Number(requested)
  if (!isFinite(ask) || ask < 0) ask = 0
  return Math.min(30000, Math.max(base, ask))
}

function trim(items, limit) {
  var cap = Math.max(1, Math.min(MAX_ITEMS, Number(limit) || 100))
  var out = []
  for (var i = 0; i < items.length && out.length < cap; i++) {
    var item = normalise(items[i])
    if (item) out.push(item)
  }
  return out
}

// Newest first. A replacement keeps its id but becomes the newest item and
// unread again.
function upsert(items, entry, limit) {
  var item = normalise(entry)
  if (!item) return items
  var out = [item]
  for (var i = 0; i < items.length; i++) {
    if (items[i] && items[i].id === item.id) continue
    out.push(items[i])
  }
  return trim(out, limit)
}

function remove(items, id) {
  var out = []
  for (var i = 0; i < items.length; i++) {
    if (items[i] && items[i].id !== id) out.push(items[i])
  }
  return out
}

function find(items, id) {
  for (var i = 0; i < items.length; i++) {
    if (items[i] && items[i].id === id) return items[i]
  }
  return null
}

function unreadCount(items) {
  var count = 0
  for (var i = 0; i < items.length; i++) if (items[i] && !items[i].read) count++
  return count
}

function matches(item, query) {
  var needle = String(query || "").toLowerCase().replace(/^\s+|\s+$/g, "")
  if (needle === "") return true
  var haystack = (String(item.app || "") + "\n" + String(item.summary || "") + "\n" + String(item.body || "")).toLowerCase()
  var words = needle.split(/\s+/)
  for (var i = 0; i < words.length; i++) {
    if (words[i] !== "" && haystack.indexOf(words[i]) === -1) return false
  }
  return true
}

function filterItems(items, query) {
  var out = []
  for (var i = 0; i < items.length; i++) {
    if (items[i] && matches(items[i], query)) out.push(items[i])
  }
  return out
}

// Groups newest-first. With grouping off, one headerless group keeps the panel
// layout code identical.
function groups(items, grouped) {
  if (!grouped) return [{ key: "all", app: "", icon: "", header: false, entries: items, unread: unreadCount(items) }]
  var order = []
  var byKey = {}
  for (var i = 0; i < items.length; i++) {
    var item = items[i]
    if (!item) continue
    var name = String(item.app || "").replace(/^\s+|\s+$/g, "")
    var key = name === "" ? "other" : name.toLowerCase()
    var group = byKey[key]
    if (!group) {
      group = { key: key, app: name === "" ? "Other" : name, icon: item.icon, header: true, entries: [], unread: 0 }
      byKey[key] = group
      order.push(group)
    }
    if (group.icon === "" && item.icon !== "") group.icon = item.icon
    group.entries.push(item)
    if (!item.read) group.unread += 1
  }
  return order
}

function parseState(raw) {
  var out = { items: [], doNotDisturb: false, legacy: 0 }
  var text = String(raw || "").replace(/^\s+|\s+$/g, "")
  if (text === "") return out
  try {
    var parsed = JSON.parse(text)
    if (!parsed || typeof parsed !== "object") return out
    out.doNotDisturb = parsed.doNotDisturb === true
    if (Array.isArray(parsed.items)) {
      for (var i = 0; i < parsed.items.length && out.items.length < MAX_ITEMS; i++) {
        var row = parsed.items[i]
        var item = normalise(row)
        if (!item) continue
        // A row written before the flag existed carries no proof that its
        // sender allowed it to be kept. Show it for this session, but let the
        // next save drop it instead of persisting it again.
        if (!row || row.transient === undefined) {
          item.transient = true
          out.legacy += 1
        }
        out.items.push(item)
      }
    }
  } catch (error) {
    console.warn("omnia: ignoring unreadable notification store:", error)
  }
  return out
}

// Rows the sender marked transient stay in memory for this session only, so a
// restart cannot resurrect a message that was meant to be ephemeral.
function persistable(items) {
  var out = []
  for (var i = 0; i < items.length; i++) {
    if (items[i] && items[i].transient !== true) out.push(items[i])
  }
  return out
}

function serialise(items, doNotDisturb) {
  return JSON.stringify({
    version: 2,
    doNotDisturb: doNotDisturb === true,
    items: trim(persistable(items || []), MAX_ITEMS)
  })
}

function pad2(value) {
  var n = Number(value) || 0
  return n < 10 ? "0" + n : String(n)
}

// "auto" follows the desktop's 24-hour convention; 12h is opt-in.
function formatClock(ts, mode) {
  var date = new Date(Number(ts) || Date.now())
  var hours = date.getHours()
  if (mode === "12h") {
    var suffix = hours >= 12 ? "PM" : "AM"
    var twelve = hours % 12
    if (twelve === 0) twelve = 12
    return twelve + ":" + pad2(date.getMinutes()) + " " + suffix
  }
  return pad2(hours) + ":" + pad2(date.getMinutes())
}

var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

function relativeTime(ts, now, mode) {
  var then = Number(ts) || 0
  var moment = Number(now) || Date.now()
  var seconds = Math.max(0, Math.floor((moment - then) / 1000))
  if (seconds < 60) return "now"
  if (seconds < 3600) return Math.floor(seconds / 60) + "m"
  if (seconds < 86400) return Math.floor(seconds / 3600) + "h"
  if (seconds < 604800) return Math.floor(seconds / 86400) + "d"
  var date = new Date(then)
  var clock = mode === "12h" ? formatClock(then, "12h") : ""
  return date.getDate() + " " + MONTHS[date.getMonth()] + (clock === "" ? "" : " " + clock)
}
