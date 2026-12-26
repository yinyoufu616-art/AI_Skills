---
name: agy-dsh-hybrid-routing
description: Antigravity + DSH 四象限混合调度规则与定制版 dsh-agy-bridge（唯一完整源码源位于 antigravity-dsh-kit，避免两头维护）。
---

# agy-dsh-hybrid-routing

本技能不再存放重复的 `overlay/` 补丁副本，以避免多处维护导致版本不一致。

**唯一完整源码源（单一权威源，含全量插件 + 全局规则 + 一键安装脚本）**：
- 本机路径：`D:\ai-config\antigravity-dsh-kit`
- 新机器部署：直接克隆该完整仓并执行一条命令，无需先装原版插件再打补丁：

```powershell
git clone <你的 antigravity-dsh-kit 远端 URL>
cd antigravity-dsh-kit
.\install.ps1
```

## 已内置的 5 项增强（已通过 676/676 单测与风控扫描）

1. **四象限混合路由**（`rules/GEMINI.global.md` + `dsh-agy-bridge/agy-plugin/rules/AGENTS.md`）。
2. **空闲会话复用 5 分钟上限**（`bridge-lifecycle.mjs`：`DSH_BRIDGE_REUSE_IDLE_MAX_AGE_MS=300000`）。
3. **45s 零输出早停 & 纯 `thinking` 40k 字符 / 90s 熔断**（`bridge-server.mjs`：`zero_output_timeout` / `thinking_loop`）。
4. **规则瘦身**（`AGENTS.md` 15.3KB → ~5.1KB，低频下沉至 `docs/advanced-ops.md`）。
5. **自动 Token 账本**（`hook-post-invocation.mjs`：涉及 `field-debug` 的回合结束自动追加 `~/.gemini/field-debug-metrics.jsonl`）。

> 首次部署或更新 `dsh-plugin` 后，**重启一次 DSH 宿主进程**即可让运行时逻辑生效。
