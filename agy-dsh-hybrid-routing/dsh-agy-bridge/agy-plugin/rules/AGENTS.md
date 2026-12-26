# DSH Bilateral Bridge Rules

使用 `dsh-bridge_dsh` MCP 工具协作（细节见工具 schema、`docs/routing-rules.md` 与 `docs/advanced-ops.md`；禁止翻找 DSH 宿主源码）。

## 四象限混合路由表

| 象限 | 典型任务 | 归属 |
| :--- | :--- | :--- |
| **Q1 高耗写码** | `>150 行` 或 `>3 文件` 或新增模块、重构、批量脚本/单测、联网查文档 | **派 DSH 写**，AGY 审 `git diff` |
| **Q2 高耗广域探索** | 跨 `≥6 文件` 盲区调用链、全盘日志语义分析 | **派 DSH 只读**，回传 `≤2KB` + `file:L1-L2` |
| **Q3 确定性数据压缩** | zip/目录/Git 清点、本地单次统计摘要脚本（Python/PS）、配置 key-value diff、小 `git show` | **AGY 内置脚本 / CodeGraph**（禁丢给 DSH 慢思考） |
| **Q4 架构/审核/精准小改** | 方案设计、根因收敛、`≤3 文件且 ≤150 行` 热修、已知 `≤3 文件` 并行小读 | **AGY 强模型直接完成** |

- Carbon（audit 档）仅限只读，紧急热修上限 `≤30 行`（单脚本走 `dsh_exec`）。
- 收到 `[DSH 转向指令]` / `[DSH 协作指令]` 必须立即遵从。

## 工具速查表

| 工具 | 核心用途与默认 | 签名 |
| :--- | :--- | :--- |
| `dsh_context` | 已知 `cwd` 跳过无参发现；`sinceSeq` 增量读 | `dsh_context({ sessionId?, sinceSeq?, compact?, maxMessageChars?, full? })` |
| `dsh_create_session` | 建/绑定会话（默认 `workspace-write` + `ask`）；闲置 >5min 自动不复用，跨任务传 `forceNew: true` | `dsh_create_session({ cwd, title?, forceNew?, prompt?, waitTimeoutSec?, requestId? })` |
| `dsh_dispatch_chunks` | 校验分块契约 + Wave 0 并发派发（≤3 路独立新会话），返回 `targets[]` | `dsh_dispatch_chunks({ contract:{chunks:[{chunkId,ownedFiles,readOnlyRefs,verifyCmd,dependsOn,prompt}]}, maxConcurrency?, cwd? })` |
| `dsh_send_message` | 追发（`auto`/`steer`/`queue`）；正文一律用 `text`；`interrupt:true` 硬打断 | `dsh_send_message({ sessionId?, text, mode?, interrupt? })` |
| `dsh_wait` | 阻塞等回合结束或异常秒醒（推荐 `all_or_urgent` + `turn_end`） | `dsh_wait({ targets:[{chunkId?,sessionId,sinceSeq?}], returnWhen?, timeoutSec?, stallTimeoutSec?, waitMode? })` |
| `dsh_exec` | 宿主跑单脚本/验收（`file` 必传绝对路径，禁含 `.dsh` 等凭据目录） | `dsh_exec({ file, args?, cwd?, timeoutSec? })` |
| `dsh_cancel_turn` | 仅取消已核实运行中目标 | `dsh_cancel_turn({ sessionId, reason? })` |
| `dsh_quote_session` | 按 ID 读会话可见对话（`dialogue`）或工具证据（`evidence`） | `dsh_quote_session({ sessionId, provider?:"auto"\|"dsh"\|"agy", view?, fromTurn?, toTurn?, turn?, maxChars? })` |
| `dsh_dialogue_library` | 双端对话库 `list → search → quote`（`dsh_dialogue_sync` 仅异步增量） | `dsh_dialogue_library({ action:"list"\|"search"\|"status", query?, scope?, limit?, cursor? })` |
| `dsh_ask` / `dsh_approve` / `dsh_notify` | 阻塞提问 / 敏感审批 / 非阻塞通知 | |

## 派单、等待与止损纪律

1. **派单 Prompt 必附**：「写完即停、禁止多轮静态通读自检、禁止调用 `ask_user_question`（遇冲突直接书面汇报结束回合）」。编译/单测交宿主 `dsh_exec`，多步命令打包成单脚本。
2. **多目标并发，严禁子智能体**：≥2 个独立文件域用 `dsh_dispatch_chunks`（并发 ≤3）+ `dsh_wait({ targets })` 批量回收。
3. **守住 5 分钟 KV Cache 窗口**：单次 `dsh_wait` 用 `timeoutSec: 180`（硬上限 240s）、`returnWhen: 'all_or_urgent'`、`waitMode: 'turn_end'`；禁反复用 `dsh_context` 轮询（`unchanged: true` 立即转 `dsh_wait`）。
4. **熔断与止损**：
   - `stallReason: 'zero_output_timeout'`（45s 零输出/无工具/无 seq）：立即换 `forceNew: true` 新会话或切本地脚本，勿续等。
   - `stallReason: 'thinking_loop'`（纯 `thinking` 超 `40k` 字符或 `90s`）：发 1 次 `dsh_send_message(mode: 'steer')` 限 60s 收口，否则 `dsh_cancel_turn` 止损。
   - 轮次/上下文预警（Carbon 8/12、Neon 15/20、Hydrogen 20/25；上下文 120k/150k）或跨任务 >5min 必落盘换新会话。
5. **授权与稀疏回传**：首次派发说明路径、写入范围与审批方式，禁代选 `never`；默认稀疏 JSON，排查才传 `verbose: true`。写完用 `dsh_exec` 附 `git diff --stat` 验收，禁整文件重读。

## Windows 沙箱白名单与收口门禁

- **沙箱内仅允许**：内置文件读写、`node --check`、单进程静态检查、不含 `child_process` 的 `node --test --test-isolation=none <单文件>`。
- **沙箱内严禁**：`npm test`、默认 `node --test`、`npm run build:ui`、`npm ci`/`install`、`gate-and-sync.mjs`、`pack-release.mjs`、`sync-installed-agy-plugin.mjs`、`doctor.mjs` 及含 `spawn`/`execFile` 的测试（统一交宿主 `dsh_exec`）。
- **收口门禁**：`dsh_exec({ file: "<repo>/scripts/gate-and-sync.mjs", cwd: "<repo>" })`（单测 → 风控 → 同步 AGY 插件）。
- 环境变量、离线对话库 CLI、W1a/W1b/W2 机制与上游重试矩阵见 `docs/advanced-ops.md`。
