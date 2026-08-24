import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import qs.Common
import qs.Components
import qs.Services
import qs.Widgets.common

MouseArea {
    id: root

    required property var modelData
    property var screen: null
    readonly property bool useSymbolFallback: String(root.modelData.id || "").toLowerCase().includes("fcitx")
        || root.trayIconSource === ""
    readonly property string trayIconSource: {
        const icon = root.modelData && root.modelData.icon ? String(root.modelData.icon).split("?")[0] : "";
        if (icon.startsWith("image://icon//"))
            return "file://" + icon.slice("image://icon".length);
        if (icon.startsWith("image://icon/")) {
            const themeName = icon.slice("image://icon/".length).replace(/-symbolic$/, "");
            if (themeName === "input-keyboard")
                return "";
            const themed = Quickshell.iconPath(themeName, "");
            return themed && themed !== "" ? themed : "";
        }
        if (icon.startsWith("image://") || icon.startsWith("qspixmap://"))
            return icon;
        if (icon.startsWith("file://") || icon.startsWith("/"))
            return icon.startsWith("/") ? "file://" + icon : icon;
        const themeName = icon.replace(/-symbolic$/, "");
        const resolved = themeName.length > 0 ? Quickshell.iconPath(themeName, "") : "";
        if (resolved && resolved !== "")
            return resolved;
        return "";
    }

    signal menuOpened(var qsWindow)
    signal menuClosed()

    implicitWidth: 20
    implicitHeight: 20
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    function closeMenu() {
        if (menu.active && menu.item && typeof menu.item.close === "function")
            menu.item.close();
    }

    function closeOtherMenus() {
        if (!root.parent)
            return;

        const siblings = root.parent.children;
        for (let i = 0; i < siblings.length; i += 1) {
            const sibling = siblings[i];
            if (sibling === root)
                continue;
            if (typeof sibling.closeMenu === "function")
                sibling.closeMenu();
        }
    }

    onPressed: event => {
        if (event.button === Qt.LeftButton) {
            root.modelData.activate();
            root.closeMenu();
        } else if (event.button === Qt.RightButton) {
            if (root.modelData.hasMenu || root.modelData.menu) {
                if (menu.active && menu.item && typeof menu.item.close === "function") {
                    menu.item.close();
                } else {
                    root.closeOtherMenus();
                    menu.open();
                }
            }
        }
        event.accepted = true;
    }

    Loader {
        id: menu

        active: false

        function open() {
            menu.active = true;
        }

        sourceComponent: TrayMenu {
            Component.onCompleted: this.open()

            trayItemMenuHandle: root.modelData.menu
            trayItemId: root.modelData.id || ""
            anchorItem: root
            screen: root.screen

            onMenuOpened: window => root.menuOpened(window)
            onMenuClosed: {
                root.menuClosed();
                menu.active = false;
            }
        }
    }

    IconImage {
        id: trayIcon

        source: root.trayIconSource
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
        asynchronous: true
        mipmap: true
        visible: !root.useSymbolFallback
    }

    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.useSymbolFallback
        text: String(root.modelData.id || "").toLowerCase().includes("fcitx") ? "keyboard" : "apps"
        iconSize: 18
        color: Appearance.colors.colOnLayer0
    }

    PopupToolTip {
        extraVisibleCondition: root.containsMouse
        text: TrayService.getTooltipForItem(root.modelData)
    }
}
