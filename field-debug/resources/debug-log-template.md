# 现场调试 {{TITLE}}

## 接力面板
| 项 | 值 |
| --- | --- |
| 问题编号 | {{ISSUE_ID}} |
| 状态 | {{STATUS}} |
| 当前阶段 | {{PHASE}} |
| 已确认根因 | 待确认 |
| 待验证假设 | {{HYPOTHESES}} |
| 阻塞点 | {{BLOCKER}} |
| 修复分支/Commit | {{BRANCH}} / {{COMMIT}} |
| 闭环状态 | ①本地已提交 ②已编译发包 ③现场回收验真 ④上机实测 |
| 下一步 | {{NEXT_ACTION}} |

## 1. 现场基线快照
| 项 | 值 |
| --- | --- |
| 日期 | {{DATE}} |
| 分支/Commit | {{BRANCH}} / {{COMMIT}} |
| 现场 IP / 运行目录 | {{TARGET_IP}} / {{TARGET_APP_DIR}} |
| 权威配置根 | {{TARGET_CONFIG_ROOT}} |
| Component.dll 版本/时间 | {{COMPONENT_VERSION}} / {{COMPONENT_TIME}} |
| 指纹采集时间 | {{COLLECTED_AT_UTC}} |
| baseline 文件数 | {{BASELINE_FILES}} |
| 证据指针 | evidence/README.md |

## 2. 关键证据与会话速览
{{SESSION_TABLE}}

## 3. 假设-验证台账
| 编号 | 假设 | 验证/证据 | 结论 | 依据 |
| --- | --- | --- | --- | --- |
| H1 | 待填 | 待填 | 待验 | 待填 |

## 4. 配置变更与四态闭环
| 轮次 | 文件/键 | 旧→新 | 标签 | 原因 | 快照 |
| --- | --- | --- | --- | --- | --- |
| round-1 | 待填 | 待填 | [临时]/[待回写-通用]/[单机台标定] | 待填 | configs/round-1/ |

- ①本地已提交：{{BRANCH}} @ {{COMMIT}}
- ②已编译发包：待填（ObfuscateOutput.csproj -c Release）
- ③现场回收验真：待填（指纹/配置 diff）
- ④上机实测结论：待填（未实测不得标已解决）
- 回滚点：待填
