# 版本完整性核验 · 2026-12-29

## 恢复结果 · 2026-12-29

主项目已在原路径恢复至 2f53107。以下历史核验段落描述恢复前的情况。当前以本节和[当前状态](current-state.md)为准。

- 恢复前将原主目录完整压缩，含 .git、.godot 和未提交改动。工作区 backups/RogTry-before-restore-20261229/ 中的 RogTry-original.zip 和可浏览的 rog-try-v-0.1/ 都与原清单逐文件核对一致，共 6,045 个文件。原目录被占用，最终保留目录结构，逐文件恢复归档，重新生成 Godot 导入缓存。
- 归档之外的 74 个独有文件保存在同一备份区的 original-only/，包含 70 份旧测试日志、两份编号脚本、first_act.tres.orig 和恢复前的核验报告。该报告已同时带回主项目。历史缓存与旧 Git 记录可从完整备份取回。
- 归档 1,223 个跟踪文件在恢复时逐一核对通过。恢复后仅更新开发记忆，另有 Godot 自动生成的 tests/run_switch_tests.gd.uid。未更改游戏规则，未提交或推送。
- Godot 4.7.2 在原路径重新导入成功，D3D12 正式主场景开局画面可见。商店配装、48 件装备图标、十种阵型、战斗播放、3–9 人敌阵、跨幕流程、地图交互和正式冒险 8 组验证均通过，含 7 场实际战斗。跨幕事务使用预设胜利条件，完整三幕人工试玩和导出尚未验收。
- 证据保存在工作区 .validation/restore-1228-20261229/ 中的 checks.json、各组日志和 opening/opening00000011.png。导入日志在 .validation/portable-check/。

## 恢复前的核验

结论：主项目当前不完整；12月28日 Git bundle 提交 `2f53107e51a04fd97d3906f83c9c174bcf6ae02a` 是已通过本轮验证的完整恢复来源。核验没有恢复、覆盖、合并原目录，没有提交或推送。

## 版本边界

| 位置／版本 | 本轮核验结果 | 用途 |
|---|---|---|
| `Game/rog-try-v-0.1` | 缺9个运行脚本、3个测试、1份文档及6个`.gdignore`；冷导入出现文件缺失及解析错误 | 保留现场，不能作为可运行基线 |
| `outputs/rogtry-publish-1228` | 1213个文件；相对bundle缺10个隐藏配置文件；其他文件忽略CRLF/LF后内容全部一致 | 代码资源副本，不是完整Git检出；本目录没有`.git` |
| `outputs/RogTry-20261228-xinhai16.bundle` | 1223个已跟踪文件，Git历史与对象完整；隔离检出、冷导入、正式启动和8项相关回归通过 | 最新可信恢复来源，提交`2f53107` |
| GitHub `harryhuang928/RogTry` main | 本轮插件实时读取为`eba1df2317c011b01b9da541feabe5553ab072ab`，目录树`6814e2445c4f71fedbfb94a15d9e35e3afef0b61`；与bundle父提交一致，独立检出冷导入及启动通过 | 已发布的12月25日阶段版本，未包含26–28日内容 |

`2f53107`的直接父提交是`eba1df2`。这条归档历史可用于后续正常推进；主项目的本地main仍为`a41b712`，其旧的origin/main缓存不能表示真实远端，不能强推。

## 主项目问题

缺失的9个运行脚本：

- `scripts/battle/battle_simulation.gd`
- `scripts/run/adventure.gd`
- `scripts/run/encounter_definition.gd`
- `scripts/run/enemy_lineup.gd`
- `scripts/run/run_flow_state.gd`
- `scripts/run/second_act_content.gd`
- `scripts/run/third_act_content.gd`
- `scripts/ui/paper_ui.gd`
- `scripts/ui/portrait_card.gd`

另外，`keyword_runtime.gd`、`battle_unit.gd`、`recruitment_shop_view.gd`、`equipment_view.gd`及5份测试仍与12月25日版本一致，未纳入12月28日归档的修改。主项目还有`enemy_lineup(2).gd`、`run_switch_tests(1).gd`和`first_act.tres.orig`；两个编号脚本均与归档正式文件不一致，不能直接改名代替。

默认`Start-RogTry.cmd`经`tools/workspace.ps1`仍启动上述主项目，因此不会自动运行验证通过的归档。

发布目录缺失的10个隐藏文件为：`.editorconfig`、`.gitattributes`、`.gitignore`、`.rgignore`，以及`art/ui/paper/`下`battle-20261227`、`compact-20261226`、`equipment-source`、`formations-20261228`、`lineup-20261227`、`market-20261226`中的`.gdignore`。没有这些文件会改变版本管理或资源导入行为。

## 实际验证

- 使用Godot `4.7.2.stable.official.ed1daf0bf`；在独立目录重新检出，不依赖原有`.godot`缓存。
- bundle完整历史验证与`git fsck --full`通过；bundle SHA-256：`83F51D0EECF5792603477C83F2D32A64ABFE7F58CAB63D1460FB68DE0234A349`。
- 最新归档固定字面量资源引用检查未发现缺失；动态职业图路径通过启动和相关UI／装备测试补充覆盖。
- 最新归档与云端旧版均冷导入、正式主场景启动通过，未出现脚本或资源加载错误。
- 主项目隔离副本冷导入失败：缺少`adventure.gd`等资源，并发生关联类型解析错误。Godot该次返回0，但日志有明确错误，因此结论仍为失败。

| 现有验证 | 结果 |
|---|---|
| 装备图标 | 48枚，0失败 |
| 商店与配装 | 36项，0失败 |
| 十种阵型切换 | 0失败 |
| 战斗播放 | 0失败，40次行动及相关状态场景 |
| 敌方阵容 | 覆盖3–9人，0失败 |
| 三幕流程事务 | 127项，0失败；首领胜利为注入样例，不代表自然通关 |
| 地图交互 | 63项，0失败 |
| 正式冒险回归 | 5个案例、602项、7场实际战斗，0失败 |

所有8项均退出码0、无超时、无脚本错误。本轮为无界面功能核验，未进行新版整体人工试玩、图像审阅或导出验收，不据此认定难度、手感或美术已获认可。

原始证据：工作区`.validation/version-integrity-20261229/`中的`comparison.json`、各版本文件哈希清单、导入／启动日志及`checks.json`。可信隔离检出位于其`bundle-checkout/`；测试生成缓存及1份未提交UID，不改变已提交的1223文件快照。

## 核验时建议的下一步（已执行恢复）

恢复时以bundle的`2f53107`完整检出为基础，先保留现主项目及编号副本，再核对必要的本地独有内容；不要只复制缺失脚本或以不完整发布目录覆盖。恢复后的默认启动路径、近期交互和实际画面还需确认。若要更新GitHub，先再次核对远端，保持正常历史推进。
