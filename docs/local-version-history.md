# 本地版本记录与恢复

更新日期：2026-12-04。

按用户要求，目前使用本地 Git 保存开发记录，不依赖 GitHub 连接，不自动尝试登录或推送。

## 2026-12-04 考题与随机BUFF功能首版

- 标签：`checkpoint-2026-12-04-exam-buffs-v1`；提交说明：`Implement first-act exams and battle-local encounter buffs`。这是功能检查点，整体数值与实际购买对策仍继续验收，不表示里程碑完全封版。
- 保存九项本场BUFF、两精英／一首领正式池、消费前和战前说明、BUFF与考题专项、真实对策／24局统计／原生正常播放工具、历史章节回放夹具及状态文档。
- 最终有效回归26套87,540项通过（23套初跑＋3套重查）；另24局312场为22通关2首领败局，原生14场正常播放通关。精确边界见[首版结果](milestones/exam-results-20261204.md)。旧历史报告的SHA保持原值，初次失败日志不抹去。
- 本地备份：`D:/CodexForGame/exports/RogTry-checkpoint-20261204-exam-buffs-v1.bundle` 与同名前缀 `-evidence.zip`。ZIP包含本轮报告、日志、截图、历史回放必需输入和当前源码原始字节；`_rogtry_evidence/manifest.json`记录各项SHA与长度。解压到从bundle新克隆的工程后按manifest核对，可恢复原始换行指纹。
- 当前源码与各次采集源码哈希分别保留：24局采集后仅调整BUFF弹层视觉／Esc和历史验证工具，不改该候选的战斗、抽取与购买策略；不冒称所有报告来自最后一次全量执行。验证记录位于 `.godot/milestone-20261204/checkpoint-verification.json`。

## 2026-12-03 第一幕正式接入与对策检查点

- 带注释标签：`checkpoint-2026-12-03-counterplay`；提交说明：`Complete first-act integration and counterplay validation`。
- 保存范围：总协调冻结清单实际 52 个路径，加本文，共 53 个路径。包含消费前公开威胁查看、共用敌阵构造、三类 I 档正式普通战投放、回生主体生命的章节独立 ×1.5 校准、角色／装备对策分析、十五局对照、历史输入修复与文档。各线冻结内容保持原样，G2 只更新版本记录及自有两份材料。
- 最终验证为 **24 套、82,194 项、0 失败**，由 **22 套未受影响的初次集中结果＋E1、E2 修复后顺序补测**组成，不是第二次全量运行 24 套。初次 final24 的 E2 失败结果和日志完整保留；E1 补测 6,421 项／1,440 场，E2 补测 589 项／219 场。引用检查 577 文件、0 错误、0 警告。本次 Git 保存没有重新运行玩法测试。
- P2 校准十五局 2,190 项通过；186 个最终源文件、P2 的 151 项源指纹、E1 的 130 项与 E2 的 12 项当前指纹全部匹配。两次额外真实 F5 烟测分别为 49 项／14 战、45 项／12 战，仍不计作新的十五局独立样本，也不宣称测过正常播放秒数。
- **原 E1 完整字节未找回**：有效原 E2 记录的原 E1 SHA-256 为 `0119cdc44d05c84736275f4a8b5ca2461017f4517cea3c1120ee1bae39329061`。旧路径现存文件只作为覆盖事故证据，不是有效原件。有效输入为独立重建的 13 条／156 场条件序列，来源是 `a368cd7` 的旧章节配置；重建 SHA-256 为 `31eeff9e9baed2ce17c5acab22534fae84e107d6aed9fc073c53c355c0e1a2ab`，不是完整 90 条原 E1 的恢复，也不是自然供给样本。与有效原 E2 快照的 13 条／28 对后续战斗逐字段比较，72,477 个标量字段零差异。
- 完整 Git 历史：`D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay.bundle`，以 `--all` 保存并验证。机器证据：`D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay-evidence.zip`，有限载荷 **438 项**（252 份证据、186 份当前匹配的源码原始字节），另含 ZIP manifest。逐成员核对长度、SHA-256、CRC 及打包前后源文件不变；既有检查点与备份继续保留。
- 证据包明确保留 P1 baseline、P2 首版／校准版、校准前五快照及清单、原失败集中记录、修复补测、E1 重建及来源审计、原生报告与截图。有效原 E2 为 `.godot/milestone-20261203/precalibration/equipment-counterplay.json`；E2 当前读取独立重建输入，不再读取旧 E1 覆盖路径。
- 恢复顺序：先从 bundle 克隆到新目录并核对标签提交，再将配套 ZIP 按原项目相对路径解压到该新项目，核对 `_rogtry_evidence/manifest.json` 每项 SHA／长度／CRC。ZIP 中源码按二进制原字节保存，用于恢复 Git 换行规范化可能改变的 raw SHA。历史数据恢复后再检查 E1 重建输入、来源 manifest、有效 E2、P1 及 P2 的固定哈希，复跑采用新输出目录或标签。
- 精确载荷和恢复边界见 [G2 收口记录](milestones/git-integration-20261202.md)及[有限载荷清单](milestones/git-evidence-candidates-20261203.json)。提交及备份实测哈希由保存执行结果给出，正文使用稳定标签和文件名，避免自引用。

## 2026-12-02 准备阶段证据检查点

- 标签：`checkpoint-2026-12-02-evidence`，带注释标签。
- 本地提交说明：`Complete first-act preparation reports and counterplay baseline`。
- 内容：C1 角色能力报告、P1 真实供给十五局基线、E1 装备价值分析、N1 三类隔离敌阵候选，以及相应工具、测试、UID、协调文档与 G1 追溯记录；共 29 个路径，包括本文。具体成果见[本轮结果](milestones/results-20261202.md)。
- 性质：第一幕构筑与对策的准备阶段快照。消费前威胁入口、正式候选投放、接入后整幕对照及原生界面验收尚未完成，继续按[当前里程碑](current-milestone.md)推进；本标签不表示整体验收通过。
- 验证来源：总协调 2026-12-02 的 19 套、37,610 项检查通过，引用检查 553 文件、0 错误、0 警告。本次保存核对已有结果、日志存在性、P1 最终报告哈希及配置指纹，没有重新运行玩法测试。
- P1 最终配置指纹：`221808df2983f57ed2f410cb897777f0ccb23faa55e9d99f30d9b9fc169ed7c3`；`baseline.json` SHA-256：`7e7f7fa2cff692e7b49984a608673aeab7242fe2cf09ca96ef986f802611e10a`。
- 完整历史备份：`D:/CodexForGame/exports/RogTry-checkpoint-20261202-evidence.bundle`，使用 `--all` 保存历史与标签，并执行 `git bundle verify`。
- 原有三个检查点及 bundle 继续保留。`.godot/` 中的机器报告、测试日志及其他已忽略缓存不纳入 Git 或 bundle；可复跑源码、统计说明与报告指纹随本检查点保存。
- 经验机制已撤销的项目约定继续生效；本次没有调整正式角色、装备价格、敌池、曲线或共享界面。

## 2026-11-25 开发基线

- 标签：`checkpoint-2026-11-25`。
- 内容：当前工作区全部源码、场景、资源、测试与文档，包括全装备系统、敌人技能及独立验证入口、速度与标准攻击 HTK 数值校准，以及招募与战斗的后续修改。实际范围以 [设计文档入口](README.md) 和专题为准。
- 项目约定继续保留：经验机制已撤销，成长按招募／晋升、装备与遗物设计。
- 性质：当前开发快照。本次保存不重新运行玩法测试，不将历史验证记录视为本次执行结果。
- 之前的检查点及提交历史继续保留；Godot 缓存、临时日志与插件安装包按 Git 忽略规则排除。
- 完整历史备份：`D:/CodexForGame/exports/RogTry-checkpoint-20261125.bundle`。

## 2026-11-24 跨商店锁定修复

- 本地提交说明：`Preserve locked recruitment offers between shop visits`。
- 离店保留锁定槽及实体牌／阶级／路线；下次商店重抽未锁槽，重置刷新费用；购买／失效商品或新局按对应边界清理锁定。
- 招募专项 12 组、262 项检查、2 场实际战斗通过，覆盖下一关商店界面的锁定显示。
- 保留工作区已有的装备设计文档修改，本次提交不纳入该讨论。

## 2026-11-23 第一幕招募流程

- 本地提交说明：`Complete first-act recruitment adventure and document tuning gaps`。
- 完成分支第一幕、金币宝箱／事件、敌人曲线和幕底结算；移除休息与独立商店，保留每场满状态与战后商店。
- 修复基线资源中缺失的角色登记／技能／晋升引用和退回旧单位的属性。
- 验证：12 套、143 组、23,600 项检查通过；第一幕 100 地图种子、39 场实战。引用检查 474 文件无错误或警告；新版界面实际跑通第一幕并核对结算。
- 测试数值及后续决策见 [当前需确定数值缺口](current-numeric-gaps.md)。没有推送远端或导出发布。

## 2026-11-23 开发基线

- 标签：`checkpoint-2026-11-23`。
- 内容：当前工作区的源码、资源、场景、测试与设计文档，包含角色晋升、技能词条结算、招募购买及通灵相关后续开发；具体实现范围以 [设计文档入口](README.md) 及对应专题为准。
- 项目根目录 `AGENTS.md` 随版本保存：经验机制已从需求中撤销；成长按招募／晋升、装备与遗物设计。
- 性质：开发快照。本次保存未重新执行玩法测试，已有验证记录保留各自日期与范围。
- 旧的 `checkpoint-2026-11-04` 标签和历史继续保留。
- 本地完整历史备份：`D:/CodexForGame/exports/RogTry-checkpoint-20261123.bundle`。
- Git 忽略的 Godot 缓存、测试日志和插件安装包不纳入基线。

## 2026-11-04 检查点

- 标签：`checkpoint-2026-11-04`。
- 内容：当前工作区的源码、场景、资源、测试和设计文档，包含艾米及通灵相关实现。
- 性质：当前开发快照；本次保存不重新执行玩法测试，不将其标记为正式发布版。
- Godot 缓存、生成的测试日志和插件安装包按 `.gitignore` 排除。
- 本地历史备份：`D:/CodexForGame/exports/RogTry-checkpoint-20261104.bundle`。

## 查找与恢复

在项目根目录执行以下只读命令可查看版本：

```powershell
git log --oneline --decorate
git show --stat checkpoint-2026-12-03-counterplay
```

以后需要回到当前基线，可以直接要求助手“恢复到 checkpoint-2026-12-03-counterplay”。旧版本可继续指定其日期标签。恢复前保存当时未提交的工作，再建立恢复分支；保留后续历史，不使用强制重置覆盖它。

对应的分支命令为：

```powershell
git switch -c restore-20261203-counterplay checkpoint-2026-12-03-counterplay
```

也可以从 bundle 在另一个目录恢复完整仓库：

```powershell
git clone D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay.bundle D:/CodexForGame/Game/RogTry-restored-20261203-counterplay
```

后续完成一个开发阶段后继续创建本地提交，重要节点增加日期标签。远端地址保留为配置，联网同步另行处理。
