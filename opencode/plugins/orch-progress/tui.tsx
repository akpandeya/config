// TUI part: shows orchestrator subagent progress in a right-side session panel.
//
// - Watches server events and periodically syncs child sessions of the
//   currently open session.
// - Auto-opens the panel while any child is running or needs attention
//   (pending permission or question/form); auto-closes after 30s of quiet.
//   Attention items block auto-close: if something needs you, it stays open.
// - /progress or ctrl+alt+p toggles the panel manually.
// - Inside the panel: f = fullscreen, o = jump to the session that needs
//   attention, q = close.
//
// Session shapes (verified against the live server API):
//   session = { id, agent, title, parentID, tokens: {input, output, reasoning,
//             cache: {read, write}}, cost: number, permissions: [],
//             time: {created, updated, busy} }
//   permission = { id, sessionID, action, resources: string[], message }
//   form       = { id, sessionID, title, fields }
import { For, Show, createSignal } from "solid-js"
import { Plugin, usePlugin } from "@opencode/plugin/tui"

const PANEL_NAME = "avanindra.orch-progress"
const IDLE_CLOSE_MS = 30_000
const EVENT_ACTIVE_MS = 15_000
const UPDATED_ACTIVE_MS = 20_000

type Row = {
  sessionID: string
  agent: string
  title: string
  status: "running" | "idle" | "done"
  activity: string
  elapsed: string
  tokens: number
  cost: number
  attention: string[]
}

// Module-level so the panel component (which may mount/unmount) shares
// state with the setup() loop that feeds it.
const [rows, setRows] = createSignal<Row[]>([])
const [ctx, setCtx] = createSignal<{
  tokens: number
  cached: number
  cost: number
  pct: number | null
} | null>(null)
const [mcp, setMcp] = createSignal<{ name: string; status: string }[]>([])

const eventAt: Record<string, number> = {}
const firstSeen: Record<string, number> = {}
let trackedRoot: string | undefined
let mode: "auto" | "open" = "auto"
let lastActiveAt = 0
let lastRefreshAt = 0
let refreshQueued = false

function rootSessionOf(route: any): string | undefined {
  return route?.sessionID ?? route?.data?.sessionID ?? undefined
}

// No status field exists on sessions: derive running from a recent
// time.updated (it ticks while the agent works), done from time.busy
// (it has run before and gone quiet), idle otherwise (queued).
function statusOf(s: any, sid: string): Row["status"] {
  const now = Date.now()
  if (now - (eventAt[sid] ?? 0) < EVENT_ACTIVE_MS) return "running"
  const updated = Number(s?.time?.updated ?? 0)
  if (updated && now - updated < UPDATED_ACTIVE_MS) return "running"
  if (s?.time?.busy) return "done"
  return "idle"
}

function tokensOf(t: any): number {
  if (!t || typeof t !== "object") return 0
  return (Number(t.input) || 0) + (Number(t.output) || 0) + (Number(t.reasoning) || 0)
}

function activityOf(messages: any[]): string {
  for (let i = messages.length - 1; i >= 0; i--) {
    const parts = messages[i]?.parts ?? []
    for (let j = parts.length - 1; j >= 0; j--) {
      const p = parts[j]
      if (!p) continue
      if (p.type === "tool") {
        const name = p.tool ?? p.name ?? "tool"
        const title = p.state?.title ?? ""
        return title ? `${name}: ${title}` : name
      }
      if (p.type === "text" && p.text) return String(p.text).replace(/\s+/g, " ").slice(0, 80)
    }
  }
  return ""
}

function attentionItems(perms: any[], forms: any[], pend: any[]): string[] {
  const out: string[] = []
  for (const p of perms) {
    const res =
      Array.isArray(p?.resources) && p.resources.length
        ? ` ${String(p.resources[0]).split("/").pop()}`
        : ""
    out.push(`permission: ${p?.action ?? "unknown"}${res}`)
  }
  for (const f of forms) out.push(`question: ${String(f?.title ?? "form").slice(0, 40)}`)
  for (const q of pend) out.push(`needs you: ${String(q?.title ?? q?.type ?? "item").slice(0, 40)}`)
  return out
}

function elapsedOf(sid: string): string {
  const start = firstSeen[sid]
  if (!start) return ""
  const secs = Math.max(0, Math.round((Date.now() - start) / 1000))
  if (secs < 60) return `${secs}s`
  return `${Math.floor(secs / 60)}m${String(secs % 60).padStart(2, "0")}s`
}

function sortRows(list: Row[]): Row[] {
  const rank = (r: Row) =>
    r.attention.length > 0 ? 0 : r.status === "running" ? 1 : r.status === "idle" ? 2 : 3
  return [...list].sort((a, b) => rank(a) - rank(b))
}

function fmt(n: number): string {
  return n.toLocaleString("en-US")
}

export default Plugin.define({
  id: "avanindra.orch-progress.tui",
  setup(context) {
    const theme: any = (context as any).theme ?? {}
    const fgBase = theme?.text?.base
    const fgMuted = theme?.text?.muted ?? theme?.text?.secondary

    function activePanelName(): string | undefined {
      try {
        const cur = (context.ui.panel as any).current?.()
        return typeof cur === "string" ? cur : cur?.name
      } catch {
        return undefined
      }
    }

    async function refresh() {
      const route = context.ui.router.current()
      const root = rootSessionOf(route)
      if (!root) {
        if (trackedRoot) setRows([])
        trackedRoot = undefined
        return
      }
      if (root !== trackedRoot) {
        trackedRoot = root
        lastActiveAt = 0
      }

      try {
        await context.data.session.sync(root)
      } catch {}
      const family = (context.data.session.family(root) as string[] | undefined) ?? []
      const children = family.filter((id) => id !== root)
      const loc = context.location ?? context.data.location.default()

      // Context stats for the root session, from the session object itself.
      try {
        const rs: any = context.data.session.get(root) ?? {}
        const cached = Number(rs?.tokens?.cache?.read) || 0
        const total = tokensOf(rs?.tokens)
        let pct: number | null = null
        try {
          const models = (context.data.location.model.list(loc) ?? []) as any[]
          const key = String(rs?.model ?? "")
          const m = models.find(
            (x) => key && (String(x?.id ?? "") === key || String(x?.id ?? "").endsWith(key.split("/").pop() ?? "")),
          )
          const limit = Number(m?.limit?.context ?? m?.context_limit ?? 0)
          if (limit > 0 && total > 0) pct = Math.round(((total + cached) / limit) * 100)
        } catch {}
        setCtx({ tokens: total, cached, cost: Number(rs?.cost) || 0, pct })
      } catch {}

      const out: Row[] = []
      for (const id of children) {
        if (!firstSeen[id]) firstSeen[id] = Date.now()
        try {
          await context.data.session.sync(id)
        } catch {}

        const s: any = context.data.session.get(id) ?? {}

        let perms: any[] = Array.isArray(s.permissions) ? s.permissions : []
        let forms: any[] = []
        let msgs: any[] = []
        try {
          await context.data.session.permission.sync(id)
          perms = (context.data.session.permission.list(id) ?? []) as any[]
        } catch {}
        try {
          await context.data.session.form.sync(id, loc)
          forms = (context.data.session.form.list(id, loc) ?? []) as any[]
        } catch {}
        try {
          await context.data.session.message.sync(id)
          msgs = (context.data.session.message.list(id) ?? []) as any[]
        } catch {}

        out.push({
          sessionID: id,
          agent: String(s.agent ?? "agent"),
          title: String(s.title ?? id.slice(0, 8)),
          status: statusOf(s, id),
          activity: activityOf(msgs),
          elapsed: elapsedOf(id),
          tokens: tokensOf(s.tokens),
          cost: Number(s.cost) || 0,
          attention: attentionItems(perms, forms, pendSafe(id, loc)),
        })
      }

      setRows(sortRows(out))
      maybeAuto()
    }

    // Pending inbox items are a best-effort extra; the documented attention
    // sources are permissions and forms.
    let pendCache: any[] = []
    function pendSafe(_id: string, _loc: any): any[] {
      return pendCache
    }

    async function syncMcp() {
      const loc = context.location ?? context.data.location.default()
      try {
        await context.data.location.mcp.server.sync(loc)
      } catch {}
      try {
        const list = (context.data.location.mcp.server.list(loc) ?? []) as any[]
        setMcp(
          list.map((s) => {
            const st = s?.status
            const raw = typeof st === "string" ? st : st?.status ?? s?.state
            const label = String(raw ?? "unknown")
            return {
              name: String(s.name ?? s.id ?? "?"),
              status: label.charAt(0).toUpperCase() + label.slice(1),
            }
          }),
        )
      } catch {}
    }

    function maybeAuto() {
      if (mode !== "auto") return
      const active = rows().some((r) => r.status === "running" || r.attention.length > 0)
      if (active) {
        lastActiveAt = Date.now()
        if (activePanelName() !== PANEL_NAME) {
          try {
            context.ui.panel.open(PANEL_NAME)
          } catch {}
        }
      } else if (
        lastActiveAt &&
        Date.now() - lastActiveAt > IDLE_CLOSE_MS &&
        activePanelName() === PANEL_NAME
      ) {
        try {
          context.ui.panel.close()
        } catch {}
      }
    }

    function scheduleRefresh() {
      if (refreshQueued) return
      const wait = Math.max(0, 1000 - (Date.now() - lastRefreshAt))
      refreshQueued = true
      setTimeout(() => {
        refreshQueued = false
        lastRefreshAt = Date.now()
        void refresh().catch(() => {})
      }, wait)
    }

    // Event-driven updates (poll every 3s as a safety net).
    const stopEvents = context.data.listen((evt: any) => {
      const d = evt?.details ?? evt
      const p = d?.properties ?? {}
      const sid = p?.sessionID ?? p?.info?.sessionID ?? p?.info?.id
      if (!sid) return
      eventAt[sid] = Date.now()
      scheduleRefresh()
    })
    const timer = setInterval(() => {
      lastRefreshAt = Date.now()
      void refresh().catch(() => {})
    }, 3000)
    void syncMcp()
    const mcpTimer = setInterval(() => void syncMcp().catch(() => {}), 20000)

    function toggle() {
      const open = activePanelName() === PANEL_NAME
      mode = open ? "auto" : "open"
      try {
        if (open) context.ui.panel.close()
        else context.ui.panel.open(PANEL_NAME)
      } catch {}
    }

    context.keymap.layer(() => ({
      mode: "global",
      priority: 10,
      commands: [
        {
          id: "avanindra.orch.progress",
          title: "Toggle orchestrator progress",
          group: "Orchestrator",
          bind: "ctrl+alt+p",
          palette: true,
          slash: { name: "progress" },
          run: toggle,
        },
      ],
      bindings: ["avanindra.orch.progress"],
    }))

    const unregisterPanel = context.ui.slot({
      append: "session.panel",
      render: (panel: any) => (
        <Show when={panel.name === PANEL_NAME}>
          <ProgressPanel panel={panel} fgBase={fgBase} fgMuted={fgMuted} />
        </Show>
      ),
    })

    return () => {
      stopEvents()
      clearInterval(timer)
      clearInterval(mcpTimer)
      unregisterPanel()
    }
  },
})

function truncate(text: string, width: number): string {
  const w = Math.max(10, Math.floor(width) - 2)
  return text.length > w ? text.slice(0, w - 1) + "…" : text
}

function ProgressPanel(props: {
  panel: any
  fgBase?: string
  fgMuted?: string
}) {
  const context = usePlugin()
  // Manual open should not fight auto mode after the user closes with q.
  const releaseMode = () => {
    if (mode === "open") mode = "auto"
  }

  context.keymap.layer(() => ({
    commands: [
      { id: "avanindra.orch.fullscreen", bind: "f", run: () => props.panel.toggleFullscreen?.() },
      {
        id: "avanindra.orch.close",
        bind: "q",
        run: () => {
          releaseMode()
          props.panel.close?.()
        },
      },
      { id: "avanindra.orch.jump", bind: "o", run: () => jumpToAttention() },
    ],
  }))

  function jumpToAttention() {
    const list = rows()
    const target =
      list.find((r) => r.attention.length > 0) ??
      list.find((r) => r.status === "running") ??
      list[0]
    if (!target) return
    try {
      if (context.ui.tabs.enabled()) context.ui.tabs.focus(target.sessionID)
      else context.ui.router.navigate({ type: "session", sessionID: target.sessionID } as any)
    } catch {}
  }

  const attentionRows = () => rows().filter((r) => r.attention.length > 0)
  const totals = () => {
    const list = rows()
    return {
      tokens: list.reduce((acc, r) => acc + r.tokens, 0),
      cost: list.reduce((acc, r) => acc + r.cost, 0),
    }
  }
  const statusIcon = (r: Row) =>
    r.attention.length > 0 ? "⚠" : r.status === "running" ? "●" : r.status === "idle" ? "○" : "✓"
  const width = () => Math.max(24, Number(props.panel.width) || 40)

  return (
    <box flexDirection="column" paddingLeft={1} paddingRight={1} paddingTop={1}>
      <text fg={props.fgBase}>ORCHESTRATION</text>
      <Show
        when={rows().length > 0}
        fallback={<text fg={props.fgMuted}>no subagents yet</text>}
      >
        <For each={attentionRows()}>
          {(r) => (
            <text fg={props.fgBase}>
              {r.attention.map((a) => `⚠ ${truncate(a, width() - 4)}`).join("  ")}
            </text>
          )}
        </For>
        <For each={rows()}>
          {(r) => (
            <box flexDirection="column">
              <text>
                {`${statusIcon(r)} ${r.agent} · ${r.status} · ${r.elapsed}`}
              </text>
              <Show when={r.activity}>
                <text fg={props.fgMuted}>{`  ${truncate(r.activity, width() - 3)}`}</text>
              </Show>
            </box>
          )}
        </For>
        <text fg={props.fgMuted}>
          {`${fmt(totals().tokens)} tok · $${totals().cost.toFixed(2)} · f full · o open · q close`}
        </text>
      </Show>
      <Show when={ctx()}>
        {(c) => (
          <box flexDirection="column" marginTop={1}>
            <text fg={props.fgBase}>CONTEXT</text>
            <text fg={props.fgMuted}>
              {`${fmt(c().tokens)} tok${c().cached ? ` (${fmt(c().cached)} cached)` : ""}${c().pct != null ? ` · ${c().pct}% used` : ""} · $${c().cost.toFixed(2)}`}
            </text>
            <Show when={mcp().length > 0}>
              <box flexDirection="column" marginTop={1}>
                <text fg={props.fgBase}>MCP</text>
                <For each={mcp()}>
                  {(s) => <text>{`${s.name.padEnd(16, " ").slice(0, 16)}  ${s.status}`}</text>}
                </For>
              </box>
            </Show>
          </box>
        )}
      </Show>
    </box>
  )
}
