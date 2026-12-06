import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import M3Shapes
import Quickshell
import qs.Common
import qs.Components
import qs.Services
import qs.Widgets.common

Item {
    id: root

    property bool foreground: false
    signal collapseRequested()
    signal closeRequested()
    property string page: "chat"
    property var editingMessage: null
    property var draftMedia: []
    property bool pasteRequested: false
    property string mediaIssue: ""

    function paste(): void {
        if (AssistantService.pastingMedia || root.pasteRequested || inputArea.readOnly)
            return;
        root.pasteRequested = true;
        root.mediaIssue = "";
        AssistantService.pasteMedia();
    }
    property var historyTarget: null
    property var historyMenuRecord: null
    property var suspendedHistoryDialog: null
    property bool wasForeground: false
    readonly property bool hasProgress: (AssistantService.busy || AssistantService.resetPending)
        && !AssistantService.approval
    readonly property bool streaming: AssistantService.replyIndex >= 0
        && !AssistantService.stopping

    function submit(): void {
        if (!root.editingMessage && !root.pasteRequested
                && AssistantService.submit(inputArea.text, [], root.draftMedia)) {
            inputArea.clear();
            root.draftMedia = [];
            root.mediaIssue = "";
        }
    }

    function beginEdit(stamp: string, text: string): void {
        if (!stamp || !AssistantService.canRetry)
            return;
        messagesView.followTail = false;
        root.editingMessage = { stamp: stamp, original: text, draft: text };
    }

    function endEdit(): void {
        root.editingMessage = null;
    }

    function copyMessage(text: string): void {
        Quickshell.clipboardText = text;
    }

    function quoteMessage(text: string): void {
        const quote = text.split(/\r?\n/).map(line => "> " + line).join("\n");
        const separator = inputArea.length ? (inputArea.text.endsWith("\n\n") ? ""
            : inputArea.text.endsWith("\n") ? "\n" : "\n\n") : "";
        inputArea.insert(inputArea.length, separator + quote + "\n\n");
        inputArea.cursorPosition = inputArea.length;
        root.showChat();
    }

    function showChat(): void {
        root.page = "chat";
        Qt.callLater(() => inputArea.forceActiveFocus());
    }

    function showModels(): void {
        if (AssistantService.requestModels()) {
            modelSearch.clear();
            root.page = "models";
            Qt.callLater(() => modelSearch.forceActiveFocus());
        }
    }

    function syncForeground(): void {
        if (root.wasForeground === root.foreground)
            return;
        root.wasForeground = root.foreground;
        AssistantService.setPanelOpen(root.foreground);
        if (!root.foreground) {
            historyMenu.close();
            if (historyDialog.visible && root.historyTarget) {
                root.suspendedHistoryDialog = { target: root.historyTarget, title: renameField.text };
                historyDialog.close();
            }
            return;
        }
        Qt.callLater(root.restoreForeground);
    }

    function restoreForeground(): void {
        if (!root.foreground)
            return;
        if (AssistantService.approval) {
            root.showChat();
        } else if (root.suspendedHistoryDialog) {
            const saved = root.suspendedHistoryDialog;
            root.suspendedHistoryDialog = null;
            root.historyTarget = saved.target;
            renameField.text = saved.title;
            historyDialog.open();
        } else if (root.page === "models") {
            modelSearch.forceActiveFocus();
        } else if (root.page === "chat" && !root.editingMessage) {
            inputArea.forceActiveFocus();
        }
    }

    Component.onCompleted: {
        root.syncForeground();
        AssistantService.refreshHistory();
    }
    Component.onDestruction: AssistantService.setPanelOpen(false)
    onForegroundChanged: root.syncForeground()

    Shortcut {
        enabled: root.foreground && !inputArea.inputMethodComposing
            && !historyDialog.visible && !historyMenu.visible
        sequence: "Esc"
        onActivated: {
            if (root.page === "models" || root.page === "settings")
                root.showChat();
            else if (root.page === "chat" && root.editingMessage && AssistantService.canRetry)
                root.endEdit();
            else
                root.collapseRequested();
        }
    }

    Connections {
        target: AssistantService
        function onMediaPasted(items, issue) {
            if (!root.pasteRequested)
                return;
            root.pasteRequested = false;
            if (!items.length && (!issue || issue === "missing-dependency") && inputArea.canPaste) {
                inputArea.paste();
                return;
            }
            const media = root.draftMedia.slice();
            for (const item of items) {
                if (media.some(existing => existing.path === item.path))
                    continue;
                if (media.length === 4) {
                    issue = "too-many";
                    break;
                }
                media.push(item);
            }
            root.draftMedia = media;
            const messages = {
                "too-many": qsTr("每条消息最多粘贴 4 个附件。"),
                "too-large": qsTr("单个附件不能超过 32 MiB。"),
                "unsupported-file": qsTr("请粘贴图片、音频或视频。"),
                "local-files-only": qsTr("请从文件管理器复制本地媒体文件。"),
                "unreadable": qsTr("无法读取剪贴板中的附件。"),
                "missing-dependency": qsTr("粘贴附件需要 wl-clipboard 和 file。")
            };
            root.mediaIssue = messages[issue] || "";
        }
        function onEditedMessageSent() { root.endEdit(); }
        function onCurrentHistoryDeleted() {
            root.endEdit();
            inputArea.clear();
        }
        function onModelSelected() {
            if (root.foreground && root.page === "models")
                root.showChat();
        }
        function onApprovalChanged() {
            if (root.foreground && AssistantService.approval && root.page !== "chat")
                root.showChat();
        }
    }

    function confirmHistoryChange(record, action: string): void {
        root.historyTarget = { file: record.file, title: record.title, action: action };
        renameField.text = action === "rename" ? record.title.slice(0, 120) : "";
        historyDialog.open();
    }

    Menu {
        id: historyMenu
        objectName: "assistantHistoryMenu"
        popupType: Popup.Item
        Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
        MenuItem {
            text: qsTr("重命名")
            onTriggered: root.confirmHistoryChange(root.historyMenuRecord, "rename")
        }
        MenuItem {
            text: qsTr("删除…")
            onTriggered: root.confirmHistoryChange(root.historyMenuRecord, "trash")
        }
    }

    Dialog {
        id: historyDialog
        objectName: "assistantHistoryDialog"
        readonly property bool renaming: root.historyTarget !== null
            && root.historyTarget.action === "rename"
        modal: true
        dim: false
        popupType: Popup.Item
        width: Math.min(360, root.width - 36)
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        padding: 20
        readonly property string heading: renaming ? qsTr("重命名对话") : qsTr("删除对话？")
        Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
        Material.accent: Appearance.colors.colPrimary
        onOpened: {
            if (renaming) {
                renameField.forceActiveFocus();
                renameField.selectAll();
            }
        }
        onClosed: {
            if (!visible)
                root.historyTarget = null;
        }
        background: Rectangle {
            radius: Appearance.rounding.extraLarge
            color: Appearance.m3colors.m3surfaceContainerHigh
        }
        contentItem: ColumnLayout {
            spacing: 16
            Label {
                Layout.fillWidth: true
                text: historyDialog.heading
                Accessible.role: Accessible.Heading
                font.family: Sizes.fontFamily
                font.pixelSize: Sizes.typeTitleLarge
                color: Appearance.colors.colOnSurface
            }
            MaterialTextField {
                id: renameField
                objectName: "assistantHistoryTitle"
                Layout.fillWidth: true
                visible: historyDialog.renaming
                placeholderText: qsTr("对话名称")
                maximumLength: 120
                onAccepted: {
                    if (historyConfirm.enabled)
                        historyConfirm.click();
                }
            }
            Label {
                Layout.fillWidth: true
                visible: !historyDialog.renaming
                text: qsTr("将「%1」移到回收目录。").arg(root.historyTarget
                    ? root.historyTarget.title || qsTr("未命名对话") : "")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.family: Sizes.fontFamily
                color: Appearance.colors.colOnSurfaceVariant
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                Button {
                    text: qsTr("取消")
                    flat: true
                    onClicked: historyDialog.close()
                }
                Button {
                    id: historyConfirm
                    objectName: "assistantHistoryConfirm"
                    text: historyDialog.renaming ? qsTr("保存") : qsTr("移到回收目录")
                    highlighted: true
                    Material.accent: historyDialog.renaming ? Appearance.colors.colPrimary : Appearance.colors.colError
                    enabled: !!root.historyTarget && AssistantService.canManageHistory
                        && (!historyDialog.renaming || renameField.text.trim() !== "")
                    onClicked: {
                        const target = root.historyTarget;
                        if (target && AssistantService.changeHistory(target.file, target.action, renameField.text))
                            historyDialog.close();
                    }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Appearance.spacing.panelPadding
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 10

            Item {
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48

                MaterialShape {
                    anchors.fill: parent
                    shape: MaterialShape.Cookie9Sided
                    color: Appearance.colors.colPrimaryContainer
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "auto_awesome"
                    iconSize: 23
                    fill: 1
                    color: Appearance.colors.colOnPrimaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 240
                Layout.leftMargin: 4
                spacing: 4

                Label {
                    text: qsTr("助手")
                    color: Appearance.colors.colOnSurface
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeHeadlineSmall
                    font.weight: Font.DemiBold
                }
                Button {
                    id: modelButton
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: modelCaption.implicitWidth + 40
                    Layout.preferredHeight: 32
                    leftPadding: 10
                    rightPadding: 8
                    topPadding: 0
                    bottomPadding: 0
                    enabled: root.page === "models" || (!AssistantService.busy
                        && !AssistantService.resetPending && !AssistantService.modelOperation)
                    text: AssistantService.modelName || qsTr("选择模型")
                    Accessible.name: qsTr("切换模型，当前 %1").arg(text)
                    onClicked: root.page === "models" ? root.showChat() : root.showModels()

                    background: Rectangle {
                        radius: height / 2
                        color: modelButton.down ? Appearance.colors.colSecondaryContainerActive
                            : modelButton.hovered || modelButton.activeFocus
                                ? Appearance.colors.colSecondaryContainerHover
                                : Appearance.colors.colSecondaryContainer
                        opacity: modelButton.enabled ? 1 : 0.55
                    }
                    contentItem: Item {
                        Label {
                            id: modelCaption
                            anchors.left: parent.left
                            anchors.right: modelChevron.left
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelButton.text
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Appearance.colors.colOnSecondaryContainer
                            font.family: Sizes.fontFamily
                            font.pixelSize: Sizes.typeLabelMedium
                            font.weight: Font.Medium
                        }
                        MaterialSymbol {
                            id: modelChevron
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.page === "models" ? "expand_less" : "expand_more"
                            iconSize: 16
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }
            }

            ToolButton {
                implicitWidth: 40
                implicitHeight: 40
                enabled: !AssistantService.busy && !AssistantService.resetPending
                    && !AssistantService.modelOperation
                onClicked: {
                    if (AssistantService.newSession()) {
                        root.endEdit();
                        root.showChat();
                    }
                }
                Accessible.name: qsTr("新对话")
                ToolTip.visible: hovered
                ToolTip.text: Accessible.name
                contentItem: MaterialSymbol {
                    text: "add_comment"
                    iconSize: 21
                    color: Appearance.colors.colOnSurfaceVariant
                    opacity: parent.enabled ? 1 : 0.38
                }
            }

            ToolButton {
                implicitWidth: 40
                implicitHeight: 40
                Accessible.name: qsTr("助手设置")
                ToolTip.visible: hovered
                ToolTip.text: Accessible.name
                enabled: root.page === "settings" || AssistantService.canRetry
                onClicked: {
                    if (root.page === "settings")
                        root.showChat();
                    else
                        root.page = "settings";
                }
                contentItem: MaterialSymbol {
                    text: "settings"
                    iconSize: 21
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            ToolButton {
                implicitWidth: 40
                implicitHeight: 40
                onClicked: root.closeRequested()
                Accessible.name: qsTr("关闭")
                ToolTip.visible: hovered
                ToolTip.text: Accessible.name
                contentItem: MaterialSymbol {
                    text: "close"
                    iconSize: 21
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }

        StyledButtonGroup {
            id: pageTabs
            visible: root.page === "chat" || root.page === "history"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            readonly property real segmentWidthHint: Math.max(1, (root.width - 2 * Appearance.spacing.panelPadding - 2) / 2)
            model: [
                { value: "chat", label: qsTr("对话"), icon: "chat_bubble", width: segmentWidthHint },
                { value: "history", label: qsTr("历史"), icon: "history", width: segmentWidthHint }
            ]
            currentValue: root.page
            style: StyledButtonGroup.Style.Tonal
            buttonHeight: 44
            pressedExpansion: 0
            onValueSelected: value => {
                root.page = value;
                if (value === "history")
                    AssistantService.refreshHistory();
                else
                    Qt.callLater(() => inputArea.forceActiveFocus());
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Appearance.rounding.extraLarge
            color: Appearance.m3colors.m3surfaceContainerLowest
            clip: true

            ColumnLayout {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - 40)
                spacing: 10
                visible: root.page === "chat" && messagesView.count === 0
                    && !root.hasProgress && !AssistantService.approval

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 76
                    Layout.preferredHeight: 76
                    MaterialShape {
                        anchors.fill: parent
                        shape: MaterialShape.SoftBurst
                        color: Appearance.colors.colSecondaryContainer
                    }
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "auto_awesome"
                        iconSize: 33
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("今天想做什么？")
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: Appearance.colors.colOnSurface
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeHeadlineSmall
                }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("查系统状态、找文件，或继续之前的对话。")
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: Appearance.colors.colOnSurfaceVariant
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeBodyMedium
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                visible: root.page === "models"
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    ToolButton {
                        onClicked: root.showChat()
                        Accessible.name: qsTr("返回对话")
                        contentItem: MaterialSymbol {
                            text: "arrow_back"
                            iconSize: 22
                            color: Appearance.colors.colOnSurface
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("选择模型")
                        color: Appearance.colors.colOnSurface
                        font.family: Sizes.fontFamily
                        font.pixelSize: Sizes.typeTitleMedium
                        font.weight: Font.DemiBold
                    }
                    Label {
                        visible: !AssistantService.modelOperation && !AssistantService.modelError
                        text: modelSearch.text.trim() === ""
                            ? qsTr("%1 个模型").arg(modelList.count)
                            : qsTr("%1 / %2 个模型").arg(modelList.count).arg(AssistantService.availableModels.length)
                        color: Appearance.colors.colOnSurfaceVariant
                        font.family: Sizes.fontFamily
                        font.pixelSize: Sizes.typeLabelMedium
                    }
                }

                MaterialTextField {
                    id: modelSearch
                    Layout.fillWidth: true
                    placeholderText: qsTr("搜索模型或服务商")
                    font.family: Sizes.fontFamily
                    Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
                    onTextChanged: modelList.positionViewAtBeginning()
                    onAccepted: {
                        const first = modelList.model[0];
                        if (first)
                            AssistantService.selectModel(first.provider, first.id);
                    }
                }

                Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: AssistantService.modelError || (AssistantService.modelOperation === "list"
                        ? qsTr("正在读取模型列表…") : AssistantService.modelOperation === "set"
                            ? qsTr("正在切换模型…") : "")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: AssistantService.modelError ? Appearance.colors.colError
                        : Appearance.colors.colOnSurfaceVariant
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeBodySmall
                }

                ListView {
                    id: modelList
                    objectName: "assistantModelList"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    flickableDirection: Flickable.VerticalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    spacing: 4
                    model: {
                        const query = modelSearch.text.trim().toLowerCase();
                        return AssistantService.availableModels.filter(model => !query
                            || (model.name + " " + model.id + " " + model.provider).toLowerCase().includes(query));
                    }
                    ScrollBar.vertical: StyledScrollBar {
                        policy: modelList.contentHeight > modelList.height
                            ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    }

                    delegate: ItemDelegate {
                        id: modelRow
                        required property var modelData
                        readonly property bool selected: modelData.id === AssistantService.modelName
                            && modelData.provider === AssistantService.modelProvider
                        width: Math.max(1, ListView.view.width - 8)
                        implicitHeight: 60
                        enabled: !AssistantService.modelOperation
                        Accessible.name: modelData.name + " · " + modelData.provider
                        onClicked: AssistantService.selectModel(modelData.provider, modelData.id)
                        background: Rectangle {
                            radius: Appearance.rounding.normal
                            color: modelRow.selected ? Appearance.colors.colPrimaryContainer
                                : modelRow.hovered || modelRow.activeFocus
                                    ? Appearance.m3colors.m3surfaceContainerHigh
                                    : Appearance.m3colors.m3surfaceContainerLow
                        }
                        contentItem: RowLayout {
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Label {
                                    Layout.fillWidth: true
                                    text: modelRow.modelData.name
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: modelRow.selected ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnSurface
                                    font.family: Sizes.fontFamily
                                    font.pixelSize: Sizes.typeBodyMedium
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: modelRow.modelData.provider + (modelRow.modelData.id === modelRow.modelData.name
                                        ? "" : " · " + modelRow.modelData.id)
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: modelRow.selected ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                                    font.family: Sizes.fontFamilyMono
                                    font.pixelSize: Sizes.typeLabelSmall
                                }
                            }
                            MaterialSymbol {
                                visible: modelRow.selected
                                text: "check"
                                iconSize: 20
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: modelList.count === 0 && !AssistantService.modelOperation
                            && !AssistantService.modelError
                        text: qsTr("没有匹配的模型")
                        color: Appearance.colors.colOnSurfaceVariant
                        font.family: Sizes.fontFamily
                    }
                }
            }

            Loader {
                anchors.fill: parent
                anchors.margins: 14
                active: root.page === "settings"
                sourceComponent: AssistantSettings {
                    foreground: root.foreground
                    onBackRequested: root.showChat()
                }
            }

            ListView {
                id: historyView
                anchors.fill: parent
                anchors.margins: 12
                visible: root.page === "history"
                clip: true
                spacing: 8
                model: AssistantService.history
                ScrollBar.vertical: StyledScrollBar {}
                header: Label {
                    width: historyView.width
                    height: visible ? implicitHeight + 8 : 0
                    visible: text !== ""
                    text: AssistantService.historyActionError
                    color: Appearance.colors.colError
                    font.family: Sizes.fontFamily
                    wrapMode: Text.Wrap
                }

                delegate: Item {
                    id: historyRow
                    required property var modelData
                    width: Math.max(0, ListView.view.width - 10)
                    height: historyCard.height

                    Rectangle {
                        id: historyCard
                        width: parent.width
                        height: Math.max(historyContent.implicitHeight + 28, 58)
                        radius: Appearance.rounding.normal
                        color: historyMouse.pressed ? Appearance.colors.colLayer3Active
                            : historyMouse.containsMouse ? Appearance.colors.colLayer3Hover
                            : AssistantService.sessionFile === historyRow.modelData.file
                                ? Appearance.colors.colSecondaryContainer
                                : Appearance.colors.colSurfaceContainer

                        Column {
                            id: historyContent
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.right: historyOptions.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            Text {
                                width: parent.width
                                text: historyRow.modelData.title || qsTr("未命名对话")
                                textFormat: Text.PlainText
                                color: Appearance.colors.colOnSurface
                                font.family: Sizes.fontFamily
                                font.pixelSize: Sizes.typeBodyMedium
                                font.weight: Font.Medium
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }

                            Text {
                                text: qsTr("%1 轮 · %2").arg(historyRow.modelData.turns).arg(
                                    Qt.formatDateTime(new Date(historyRow.modelData.modified), "yyyy-MM-dd HH:mm"))
                                color: Appearance.colors.colOnSurfaceVariant
                                font.family: Sizes.fontFamilyMono
                                font.pixelSize: Sizes.typeLabelSmall
                            }
                        }

                        MouseArea {
                            id: historyMouse
                            anchors.left: parent.left
                            anchors.right: historyOptions.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (AssistantService.loadHistory(historyRow.modelData.file)) {
                                    root.endEdit();
                                    root.showChat();
                                }
                            }
                        }

                        RoundButton {
                            id: historyOptions
                            objectName: "assistantHistoryOptions"
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40
                            height: 40
                            padding: 0
                            enabled: AssistantService.canManageHistory
                            Accessible.name: qsTr("对话选项")
                            ToolTip.visible: hovered
                            ToolTip.text: Accessible.name
                            background: Rectangle {
                                radius: height / 2
                                color: historyOptions.down || historyOptions.activeFocus
                                    ? Appearance.colors.colSecondaryContainerActive
                                    : historyOptions.hovered ? Appearance.colors.colSecondaryContainerHover
                                    : Appearance.m3colors.m3surfaceContainerHigh
                                opacity: historyOptions.enabled ? 1 : 0.45
                            }
                            onClicked: {
                                root.historyMenuRecord = historyRow.modelData;
                                historyMenu.popup(historyOptions, historyOptions.width - historyMenu.width, historyOptions.height);
                            }
                            contentItem: MaterialSymbol {
                                text: "more_horiz"
                                iconSize: 20
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: !AssistantService.historyLoading
                        && historyView.count === 0
                    text: AssistantService.historyError || qsTr("还没有历史对话")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeBodyMedium
                }
            }

            ListView {
                id: messagesView
                anchors.fill: parent
                anchors.margins: 12
                visible: root.page === "chat"
                clip: true
                spacing: 12
                model: AssistantService.messages
                ScrollBar.vertical: StyledScrollBar {}
                property bool followTail: true

                function followLatest(): void {
                    if (followTail && !moving && visible) {
                        forceLayout();
                        positionViewAtEnd();
                    }
                }
                onMovementEnded: followTail = atYEnd
                onCountChanged: Qt.callLater(followLatest)
                onVisibleChanged: {
                    if (visible)
                        Qt.callLater(followLatest);
                }
                onContentHeightChanged: Qt.callLater(followLatest)
                onHeightChanged: Qt.callLater(followLatest)

                footer: Item {
                    id: progressFooter
                    width: messagesView.width
                    height: root.hasProgress ? 62 : 0
                    onHeightChanged: Qt.callLater(messagesView.followLatest)

                    Rectangle {
                        id: progressPill
                        y: 10
                        width: Math.min(parent.width - 8, progressRow.implicitWidth + 24)
                        height: 46
                        radius: height / 2
                        color: Appearance.colors.colSecondaryContainer
                        visible: root.hasProgress

                        RowLayout {
                            id: progressRow
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            Item {
                                Layout.preferredWidth: 25
                                Layout.preferredHeight: 25
                                MaterialLoadingIndicator {
                                    id: replyIndicator
                                    objectName: "assistantReplyIndicator"
                                    anchors.centerIn: parent
                                    contained: false
                                    scale: 0.58
                                    visible: !root.streaming
                                    running: root.foreground && root.page === "chat"
                                        && root.hasProgress && visible
                                    indicatorColor: Appearance.colors.colOnSecondaryContainer
                                }
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    visible: root.streaming
                                    text: "edit_note"
                                    iconSize: 22
                                    color: Appearance.colors.colOnSecondaryContainer
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                text: AssistantService.activity || qsTr("正在等待回复…")
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Appearance.colors.colOnSecondaryContainer
                                font.family: Sizes.fontFamily
                                font.pixelSize: Sizes.typeLabelLarge
                                font.weight: Font.Medium
                            }
                        }
                    }
                }

                Connections {
                    target: AssistantService
                    function onBusyChanged() {
                        if (AssistantService.busy) {
                            messagesView.followTail = true;
                            Qt.callLater(messagesView.followLatest);
                        }
                    }
                }

                delegate: Item {
                    id: messageRow
                    required property int index
                    required property string speaker
                    required property string bodyText
                    required property string messageStamp
                    required property var details
                    readonly property bool fromUser: speaker === "user"
                    readonly property bool isTool: speaker === "tool"
                    readonly property bool beingEdited: fromUser && root.editingMessage !== null
                        && root.editingMessage.stamp === messageStamp && root.editingMessage.original === bodyText
                    width: Math.max(1, ListView.view.width - 8)
                    height: isTool ? toolCard.height : beingEdited ? inlineEditor.height
                        : bubble.height + (messageActions.visible ? messageActions.height + 4 : 0)

                    Loader {
                        id: toolCard
                        anchors.left: parent.left
                        anchors.right: parent.right
                        active: messageRow.isTool
                        sourceComponent: AssistantToolCard { details: messageRow.details }
                    }

                    Loader {
                        id: inlineEditor
                        anchors.right: parent.right
                        width: parent.width * 0.94
                        active: messageRow.beingEdited
                        onLoaded: Qt.callLater(() => {
                            if (active) {
                                messagesView.forceLayout();
                                messagesView.positionViewAtIndex(messageRow.index, ListView.Contain);
                            }
                        })
                        sourceComponent: Rectangle {
                            radius: Appearance.rounding.large
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            implicitHeight: editControls.implicitHeight + 24

                            ColumnLayout {
                                id: editControls
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 8

                                Label {
                                    text: qsTr("编辑消息")
                                    font.family: Sizes.fontFamily
                                    font.pixelSize: Sizes.typeLabelLarge
                                    color: Appearance.colors.colOnSurfaceVariant
                                }
                                ScrollView {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Math.max(66, Math.min(210, inlineInput.implicitHeight))
                                    contentWidth: availableWidth
                                    clip: true
                                    ScrollBar.vertical: StyledScrollBar {}

                                    TextArea {
                                        id: inlineInput
                                        objectName: "assistantInlineEditor"
                                        textFormat: TextEdit.PlainText
                                        wrapMode: TextEdit.Wrap
                                        selectByMouse: true
                                        font.family: Sizes.fontFamily
                                        font.pixelSize: Sizes.typeBodyMedium
                                        color: Appearance.colors.colOnSurface
                                        Material.accent: Appearance.colors.colPrimary
                                        readOnly: !AssistantService.canRetry
                                        Accessible.name: qsTr("编辑消息")
                                        Component.onCompleted: {
                                            text = root.editingMessage ? root.editingMessage.draft : "";
                                            cursorPosition = length;
                                            Qt.callLater(forceActiveFocus);
                                        }
                                        Connections {
                                            target: root
                                            function onForegroundChanged() {
                                                if (root.foreground && messageRow.beingEdited)
                                                    Qt.callLater(inlineInput.forceActiveFocus);
                                            }
                                        }
                                        onTextChanged: {
                                            if (messageRow.beingEdited)
                                                root.editingMessage.draft = text;
                                        }
                                        Keys.onPressed: event => {
                                            if (!inputMethodComposing && !readOnly
                                                    && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                                    && !(event.modifiers & Qt.ShiftModifier)) {
                                                if (resendButton.enabled)
                                                    resendButton.click();
                                                event.accepted = true;
                                            }
                                        }
                                        Keys.onEscapePressed: event => {
                                            if (!inputMethodComposing && !readOnly) {
                                                root.endEdit();
                                                event.accepted = true;
                                            }
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.alignment: Qt.AlignRight
                                    Button {
                                        objectName: "assistantCancelEdit"
                                        flat: true
                                        text: qsTr("取消")
                                        enabled: AssistantService.canRetry
                                        onClicked: root.endEdit()
                                    }
                                    Button {
                                        id: resendButton
                                        objectName: "assistantResendButton"
                                        text: qsTr("重发")
                                        highlighted: true
                                        Material.accent: Appearance.colors.colPrimary
                                        enabled: AssistantService.canRetry && inlineInput.text.trim() !== ""
                                        onClicked: {
                                            const edit = root.editingMessage;
                                            if (edit)
                                                AssistantService.editAndResend(edit.stamp, edit.original, inlineInput.text);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    MaterialSymbol {
                        id: messageIcon
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.topMargin: 10
                        visible: !messageRow.fromUser && !messageRow.isTool
                        text: "auto_awesome"
                        iconSize: 19
                        color: Appearance.colors.colPrimary
                    }

                    Rectangle {
                        id: bubble
                        anchors.right: messageRow.fromUser ? parent.right : undefined
                        anchors.left: messageRow.fromUser ? undefined : messageIcon.right
                        anchors.leftMargin: 8
                        visible: !messageRow.isTool && !messageRow.beingEdited
                        width: Math.max(1, messageRow.fromUser ? parent.width * 0.88
                            : parent.width - messageIcon.width - 8)
                        height: body.implicitHeight + 24
                        radius: Appearance.rounding.large
                        topLeftRadius: messageRow.fromUser ? radius : Appearance.rounding.small
                        topRightRadius: messageRow.fromUser ? Appearance.rounding.small : radius
                        color: messageRow.fromUser ? Appearance.colors.colPrimaryContainer
                            : Appearance.m3colors.m3surfaceContainerLow

                        Loader {
                            id: body
                            x: 16
                            y: 12
                            width: Math.max(1, parent.width - 32)
                            active: bubble.visible
                            sourceComponent: AssistantMessageContent {
                                fallbackText: messageRow.bodyText
                                blocks: messageRow.details.blocks
                                inkColor: messageRow.fromUser ? Appearance.colors.colOnPrimaryContainer
                                    : Appearance.colors.colOnSurface
                            }
                        }
                    }

                    Row {
                        id: messageActions
                        anchors.top: bubble.bottom
                        anchors.topMargin: 4
                        anchors.left: messageRow.fromUser ? undefined : bubble.left
                        anchors.right: messageRow.fromUser ? bubble.right : undefined
                        spacing: 4
                        visible: !messageRow.isTool && !messageRow.beingEdited && messageRow.bodyText !== ""
                            && messageRow.index !== AssistantService.replyIndex

                        Repeater {
                            model: messageRow.fromUser ? ["copy", "quote", "edit"] : ["copy", "quote", "retry"]

                            ToolButton {
                                id: messageAction
                                required property string modelData
                                readonly property bool retry: modelData === "retry"
                                readonly property bool editMessage: modelData === "edit"
                                property bool copied: false
                                readonly property string description: retry ? qsTr("重新回答")
                                    : editMessage ? qsTr("编辑并重发")
                                    : modelData === "quote" ? qsTr("引用到输入框")
                                    : copied ? qsTr("已复制") : qsTr("复制消息")
                                objectName: "assistantMessageAction-" + modelData
                                width: 36
                                height: 36
                                padding: 0
                                enabled: retry ? AssistantService.canRetry
                                    : editMessage ? AssistantService.canRetry && messageRow.messageStamp !== ""
                                    : modelData === "copy" || (!inputArea.readOnly && !root.editingMessage)
                                Accessible.name: description
                                ToolTip.visible: hovered
                                ToolTip.delay: 300
                                ToolTip.text: description
                                onClicked: {
                                    if (retry) {
                                        if (AssistantService.retryMessage(messageRow.index))
                                            root.endEdit();
                                    } else if (editMessage) {
                                        root.beginEdit(messageRow.messageStamp, messageRow.bodyText);
                                    } else if (modelData === "quote") {
                                        root.quoteMessage(messageRow.bodyText);
                                    } else {
                                        root.copyMessage(messageRow.bodyText);
                                        copied = true;
                                        copyFeedback.restart();
                                    }
                                }

                                contentItem: MaterialSymbol {
                                    text: messageAction.retry ? "refresh" : messageAction.editMessage ? "edit"
                                        : messageAction.modelData === "quote" ? "format_quote"
                                        : messageAction.copied ? "check" : "content_copy"
                                    iconSize: 18
                                    color: messageAction.copied ? Appearance.colors.colPrimary
                                        : Appearance.colors.colOnSurfaceVariant
                                    opacity: messageAction.enabled ? 1 : 0.38
                                }

                                Timer {
                                    id: copyFeedback
                                    interval: 1200
                                    onTriggered: messageAction.copied = false
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: approvalBlock
            Layout.fillWidth: true
            implicitHeight: approvalContent.implicitHeight + 28
            visible: root.page === "chat" && AssistantService.approval !== null
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.color: Appearance.colors.colOutlineVariant

            ColumnLayout {
                id: approvalContent
                anchors.fill: parent
                anchors.margins: 14
                spacing: 5

                RowLayout {
                    MaterialSymbol {
                        text: "\ue8e8"
                        iconSize: 19
                        color: Appearance.colors.colPrimary
                    }
                    Label {
                        Layout.fillWidth: true
                        text: AssistantService.approval?.title || qsTr("确认工具操作")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Appearance.colors.colOnSurface
                        font.family: Sizes.fontFamily
                        font.weight: Font.DemiBold
                    }
                }

                ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(98, approvalDetails.implicitHeight)
                    contentWidth: availableWidth
                    clip: true
                    ScrollBar.vertical: StyledScrollBar {}
                    background: Rectangle {
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainerLow
                    }

                    TextArea {
                        id: approvalDetails
                        text: AssistantService.approval ? AssistantService.approval.message : ""
                        textFormat: TextEdit.PlainText
                        color: Appearance.colors.colOnSurface
                        font.family: Sizes.fontFamilyMono
                        font.pixelSize: Sizes.typeLabelMedium
                        wrapMode: TextEdit.Wrap
                        readOnly: true
                        selectByMouse: true
                        padding: 10
                        background: null
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    Button {
                        flat: true
                        text: qsTr("拒绝")
                        Material.foreground: Appearance.colors.colOnSurfaceVariant
                        onClicked: AssistantService.answerApproval(false)
                    }
                    Button {
                        objectName: "assistantAllowAlways"
                        visible: !!AssistantService.approval?.toolName
                        flat: true
                        text: qsTr("永久允许 %1").arg(AssistantService.approval?.toolName || "")
                        Material.foreground: Appearance.colors.colPrimary
                        onClicked: AssistantService.answerApproval("always")
                    }
                    Button {
                        id: allowAction
                        text: qsTr("允许一次")
                        font.family: Sizes.fontFamily
                        font.pixelSize: Sizes.typeLabelLarge
                        font.weight: Font.Medium
                        leftPadding: 16
                        rightPadding: 16
                        onClicked: AssistantService.answerApproval(true)

                        background: Rectangle {
                            implicitHeight: 40
                            radius: height / 2
                            color: allowAction.down ? Appearance.colors.colSecondaryContainerActive
                                : allowAction.hovered || allowAction.visualFocus
                                    ? Appearance.colors.colSecondaryContainerHover
                                    : Appearance.colors.colSecondaryContainer
                        }
                        contentItem: Label {
                            text: allowAction.text
                            font: allowAction.font
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }
            }
        }

        ColumnLayout {
            id: composer
            Layout.fillWidth: true
            visible: root.page === "chat"
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                visible: AssistantService.error !== "" && !root.hasProgress
                spacing: 8

                MaterialSymbol {
                    text: "error_outline"
                    iconSize: 18
                    color: Appearance.colors.colError
                }
                Label {
                    Layout.fillWidth: true
                    text: AssistantService.error
                    textFormat: Text.PlainText
                    color: Appearance.colors.colError
                    font.family: Sizes.fontFamily
                    font.pixelSize: Sizes.typeLabelMedium
                    elide: Text.ElideRight
                }
            }

            Label {
                Layout.fillWidth: true
                visible: root.mediaIssue !== "" && root.editingMessage === null
                text: root.mediaIssue
                color: Appearance.colors.colOnSurfaceVariant
                wrapMode: Text.WordWrap
            }

            Flow {
                Layout.fillWidth: true
                Layout.preferredHeight: implicitHeight
                visible: root.draftMedia.length > 0 && root.editingMessage === null
                spacing: 6

                Repeater {
                    model: root.draftMedia
                    delegate: Rectangle {
                        required property var modelData
                        id: attachmentChip
                        objectName: "assistantAttachment"
                        width: Math.min(parent.width, attachmentRow.implicitWidth + 12)
                        height: attachmentRow.implicitHeight + 4
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh

                        RowLayout {
                            id: attachmentRow
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 4
                            spacing: 6

                            Image {
                                visible: source.toString() !== ""
                                source: attachmentChip.modelData.preview || ""
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 26
                                sourceSize.width: 52
                                sourceSize.height: 52
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                            }
                            MaterialSymbol {
                                visible: !attachmentChip.modelData.preview
                                text: attachmentChip.modelData.mimeType.startsWith("audio/") ? "audio_file"
                                    : attachmentChip.modelData.mimeType.startsWith("video/") ? "video_file" : "image"
                                iconSize: 18
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.maximumWidth: 148
                                text: attachmentChip.modelData.name
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: Sizes.typeLabelMedium
                                color: Appearance.colors.colOnSurface
                            }
                            Button {
                                flat: true
                                padding: 5
                                Accessible.name: qsTr("移除 %1").arg(attachmentChip.modelData.name)
                                onClicked: {
                                    root.draftMedia = root.draftMedia.filter(item => item.path !== attachmentChip.modelData.path);
                                    root.mediaIssue = "";
                                }
                                contentItem: MaterialSymbol {
                                    text: "close"
                                    iconSize: 16
                                    color: Appearance.colors.colOnSurfaceVariant
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.editingMessage === null
                spacing: 10

                Button {
                    objectName: "assistantPasteMedia"
                    Layout.alignment: Qt.AlignBottom
                    flat: true
                    enabled: !inputArea.readOnly && !root.pasteRequested
                    Accessible.name: qsTr("从剪贴板粘贴")
                    ToolTip.visible: hovered
                    ToolTip.text: Accessible.name
                    onClicked: {
                        inputArea.forceActiveFocus();
                        root.paste();
                    }
                    contentItem: MaterialSymbol {
                        text: "content_paste"
                        iconSize: 20
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                }

                ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(112, Math.max(56, inputArea.implicitHeight))
                    contentWidth: availableWidth
                    clip: true
                    ScrollBar.vertical: StyledScrollBar {}

                    background: Rectangle {
                        radius: Appearance.rounding.extraLarge
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: inputArea.activeFocus ? 1 : 0
                        border.color: Appearance.colors.colPrimary

                        Text {
                            x: inputArea.leftPadding
                            y: inputArea.topPadding
                            width: Math.max(0, parent.width - inputArea.leftPadding - inputArea.rightPadding)
                            text: qsTr("输入你想做的事…")
                            font: inputArea.font
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                            visible: inputArea.length === 0 && !inputArea.inputMethodComposing
                        }
                    }

                    TextArea {
                        id: inputArea
                        objectName: "assistantComposer"
                        Material.accent: Appearance.colors.colPrimary
                        leftPadding: 16
                        rightPadding: 16
                        topPadding: Math.max(12, (56 - inputMetrics.height) / 2)
                        bottomPadding: topPadding
                        color: Appearance.colors.colOnSurface
                        font.family: Sizes.fontFamily
                        font.pixelSize: Sizes.typeBodyMedium
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        background: null
                        readOnly: AssistantService.busy || AssistantService.resetPending
                            || AssistantService.modelOperation !== ""
                        Accessible.name: qsTr("输入你想做的事…")

                        FontMetrics { id: inputMetrics; font: inputArea.font }

                        Keys.onPressed: event => {
                            if (!inputArea.inputMethodComposing && !inputArea.readOnly
                                    && event.matches(StandardKey.Paste)) {
                                root.paste();
                                event.accepted = true;
                            } else if (!inputArea.inputMethodComposing
                                    && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                    && !(event.modifiers & Qt.ShiftModifier)) {
                                root.submit();
                                event.accepted = true;
                            }
                        }
                    }
                }

                RoundButton {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    Layout.alignment: Qt.AlignBottom
                    highlighted: true
                    Material.accent: Appearance.colors.colPrimary
                    background: Rectangle {
                        radius: Appearance.rounding.normal
                        color: !sendButton.enabled ? Appearance.m3colors.m3surfaceContainerHigh
                            : sendButton.down ? Appearance.colors.colPrimaryActive
                            : sendButton.hovered ? Appearance.colors.colPrimaryHover
                            : Appearance.colors.colPrimary
                    }
                    id: sendButton
                    objectName: "assistantSendButton"
                    enabled: AssistantService.busy ? !AssistantService.stopping
                        : (inputArea.text.trim() !== "" || root.draftMedia.length > 0)
                            && !inputArea.readOnly && !root.pasteRequested
                    onClicked: AssistantService.busy ? AssistantService.stop() : root.submit()
                    Accessible.name: AssistantService.busy ? qsTr("停止") : qsTr("发送")
                    ToolTip.visible: hovered
                    ToolTip.text: Accessible.name
                    contentItem: MaterialSymbol {
                        text: AssistantService.busy ? "stop" : "arrow_upward"
                        iconSize: 22
                        color: sendButton.enabled ? Appearance.colors.colOnPrimary
                            : Appearance.colors.colOnSurfaceVariant
                    }
                }
            }
        }
    }
}
