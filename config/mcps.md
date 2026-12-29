# Global MCP & Plugin Policy (Claude · Codex · Gemini)

Keep always-loaded MCP servers and plugins strictly scoped to tools with verified,
recurring use. Unused MCPs and plugins inject schemas, skill descriptions, and startup
hooks into every session.

## Recommended Global State (Post-2026 Ablation)

### Claude Code (`~/.claude.json`, `~/.claude/settings.json`)
- **Remove MCP `vercel`** (`https://mcp.vercel.com`): 0 tool calls across Nov–Dec 2026
  transcripts.
- **Remove MCP `robinhood-trading`**: 0 tool calls in Claude (all Robinhood automation
  runs through Codex `rh-premarket.sh` + `robinhood-readonly.config.toml`).
- **Disable plugin `vercel@claude-plugins-official`**: 0 skill/MCP calls while injecting
  36 skills (~12.5k chars) plus 4 Node.js `SessionStart` hooks and `PostToolUse`
  telemetry into every session.
- **Keep plugin `frontend-design@claude-plugins-official`** (actively used; 204 chars).
- **Keep plugin `ponytail@ponytail`** where enabled locally (73 uses in Claude).

### Codex (`~/.codex/config.toml`)
- **Keep MCP `robinhood-trading`**: required by `cb-finance/scripts/rh-premarket.sh`
  (`codex mcp get robinhood-trading`) and `~/.codex/robinhood-readonly.config.toml`.
  *(Follow-up: scope this MCP to a dedicated profile once `rh-premarket.sh` supports
  profile-scoped MCP checks so ordinary `codex exec` runs skip OAuth overhead.)*
- **Disable plugin `vibe-security-audit@personal`**: 1 use on 2026-06-03, unused since.
- **Review `~/.codex/robinhood-readonly.config.toml`**: pinned to stale `gpt-5.6-sol`
  while main `config.toml` runs `gpt-6.2-sol`.

### Gemini / Antigravity (`~/.gemini/config/mcp_config.json`)
- **Keep clean**: `{"mcpServers": {}}` globally (the 0-byte file should be valid JSON).
  Project-specific MCPs belong in each workspace's `.agents/` config, not global config.

## Applying Local Changes Safely

Because `~/.claude.json`, `~/.claude/settings.json`, `~/.codex/config.toml`, and
`~/.gemini/config/` are machine-local (not tracked in git), run:

```bash
./scripts/ablate-local-harness.sh          # dry-run: prints every planned change
./scripts/ablate-local-harness.sh --apply  # backs up originals, applies + writes restore.sh
```
