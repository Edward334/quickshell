import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
    pi.on("tool_call", async (event, ctx) => {
        if (event.toolName !== "bash" && event.toolName !== "edit" && event.toolName !== "write")
            return;

        // Show the exact arguments, without truncating commands or file changes.
        const details = event.toolName === "bash"
            ? String(event.input.command ?? "")
            : JSON.stringify(event.input, null, 2);
        if (!ctx.hasUI || !details || details.length > 20000)
            return { block: true, reason: "The full action cannot be reviewed in the desktop panel." };

        const confirmed = await ctx.ui.confirm(`Allow ${event.toolName}?`, details, { timeout: 90000 });
        if (!confirmed)
            return { block: true, reason: "Not approved. Do not retry or use another tool to bypass the denial." };
    });
}
