// src/harnesses/opencode-v2/hooks/agent-communication-wait-nudge/index.ts
// Host wiring for the nudge: the module gate and the log, nothing else.

import { Plugin } from "@opencode/plugin"
import { join } from "node:path"
import { createLogger } from "../../../../_shared/logger.ts"
import { defaultHookLog, disabledModules } from "../../on-hooks-utils"
import { DEV_BOT_ROOT } from "../agent-communication-idle/lib"
import { register } from "./lib"

export default Plugin.define({
  id: "devbot-agent-communication-wait-nudge",
  async setup(ctx: any) {
    const root: string = ctx.location?.project?.canonical || ctx.location?.directory || process.cwd()
    if (disabledModules(root, DEV_BOT_ROOT).has("agent-communication")) return

    const log = createLogger({
      module: "agent-communication",
      logFile: join(root, defaultHookLog()),
    })
    await register(ctx, { log })
  },
})
