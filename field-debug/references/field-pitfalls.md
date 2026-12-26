# 工业现场调试避坑清单

> 浓缩本次实战经验，按事故频率排序。遇到新坑请回补到本文件。

## 1. 实时运动/测量禁吃遥测节流缓存

- `MotionTelemetryService.GetSnapshotAsync` 有节流（常规 80ms / 活跃会话 2000ms），**仅限 UI 低频刷新**。
- `NcProgramExecutor` 的 `liveSeed` / `beforePos` 与 `Gt2MotionSampleRow` 采点必须直读实时 `GetCommandPositionAsync`，否则采到旧快照，造成假偏差与误判根因。

## 2. 发包与混包核查

- 覆盖现场 `net8.0-windows` 前，**彻底关闭 `LensProcess.exe`**；否则占锁导致文件未替换或半更新。
- 回收包先核对 `fingerprint.json` 中核心 DLL 修改时间与版本，防范「改了代码却跑着旧包」或占锁混包。

## 3. PowerShell 5.1 编码陷阱

- 中文 Windows 上含中文的 `.ps1` 必须保存为 **UTF-8 with BOM（`0xEF 0xBB 0xBF`）**。
- 禁用 PS 7 语法：`??`、`?:`、`&&`、`||`、`-AsHashtable`。
- 落盘后必须用 `[System.Management.Automation.Language.Parser]::ParseFile` 验证，确认输出 `PARSE_OK`。

## 4. 权威配置路径原则

- 永远从代码常量 / 主 Loader 解析，例如 `MachineConfigPaths.ConfigurationRoot = D:\JY\Configuration`、`MotionTelemetryService.ResolveSessionsRootDirectory`。
- 严禁把 `bin/` 当权威源。

## 5. 雷赛 1ms 硬件 Trace 现场特性（DMC3K5K / EtherCAT）

- 对象表为空时 `dmc_trace_reset_config_object` 返 `1409` 属正常语义（add 后即返 `0`）。
- `slaveId=0` 返 `1407`，须传真实从站号（如 `1001~1005`）。
- `dt=1/2` 须传 `dataBytes=8`（实测 `objBytes=20`）。
- `dmc_lbs_trace_*` 固件不支持，全返 `24`。
- 带 `_TestTime` 的 DLL 仅用于调试，长期生产前向雷赛确认正式版。

## 6. Windows 宿主构建与测试避坑

- Node `execFileSync` 跑 `dotnet build/test` 时将 stdout/stderr 重定向到文件，规避 MSBuild 后台节点继承管道导致挂起。
- 新 Worktree 首次 restore 可指定本地 `%USERPROFILE%\.nuget\packages`。
- 提交前务必清理 `TestResults/`，精准 `git add` 预期文件。

## 7. 现场版本交付与分支上游陷阱

- 验证通过后的修复按分支来源交付：从 `feature/yinhao/work` 切出的可分别 `merge` 进两条线；**从 `feat/pvt-main` 切出的修复若需落 `feature/yinhao/work`，必须用 `cherry-pick` 严禁直接 `merge`**，避免把未验证实验提交带进现场稳线；若稳线无该模块则免合入并留痕。现场线发新版必须打**新 tag**（如 `v1.0.5`），已推远端的现场 tag（如 `v1.0.4`）永不移动，否则现场版本记录失真。
- Agent 不执行 `git push`；用户 push 后用 `git ls-remote origin <branch/tag>` 核对远端提交与 tag 对象，再清理 `wt-*` worktree 和临时分支。
- 新 worktree 分支必须 `--no-track`；若旧分支上游误设成 `origin/feature/yinhao/work`，别人推发布分支后 IDE 会显示 `↑1↓2`，**不要点同步/拉取**（会把发布分支误合进旧功能分支），先检查 `git branch -vv` 的 upstream。

## 8. 默认配置 JSON 模板契约与字符串枚举坑

- `ConfigJsonFile.CreateReadOptions()` 必须注册 `JsonStringEnumConverter`（兼容字符串与整数枚举），否则如 `leadshine_motion_card.json` 中的 `"preferredMode": "Auto"` 会在 `App.OnStartup` 直接 `0xe0434352` 崩溃。
- 外层 DI 注册（`MotionControlContainerExtensions`）会把所有 `LoadDefaultAsync()` 失败统一包成 `"无法加载 machine.json: ..."`，排障时务必看最内层 `JsonException` 的 JSON Path，不要被外层文案误导。
- 配置加载器单测不能只测内联手写假 JSON，必须包含直接加载仓库随包发布的真实默认 JSON 模板的契约测试。

## 9. Obfuscar 混淆打包避坑

- `bin\output` 是由 `src/ObfuscateOutput/ObfuscateOutput.csproj` 自动生成的官方混淆可运行目录。
- 严禁用整方案 `dotnet build LensProcess.sln` 生成的 `bin\output` 直接发现场（会混入 `*Tests.dll` 测试依赖）；正确打混淆包命令是单独执行 `dotnet build src\ObfuscateOutput\ObfuscateOutput.csproj -c Release`。
- 覆盖现场目录时严禁覆盖 `LTDMC.dll`、`probe-map.json` 和 `D:\JY\Configuration\`。
