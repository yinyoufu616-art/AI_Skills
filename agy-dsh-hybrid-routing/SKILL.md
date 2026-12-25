---
name: agy-dsh-hybrid-routing
description: Antigravity + DSH 四象限混合调度规则与 dsh-agy-bridge 熔断增强（5min 空闲复用 TTL、45s 零输出早停、纯 thinking 循环熔断、精简 AGENTS.md），支持跨机一键部署与验收。
---

# agy-dsh-hybrid-routing

用于在任意机器上统一部署 **Antigravity（AGY 强脑） + DeepSeek Harness（DSH 高吞吐执行）** 的四象限混合调度规则与 `dsh-agy-bridge` 稳定性增强。

## 解决的 4 个核心痛点

1. **双份规则冲突**：用统一**四象限混合路由表**替代“严禁内置工具”一刀切——Q1 高耗写码 / Q2 高耗广域探索派 DSH，Q3 确定性数据压缩 / Q4 架构审核与小改走 AGY 内置脚本或 CodeGraph。
2. **复用陈旧空闲会话挂死**：`bridge-lifecycle.mjs` 新增 `DEFAULT_REUSE_IDLE_MAX_AGE_MS = 300_000`（5 分钟，环境变量 `DSH_BRIDGE_REUSE_IDLE_MAX_AGE_MS`），跳过静置超时会话。
3. **长思考黑洞击穿 5 分钟 KV Cache**：`bridge-server.mjs` 新增 `45s` 零输出早停（`zero_output_timeout`）与纯 `thinking` 超 `40k` 字符 / `90s` 熔断（`thinking_loop`），秒醒交给 AGY `steer` 或 `cancel`。
4. **常驻规则过胖（Context Rot）**：插件 `AGENTS.md` 从 `15.3KB` 压至 `~5.1KB`，低频运维与环境变量下沉至 `references/advanced-ops.md`（同步落 `docs/advanced-ops.md`）。

## 目录结构

```text
agy-dsh-hybrid-routing/
├─ SKILL.md
├─ templates/
│  ├─ GEMINI.global.md                         # 全局规则权威模板（部署时保留目标机 CODEGRAPH 区块）
│  └─ AGENTS.md                                # 精简版插件规则模板（~5.1KB）
├─ references/
│  └─ advanced-ops.md                          # 对话库 CLI、环境变量开关、Hook 机制与重试矩阵
├─ overlay/                                    # dsh-agy-bridge 增量补丁文件（镜像相对路径）
│  ├─ dsh-plugin/lib/bridge-lifecycle.mjs
│  ├─ dsh-plugin/lib/bridge-server.mjs
│  ├─ agy-plugin/bin/dsh-bridge-mcp.mjs
│  ├─ agy-plugin/rules/AGENTS.md
│  ├─ docs/advanced-ops.md
│  ├─ tests/t27-cancel-and-stall.test.mjs
│  └─ tests/t31-user-question-and-bridgelab.test.mjs
└─ scripts/
   └─ install.ps1                              # 跨机一键部署与验收脚本（零本机路径硬编码）
```

## 跨机一键部署

```powershell
# 默认自动探测 $HOME\dsh-agy-bridge：同步 GEMINI.md + 应用 overlay + 跑 gate-and-sync（单测+风控+同步）
.\scripts\install.ps1

# 指定自定义 dsh-agy-bridge 源码路径
.\scripts\install.ps1 -BridgeRepo "D:\path\to\dsh-agy-bridge"

# 跳过单测（快速同步） / 仅演练不写入
.\scripts\install.ps1 -SkipTests
.\scripts\install.ps1 -SkipTests -DryRun
```

> - 若新机器尚未安装 `dsh-agy-bridge` 源码仓，脚本会仅同步 `GEMINI.md` 与已存在的 `~/.gemini/config/plugins/dsh-agy-bridge/rules/AGENTS.md`，并提示需配合 `-BridgeRepo <path>` 应用 `dsh-plugin` 熔断补丁。
> - 应用 `overlay/` 后，**需重启一次 DSH 宿主进程**使 `dsh-plugin` 运行时逻辑生效。

## 验收清单

- [ ] `$HOME\.gemini\GEMINI.md` 上半段为四象限混合规则，且 `<!-- CODEGRAPH_START -->` 区块完好保留。
- [ ] `node <BridgeRepo>\scripts\gate-and-sync.mjs` 全绿（单测 + 风控扫描 + AGY 插件同步）。
- [ ] 已安装插件 `rules\AGENTS.md` 与本技能 `templates\AGENTS.md` 一致（≤5.5KB）。
- [ ] DSH 宿主已重启，运行时生效 5 分钟复用上限与 `zero_output_timeout` / `thinking_loop` 早停。
