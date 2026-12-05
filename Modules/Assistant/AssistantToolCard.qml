import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.Common
import qs.Components
import qs.Services

ColumnLayout {
    id: root

    required property var details
    property bool expanded: false
    readonly property string statusText: {
        switch (details.state) {
        case "running": return qsTr("运行中");
        case "done": return qsTr("已完成");
        case "denied": return qsTr("权限已拒绝");
        case "retryFailed": return qsTr("重试失败");
        case "failed": return qsTr("失败");
        case "interrupted": return qsTr("已中断");
        default: return qsTr("等待执行");
        }
    }
    readonly property color statusColor: details.state === "failed" || details.state === "retryFailed"
        ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant

    spacing: 4

    ItemDelegate {
        id: disclosure
        objectName: "assistantToolDisclosure"
        Layout.fillWidth: true
        implicitHeight: 44
        leftPadding: 12
        rightPadding: 12
        Accessible.name: qsTr("%1，%2").arg(root.details.name).arg(root.statusText)
        Accessible.description: root.expanded ? qsTr("收起工具详情") : qsTr("展开工具详情")
        onClicked: root.expanded = !root.expanded

        background: Rectangle {
            radius: Appearance.rounding.normal
            color: disclosure.hovered || disclosure.activeFocus
                ? Appearance.m3colors.m3surfaceContainerHighest
                : Appearance.m3colors.m3surfaceContainer
        }
        contentItem: RowLayout {
            spacing: 8
            MaterialSymbol {
                text: root.expanded ? "expand_more" : "chevron_right"
                iconSize: 18
                color: Appearance.colors.colOnSurfaceVariant
            }
            MaterialSymbol {
                text: "build"
                iconSize: 17
                color: Appearance.colors.colPrimary
            }
            Label {
                Layout.fillWidth: true
                text: root.details.name || qsTr("工具")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Sizes.fontFamilyMono
                font.pixelSize: Sizes.typeLabelMedium
                color: Appearance.colors.colOnSurface
            }
            Label {
                text: root.statusText
                font.family: Sizes.fontFamily
                font.pixelSize: Sizes.typeLabelMedium
                color: root.statusColor
            }
        }
    }

    Button {
        objectName: "assistantRetryTool"
        Layout.alignment: Qt.AlignRight
        visible: root.details.state === "denied"
        enabled: AssistantService.canRetry
        flat: true
        text: qsTr("重新申请权限")
        onClicked: AssistantService.retryTool(root.details.id)
    }

    Loader {
        Layout.fillWidth: true
        active: root.expanded
        visible: active
        sourceComponent: Pane {
            padding: 12
            background: Rectangle {
                radius: Appearance.rounding.normal
                color: Appearance.m3colors.m3surfaceContainerLow
            }
            contentItem: ColumnLayout {
                spacing: 8

                Label {
                    visible: !!root.details.args
                    text: qsTr("参数")
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeLabelMedium
                    color: Appearance.colors.colOnSurfaceVariant
                }
                AssistantMessageContent {
                    Layout.fillWidth: true
                    visible: !!root.details.args
                    fallbackText: root.details.args || ""
                    markdown: false
                }
                Label {
                    visible: root.details.blocks.length > 0
                    text: qsTr("结果")
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeLabelMedium
                    color: Appearance.colors.colOnSurfaceVariant
                }
                AssistantMessageContent {
                    Layout.fillWidth: true
                    visible: root.details.blocks.length > 0
                    blocks: root.details.blocks
                    markdown: false
                }
                Label {
                    visible: !root.details.args && !root.details.blocks.length
                    text: qsTr("暂无详情")
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeBodySmall
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }
}
