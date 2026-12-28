# 角色数值模型：实现与使用

2026-11-16 数值同步：本文战斗数值采用原值的 **100 倍**，概率、倍率与机制资源不变；设计和游戏配置均已同步。规则及验证见[数值单位说明](combat-number-scale.md)。

制定日期：2026-10-30；同步日期：2026-11-02。引擎：Godot 4.7.2 stable，GDScript。

本文说明角色定义、个体快照、战斗实体三层模型及数值演示。项目现已有完整单场自动战斗和单章流程；模型说明不代替[战斗规格](minimal-battle-flow.md)或[单章规格](single-run-flow-design.md)。RunUnit 的修改器能力已实现，但冒险尚未持续持有个体或接入奖励。

## 1. 三层入口

| 层级 | 文件 | 职责 |
|---|---|---|
| CharacterDefinition | `scripts/units/character_definition.gd` | Inspector 可编辑的共享角色定义，引用基础属性与资源配置 |
| RunUnit | `scripts/units/run_unit.gd` | 某个招募个体，保存角色初始快照与本轮强化 |
| BattleUnit | `scripts/units/battle_unit.gd` | 从冒险个体创建开战快照，管理本场生命、气势与临时修正 |

辅助类型：

- `UnitStats`：12 项属性，即生命、双攻双防、速度及暴击/抗暴/破击/格挡/命中/闪避。
- `StatModifier`：修改器 ID、来源 ID、作用属性、运算类型、数值。
- `StatModifierCollection`：修改器归属、替换、移除、求值。
- `UnitResourceProfile`：初始气势与气势容量。技能门槛、消耗和回气条件未写进此类型。

三个层级均不依赖场景节点、动画或外部 AI 连接；运行模型可以在无界面环境使用。

## 2. 编辑一个角色

在 Godot FileSystem 中打开 `res://data/characters/sample_guard.tres`，展开 `base_stats` 即可修改 12 项基础属性，展开 `resource_profile` 可修改初始气势与容量。

角色资源还包含名称、说明、职业、标签、头像，以及普攻/超杀、入场被动、英雄技和通灵配置。首批五角色之外已加入游侠、乐师与艾米，总池为八人、实战最多五人，详见[角色与技能](starter-roster.md)、[额外出手](extra-action-characters.md)与[通灵师艾米](spirit-medium-amy.md)。DamageResolver 处理概率短路与减法伤害，BattleSimulation 处理行动、气势、积魂触发、超限与胜负；BattleUnit 保存本场通灵状态。旧样例资源不配置技能，继续用于基础模型隔离测试。

概率使用 `1.0 = 100%`。命中率直接配置为基础值，样例为 `1.1 = 110%`，运行时不加隐藏的基础命中。概率属性可超过 100%，修正后可为负，留待攻守对抗时处理。

样例资源的生命 120000 等为演示值；资源配置的初始气势仅是模型默认。实际战斗按已明确的 BattleRules.initial_morale=50 统一初始化，当前容量 100，不应只修改样例资源就认为能改变全局初始气势。

## 3. 代码使用示例

```gdscript
var definition := load("res://data/characters/sample_guard.tres") as CharacterDefinition
var individual := RunUnit.create(definition, &"run_guard_001")

individual.add_upgrade(StatModifier.create(
    &"reward_hp_001", &"reward_001", &"max_hp", 20000.0
))

var fighter := BattleUnit.create_from_run(
    individual, &"battle_001_guard", &"ally", &"front_1"
)

print(individual.get_stats().max_hp) # 140000
print(fighter.current_hp)           # 140000
fighter.apply_damage(10000)           # 接收已算好的伤害，本场当前生命变为130000
print(definition.base_stats.max_hp) # 仍为120000
```

创建函数遇到无效定义、空 ID 等输入返回 `null`；角色定义可通过 `validation_errors()` 获得具体配置问题。调用者负责提供符合其作用域的唯一 ID，队伍/战斗管理器后续统一管理实体身份。

## 4. 强化与属性求值

数值属性在每一层内按以下次序求值，最后向下取整：

```text
有效数值 = floor((该层基础值 + 固定加成之和) × (1 + 百分比加成之和))
```

生命上限最低为 1，其余数值最低为 0。概率属性目前只接受固定百分点加减，`amount = 0.2` 表示增加 20 个百分点；拒绝相对百分比乘算，避免与已讨论规则含义冲突。

冒险强化先生成开战快照，本场临时强化再以该快照为基础计算。两层分别求值；例如基础物攻 12000、本轮固定 +2000，开战物攻为 14000；本场再加 20% 得到 16800。后续若需“基于原始基础值的加成”，应另设明确运算，不冒充当前临时百分比。

同一层内相同 `modifier_id` 替换原项；不同 ID 独立叠加。需要叠层时，由授予规则更新总值或提供不同 ID。通过 `source_id` 可以一次移除该来源的多项修正。

修改器写入集合时复制；`get_stats()`、`get_upgrades()`、`get_temporary_modifiers()` 与资源配置读取均返回独立值，外部修改返回对象不会影响已存模型。

## 5. 状态边界与当前行为

- 创建冒险个体时复制基础属性和资源配置；编辑共享角色资源不会在运行中追溯改变已经存在的个体。
- 创建战斗实体时复制冒险有效属性；此后冒险获得新强化，不改变已经进行中的战斗。下次创建战斗时读取新值。
- `apply_damage()` 只扣除已结算的非负伤害，返回实际生命损失；不会执行命中、格挡、暴击或护盾计算。
- `lose_hp_directly()` 为超限等直接扣血提供单独路径，同样返回实际损失，但不会进入攻击判定或生成受击回气；伤害与直接扣血的事件由调度器区分。
- `heal()` 不超过当前生命上限、不恢复死亡单位，并受 HEALING_BLOCKED 限制；通灵是显式恢复路径，会先解控/解禁疗再恢复满血，允许从死亡状态恢复。
- 当前采用保守的生命上限变化处理：提高上限不自动补血，降低上限仅截断超出部分，不按比例缩放生命。以后可随明确玩法调整。
- `gain_morale()` 受容量限制；`try_spend_morale()` 不足时失败且不扣除，负消耗失败。
- 模型默认创建使用满生命与配置初始气势；调用者可显式传 starting_hp、starting_morale，0 合法、-1 使用默认。产品调度器当前固定传满血默认和规则初始气势 50，并在入场效果完成后补满生命；显式参数不代表冒险已支持损耗继承。
- 本轮没有实现战间损耗回写、存档或跨轮成长；显式入场参数保留了未来接入这些政策的空间。
- 默认普攻与伤害大招按较高双攻准备基数，艾米特定技能固定取魔攻；纯效果大招可申请额外出手，通灵另行授予立即出手。BattleEntrySetup 结算入场被动与英雄生命加成。先手汇总、行动资格、概率判定、伤害、额外行动和基础控制/禁疗已在战斗模块实现；完整状态生命周期、通用复生和召唤仍未加入。

## 6. 运行演示

本节的三层模型实验室为 `res://scenes/demo/unit_model_demo.tscn`，可以打开场景后按 F6 运行。角色库查看场景为 `res://scenes/demo/starter_roster_demo.tscn`，见[角色库说明](starter-roster.md)。当前 F5 主场景为 `res://scenes/run/adventure.tscn`；从战斗节点或独立调试入口进入七选五布阵，并接入[游侠、乐师的额外出手](extra-action-characters.md)。独立战斗也可打开 `res://scenes/battle/minimal_battle.tscn` 按 F6 运行。

界面并列显示角色定义、冒险个体和战斗实体，并提供：

1. A 冒险生命 +20000 / 物攻 +2000：验证个体强化，B 与模板不变。
2. 重建战斗：将新冒险数值带入新的战斗实体。
3. A 本场伤害 / 治疗 / 气势：验证当前生命与资源独立。
4. A 临时物攻 +20% / 移除：验证战斗临时强化与按来源移除。
5. 全部重置：重建两个冒险个体与对应战斗实体。

该场景仅为模型验证工具，伤害按钮直接施加 100 点已结算伤害，不代表真实攻击公式；完整战斗应从战斗或冒险场景验证。

## 7. 验证入口

```powershell
# 初次检出时先让Godot导入项目、注册class_name
& 'D:\CodexForGame\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --editor --path 'D:\CodexForGame\Game\rog-try-v-0.1' --import --quit

# 模型边界与演示按钮集成测试
& 'D:\CodexForGame\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' --headless --path 'D:\CodexForGame\Game\rog-try-v-0.1' --script res://tests/run_unit_model_tests.gd
```

测试覆盖同种个体隔离、防御性复制、修改器运算与替换、概率溢出、战斗快照、临时强化、生命/气势边界、显式入场、非法输入及场景按钮交互。失败时返回非零退出码。

模型交付阶段的历史验证结果如下；2026-11-02 最近完整审查仍包含模型 12 组/71 项，总计 79 组/9366 项通过。界面尺寸与运行描述属于当时的演示检查，本次文档同步不重复计为实际试玩：

- Godot 4.7.2 无界面测试：12 个案例、71 项检查、0 失败，退出码 0。
- 项目引用检查：0 错误、0 警告。
- 已在连接的 Godot 编辑器运行主场景，检查 1152×648 下的界面；本次运行未报告脚本错误。
- 沙箱内命令行启动打印过系统根证书读取错误；本地模型、资源加载和场景测试均完成。此项来自运行环境，不属于测试断言失败，模型不依赖网络服务。
