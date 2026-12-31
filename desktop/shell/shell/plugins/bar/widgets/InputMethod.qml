import QtQuick
import Quickshell.Services.SystemTray
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The typing language: "A" for the keyboard as it is, or the mark of the input
// method (あ, 한, 拼). A tap switches, which a tablet has no key for. Fcitx says
// what it is set to by the icon of its tray item, so nothing here runs or polls;
// without Fcitx (omarchy-setup-input) there is no item and no widget.
BarWidget {
  id: root
  moduleName: "omarchy.input-method"

  readonly property var item: {
    var items = SystemTray.items ? SystemTray.items.values : []
    for (var i = 0; i < items.length; i++) if (String(items[i].id).toLowerCase() === "fcitx") return items[i]
    return null
  }
  readonly property string icon: item ? String(item.icon) : ""
  readonly property string mark: {
    if (/mozc|anthy|kkc|skk/i.test(icon)) return "あ"
    if (/hangul/i.test(icon)) return "한"
    if (/pinyin/i.test(icon)) return "拼"
    if (/chewing/i.test(icon)) return "注"
    if (/cangjie/i.test(icon)) return "倉"
    return "A"
  }

  function toggle() {
    if (item) item.activate()
  }

  // The bar's status icons ignore fingers; this one is for them.
  function touchTap() {
    toggle()
  }

  visible: item !== null
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.mark
    fontSize: Style.font.body
    horizontalMargin: 8
    tooltipText: Commons.I18n.t("bar.inputMethod")
    onPressed: root.toggle()
  }
}
