// Server part of the orchestrator-progress plugin.
// The TUI part (tui.tsx) does all the work; this exists so the plugin
// package is complete and auto-discovered from the global config dir.
import { Plugin } from "@opencode/plugin"

export default Plugin.define({
  id: "avanindra.orch-progress",
  setup() {},
})
