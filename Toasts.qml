pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Heads-up cards for new arrivals, stacked in the corner of every output that
// the bar does not occupy. The surface only exists while a card is on screen,
// and its mask keeps everything outside the stack click-through.
Item {
  id: root

  property var service: null

  readonly property var toasts: service && service.toasts ? service.toasts : []
  readonly property string barEdge: service && service.barEdge ? String(service.barEdge) : "top"
  readonly property int barThickness: service ? Number(service.barThickness) || 0 : 0

  readonly property int gap: Style.space(12)
  readonly property int cardWidth: Style.space(360)
  readonly property int topMargin: (barEdge === "top" ? barThickness : 0) + gap
  readonly property int rightMargin: (barEdge === "right" ? barThickness : 0) + gap
  readonly property int count: toasts.length

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: surface
      required property var modelData
      screen: modelData
      visible: root.count > 0
      color: "transparent"

      // Never steals the keyboard and never reserves screen space.
      WlrLayershell.namespace: "omnia-toasts"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      anchors { top: true; right: true }
      implicitWidth: root.cardWidth + root.rightMargin
      implicitHeight: stack.height + root.topMargin

      mask: Region { item: surface.visible ? stack : null }

      Column {
        id: stack
        x: parent.width - width - root.rightMargin
        y: root.topMargin
        width: root.cardWidth
        spacing: Style.space(8)

        Repeater {
          model: root.toasts

          ToastCard {
            required property var modelData
            width: stack.width
            entry: modelData.item
            duration: Number(modelData.duration) || 0
            onClosed: root.service.dropToast(modelData.key)
            onActivated: root.service.activate(modelData.key)
          }
        }
      }
    }
  }
}
