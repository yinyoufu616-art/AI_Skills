# 现场调试交付与关闭清单

> 触发时机：现场功能验证 OK 后执行双分支交付；全部收尾后执行关闭沉淀。**未上机实测绝不标「已解决」；未确认功能验证 OK 前，不得合入 `feature/yinhao/work` 发布线，也不得打新 tag。**

## 1. 交付前门禁与红线

- 旧现场 tag **永不移动**；严禁把不稳定开发线直接 `merge` 进现场稳线。
- 代码修复从目标分支切独立 Worktree `D:\work\lens-hub\wt-*`，创建时加 `--no-track`。
- 两线合并后的构建门禁统一为：**受影响项目 + `src\ObfuscateOutput\ObfuscateOutput.csproj -c Release` + 受影响单测**（不再强制跑全量 Debug `LensProcess.sln`）。
- 记录合并 commit 与「改动相关失败 / 基线既有失败」。
- Agent 不执行 `git push`；push 由用户执行。

## 2. 双分支交付（按修复分支来源）

### 来源 A：从 `feature/yinhao/work` 切出

1. 分别 `git merge --no-ff` 合入 `feature/yinhao/work` 与 `feat/pvt-main`。
2. 两线均跑门禁验收并记录结果（含改动相关失败 / 基线既有失败）。
3. 在 `feature/yinhao/work` 打**新的** annotated tag（如 `v1.0.5`，不覆盖既有现场 tag 如 `v1.0.4`）。

### 来源 B：从 `feat/pvt-main` 切出

1. 先 `git merge --no-ff` 合入 `feat/pvt-main` 并跑门禁。
2. **严禁直接 `merge` 到 `feature/yinhao/work`**。先判断现场稳线 `feature/yinhao/work` 是否存在该缺陷：
   - **存在** → 切到 `feature/yinhao/work`，仅用 **`git cherry-pick <修复提交>`** 摘取修复，跑门禁后打新的 annotated tag；
   - **不存在**（专属 `feat/pvt-main` 新代码）→ 只落 `feat/pvt-main`，在 `debug-log.md` 注明「`feature/yinhao/work` 无该模块，免合入」，不动现场线也不打新 tag。
3. 需要落现场稳线时，同样按来源 A/B 规则跑对应门禁并打**新** annotated tag；旧 tag 不动。

## 3. 推送与远端核对

1. Agent 给出需推送的分支 + 新 tag 的 push 清单交给用户执行（**Agent 不执行 push**）。
2. 用户 push 后，用 `git ls-remote origin <分支/tag>` 核对远端值与本地一致。
3. 远端确认包含修复后进入清理；如不一致先纠正，禁止继续清理或关闭。

## 4. 清理与核对

- `merge` 路径：`git merge-base --is-ancestor <修复提交> <目标分支>` 核对。
- `cherry-pick` 路径：核对 `feature/yinhao/work` 上新生成的 cherry-pick 提交哈希及远端 `git ls-remote` 一致性。
- 远端确认包含修复后：`git worktree remove D:\work\lens-hub\wt-*` → `git branch -d <修复分支>`。
- 不动主工作区无关未提交改动。
- 新 worktree 分支必须 `--no-track`；若旧分支 upstream 误设成 `origin/feature/yinhao/work`，IDE 显示 `↑1↓2` 时**不要点同步/拉取**（会把发布分支误合进旧功能分支），先检查 `git branch -vv` 的 upstream。
- 清理状态逐项写回 `debug-log.md`。

## 5. `debug-log.md` 交付留痕

在 `debug-log.md` 记录：

- `feat/pvt-main @<合并提交>`
- `feature/yinhao/work @<合并提交 / cherry-pick 提交 / 免合入原因>`
- `tag vX.Y.Z -> <提交>`（旧现场 tag 未移动）
- 两线门禁结果（含基线既有失败）
- 远端核对结果（分支与 tag）
- 清理状态（worktree、临时分支）
- 回滚点（回滚方式 / 备份目录 / 旧版 Commit、旧现场 tag 或包）

## 6. 关闭与知识沉淀

1. 核对 `[临时]` 参数已还原、`[待回写-通用]` 已处理。
2. 核对第 2~4 节两条分支 / 新 tag 推送核对通过、worktree 与临时分支已清理。
3. 提炼 **1~3 条共性避坑**写入 `D:\work\lens-hub\docs\project-memory.md`。
4. 更新 `D:\work\lens-hub\docs\field-debug\README.md` 标记关闭。
