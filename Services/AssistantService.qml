pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common

Singleton {
    id: root

    property bool panelOpen: false
    property bool busy: false
    property bool starting: false
    property bool ready: false
    property bool stopping: false
    property bool resetPending: false
    property bool freshSession: false
    property string modelName: ""
    property string modelProvider: ""
    property var unsavedModel: null
    property var availableModels: []
    property string modelOperation: ""
    property string modelError: ""
    property string sessionFile: ""
    property var history: []
    property string historyError: ""
    readonly property bool historyLoading: historyProcess.running
    property var historyAction: null
    property string historyActionError: ""
    property var settingsData: ({ providers: [], idleSeconds: 60 })
    property int idleSeconds: 60
    property var settingsRequest: null
    property string settingsStatus: ""
    property bool settingsFailed: false
    readonly property bool settingsBusy: settingsRequest !== null
    readonly property bool canManageHistory: canRetry && !historyLoading
    property string activity: ""
    property string error: ""
    property string queuedPrompt: ""
    property var queuedImages: []
    property var queuedMedia: []
    property bool modelAcceptsImages: false
    readonly property bool pastingMedia: pasteProcess.running
    signal mediaPasted(var items, string issue)

    function pasteMedia(): void {
        pasteProcess.running = true;
    }
    property var toolRows: new Map()
    property var streamText: []
    property string launchDiagnostic: ""
    property int replyIndex: -1
    property int pendingUserIndex: -1
    property var retryRequest: null
    property string toolRetryId: ""
    property var alwaysAllowedTools: []
    readonly property bool canRetry: !busy && !starting && !stopping && !resetPending
        && !modelOperation && !historyAction && !settingsBusy
    property var approval: null
    readonly property alias messages: transcript

    ListModel { id: transcript; dynamicRoles: true }

    function setPanelOpen(open: bool): void {
        const opening = open && !root.panelOpen;
        root.panelOpen = open;
        if (opening && !root.settingsBusy)
            root.readAssistantPreferences();
    }

    function readAssistantPreferences(): void {
        preferencesProcess.running = true;
    }

    function configure(request): bool {
        if (!root.canRetry)
            return false;
        root.settingsStatus = "";
        root.settingsFailed = false;
        root.settingsRequest = request;
        if (["general", "provider", "model"].includes(request.action) && (agent.running || agent.processId)) {
            // Pi keeps a model catalog in memory. Reload it on the next action.
            root.ready = false;
            agent.running = false;
        } else {
            settingsProcess.running = true;
        }
        return true;
    }

    function refreshHistory(): void {
        if (!historyProcess.running && !root.historyAction) {
            root.historyError = "";
            historyProcess.running = true;
        }
    }

    function changeHistory(file: string, action: string, title: string): bool {
        if (!root.canManageHistory || !root.history.some(row => row.file === file)
                || (action !== "rename" && action !== "trash"))
            return false;
        const name = title.trim();
        if (action === "rename" && (!name || name.length > 120))
            return false;
        root.historyActionError = "";
        root.historyAction = { file: file, action: action, title: name };
        if (file === root.sessionFile && (agent.running || agent.processId)) {
            // Close the active writer before changing the session on disk.
            root.ready = false;
            agent.running = false;
        } else {
            root.runHistoryAction();
        }
        return true;
    }

    function runHistoryAction(): void {
        const request = root.historyAction;
        const command = ["python3", Paths.scriptPath("system", "assistant-history.py"),
            "--" + request.action, request.file];
        if (request.action === "rename")
            command.push(request.title);
        historyActionProcess.command = command;
        historyActionProcess.running = true;
    }

    function loadHistory(file: string): bool {
        if (!root.canRetry || !root.history.some(row => row.file === file))
            return false;
        root.error = "";
        root.resetPending = true;
        root.activity = qsTr("正在载入对话…");
        if (root.ready) {
            root.rpc({ type: "switch_session", sessionPath: file });
            startupTimeout.restart();
        } else {
            root.startAgent(["--session", file]);
        }
        return true;
    }

    function currentSessionArgs(): var {
        if (root.unsavedModel)
            return ["--fresh", root.unsavedModel.provider, root.unsavedModel.id];
        if (root.freshSession)
            return ["--fresh"];
        return root.sessionFile ? ["--session", root.sessionFile] : ["--continue"];
    }

    function requestModels(): bool {
        if (!root.canRetry)
            return false;
        root.modelError = "";
        root.modelOperation = "list";
        if (root.ready) {
            root.rpc({ type: "get_available_models" });
            startupTimeout.restart();
        } else {
            root.startAgent(root.currentSessionArgs());
        }
        return true;
    }

    function selectModel(provider: string, modelId: string): bool {
        if (!root.ready || !root.canRetry)
            return false;
        root.modelError = "";
        root.modelOperation = "set";
        root.rpc({ type: "set_model", provider: provider, modelId: modelId });
        startupTimeout.restart();
        return true;
    }

    function setModelInfo(model): void {
        root.modelName = model ? model.id : "";
        root.modelProvider = model ? model.provider : "";
        root.modelAcceptsImages = model?.input?.includes("image") ?? false;
    }

    signal modelSelected()
    signal editedMessageSent()

    function startAgent(args): void {
        root.starting = true;
        root.launchDiagnostic = "";
        agent.command = ["bash", Paths.scriptPath("system", "assistant-pi.sh")].concat(args);
        agent.running = true;
        startupTimeout.restart();
    }

    function rpc(payload): void {
        agent.write(JSON.stringify(payload) + "\n");
    }

    function submit(text: string, images, media): bool {
        const attachments = media || [];
        const prompt = text.trim() || (attachments.length ? qsTr("请查看附件。") : "");
        if (!prompt || !root.canRetry)
            return false;
        root.error = "";
        root.queuedPrompt = attachments.length ? prompt + "\n\n"
            + qsTr("附件（助手工作区中的路径）") + "\n"
            + attachments.map(item => "- `" + item.path + "` (" + item.mimeType + ")").join("\n") : prompt;
        root.queuedImages = images || [];
        root.queuedMedia = attachments;
        root.activity = root.ready ? qsTr("正在等待回复…") : qsTr("正在启动 Pi…");
        root.pendingUserIndex = root.appendPrompt(root.queuedPrompt, root.queuedImages);
        root.busy = true;
        if (root.ready)
            root.sendQueued();
        else
            root.startAgent(root.currentSessionArgs());
        return true;
    }

    function sendQueued(): void {
        if (!root.queuedPrompt)
            return;
        const prompt = root.queuedPrompt;
        const images = root.modelAcceptsImages ? root.queuedImages.concat(root.queuedMedia
            .filter(item => item.image).map(item => item.image)) : [];
        root.queuedPrompt = "";
        root.queuedImages = [];
        root.queuedMedia = [];
        root.activity = qsTr("正在等待回复…");
        const request = { type: "prompt", message: prompt };
        if (images.length)
            request.images = images;
        root.rpc(request);
    }

    function retryMessage(rowIndex: int): bool {
        if (!root.canRetry || rowIndex < 0 || rowIndex >= transcript.count)
            return false;
        for (let i = rowIndex; i >= 0; --i) {
            const row = transcript.get(i);
            if (row.speaker === "user")
                return root.branchMessage(row.messageStamp, row.bodyText, row.bodyText, false);
        }
        return false;
    }

    function editAndResend(stamp: string, original: string, text: string): bool {
        return root.branchMessage(stamp, original, text, true);
    }

    function branchMessage(stamp: string, original: string, prompt: string, edited: bool): bool {
        if (!root.canRetry || !prompt.trim())
            return false;
        if (!stamp) {
            root.error = qsTr("原消息尚未保存，无法创建分支");
            return false;
        }
        root.error = "";
        root.retryRequest = { stamp: stamp, original: original, prompt: prompt, edited: edited,
            provider: root.modelProvider, model: root.modelName };
        root.activity = edited ? qsTr("正在准备重发…") : qsTr("正在准备重新回答…");
        root.resetPending = true;
        if (root.ready) {
            root.rpc({ type: "get_entries", id: "assistant-retry-entries" });
            startupTimeout.restart();
        } else {
            root.startAgent(root.currentSessionArgs());
        }
        return true;
    }

    function handleRetryResponse(event): void {
        if (!root.retryRequest)
            return;
        if (!event.success || (event.data && event.data.cancelled)) {
            root.error = event.error || qsTr("无法创建对话分支");
            root.finish();
            return;
        }
        const retry = root.retryRequest;
        if (event.id === "assistant-retry-entries") {
            const byId = new Map(event.data.entries.map(entry => [entry.id, entry]));
            let leaf = byId.get(event.data.leafId);
            while (leaf) {
                const message = leaf.message;
                if (leaf.type === "message" && message.role === "user"
                        && String(message.timestamp || "") === retry.stamp
                        && root.messageText(message) === retry.original) {
                    retry.images = root.contentParts(message).filter(part => part.type === "image");
                    root.rpc({ type: "fork", entryId: leaf.id, id: "assistant-retry-fork" });
                    startupTimeout.restart();
                    return;
                }
                leaf = byId.get(leaf.parentId);
            }
            root.error = qsTr("在当前对话中找不到原消息");
            root.finish();
        } else if (event.id === "assistant-retry-fork") {
            root.sessionFile = "";
            root.freshSession = true;
            root.unsavedModel = null;
            root.rpc({ type: "get_state", id: "assistant-retry-state" });
            startupTimeout.restart();
        } else if (event.id === "assistant-retry-state") {
            root.setModelInfo(event.data.model);
            root.rpc({ type: "get_messages", id: "assistant-retry-messages" });
        } else if (event.id === "assistant-retry-messages") {
            root.restore(event.data.messages);
            if (retry.model && (root.modelName !== retry.model || root.modelProvider !== retry.provider)) {
                root.rpc({ type: "set_model", provider: retry.provider, modelId: retry.model,
                    id: "assistant-retry-model" });
                startupTimeout.restart();
            } else {
                root.sendRetry();
            }
        } else if (event.id === "assistant-retry-model") {
            root.setModelInfo(event.data);
            root.sendRetry();
        }
    }

    function sendRetry(): void {
        const request = root.retryRequest;
        root.finish();
        if (root.submit(request.prompt, request.images) && request.edited)
            root.editedMessageSent();
    }

    function retryTool(id: string): bool {
        const index = root.toolRows.get(id);
        if (!root.canRetry || !root.panelOpen || index === undefined
                || transcript.get(index).details.state !== "denied")
            return false;
        root.error = "";
        root.toolRetryId = id;
        root.busy = true;
        if (root.ready)
            root.sendToolRetry();
        else {
            root.activity = qsTr("正在启动 Pi…");
            root.startAgent(root.currentSessionArgs());
        }
        return true;
    }

    function sendToolRetry(): void {
        root.activity = qsTr("正在重新申请权限…");
        root.rpc({ type: "prompt", id: "assistant-tool-retry",
            message: "/clavis-retry-tool " + root.toolRetryId });
        startupTimeout.restart();
    }

    function newSession(): bool {
        if (!root.canRetry)
            return false;
        root.error = "";
        if (root.ready) {
            root.resetPending = true;
            root.rpc({ type: "new_session" });
            startupTimeout.restart();
        } else {
            root.freshSession = true;
            root.sessionFile = "";
            root.unsavedModel = null;
            root.setModelInfo(null);
            root.restore([]);
        }
        return true;
    }

    function stop(): void {
        if (!root.busy || root.stopping)
            return;
        root.stopping = true;
        root.activity = qsTr("正在停止…");
        root.answerApproval(false);
        if (root.ready) {
            if (root.toolRetryId)
                root.rpc({ type: "prompt", message: "/clavis-cancel-tool-retry" });
            else
                root.rpc({ type: "abort" });
            stopTimeout.restart();
        } else {
            // Process may still be starting. Keep the request blocked until exit.
            agent.running = false;
            if (!agent.processId)
                root.finish();
        }
    }

    function answerApproval(decision): void {
        const allow = decision === true || decision === "always";
        if (!root.approval)
            return;
        const request = root.approval;
        approvalTimeout.stop();
        root.approval = null;
        if (agent.processId) {
            if (request.method === "select")
                root.rpc({ type: "extension_ui_response", id: request.id,
                    value: decision === "always" ? "always" : allow ? "once" : "deny" });
            else
                root.rpc({ type: "extension_ui_response", id: request.id, confirmed: allow });
        }
        if (allow && root.toolRetryId && !root.stopping)
            root.activity = qsTr("正在重试工具…");
    }

    function append(role: string, text: string, stamp, details): int {
        transcript.append({ speaker: role, bodyText: text, messageStamp: stamp || "",
            details: details || { blocks: [] } });
        return transcript.count - 1;
    }

    function appendPrompt(text: string, images): int {
        return root.append("user", text, "", root.richContent([{ type: "text", text: text }, ...images]));
    }

    function contentParts(message): var {
        if (typeof message.content === "string")
            return [{ type: "text", text: message.content }];
        return message.content || [];
    }

    function messageText(message): string {
        return root.contentParts(message).filter(part => part.type === "text")
            .map(part => part.text).join("\n");
    }

    function richContent(parts): var {
        return { blocks: parts.filter(part => part.type === "text" || part.type === "image") };
    }

    function appendMessage(message): void {
        const parts = root.contentParts(message);
        let segment = [];
        for (const part of parts) {
            if (part.type === "toolCall" && message.role === "assistant") {
                root.appendSegment(message, segment);
                segment = [];
                root.showTool(part.id, part.name, part.arguments, "pending");
            } else if (part.type === "text" || part.type === "image") {
                segment.push(part);
            }
        }
        root.appendSegment(message, segment);
    }

    function appendSegment(message, parts): void {
        const text = root.messageText({ content: parts });
        if (text || parts.some(part => part.type === "image"))
            root.append(message.role, text, String(message.timestamp || ""), root.richContent(parts));
    }

    function showTool(id, name, args, state, result): void {
        if (!id)
            return;
        const index = root.toolRows.get(id);
        const prior = index === undefined ? {} : transcript.get(index).details;
        // A repeated call declaration must not replace a known execution result.
        if (state === "pending" && prior.state && prior.state !== "pending")
            return;
        const content = result ? root.contentParts(result) : [];
        if (state === "failed" && ["write", "edit", "bash"].includes(name)
                && ["The user did not approve this tool call. Only this call was denied. Leave retrying this operation to the user.",
                    "Not approved. Do not retry or use another tool to bypass the denial."].includes(content[0]?.text))
            state = "denied";
        const details = { id: id, name: name || prior.name || qsTr("工具"),
            args: args === undefined ? (prior.args || "") : JSON.stringify(args, null, 2),
            state: state, blocks: content };
        if (index === undefined) {
            root.toolRows.set(id, root.append("tool", "", "", details));
        } else {
            transcript.setProperty(index, "details", details);
        }
    }

    function showToolResult(message): void {
        root.showTool(message.toolCallId, message.toolName, undefined,
            message.isError ? "failed" : "done", message);
    }

    function showToolRetryResult(message): void {
        const details = message.details;
        if (message.customType === "clavis-tool-retry" && details
                && root.toolRows.has(details.toolCallId))
            root.showTool(details.toolCallId, details.toolName, undefined,
                details.isError ? "retryFailed" : "done",
                { content: details.hasResultHeader ? root.contentParts(message).slice(1) : message.content });
    }

    function restore(messages): void {
        transcript.clear();
        root.toolRows = new Map();
        for (const message of messages || []) {
            if (message.role === "toolResult")
                root.showToolResult(message);
            else if (message.role === "custom")
                root.showToolRetryResult(message);
            else if (message.role === "user" || message.role === "assistant")
                root.appendMessage(message);
        }
    }

    function finish(): void {
        stopTimeout.stop();
        startupTimeout.stop();
        root.answerApproval(false);
        root.replyIndex = -1;
        root.pendingUserIndex = -1;
        root.queuedPrompt = "";
        root.queuedImages = [];
        root.queuedMedia = [];
        root.streamText = [];
        root.toolRetryId = "";
        for (const index of root.toolRows.values()) {
            const details = transcript.get(index).details;
            if (details.state === "running" || details.state === "pending")
                transcript.setProperty(index, "details", Object.assign({}, details, { state: "interrupted" }));
        }
        if (root.retryRequest) {
            root.retryRequest = null;
            root.resetPending = false;
        }
        root.starting = false;
        root.stopping = false;
        root.activity = "";
        root.busy = false;
    }

    function handleResponse(event): void {
        if (event.id === "assistant-tool-retry") {
            if (root.toolRetryId) {
                if (!event.success)
                    root.error = event.error || qsTr("无法重新申请权限");
                root.finish();
            }
            return;
        }
        if (typeof event.id === "string" && event.id.startsWith("assistant-retry-")) {
            root.handleRetryResponse(event);
            return;
        }
        if (event.command === "get_available_models" || event.command === "set_model") {
            startupTimeout.stop();
            if (!event.success) {
                root.modelError = event.error || qsTr("无法读取或切换模型");
            } else if (event.command === "get_available_models") {
                root.availableModels = event.data.models.map(model => ({
                    id: model.id, name: model.name || model.id, provider: model.provider
                })).sort((a, b) => a.provider.localeCompare(b.provider) || a.id.localeCompare(b.id));
            } else {
                root.setModelInfo(event.data);
                if (!root.sessionFile)
                    root.unsavedModel = {provider: root.modelProvider, id: root.modelName};
            }
            root.modelOperation = "";
            if (event.success && event.command === "set_model")
                root.modelSelected();
            return;
        }
        if (!event.success) {
            root.error = event.error || qsTr("Pi 请求失败");
            if (event.command === "new_session" || event.command === "switch_session") {
                root.resetPending = false;
                root.finish();
            } else if (event.command === "prompt")
                root.finish();
            else if (event.command === "get_state" || event.command === "get_messages") {
                if (root.modelOperation) {
                    root.modelError = root.error;
                    root.modelOperation = "";
                }
                root.resetPending = false;
                root.ready = false;
                agent.running = false;
                root.finish();
            }
            return;
        }
        if (event.command === "get_state") {
            root.setModelInfo(event.data.model);
            if (event.data.messageCount > 0) {
                root.freshSession = false;
                root.sessionFile = event.data.sessionFile || "";
                root.unsavedModel = null;
            }
        } else if (event.command === "get_messages") {
            root.restore(event.data.messages);
            root.ready = true;
            root.starting = false;
            if (root.retryRequest) {
                root.rpc({ type: "get_entries", id: "assistant-retry-entries" });
                startupTimeout.restart();
                return;
            }
            root.resetPending = false;
            startupTimeout.stop();
            if (root.toolRetryId) {
                root.sendToolRetry();
            } else if (root.queuedPrompt) {
                root.pendingUserIndex = root.appendPrompt(root.queuedPrompt, root.queuedImages);
                root.sendQueued();
            } else if (root.modelOperation === "list") {
                root.rpc({ type: "get_available_models" });
                startupTimeout.restart();
            } else {
                root.finish();
            }
        } else if (event.command === "new_session" || event.command === "switch_session") {
            if (event.data.cancelled) {
                root.resetPending = false;
                root.finish();
                return;
            }
            root.freshSession = event.command === "new_session";
            root.sessionFile = "";
            root.unsavedModel = null;
            root.rpc({ type: "get_state" });
            root.rpc({ type: "get_messages" });
        }
    }

    function consume(line: string): void {
        let event;
        try {
            event = JSON.parse(line);
        } catch (_) {
            return;
        }
        switch (event.type) {
        case "response":
            root.handleResponse(event);
            break;
        case "extension_ui_request":
            if (event.method === "setStatus" && event.statusKey === "clavis-permissions-changed") {
                root.readAssistantPreferences();
            } else if (event.method === "setStatus" && event.statusKey === "clavis-permission-error") {
                root.error = qsTr("无法保存 %1 的永久授权").arg(event.statusText);
            } else if (event.method === "setStatus" && event.statusKey === "clavis-tool-retry-continuing"
                    && root.toolRetryId && event.statusText === root.toolRetryId) {
                root.toolRetryId = "";
                root.activity = qsTr("正在继续任务…");
            } else if (event.method === "setStatus" && event.statusKey === "clavis-tool-retry-unavailable") {
                root.error = qsTr("这次工具调用已无法重新申请权限");
            } else if (event.method === "confirm" || event.method === "select") {
                const permission = event.method === "select"
                    ? /^Clavis permission: (bash|edit|write)\n/.exec(event.title || "") : null;
                if (!root.stopping && !root.approval && (event.method === "confirm" || permission)) {
                    if (permission) {
                        event.toolName = permission[1];
                        event.message = event.title.slice(permission[0].length);
                        event.title = qsTr("允许 %1 执行？").arg(event.toolName);
                    }
                    if (root.toolRetryId)
                        startupTimeout.stop();
                    root.approval = event;
                    approvalTimeout.interval = Math.max(100, (event.timeout || 90000) - 250);
                    approvalTimeout.restart();
                } else {
                    root.rpc({ type: "extension_ui_response", id: event.id, cancelled: true });
                }
            } else if (["input", "editor"].includes(event.method)) {
                root.rpc({ type: "extension_ui_response", id: event.id, cancelled: true });
            }
            break;
        case "message_start":
            if (event.message.role === "assistant") {
                root.replyIndex = -1;
                root.streamText = [];
            }
            break;
        case "message_update": {
            const part = event.assistantMessageEvent;
            if (part && part.type === "text_delta") {
                if (root.replyIndex === -1)
                    root.replyIndex = root.append("assistant", "");
                const index = part.contentIndex || 0;
                root.streamText[index] = (root.streamText[index] || "") + part.delta;
                transcript.setProperty(root.replyIndex, "bodyText", root.streamText.filter(Boolean).join("\n\n"));
                if (!root.stopping)
                    root.activity = qsTr("正在回复…");
            } else if (part && part.type === "thinking_start" && !root.stopping) {
                root.activity = qsTr("正在思考…");
            }
            break;
        }
        case "message_end":
            if (event.message.role === "user" && root.pendingUserIndex >= 0) {
                const userIndex = root.pendingUserIndex;
                const parts = root.contentParts(event.message);
                transcript.setProperty(userIndex, "messageStamp", String(event.message.timestamp || ""));
                transcript.setProperty(userIndex, "bodyText", root.messageText(event.message));
                transcript.setProperty(userIndex, "details", root.richContent(parts));
                root.pendingUserIndex = -1;
            } else if (event.message.role === "assistant") {
                const parts = root.contentParts(event.message);
                if (root.replyIndex !== -1 && !parts.some(part => part.type === "toolCall")) {
                    transcript.setProperty(root.replyIndex, "bodyText", root.messageText(event.message));
                    transcript.setProperty(root.replyIndex, "details", root.richContent(parts));
                } else {
                    if (root.replyIndex >= 0)
                        transcript.remove(root.replyIndex);
                    root.appendMessage(event.message);
                }
                root.replyIndex = -1;
                root.freshSession = false;
                if (event.message.stopReason === "error")
                    root.error = event.message.errorMessage || qsTr("模型请求失败");
            } else if (event.message.role === "toolResult") {
                root.showToolResult(event.message);
            } else if (event.message.role === "custom") {
                root.showToolRetryResult(event.message);
            }
            break;
        case "tool_execution_start":
            root.showTool(event.toolCallId, event.toolName, event.args, "running");
            if (!root.stopping)
                root.activity = qsTr("正在调用 %1…").arg(event.toolName);
            break;
        case "tool_execution_end":
            root.showTool(event.toolCallId, event.toolName, undefined,
                event.isError ? "failed" : "done", event.result);
            if (!root.stopping && !root.approval)
                root.activity = qsTr("正在等待回复…");
            break;
        case "auto_retry_start":
            if (!root.stopping)
                root.activity = qsTr("正在重试…");
            break;
        case "compaction_start":
            if (!root.stopping)
                root.activity = qsTr("正在整理上下文…");
            break;
        case "agent_settled":
            root.rpc({ type: "get_state" });
            if (root.panelOpen)
                root.refreshHistory();
            root.finish();
            break;
        }
    }

    Process {
        id: pasteProcess
        command: ["python3", Paths.scriptPath("system", "assistant-paste.py")]
        stdout: StdioCollector { id: pasteOutput }
        onExited: code => {
            if (code === 0) {
                try {
                    const result = JSON.parse(pasteOutput.text);
                    root.mediaPasted(result.items, result.error || "");
                    return;
                } catch (_) {}
            }
            root.mediaPasted([], "unreadable");
        }
    }

    Process {
        id: historyProcess
        command: ["python3", Paths.scriptPath("system", "assistant-history.py")]
        stdout: StdioCollector {
            id: historyOutput
            onStreamFinished: {
                if (!text.trim())
                    return;
                try {
                    const records = JSON.parse(text);
                    if (Array.isArray(records))
                        root.history = records;
                } catch (_) {
                    root.historyError = qsTr("无法读取对话历史");
                }
            }
        }
        onExited: code => {
            if (code !== 0)
                root.historyError = qsTr("无法读取对话历史");
        }
    }

    Process {
        id: preferencesProcess
        command: ["python3", Paths.scriptPath("system", "assistant-settings.py"), "--preferences"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const prefs = JSON.parse(text);
                    root.alwaysAllowedTools = prefs.alwaysAllowedTools || [];
                    if (!root.settingsBusy)
                        root.idleSeconds = prefs.idleSeconds;
                } catch (_) {}
            }
        }
    }

    Process {
        id: settingsProcess
        command: ["python3", Paths.scriptPath("system", "assistant-settings.py")]
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(root.settingsRequest) + "\n");
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            id: settingsOutput
        }
        onExited: code => {
            const action = root.settingsRequest.action;
            root.settingsRequest = null;
            stdinEnabled = true;
            if (code === 0) {
                try {
                    const data = JSON.parse(settingsOutput.text);
                    root.alwaysAllowedTools = data.alwaysAllowedTools || [];
                    if (action === "revoke-permission") {
                        root.settingsStatus = qsTr("已撤销永久授权");
                        return;
                    }
                    root.settingsData = data;
                    root.idleSeconds = data.idleSeconds;
                    if (action !== "read") {
                        root.availableModels = [];
                        root.settingsStatus = qsTr("已保存");
                    }
                    return;
                } catch (_) {}
            }
            root.settingsFailed = true;
            root.settingsStatus = qsTr("无法读取或保存设置，请检查字段和 Pi 配置文件。");
        }
    }

    Process {
        id: historyActionProcess

        onExited: code => {
            const request = root.historyAction;
            if (!request)
                return;
            if (code !== 0) {
                root.historyActionError = request.action === "rename"
                    ? qsTr("无法重命名对话，请重试。") : qsTr("无法删除对话，请重试。");
            } else if (request.action === "trash" && request.file === root.sessionFile) {
                root.sessionFile = "";
                root.freshSession = true;
                root.unsavedModel = null;
                root.error = "";
                root.setModelInfo(null);
                root.restore([]);
                root.currentHistoryDeleted();
            }
            root.historyAction = null;
            root.refreshHistory();
        }
    }

    signal currentHistoryDeleted()

    Process {
        id: agent
        stdinEnabled: true
        stdout: SplitParser { onRead: line => root.consume(line) }
        stderr: SplitParser {
            onRead: line => {
                // Avoid mirroring provider diagnostics or credentials into the UI.
                if (line.startsWith("Pi executable not found"))
                    root.launchDiagnostic = line;
            }
        }
        onStarted: {
            if (!root.starting) {
                agent.running = false;
                return;
            }
            root.rpc({ type: "get_state" });
            root.rpc({ type: "get_messages" });
        }
        onExited: code => {
            if ((root.busy || root.resetPending) && !root.stopping) {
                root.error = root.launchDiagnostic || root.error
                    || qsTr("Pi 进程已退出（%1）").arg(code);
            }
            if (root.modelOperation) {
                root.modelError = root.launchDiagnostic || qsTr("Pi 进程已退出（%1）").arg(code);
                root.modelOperation = "";
            }
            root.ready = false;
            root.resetPending = false;
            root.finish();
            if (root.historyAction && !historyActionProcess.running)
                root.runHistoryAction();
            if (root.settingsBusy && !settingsProcess.running)
                settingsProcess.running = true;
        }
    }

    Timer {
        id: startupTimeout
        interval: 15000
        onTriggered: {
            if (root.modelOperation) {
                root.modelError = qsTr("Pi 未及时响应。请重试。");
                root.modelOperation = "";
            } else {
                root.error = qsTr("Pi 未及时响应。请重试。");
            }
            root.ready = false;
            root.resetPending = false;
            agent.running = false;
            root.finish();
        }
    }

    Timer {
        id: stopTimeout
        interval: 5000
        onTriggered: agent.running = false
    }

    Timer {
        id: approvalTimeout
        onTriggered: root.answerApproval(false)
    }

    Timer {
        interval: Math.max(1, root.idleSeconds) * 1000
        running: root.idleSeconds > 0 && agent.running && root.ready
            && root.canRetry && !root.panelOpen
        onTriggered: agent.running = false
    }
}
