# Troubleshooting matrix — Codex + Command Code + DeepSeek V4.1 Flash

Each row is a confirmed pattern from public issues or direct packet capture.
Check config parsing first with `codex debug models`, then test via CLI, then Desktop.

| Symptom | Root cause | Fix |
|---|---|---|
| `Missing environment variable: <long-secret>` | Secret value was pasted into `env_key` instead of the env var name | `env_key = "CMD_API_KEY"`; set the real value only in the environment variable |
| `Missing environment variable: CMD_API_KEY` (Desktop) | User env var set, but Explorer/Codex process started before it and inherited stale environment | Restart Explorer/sign out, or launch Desktop from a process with `$env:CMD_API_KEY` loaded; never print the key |
| `403 Forbidden: MODEL_NOT_IN_PLAN: GPT-...` | Request still uses a GPT model (old thread/default) not included in Command Code plan | Select `deepseek/deepseek-v4.1-flash`; start a **new** thread; old threads persist `model_provider`/model |
| `invalid_request_error, param: input` | Model catalog entry carries `tool_mode = "code_mode_only"` / `use_responses_lite = true`; tools move into `input.additional_tools`, which Command Code rejects | Use non-Responses-Lite entry from `templates/models.json`; verify with `codex debug models` |
| `invalid_request_error, param: tools` — `tool_search` | `supports_search_tool = true` emits a `tool_search` tool type unsupported by the upstream | Set `"supports_search_tool": false` in `models.json` |
| `invalid_request_error, param: tools` — duplicate names | Multiple MCP namespaces expose same flat names: `cua_repl` and `node_repl` both expose `js/js_reset/js_add_node_module_dir`; Desktop also injects `artifact_session` using `node_repl.exe` | Disable `unified-computer-use` plugin (`cua_repl`), and add `[mcp_servers.cua_repl] enabled=false` and `[mcp_servers.artifact_session] enabled=false` with valid `command`/`args`; do not disable `node_repl` |
| Config error `invalid transport in mcp_servers.<id>` | Disabled MCP server block lacks `command` (or URL/transport) | Include `command = '<node_repl.exe path>'` and `args = []` alongside `enabled = false` |
| Desktop reverts `node_repl` `enabled = false` or rewrites config | Desktop startup rewrites managed `node_repl`/runtime paths and parts of `config.toml` | Back up, exit Desktop, edit; after restart verify fields survived; disable other namespace sources instead of `node_repl` |
| Model picker still shows ChatGPT/wrong model | Desktop UI custom-provider limitations, cached state, old thread persisted GPT | New thread after global config; `model_catalog_json` replacement catalog; restart Desktop; last resort is CLI |
| Long patch/tool session returns `param: input`/`param: tools` after prompts work | Command Code issue #1185: `/provider/v1/responses` drops `type:"custom"` tools and rejects `custom_tool_call` / `custom_tool_call_output` history for `deepseek/deepseek-v4.1-flash` | Upstream limitation; use short sessions, local protocol-normalizing proxy, CLI, or wait for fix |

## Diagnostic capture for persistent `param: tools`

1. Back up `config.toml`; temporarily set provider `base_url` to a local capture
   server (e.g. `http://127.0.0.1:18770/v1`).
2. Restart Codex with `CMD_API_KEY` loaded; send a message in a **new** conversation.
3. Inspect captured JSON `tools[]`:
   - list all `type: "namespace"` entries and their inner tool names;
   - find duplicates across namespaces (`Counter` over flattened names);
   - look for tools/entries with `type: "tool_search"` or `input[].type: "additional_tools"`.
4. Reproduce against the real API by removing suspected tool/namespace; confirm 200.
5. Restore the real `base_url`, remove capture server, and restart Codex.

## Reference issues

- Command Code Provider API docs: https://commandcode.ai/docs/provider
- Command Code #1185 (custom tools / custom_tool_call history incompatibility with deepseek-v4.1-flash)
- Command Code #930, #1250 (plan gates / `MODEL_NOT_IN_PLAN`)
- Bifrost #7048 (duplicate `js` / `js_reset` names from `cua_repl` + `node_repl` for DeepSeek 4.1 Flash)
- Codex #23186 (namespace tools not flattened for custom providers)
- Codex #31882, #31894 (Responses-Lite `additional_tools` causes 400 on third-party providers)
- Codex #31750 (`supports_search_tool: false` exposes MCP tools directly)
- Codex #57079 (Desktop startup rewrites `node_repl` and drops `enabled=false`)
- Codex #36465 (Desktop overwrites user `config.toml`)
- Codex #29156, #19694, #68873 (Desktop custom provider/model picker limitations)
- Codex #24362, #31153 (Windows processes do not inherit newly created user env vars)

## Safety checklist before committing docs/config templates

- No literal key values, tokens, or `user_...` long strings.
- No `auth.json`, session logs, or config backups copied into the repository.
- Placeholders only: `<USER>`, `<PATH_TO_CHATGPT_EXE>`, `<PATH_TO_NODE_REPL_EXE>`, `CMD_API_KEY` variable name.
