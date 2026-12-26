# AI_Skills（个人总合技能与插件库）

集中管理自建与深度定制的 AI Skill、全局调度规则和桥接插件，**单一权威源，跨机一套直接照搬**。

## 模块总览

### 1. 编排与调度
| 名称 | 内容 | 说明 |
| :--- | :--- | :--- |
| [agy-dsh-hybrid-routing](./agy-dsh-hybrid-routing/SKILL.md) | 完整定制版 `dsh-agy-bridge` + `rules/GEMINI.global.md` + `install.ps1` | 四象限混合路由、5min 会话复用上限、45s 零输出/思考熔断、规则瘦身与自动 Token 账本（676 pass） |

### 2. 工业现场调试
| 名称 | 内容 | 说明 |
| :--- | :--- | :--- |
| [field-debug](./field-debug/SKILL.md) | `Init-FieldDebug.ps1` + `Collect-FieldDebugBundle.ps1` + 交付清单 | 只读采集、0 Token 一键建档、配置防漂移、双分支交付与 `~/.gemini/field-debug-metrics.jsonl` 账本 |

### 3. 模型接入与排障
| 名称 | 内容 | 说明 |
| :--- | :--- | :--- |
| [codex-commandcode-deepseek](./codex-commandcode-deepseek/SKILL.md) | 配置模板 + 模型目录 + 排障文档 + 校验脚本 | Codex 接入 Command Code 与 DeepSeek Flash 排障模板（不含密钥） |

### 4. 文档与效率工具
| 名称 | 内容 | 说明 |
| :--- | :--- | :--- |
| [baoyu-markdown-to-html](./baoyu-markdown-to-html/SKILL.md) | Markdown → 交互式 HTML 脚本 | 支持交互清单，便于分享与汇报 |

## 新机器快速启用

```powershell
git clone https://github.com/yinyoufu616-art/AI_Skills.git "$HOME\AI_Skills"
& "$HOME\AI_Skills\agy-dsh-hybrid-routing\install.ps1"
```
