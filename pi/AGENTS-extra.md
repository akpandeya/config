## Jira tickets

For Jira tickets, use the `jira` CLI (e.g. `jira view TGH-xxxx`) to fetch
summary/acceptance criteria before planning; it is allowlisted in plan mode
(read-only subcommands: view, list, issue view/list, board, sprint, comment list).

## Ticket-driven work

When the user asks to work on a ticket or issue ("work on TGH-123", "fix gh
issue #45", "pick up that story"), load the `pick-up-issue` skill first: it
resolves the ticket via `jira`/`gh`, judges whether the body is a complete
task spec, and either implements it directly or routes to the decomposition
pipeline. The explicit entry point is `/pick-up-ticket <number|KEY>` (Claude
Code `/pick-up-ticket`, pi `/pick-up-ticket` prompt template).

## App Kitchen

For App Kitchen work (build/host/deploy internal HelloFresh apps), the global
`app-kitchen` MCP server is configured (production; sign in with
`pi mcp login app-kitchen`; needs VPN, local port 5173 free). Call `server_info`
FIRST for current guidance, then follow the journey the server names
(`skill://app-kitchen-new-app/SKILL.md` for a new app,
`skill://app-kitchen-onboard-existing-app/SKILL.md` for an existing one). Do not
copy deployment rules into the user's project, and do not fall back to
GitHub-first authoring instructions. Full skill text:
`~/.claude/plugins/marketplaces/hellofresh-claude-plugins/plugins/app-kitchen/skills/app-kitchen/SKILL.md`.
