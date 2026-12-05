import { mkdirSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { validateToolArguments } from "@earendil-works/pi-ai";
import {
    createBashTool, createEditTool, createWriteTool, SettingsManager,
    type ExtensionAPI, type ExtensionContext,
} from "@earendil-works/pi-coding-agent";

const tools = { bash: createBashTool, edit: createEditTool, write: createWriteTool };
type ProtectedTool = keyof typeof tools;
const permissionDir = join(process.env.XDG_CONFIG_HOME || join(homedir(), ".config"),
    "clavis", "assistant-permissions");
const retryType = "clavis-tool-retry";
const denied = "The user did not approve this tool call. Only this call was denied. Leave retrying this operation to the user.";
const previousDenial = "Not approved. Do not retry or use another tool to bypass the denial.";

function isProtected(name: string): name is ProtectedTool {
    return Object.hasOwn(tools, name);
}

async function requestPermission(name: ProtectedTool, input: Record<string, unknown>,
    ctx: ExtensionContext, signal?: AbortSignal): Promise<boolean> {
    const details = JSON.stringify(input, null, 2);
    if (!ctx.hasUI || signal?.aborted)
        return false;
    const choice = await ctx.ui.select(`Clavis permission: ${name}\n${details}`,
        ["deny", "once", "always"], { timeout: 90000, signal });
    if (signal?.aborted)
        return false;
    if (choice === "always") {
        try {
            mkdirSync(permissionDir, { recursive: true, mode: 0o700 });
            writeFileSync(join(permissionDir, name), "", { flag: "wx", mode: 0o600 });
        } catch (error) {
            if ((error as NodeJS.ErrnoException).code !== "EEXIST") {
                ctx.ui.setStatus("clavis-permission-error", name);
                return false;
            }
        }
        ctx.ui.setStatus("clavis-permissions-changed", name);
    }
    return choice === "once" || choice === "always";
}

export default function (pi: ExtensionAPI) {
    let retry: AbortController | undefined;

    pi.registerCommand("clavis-cancel-tool-retry", {
        description: "Cancel a desktop tool retry",
        handler: async () => { retry?.abort(); },
    });

    pi.registerCommand("clavis-retry-tool", {
        description: "Review and retry one denied desktop tool call",
        handler: async (id, ctx) => {
            const branch = ctx.sessionManager.getBranch();
            const result = branch.findLast(entry => entry.type === "message"
                && entry.message.role === "toolResult" && entry.message.toolCallId === id);
            if (ctx.mode !== "rpc" || !ctx.isIdle() || retry || result?.type !== "message"
                || result.message.role !== "toolResult" || !result.message.isError
                || result.message.content[0]?.type !== "text"
                || ![denied, previousDenial].includes(result.message.content[0].text)
                || branch.some(entry => entry.type === "custom_message" && entry.customType === retryType
                    && (entry.details as { toolCallId?: string } | undefined)?.toolCallId === id)) {
                ctx.ui.setStatus("clavis-tool-retry-unavailable", id);
                return;
            }
            const name = result.message.toolName;
            const call = branch.flatMap(entry => entry.type === "message" && entry.message.role === "assistant"
                ? entry.message.content : []).findLast(part => part.type === "toolCall" && part.id === id);
            if (!isProtected(name) || !pi.getActiveTools().includes(name)
                || call?.type !== "toolCall" || call.name !== name) {
                ctx.ui.setStatus("clavis-tool-retry-unavailable", id);
                return;
            }

            const controller = new AbortController();
            retry = controller;
            try {
                const settings = name === "bash" ? SettingsManager.create(ctx.cwd) : undefined;
                const tool = settings ? createBashTool(ctx.cwd, {
                    commandPrefix: settings.getShellCommandPrefix(), shellPath: settings.getShellPath(),
                }) : tools[name](ctx.cwd);
                const args = validateToolArguments(tool, {
                    ...call, arguments: tool.prepareArguments?.(call.arguments) ?? call.arguments,
                });
                if (!await requestPermission(name, args, ctx, controller.signal))
                    return;
                let content;
                let isError = false;
                try {
                    ({ content } = await tool.execute(id, args, controller.signal));
                } catch (error) {
                    content = [{ type: "text" as const, text: error instanceof Error ? error.message : String(error) }];
                    isError = true;
                }
                const triggerTurn = !controller.signal.aborted;
                if (triggerTurn)
                    ctx.ui.setStatus("clavis-tool-retry-continuing", id);
                pi.sendMessage({ customType: retryType, content: [
                    { type: "text", text: `I approved a retry of the previously denied ${name} call (${id}). `
                        + `The retry ${isError ? "failed" : "completed"}. Use the following result and continue the current task.` },
                    ...content,
                ], display: true, details: { toolCallId: id, toolName: name, isError, hasResultHeader: true } }, { triggerTurn });
            } catch {
                ctx.ui.setStatus("clavis-tool-retry-unavailable", id);
            } finally {
                retry = undefined;
            }
        },
    });
    pi.on("tool_call", async (event, ctx) => {
        if (!isProtected(event.toolName)
            || statSync(join(permissionDir, event.toolName), { throwIfNoEntry: false })?.isFile())
            return;
        if (!await requestPermission(event.toolName, event.input, ctx, ctx.signal))
            return { block: true, reason: denied };
    });
}
