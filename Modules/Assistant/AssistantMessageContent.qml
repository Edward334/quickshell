import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Common
import qs.Components

ColumnLayout {
    id: root

    property string fallbackText: ""
    property var blocks: []
    property bool markdown: true
    property color inkColor: Appearance.colors.colOnSurface

    spacing: 8

    function safeMarkdown(text: string): string {
        // Qt renders Markdown image syntax as a document resource. Pi image blocks
        // use the separate preview below, which accepts only embedded raster data.
        return text.replace(/!\[/g, "&#33;[").replace(/<(?=[a-zA-Z!/?])/g, "&lt;");
    }

    function renderBlocks(): var {
        const source = root.blocks.length ? root.blocks
            : root.fallbackText ? [{ type: "text", text: root.fallbackText }] : [];
        if (!root.markdown)
            return source;

        const rendered = [];
        for (const block of source) {
            if (block.type !== "text") {
                rendered.push(block);
                continue;
            }
            let fence = null;
            let lines = [];
            for (const line of (block.text || "").split(/\r?\n/)) {
                const marker = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
                if (!fence && marker && !marker[2].includes(marker[1][0])) {
                    if (lines.join("\n").trim())
                        rendered.push({ type: "text", text: lines.join("\n") });
                    fence = marker[1];
                    lines = [];
                } else if (fence && marker && marker[1][0] === fence[0]
                        && marker[1].length >= fence.length && !marker[2].trim()) {
                    rendered.push({ type: "code", text: lines.join("\n") });
                    fence = null;
                    lines = [];
                } else {
                    lines.push(line);
                }
            }
            if (lines.length && (fence || lines.join("\n").trim()))
                rendered.push({ type: fence ? "code" : "text", text: lines.join("\n") });
        }
        return rendered;
    }

    Repeater {
        model: root.renderBlocks()

        delegate: Loader {
            id: blockLoader
            required property var modelData
            Layout.fillWidth: true
            sourceComponent: modelData.type === "image" ? imageBlock
                : modelData.type === "code" ? codeBlock
                : modelData.type === "text" ? textBlock : null

            Component {
                id: textBlock

                TextEdit {
                    objectName: "assistantMessageText"
                    text: root.markdown ? root.safeMarkdown(blockLoader.modelData.text || "")
                        : blockLoader.modelData.text || ""
                    textFormat: root.markdown ? TextEdit.MarkdownText : TextEdit.PlainText
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    color: root.inkColor
                    selectionColor: Appearance.colors.colSecondaryContainer
                    selectedTextColor: Appearance.colors.colOnSecondaryContainer
                    font.family: root.markdown ? Sizes.fontFamily : Sizes.fontFamilyMono
                    font.pixelSize: Sizes.typeBodyMedium
                    onLinkActivated: url => {
                        if (/^https?:\/\//i.test(url))
                            Qt.openUrlExternally(url);
                    }
                    HoverHandler {
                        cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor
                    }
                }
            }

            Component {
                id: codeBlock

                Rectangle {
                    implicitHeight: codeText.y + codeText.contentHeight + 10
                    radius: Appearance.rounding.small
                    color: Appearance.m3colors.m3surfaceContainerLowest

                    Button {
                        id: copyCode
                        objectName: "assistantCopyCode"
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 4
                        flat: true
                        padding: 8
                        Accessible.name: copied.running ? qsTr("已复制") : qsTr("复制代码")
                        ToolTip.visible: hovered || copied.running
                        ToolTip.text: Accessible.name
                        onClicked: {
                            Quickshell.clipboardText = blockLoader.modelData.text;
                            copied.restart();
                        }

                        contentItem: MaterialSymbol {
                            text: copied.running ? "check" : "content_copy"
                            iconSize: 18
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        Timer { id: copied; interval: 1200 }
                    }

                    TextEdit {
                        id: codeText
                        objectName: "assistantMessageCode"
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: copyCode.bottom
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        text: blockLoader.modelData.text
                        textFormat: TextEdit.PlainText
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        color: Appearance.colors.colOnSurface
                        selectionColor: Appearance.colors.colSecondaryContainer
                        selectedTextColor: Appearance.colors.colOnSecondaryContainer
                        font.family: Sizes.fontFamilyMono
                        font.pixelSize: Sizes.typeBodySmall
                    }
                }
            }

            Component {
                id: imageBlock

                Rectangle {
                    implicitHeight: image.status === Image.Ready
                        ? Math.max(24, Math.min(340, image.implicitHeight * width / Math.max(1, image.implicitWidth)))
                        : 42
                    radius: Appearance.rounding.small
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    clip: true

                    Image {
                        id: image
                        objectName: "assistantMessageImage"
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        sourceSize.width: 900
                        sourceSize.height: 900
                        source: {
                            const block = blockLoader.modelData;
                            const mime = String(block.mimeType || "");
                            const data = block.data;
                            return /^image\/(png|jpeg|webp|gif)$/i.test(mime)
                                && typeof data === "string" && data.length <= 16 * 1024 * 1024
                                ? "data:" + mime + ";base64," + data : "";
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: image.status !== Image.Ready
                        text: image.status === Image.Loading ? qsTr("正在载入图片…") : qsTr("无法预览此图片")
                        color: Appearance.colors.colOnSurfaceVariant
                        font.family: Sizes.fontFamily
                        font.pixelSize: Sizes.typeBodySmall
                    }
                }
            }
        }
    }
}
