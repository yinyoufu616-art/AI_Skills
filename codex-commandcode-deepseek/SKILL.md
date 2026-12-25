---
name: codex-commandcode-deepseek
description: Configure and troubleshoot OpenAI Codex (CLI and Desktop) with the Command Code Provider API and DeepSeek V4.1 Flash. Use when Codex shows ChatGPT/GPT models, returns 403 MODEL_NOT_IN_PLAN, invalid_request_error param tools, invalid_request_error param input, Missing environment variable CMD_API_KEY, duplicate MCP namespace tools (js/js_reset, node_repl/cua_repl/artifact_session), or when configuring model_provider, wire_api=responses, model_catalog_json/models.json, and Windows environment variables for third-party Codex providers.
version: 1.0.0
---

# Codex + Command Code + DeepSeek V4.1 Flash

Configure a third-party `model_provider` in Codex, make DeepSeek available in the
model catalog, and diagnose the known Desktop/Command Code compatibility failures.

## Hard rules

- **Never ask for, print, store, or commit the real API key.** Only reference the
  environment variable name `CMD_API_KEY`. Never copy `config.toml` backups, session
  logs, or auth files into a repo/skill.
- **Back up before editing** `~/.codex/config.toml` with a timestamped copy.
- **Fully exit Codex Desktop before editing config.** Desktop rewrites `config.toml`
  on startup and can overwrite manual edits.
- **Prefer Codex CLI for verification**, then test Desktop in a **new conversation**.
- **Do not rely on `[mcp_servers.node_repl] enabled = false`** in Desktop: startup
  rewrites that block and drops `enabled = false`.
- **Never write the key into `config.toml`.** `env_key = "CMD_API_KEY"` is a variable
  name, not the secret value; putting the secret there causes
  `Missing environment variable: <your-secret>`.
- **Validate config before launching** (`codex debug models`) and restore the
  timestamped backup if parsing fails.

## Required configuration (top of `~/.codex/config.toml`)

Top-level keys must appear **before the first `[table]`**.

```toml
model_provider = "command_code"
model = "deepseek/deepseek-v4.1-flash"
forced_login_method = "api"
model_catalog_json = "C:/Users/<USER>/.codex/models.json"

[model_providers.command_code]
name = "Command Code"
base_url = "https://api.commandcode.ai/provider/v1"
env_key = "CMD_API_KEY"
wire_api = "responses"
requires_openai_auth = false
```

Notes:

- `wire_api = "responses"` is required by current Codex (`chat` is rejected).
- Use `~/.codex/models.json` from the template, replacing `<USER>` with the real
  Windows user folder and using forward slashes.
- Provider API requires a Command Code plan with API access (Go has no API access).

## Model catalog (`models.json`)

`model_catalog_json` **replaces** the whole bundled catalog. A minimal entry with only
`slug` fails parsing; copy the complete entry from `templates/models.json` and edit
`slug` / `display_name` / context fields.

Critical fields for Command Code + DeepSeek:

- `use_responses_lite = false`
- `tool_mode` = `null` or `"direct"` (never `"code_mode_only"`)
- `supports_search_tool = false` (removes unsupported `tool_search` tool)
- `multi_agent_version = null`
- `visibility = "list"`, `supported_in_api = true`
- `pick` a template entry copied from a model without Responses-Lite metadata rather
  than from `gpt-5.6-*`/`gpt-6.*`.

Why: Codex applies per-model metadata unconditionally to third-party providers.
Responses-Lite metadata moves tools into an `input` item of type `additional_tools`
(Command Code rejects it with `param: input`), and `supports_search_tool` emits a
`tool_search` tool Command Code rejects with `param: tools`.

Verify the catalog:

```powershell
codex debug models
# Expected: models list contains only deepseek/deepseek-v4.1-flash
```

## Codex Desktop: disable duplicate MCP tool namespaces

Command Code rejects duplicate flattened tool names across namespaces. Desktop
auto-injects multiple `node_repl`-based namespaces that all expose
`js` / `js_reset` / `js_add_node_module_dir`:

- `mcp__cua_repl` from plugin `unified-computer-use`
- `mcp__node_repl` (app-managed; do not try to disable; Desktop rewrites it)
- `mcp__artifact_session` (desktop presentation artifact tool, also uses `node_repl.exe`)

Working Desktop recipe (see `templates/config.desktop.toml`):

```toml
[mcp_servers.cua_repl]
command = '<PATH_TO_CHATGPT_EXE>'
enabled = false

[mcp_servers.artifact_session]
args = []
command = '<PATH_TO_NODE_REPL_EXE>'
enabled = false

[plugins."unified-computer-use@openai-bundled"]
enabled = false
```

- `cua_repl` / `artifact_session` entries need a valid `command` or Codex fails with
  `invalid transport`.
- The `node_repl.exe` path is in the existing `[mcp_servers.node_repl].command`
  value; Desktop may change its runtime hash after updates.
- Desktop will still rewrite `[mcp_servers.node_repl]` and parts of `config.toml` on
  startup; after restarting, re-check that `cua_repl`, `artifact_session`,
  `unified-computer-use`, and top-level model fields survived.
- If `param: tools` persists, capture the actual request (temporary localhost
  `base_url` + capture server) and list namespace tool names to find new duplicates.

## Windows `CMD_API_KEY` environment variable

- Set once as a **user-level** environment variable (no output needed):

```powershell
[Environment]::SetEnvironmentVariable("CMD_API_KEY", "REPLACE_WITH_KEY", "User")
```

- Existing Explorer/Codex processes do not see newly created user variables.
  Restart Explorer (or sign out/in), or launch Codex from a process where
  `$env:CMD_API_KEY` is loaded from user scope.

```powershell
$env:CMD_API_KEY = [Environment]::GetEnvironmentVariable("CMD_API_KEY", "User")
Start-Process "C:\Program Files\WindowsApps\OpenAI.Codex_*\app\ChatGPT.exe"
```

- Note: Command Code's own CLI reads `COMMAND_CODE_API_KEY`; this Codex setup uses
  `CMD_API_KEY` via `env_key`. Never echo the value.

## Verification order

1. `codex debug models` — config parses and only the DeepSeek slug is listed.
2. CLI simple request:
   ```powershell
   codex exec --skip-git-repo-check "Reply with exactly: OK"
   ```
3. CLI real tool/edit test (see risk section).
4. Desktop: restart, **new conversation**, send `hi`; confirm no
   `Missing environment variable` / `param: tools` / `param: input`.
5. After any change, re-check `config.toml` was not overwritten on Desktop restart.

## Known upstream limitation (unresolved)

Command Code issue #1185: `deepseek/deepseek-v4.1-flash` on
`/provider/v1/responses` may drop `type: "custom"` tools and reject
`custom_tool_call` / `custom_tool_call_output` history items, causing `param: input`
or `param: tools` 400s in long tool/patch sessions even after the config above works.
Short chats can work while file-editing tool loops fail. Mitigations: test short
sessions, use a local Responses protocol-normalizing proxy, or wait for an upstream
Command Code fix. Do not claim full long-session stability without testing a real
file edit.

## Files

- `templates/config.cli.toml` — minimal CLI config
- `templates/config.desktop.toml` — Desktop config incl. namespace workarounds
- `templates/models.json` — complete single-model catalog template
- `references/troubleshooting.md` — error matrix, root causes, evidence links
- `scripts/validate.ps1` — read-only config/catalog/key-presence check (never prints key)
