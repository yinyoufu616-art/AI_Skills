---
name: field-debug
description: 现场调试可追溯工作流：只读取证、证据链定界、配置防漂移、四态闭环与双分支交付。
---

# field-debug（现场调试）

## 铁律
- **严禁 AI 读大模板并手写建档。** 收到现场问题/bundle 时先跑一条 `Init-FieldDebug.ps1`（若已有 `debug-log.md` 则直接读），只消费脚本 ≤25 行 stdout，直接进入分层定界。
- 建档：`powershell -File scripts\Init-FieldDebug.ps1 -Slug <slug> [-BundleZip <zip>] [-ExtraEvidence <path>] [-Branch <branch>] [-Force] [-DryRun]`。
- 活文档在 `D:\work\lens-hub\docs\field-debug\<YYYYMMDD>-<slug>\`；大 CSV/日志/录屏一律外置，只挂路径与核心指标。

## 4 步闭环
1. **建档采集**：用 `scripts\Collect-FieldDebugBundle.ps1` 自动只读采集；`Init-FieldDebug.ps1` 生成 `debug-log.md`、`evidence\README.md` 并幂等登记 `README.md`。能机读的自动查/算，只向用户一次问清 ≤3 个最小阻塞项。
2. **证据链定界**（先拿证再猜因）：核现场二进制版本/时间戳 → NC 理论坐标 → `TrajectorySessions` 实际下发（`input_path.csv` vs `ptpEvents.target`）→ `trace_live.csv`/硬件探针。假设及排除项全写入假设-验证台账。
3. **配置防漂移**：`configs/baseline/` 只读永不改；每轮调参快照入 `configs/round-N/` 并自动 diff；每条变更标 `[临时]`/`[待回写-通用]`/`[单机台标定]`；尽量单变量验证。
4. **四态闭环**：`①本地已提交` → `②已编译发包`（记关键 DLL 时间/版本）→ `③现场回收验真`（无混包/配置未漂移）→ `④上机实测结论`。未上机实测绝不标「已解决」；未确认现场功能 OK 前不得合入 `feature/yinhao/work` 或打新 tag。

## 安全红线
- 排查/采集阶段严格只读现场机；仅用户明确部署指令时用带进程锁、备份、SHA256 校验的部署脚本更新程序目录；任何时候禁覆盖现场 `LTDMC.dll`、`probe-map.json`、`D:\JY\Configuration\`。
- 禁自动运行 `MotionControl.HardwareSmokeTest` 或触发真机运动。
- Agent 不执行 `git push`（由用户 push 后核对远端）。

## 按需查阅
- 交付与收尾：[references/delivery-checklist.md](./references/delivery-checklist.md)
- 避坑清单：[references/field-pitfalls.md](./references/field-pitfalls.md)
