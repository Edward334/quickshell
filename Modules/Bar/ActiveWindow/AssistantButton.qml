import QtQuick
import QtQuick.Controls.Material
import qs.Common
import qs.Components
import qs.Widgets.common

ToolButton {
    id: root

    implicitWidth: 36
    implicitHeight: 32
    padding: 0
    hoverEnabled: true
    Accessible.name: qsTr("助手")
    Accessible.description: qsTr("Super+Shift+A")

    background: Rectangle {
        radius: height / 2
        color: WidgetState.assistantOpen ? Appearance.colors.colPrimary
            : root.down ? Appearance.colors.colPrimaryContainerActive
            : root.hovered || root.activeFocus ? Appearance.colors.colPrimaryContainerHover
            : Appearance.colors.colPrimaryContainer

        Behavior on color {
            ColorAnimation { duration: Appearance.animation.expressiveFastEffects.duration }
        }
    }

    contentItem: MaterialSymbol {
        text: "auto_awesome"
        iconSize: 18
        fill: WidgetState.assistantOpen ? 1 : 0
        color: WidgetState.assistantOpen ? Appearance.colors.colOnPrimary
            : Appearance.colors.colOnPrimaryContainer
    }

    PopupToolTip {
        extraVisibleCondition: root.hovered
        text: qsTr("助手 (Super+Shift+A)")
    }
}
