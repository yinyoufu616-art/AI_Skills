---
name: agy-dsh-hybrid-routing
description: 完整定制版 dsh-agy-bridge + Antigravity 四象限混合调度规则与一键跨机部署脚本（自包含，无需先装原版插件再打补丁）。
---

# agy-dsh-hybrid-routing

自包含的 **Antigravity + DeepSeek Harness（DSH）** 完整协作套件，直接内置定制版 `dsh-agy-bridge` 源码、全局四象限规则模板与一键安装脚本。换机后克隆 `AI_Skills` 即可一步照搬，零补丁搬运、零两头维护。

## 内置的 5 项增强（已通过 676/676 单测与风控扫描）

1. **四象限混合路由**（`rules/GEMINI.global.md` + `dsh-agy-bridge/agy-plugin/rules/AGENTS.md`）：
   - Q1 高耗写码 / Q2 高耗广域探索 → 派 DSH；
   - Q3 确定性数据压缩 / Q4 架构审核与小改 → AGY 内置脚本 / CodeGraph。
2. **空闲会话复用 5 分钟上限**（`bridge-lifecycle.mjs`：`DSH_BRIDGE_REUSE_IDLE_MAX_AGE_MS=300000`）。
3. **45s 零输出早停 & 纯 `thinking` 40k 字符 / 90s 熔断**（`bridge-server.mjs`：`zero_output_timeout` / `thinking_loop`）。
4. **规则瘦身**（`AGENTS.md` 15.3KB → ~5.1KB，低频细节下沉至 `docs/advanced-ops.md`）。
5. **自动 Token 账本**（`hook-post-invocation.mjs`：涉及 `field-debug` 的回合结束自动追加 `~/.gemini/field-debug-metrics.jsonl`，约 220B/条）。

## 一键部署与验收

```powershell
# 完整验收（跑单测 + 风控扫描 + 同步全局规则与 AGY 插件）
.\agy-dsh-hybrid-routing\install.ps1

# 快速同步（跳过单测） / 仅演练不写入
.\agy-dsh-hybrid-routing\install.ps1 -SkipTests
.\agy-dsh-hybrid-routing\install.ps1 -SkipTests -DryRun
```

> 首次部署或更新 `dsh-plugin` 后，**重启一次 DSH 宿主进程**即可让运行时逻辑生效。
