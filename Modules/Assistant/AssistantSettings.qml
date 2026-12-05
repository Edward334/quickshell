import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

ColumnLayout {
    id: root
    signal backRequested()
    property bool foreground: false
    property string section: "general"
    readonly property var catalog: AssistantService.settingsData.providers || []
    readonly property var apiTypes: ["openai-completions", "openai-responses", "anthropic-messages", "google-generative-ai"]
    readonly property var levels: ["", "off", "minimal", "low", "medium", "high", "xhigh", "max"]
    readonly property var selectedProvider: catalog[providerSelect.currentIndex] || null
    readonly property var selectedModelProvider: catalog[modelProvider.currentIndex] || null
    readonly property var models: selectedModelProvider ? selectedModelProvider.models : []
    property bool loaded: false
    property string editingModelId: ""
    property var savedModelSelection: null
    readonly property bool duplicateModelId: models.some(record => record.id === modelId.text.trim()
        && record.id !== editingModelId)

    spacing: 12
    Material.theme: Appearance.m3colors.darkmode ? Material.Dark : Material.Light
    Material.accent: Appearance.colors.colPrimary

    function populate() {
        const data = AssistantService.settingsData;
        defaultProvider.text = data.defaultProvider || "";
        defaultModel.text = data.defaultModel || "";
        thinking.currentIndex = Math.max(0, levels.indexOf(data.thinking || ""));
        idle.text = String(data.idleSeconds ?? 60);
        loaded = true;
    }

    function loadProvider() {
        const record = selectedProvider;
        providerId.text = record ? record.id : "";
        endpoint.text = record ? record.baseUrl : "";
        api.currentIndex = Math.max(0, apiTypes.indexOf(record ? record.api : ""));
        credential.clear();
        environment.checked = false;
    }

    function loadModel() {
        const record = models[modelSelect.currentIndex];
        editingModelId = record ? record.id : "";
        modelId.text = editingModelId;
        modelName.text = record ? record.name : "";
        contextSize.text = String(record ? record.contextWindow : 128000);
        outputSize.text = String(record ? record.maxTokens : 16384);
        reasoning.checked = !!record?.reasoning;
        vision.checked = !!record?.image;
        inputPrice.text = String(record?.cost.input ?? 0);
        outputPrice.text = String(record?.cost.output ?? 0);
        readPrice.text = String(record?.cost.cacheRead ?? 0);
        writePrice.text = String(record?.cost.cacheWrite ?? 0);
    }

    onForegroundChanged: {
        if (!foreground) {
            thinking.popup.close();
            providerSelect.popup.close();
            api.popup.close();
            modelProvider.popup.close();
            modelSelect.popup.close();
        }
    }

    Component.onCompleted: {
        if (!AssistantService.configure({action: "read"}))
            populate();
    }
    Connections {
        target: AssistantService
        function onSettingsDataChanged() { root.populate(); }
        function onSettingsFailedChanged() {
            if (AssistantService.settingsFailed)
                root.savedModelSelection = null;
        }
        function onSettingsBusyChanged() {
            if (!AssistantService.settingsBusy)
                credential.clear();
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Button { text: qsTr("返回"); flat: true; onClicked: root.backRequested() }
        Label {
            Layout.fillWidth: true
            text: qsTr("助手设置")
            font.family: Sizes.fontFamily
            font.pixelSize: Sizes.typeTitleLarge
            color: Appearance.colors.colOnSurface
        }
    }

    StyledButtonGroup {
        Layout.alignment: Qt.AlignHCenter
        model: [
            { value: "general", label: qsTr("通用"), icon: "tune" },
            { value: "provider", label: qsTr("供应商"), icon: "dns" },
            { value: "model", label: qsTr("模型"), icon: "memory" }
        ]
        style: StyledButtonGroup.Style.Tonal
        currentValue: root.section
        pressedExpansion: 0
        onValueSelected: value => root.section = value
    }

    ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: availableWidth
        clip: true
        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            width: Math.max(0, parent.width - 12)
            spacing: 12
            enabled: root.loaded && AssistantService.canRetry

            ColumnLayout {
                Layout.fillWidth: true
                visible: root.section === "general"
                spacing: 10
                Label { text: qsTr("Pi 默认模型与推理"); color: Appearance.colors.colOnSurface; font.pixelSize: Sizes.typeTitleMedium }
                MaterialTextField { id: defaultProvider; Layout.fillWidth: true; placeholderText: qsTr("默认供应商 ID") }
                MaterialTextField { id: defaultModel; Layout.fillWidth: true; placeholderText: qsTr("默认模型 ID") }
                ComboBox {
                    id: thinking
                    Layout.fillWidth: true
                    Accessible.name: qsTr("默认推理档位")
                    model: [qsTr("由 Pi 决定推理档位"), "off", "minimal", "low", "medium", "high", "xhigh", "max"]
                }
                Label { text: qsTr("关闭侧栏后空闲退出（秒，0 表示保持运行）"); color: Appearance.colors.colOnSurfaceVariant }
                MaterialTextField {
                    id: idle
                    Layout.fillWidth: true
                    placeholderText: qsTr("0–3600 秒")
                    validator: IntValidator { bottom: 0; top: 3600 }
                }
                Button {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("保存通用设置")
                    highlighted: true
                    enabled: idle.acceptableInput && (!!defaultProvider.text.trim() === !!defaultModel.text.trim())
                    onClicked: AssistantService.configure({action: "general", defaultProvider: defaultProvider.text,
                        defaultModel: defaultModel.text, thinking: root.levels[thinking.currentIndex], idleSeconds: Number(idle.text)})
                }
                Label {
                    visible: AssistantService.alwaysAllowedTools.length > 0
                    text: qsTr("永久授权")
                    color: Appearance.colors.colOnSurface
                    font.pixelSize: Sizes.typeTitleMedium
                }
                Repeater {
                    model: AssistantService.alwaysAllowedTools
                    delegate: RowLayout {
                        required property string modelData
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: parent.modelData
                            font.family: Sizes.fontFamilyMono
                            color: Appearance.colors.colOnSurface
                        }
                        Button {
                            text: qsTr("撤销")
                            flat: true
                            Accessible.name: qsTr("撤销 %1 的永久授权").arg(parent.modelData)
                            onClicked: AssistantService.configure({ action: "revoke-permission", tool: parent.modelData })
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: root.section === "provider"
                spacing: 10
                ComboBox {
                    id: providerSelect
                    Layout.fillWidth: true
                    model: root.catalog.map(record => record.id).concat([qsTr("＋ 添加供应商")])
                    onActivated: root.loadProvider()
                }
                MaterialTextField { id: providerId; Layout.fillWidth: true; placeholderText: qsTr("供应商 ID"); readOnly: root.selectedProvider !== null }
                MaterialTextField { id: endpoint; Layout.fillWidth: true; placeholderText: qsTr("接口地址（HTTPS）") }
                ComboBox { id: api; Layout.fillWidth: true; model: root.apiTypes; Accessible.name: qsTr("API 类型") }
                Switch { id: environment; text: qsTr("使用环境变量名"); enabled: !root.selectedProvider?.storedAuth }
                MaterialTextField {
                    id: credential
                    Layout.fillWidth: true
                    enabled: !root.selectedProvider?.storedAuth
                    echoMode: environment.checked ? TextInput.Normal : TextInput.Password
                    placeholderText: environment.checked ? qsTr("环境变量名") : qsTr("API Key（选填）")
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: root.selectedProvider?.storedAuth
                        ? qsTr("此供应商已有 Pi 登录凭据。请在 Pi 中使用 /login 更新。")
                        : qsTr("留空保留已有凭据。直接填写的 Key 以明文保存在本机的 Pi models.json。")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Sizes.typeBodySmall
                }
                Button {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("保存供应商")
                    highlighted: true
                    enabled: providerId.text.trim() !== "" && endpoint.text.trim() !== ""
                    onClicked: AssistantService.configure({action: "provider", provider: providerId.text.trim(),
                        baseUrl: endpoint.text, api: api.currentText, credential: credential.text, environment: environment.checked})
                }
                Component.onCompleted: root.loadProvider()
                Connections {
                    target: AssistantService
                    function onSettingsDataChanged() { Qt.callLater(root.loadProvider); }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: root.section === "model"
                spacing: 10
                ComboBox {
                    id: modelProvider
                    Layout.fillWidth: true
                    model: root.catalog.map(record => record.id)
                    onActivated: { modelSelect.currentIndex = 0; root.loadModel(); }
                    Accessible.name: qsTr("模型供应商")
                }
                ComboBox {
                    id: modelSelect
                    Layout.fillWidth: true
                    model: root.models.map(record => record.id).concat([qsTr("＋ 添加模型")])
                    onActivated: root.loadModel()
                }
                MaterialTextField {
                    id: modelId
                    objectName: "assistantModelIdField"
                    Layout.fillWidth: true
                    placeholderText: qsTr("模型 ID")
                    maximumLength: 200
                }
                Label {
                    Layout.fillWidth: true
                    visible: root.duplicateModelId
                    text: qsTr("此供应商下已有相同的模型 ID")
                    color: Appearance.colors.colError
                    wrapMode: Text.WordWrap
                }
                MaterialTextField { id: modelName; Layout.fillWidth: true; placeholderText: qsTr("显示名称") }
                Label { text: qsTr("上下文上限 / 最大输出（tokens）"); color: Appearance.colors.colOnSurfaceVariant }
                RowLayout {
                    MaterialTextField { id: contextSize; Layout.fillWidth: true; placeholderText: qsTr("上下文上限"); validator: IntValidator { bottom: 1; top: 100000000 } }
                    MaterialTextField { id: outputSize; Layout.fillWidth: true; placeholderText: qsTr("最大输出"); validator: IntValidator { bottom: 1; top: 100000000 } }
                }
                RowLayout {
                    Switch { id: reasoning; text: qsTr("推理") }
                    Switch { id: vision; text: qsTr("图片输入") }
                }
                Label { text: qsTr("价格（美元 / 百万 tokens）"); color: Appearance.colors.colOnSurface }
                GridLayout {
                    columns: 2
                    Layout.fillWidth: true
                    Label { text: qsTr("输入") }
                    MaterialTextField { id: inputPrice; Layout.fillWidth: true; validator: DoubleValidator { bottom: 0; locale: "C" } }
                    Label { text: qsTr("输出") }
                    MaterialTextField { id: outputPrice; Layout.fillWidth: true; validator: DoubleValidator { bottom: 0; locale: "C" } }
                    Label { text: qsTr("缓存读取") }
                    MaterialTextField { id: readPrice; Layout.fillWidth: true; validator: DoubleValidator { bottom: 0; locale: "C" } }
                    Label { text: qsTr("缓存写入") }
                    MaterialTextField { id: writePrice; Layout.fillWidth: true; validator: DoubleValidator { bottom: 0; locale: "C" } }
                }
                Button {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("保存模型")
                    highlighted: true
                    objectName: "assistantSaveModelButton"
                    enabled: !!root.selectedModelProvider && modelId.text.trim() !== "" && !root.duplicateModelId
                        && contextSize.acceptableInput && outputSize.acceptableInput && Number(outputSize.text) <= Number(contextSize.text)
                        && inputPrice.acceptableInput && outputPrice.acceptableInput && readPrice.acceptableInput && writePrice.acceptableInput
                    onClicked: {
                        const selection = { provider: root.selectedModelProvider.id, id: modelId.text.trim() };
                        if (AssistantService.configure({action: "model", provider: selection.provider,
                                id: selection.id, existingId: root.editingModelId, name: modelName.text,
                                contextWindow: Number(contextSize.text), maxTokens: Number(outputSize.text),
                                reasoning: reasoning.checked, image: vision.checked,
                                cost: {input: Number(inputPrice.text), output: Number(outputPrice.text),
                                    cacheRead: Number(readPrice.text), cacheWrite: Number(writePrice.text)}}))
                            root.savedModelSelection = selection;
                    }
                }
                Component.onCompleted: root.loadModel()
                Connections {
                    target: AssistantService
                    function onSettingsDataChanged() {
                        Qt.callLater(() => {
                            const saved = root.savedModelSelection;
                            root.savedModelSelection = null;
                            if (saved) {
                                const providerIndex = root.catalog.findIndex(record => record.id === saved.provider);
                                if (providerIndex >= 0)
                                    modelProvider.currentIndex = providerIndex;
                                const modelIndex = root.models.findIndex(record => record.id === saved.id);
                                if (modelIndex >= 0)
                                    modelSelect.currentIndex = modelIndex;
                            }
                            root.loadModel();
                        });
                    }
                }
            }
        }
    }

    Label {
        Layout.fillWidth: true
        visible: text !== ""
        text: AssistantService.settingsBusy ? qsTr("正在处理…") : AssistantService.settingsStatus
        color: AssistantService.settingsFailed ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
        wrapMode: Text.WordWrap
    }
}
