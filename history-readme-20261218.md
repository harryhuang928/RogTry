# RogTry

2026-12-17 工作区迁移：完整工作区中的双击入口和异地开发说明见 [迁移说明](../../README-MIGRATION.md)。游戏源码与玩法未因迁移调整。

2026-11-25 已同步[速度与标准攻击 HTK 基线](docs/combat-readability-and-htk.md)：速度缩小 10 倍，100% 标准攻击测量脆皮 1 次、防护 3 次；详见专题中的穿搭与验证范围。

**2026-11-23：F5 可试玩完整第一幕招募流程。** 保留分支选路，每场满状态，战后开店；金币宝箱／事件与幕底结算已接通。详见[第一幕实现](docs/first-act-implementation.md)和[待确定数值](docs/current-numeric-gaps.md)。

使用 Godot 开发的单人 Roguelite 原型，结合分支路线选择、战前编成布阵与自动战斗。

## 开发环境与运行

- 引擎：Godot 4.7.2 stable。
- 打开仓库根目录的 `project.godot`，等待首次导入完成。
- 按 F5 空队进入幕首商店，使用 50 金币招募；随后查看地图、布阵并自动战斗，胜利确认后再次开店。
- 独立战斗可从冒险中的调试入口进入，或打开 `scenes/battle/minimal_battle.tscn` 按 F6。
- 敌人技能验证：打开 `scenes/battle/enemy_skill_lab.tscn` 按 F6，选择七类三档或组合敌阵；见[实现说明](docs/enemy-skill-implementation.md)。

当前已有十六名角色、十五人双路线晋升、角色购买与有限牌库、同名合成、额外出手及通灵联动、单章地图、胜败和重开。C/B/A 购买价为 15/30/60；S 仅合成取得，当前沿用 A 级战力。第一幕宝箱／事件提供金币，休息与独立商店节点已移除；48 件装备已接入购买和三格穿戴，七类敌人技能可在独立场景验证。遗物、存档和跨轮解锁尚未接入。

`addons/godot_ai/` 为现有开发辅助插件，随工程保留；本地插件安装包和 `.godot/` 缓存不进入版本历史。

## 文档

- [设计文档入口与状态说明](docs/README.md)
- [项目现状](docs/project-overview.md)
- [角色购买、有限牌库与同名晋升](docs/character-purchase-implementation.md)
- [单章流程规格](docs/single-run-flow-design.md)
- [单章流程实现与验证](docs/single-run-flow-implementation.md)
- [角色与额外出手](docs/extra-action-characters.md)
- [第三轮开发计划](docs/third-cycle-plan.md)
- [开发原则草案](docs/development-baseline.md)

已确认玩法以相应专题规格为准，草案与建议不自动视为最终规则。部分研究资料位于原工作区的项目目录外，未包含在此仓库中。

## 无界面验证

以下命令在仓库根目录的 PowerShell 执行。`godot` 应指向 Godot 4.7.2 控制台程序；也可替换为其绝对路径。

```powershell
godot --headless --editor --path . --import --quit
if ($LASTEXITCODE -ne 0) { throw '首次导入失败' }

$testLogPath = Join-Path (Get-Location) '.godot/test-logs'
New-Item -ItemType Directory -Path $testLogPath -Force | Out-Null
$testScripts = @('map', 'flow', 'adventure', 'battle', 'unit_model', 'starter_roster', 'extra_action', 'spirit', 'promotion', 'amy_promotion', 'recruitment', 'equipment', 'enemy_skill')
foreach ($testSuite in $testScripts) {
    godot --headless --path . --log-file (Join-Path $testLogPath "$testSuite.log") --script "res://tests/run_${testSuite}_tests.gd"
    if ($LASTEXITCODE -ne 0) { throw "测试失败：$testSuite" }
}
```

2026-11-02 最近一次审查复跑为 79 组、9366 项检查、0 失败。完整覆盖和环境日志限制见单章实现文档及第三轮计划。

## 版本记录

目前按用户要求使用本地 Git 记录，恢复方式与检查点见[本地版本记录](docs/local-version-history.md)。远端仓库为 <https://github.com/harryhuang928/RogTry>，默认分支为 `main`；网络恢复前不自动登录或推送。首份工程快照承接远端初始提交，后续按设计与实现阶段记录提交。
