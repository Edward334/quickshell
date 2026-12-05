//@ pragma UseQApplication
import QtQuick
import Quickshell
import qs.Modules.Assistant
import qs.Services

ShellRoot {
    id: root

    property int phase: 0
    property bool sawDelta: false
    property bool sawApproval: false
    readonly property bool motionTest: Quickshell.env("CLAVIS_ASSISTANT_SMOKE_MOTION") === "1"

    function findNamedItem(item, name) {
        if (item.objectName === name)
            return item;
        for (const child of item.children || []) {
            const found = findNamedItem(child, name);
            if (found)
                return found;
        }
        return null;
    }

    function fail(message: string): void {
        console.error("ASSISTANT_SMOKE_FAIL", message);
        Qt.exit(1);
    }

    property string historyFile: ""
    property string targetProvider: ""
    property string targetModel: ""
    property int retainedMessageCount: 0

    FloatingWindow {
        implicitWidth: 500
        implicitHeight: 780
        visible: root.motionTest || Quickshell.env("CLAVIS_ASSISTANT_SMOKE_VISUAL") === "1"

        AssistantWindow {
            id: assistantPanel
            anchors.fill: parent
            foreground: true
            page: "chat"
        }
    }

    Component.onCompleted: {
        AssistantService.setPanelOpen(true);
        if (root.motionTest) {
            AssistantService.append("user", "帮我看看当前的系统状态。");
            AssistantService.activity = qsTr("正在等待回复…");
            AssistantService.busy = true;
            motionCheck.start();
        } else if (Quickshell.env("CLAVIS_ASSISTANT_SMOKE_LIVE") === "1") {
            phase = 1;
            if (!AssistantService.submit("Reply with exactly CLAVIS_STREAM_OK. Do not call tools."))
                fail("initial prompt refused");
        } else {
            phase = 4;
            AssistantService.refreshHistory();
        }
    }

    Connections {
        target: AssistantService

        function onActivityChanged() {
            if (root.phase === 1 && AssistantService.activity === qsTr("正在回复…"))
                root.sawDelta = true;
        }

        function onApprovalChanged() {
            const request = AssistantService.approval;
            if (root.phase !== 2 || !request)
                return;
            root.sawApproval = request.title === "Allow bash?"
                && request.message.includes("CLAVIS_APPROVAL_SMOKE");
            Qt.callLater(() => AssistantService.answerApproval(false));
        }

        function onBusyChanged() {
            if (AssistantService.busy || root.phase === 0)
                return;
            if (AssistantService.error) {
                root.fail(AssistantService.error);
                return;
            }
            if (root.phase === 1) {
                const messages = AssistantService.messages;
                if (!root.sawDelta || messages.count !== 2
                        || !messages.get(1).bodyText.includes("CLAVIS_STREAM_OK")) {
                    root.fail("missing streamed reply");
                    return;
                }
                root.phase = 2;
                Qt.callLater(() => {
                    if (!AssistantService.submit("Call the bash tool once with this exact harmless command: printf CLAVIS_APPROVAL_SMOKE. If it is denied, do not retry. Just reply that it was denied."))
                        root.fail("tool prompt refused");
                });
            } else if (root.phase === 2) {
                if (!root.sawApproval) {
                    root.fail("missing command confirmation");
                    return;
                }
                root.phase = 3;
                Qt.callLater(() => {
                    if (!AssistantService.newSession())
                        root.fail("new session refused");
                });
            }
        }

        function onHistoryChanged() {
            if (root.phase !== 4 || AssistantService.history.length === 0)
                return;
            root.historyFile = AssistantService.history[0].file;
            root.phase = 5;
            if (!AssistantService.loadHistory(root.historyFile))
                root.fail("cold history load refused");
        }

        function onResetPendingChanged() {
            if (AssistantService.resetPending)
                return;
            Qt.callLater(() => {
                if (AssistantService.error) {
                    root.fail(AssistantService.error);
                    return;
                }
                const messages = AssistantService.messages;
                if (root.phase === 5 || root.phase === 7) {
                    if (AssistantService.sessionFile !== root.historyFile || messages.count < 2
                            || !messages.get(1).bodyText.includes("CLAVIS_STREAM_OK")) {
                        root.fail("expected history was not restored");
                        return;
                    }
                    if (root.phase === 5) {
                        root.phase = 6;
                        if (!AssistantService.newSession())
                            root.fail("new session refused");
                        return;
                    }
                } else if (root.phase === 3 || root.phase === 6) {
                    if (messages.count !== 0) {
                        root.fail("conversation not cleared");
                        return;
                    }
                    if (root.phase === 6) {
                        root.phase = 7;
                        if (!AssistantService.loadHistory(root.historyFile))
                            root.fail("warm history switch refused");
                        return;
                    }
                } else {
                    return;
                }
                if (root.phase === 7) {
                    root.phase = 8;
                    root.retainedMessageCount = messages.count;
                    assistantPanel.showModels();
                    if (assistantPanel.page !== "models")
                        root.fail("model picker did not open");
                    return;
                }
                console.log("ASSISTANT_SMOKE_PASS", AssistantService.modelName);
                Qt.quit();
            });
        }

        function onModelOperationChanged() {
            if (root.phase !== 8 || AssistantService.modelOperation)
                return;
            if (AssistantService.modelError) {
                root.fail(AssistantService.modelError);
                return;
            }
            const candidates = AssistantService.availableModels;
            const other = candidates.find(model => model.provider === AssistantService.modelProvider
                && model.id !== AssistantService.modelName);
            if (!other) {
                root.fail("expected a second available model from the same provider");
                return;
            }
            root.targetProvider = other.provider;
            root.targetModel = other.id;
            root.phase = 9;
            Qt.callLater(() => {
                if (!AssistantService.selectModel(root.targetProvider, root.targetModel))
                    root.fail("model selection refused");
            });
        }

        function onModelSelected() {
            if (root.phase !== 9)
                return;
            Qt.callLater(() => {
                if (AssistantService.modelName !== root.targetModel
                        || AssistantService.modelProvider !== root.targetProvider
                        || AssistantService.sessionFile !== root.historyFile
                        || AssistantService.messages.count !== root.retainedMessageCount
                        || assistantPanel.page !== "chat") {
                    root.fail("model selection did not preserve the current conversation");
                    return;
                }
                console.log("ASSISTANT_SMOKE_PASS", AssistantService.modelName);
                Qt.quit();
            });
        }
    }

    Timer {
        id: motionCheck
        interval: 450
        repeat: true
        property int step: 0
        onTriggered: {
            const indicator = root.findNamedItem(assistantPanel, "assistantReplyIndicator");
            if (!indicator) {
                root.fail("missing reply progress indicator");
                return;
            }
            if (step === 0) {
                if (!indicator.visible || !indicator.running || indicator.animationProgress <= 0) {
                    root.fail("waiting indicator did not animate");
                    return;
                }
                AssistantService.consume(JSON.stringify({type: "tool_execution_start", toolName: "ls"}));
                if (!indicator.running || !AssistantService.activity.includes("ls")) {
                    root.fail("missing tool progress");
                    return;
                }
                AssistantService.consume(JSON.stringify({type: "message_update",
                    assistantMessageEvent: {type: "text_delta", delta: "正在整理系统状态。"}}));
                step += 1;
            } else if (step === 1) {
                if (indicator.running || indicator.visible || !assistantPanel.streaming) {
                    root.fail("animation did not hand off to the streaming state");
                    return;
                }
                AssistantService.finish();
                step += 1;
            } else {
                if (indicator.running || assistantPanel.hasProgress) {
                    root.fail("reply progress did not clear");
                    return;
                }
                console.log("ASSISTANT_MOTION_PASS");
                Qt.quit();
            }
        }
    }

    Timer {
        interval: 80000
        running: true
        onTriggered: root.fail("timeout, phase " + root.phase)
    }
}
