# RogTry

Godot4.7.2单人Roguelite：分支选路、招募构筑、战前布阵与自动战斗。正式F5为三幕，17角色、34晋升路线、48装备、14遗物，体验与平衡待试玩。

当前开发基线（2026-12-22）：完善交互体验、完善美术表现、完善数值体验；围绕现有内容，不再额外设计。详见[当前里程碑](docs/current-milestone.md)。

## 运行与开发

- 完整工作区双击Start-RogTry.cmd试玩、Open-RogTry-Editor.cmd开发；也可打开本目录project.godot后按F5。
- 成长采用招募／晋升、装备、遗物，没有经验机制，小兵已删除。
- 独立战斗：scenes/battle/minimal_battle.tscn；旧原型／测试场景不等于正式规则。
- 开发辅助插件位于addons/godot_ai/，环境详情见 [迁移说明](../../README-MIGRATION.md)。

## 资料与验证

- [仓库内记忆库](docs/memory/README.md)：独立检出从此开始；完整工作区优先使用 ../../memory/。开发开始读当前状态，结束或中断前必记开发简述。
- [专题索引](docs/README.md)、[当前里程碑](docs/current-milestone.md)、[原README](history-readme-20261218.md)。
- 在本项目目录执行：godot --headless --path . --script res://tests/<相关脚本>.gd。
- godot指向4.7.2控制台程序；新检出先导入。按变更风险选择验证，查看退出码和脚本错误，不默认全量复跑。
