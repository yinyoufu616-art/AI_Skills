# DSH-AGY Bridge Advanced Operations & Env Reference

本文件承接从 `agy-plugin/rules/AGENTS.md` 下沉的低频运维、环境变量、对话库与 Hook 内部细节，按需查阅。

## 1. 对话库闭环与离线重建 CLI

- **检索闭环（先查索引，再取原文）**：`dsh_dialogue_library({ action: "list" })` → `search` 带 `query` → 把命中行的 `sessionId` / `provider` 原样交给 `dsh_quote_session`。回包行与 quote 入参同构（统一覆盖 `dsh` 与 `agy` 双端归档），禁止中间手搓格式转换，也禁止先整篇读原始 `transcript_full.jsonl` / `rollout-*.jsonl`。
- **增量同步**：`dsh_dialogue_sync` 触发异步后台增量同步（立即 `202 + jobId`），MCP 侧不暴露 `force`。
- **离线全量重建**：
  ```bash
  node scripts/sync-dialogue-library.mjs [--check-capabilities] [--dry-run] [--providers dsh,agy] [--limit N] [--since 7d] [--force] [--json]
  ```
- **zstd 降级路径**：Node 20 无 zstd 解码器时结果为 `degraded` + `ZSTD_DECODER_UNAVAILABLE` + `retryable: true`（既不是空库也不是永久失败，能力恢复后自动重试）。
- **工作区鉴权**：`scope: "current" | "allowed" | "all"`（默认 `current`），可见面 = 服务白名单 ∩ 调用方授权 ∩ `scope`；`scope: "all"` 需服务开关与调用方开关同时为真，否则失败关闭。缺省零本机绝对路径泄露，双端索引落 `indexes/dual/library-index.json`。
- **单会话引用**：`dsh_quote_session({ sessionId, provider: "auto", view: "dialogue" | "evidence", fromTurn?, toTurn?, turn?, maxChars? })`。`provider: "auto"` 撞多宿主会返回 `AMBIGUOUS_SESSION_ID`，按回包 `candidates` 显式指定 `provider: "dsh"` 或 `"agy"` 重试。

## 2. 环境变量开关速查

| 变量 | 默认值 | 作用 |
| :--- | :--- | :--- |
| `DSH_BRIDGE_REUSE_IDLE_MAX_AGE_MS` | `300000` (5min) | 空闲桥会话自动复用最大静置时长（`0` 不限制；与 KV Cache 窗口对齐） |
| `DSH_BRIDGE_ZERO_OUTPUT_STALL_SEC` | `45` | 零输出早停秒数（`0` 禁用；非 0 时不超过 `stallTimeoutSec`） |
| `DSH_BRIDGE_THINKING_MAX_CHARS` | `40000` | `turn_end` 模式下纯 `thinking` 且无正文/工具的字符熔断阈值（`0` 禁用） |
| `DSH_BRIDGE_THINKING_MAX_SEC` | `90` | `turn_end` 模式下纯 `thinking` 且无正文/工具的秒数熔断阈值（`0` 禁用） |
| `DSH_BRIDGE_HOOK_BUDGET` | on | 设为 `off` 关闭 `hook-pre-tool-use.mjs` 轮次/上下文预算前置交接提醒 |
| `DSH_BRIDGE_HOOK_WAIT_CONTINUE` | on | 设为 `off`/`0`/`false`/`no`/`disabled` 关闭 `PostToolUse(dsh_wait)` 自动无思考续等（W1b） |
| `DSH_BRIDGE_HOOK_READ_GUARD` | on | 设为 `off` 关闭原生 `read_file` 大文件整读拦截（W2） |
| `DSH_BRIDGE_READ_GUARD_MAX_BYTES` | `16384` | Read Guard 字节阈值 |
| `DSH_BRIDGE_VERBOSE_RESPONSE` | unset | 设为 `1` 关闭稀疏回传，输出全量诊断字段（单次排查可传 `verbose: true`） |
| `DSH_BRIDGE_DIALOGUE_ALLOW_ROOTS` | unset | 对话库白名单工作区根列表 |

## 3. Hook 机制细节（W1a / W1b / W2）

- **短任务直等（W1a）**：≤150s 可在 `dsh_create_session` 传 `waitTimeoutSec` + 唯一 `requestId`；返回 `waitCompleted: true` 或 `receiptStatus === 'completed'` 后禁止再调用 `dsh_wait`。
- **自动无思考续等（W1b）**：`PostToolUse(dsh_wait)` 仅对 `receiptStatus === 'still_running_budget'` 自动续等并合并结果（`overwriteResult`）；支持共享绝对 `cacheDeadlineAt`（不击穿 5 分钟缓存窗口）与用户 Steer 中断秒停。
- **预算前置交接**：`hook-pre-tool-use.mjs` 在轮次/上下文阈值（Carbon 8/12、Neon 15/20、Hydrogen 20/25；上下文 120k/150k）80%/100% 处注入三步落盘（`runId` 状态、未决验收项、原文契约指针）；命中即先落盘再冷切新会话。
- **大文件整读拦截（W2 Read Guard）**：原生 `read_file` 无 `StartLine`/`EndLine` 且文件 >16KB（非多媒体）会被 `PreToolUse` 拦截；大范围分段读（>16KB）亦会被拒绝，应先定位再读 ≤200 行。
- **CLI 会话面板**：桌面端使用“CLI 会话 (DSH)” MCP App 面板（v2 已移除 hub 通道）；`dsh_cli_sessions` 附带只读轻量 `hostSessionsSummary` 摘要。

## 4. 经济性体检与上游错误策略

- 经济性体检：`dsh_exec({ file: "<repo>/scripts/report-economics.mjs", args: ["--window", "24h"] })`
- 上游错误重试：`RATE_LIMITED`（429）永不重试；`UPSTREAM_ERROR`（502/503/504/重置）仅零输出时重试 1 次；半流中断绝不重试。
- `dsh_context` 增量游标：`sinceSeq` 只取新增正文；过大传 `maxMessageChars`，确需全文才传 `full: true`；回包 `unchanged: true` 时立即转 `dsh_wait`。
- 跨仓盲搜上限：查 DSH 宿主根因最多 2 轮 `batch_search`（排除 `backups/`、`payloads/`、`android/`），未命中改用 `dsh_ask`。
