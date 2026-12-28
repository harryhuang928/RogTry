# G2：第一幕正式接入的版本保护与收口检查表

日期：2026-12-02；收口准备更新：2026-12-03。负责人：既有「git开发」聊天。起点采样：2026-12-02 11:35:45 +08:00。

**状态：总协调已正式冻结并授权本地保存，最终范围与恢复边界见第 12 节及本地版本记录。** 第 1～11 节保留此前带时间的审计、失败和候选历史，不以其“尚未冻结”等旧状态替代最终结论。G2 只改本文、有限载荷 JSON 和本地版本记录；其他冻结内容仅按路径保存，不推送。

## 1. 依据、范围与约束

用户已明确启动下一里程碑「第一幕正式接入与对策验证」。目标和验收条件见[当前里程碑](../current-milestone.md)；准备阶段范围见[本轮准备结果](results-20261202.md)、[G1 收口](git-line-20261201.md)和[本地版本记录](../local-version-history.md)。

本轮文件责任以总协调聊天 `01a18ba9-2391-79c0-8614-4be08156ff9f` 在本次启动回合分别派发给 N2／C2／E2／P2／G2 的指令为准。G2 只读核对了该回合的派发参数，没有向其他聊天发送消息。[旧分工表](../milestone-parallel-plan.md)中的 C1／P1／E1／N1 写入范围属于准备阶段，不自动延伸到本轮；旧文“共享章节全由总协调修改”在本次明确交给 N2 的文件上由最新派发覆盖。

经验机制已撤销，不得重新引入。角色成长采用招募／晋升、装备与遗物；本轮不新增角色、装备、遗物、多幕或 S／小兵成长，不改已确认角色价格。五人／一通灵师、每人三装备、每战满状态等现行约定继续有效。本次 Git 审计不改玩法或数值。

## 2. 可恢复的起点

| 项目 | 实际核对结果 |
|---|---|
| 项目根目录 | `D:/CodexForGame/Game/rog-try-v-0.1` |
| 分支 | `main` |
| HEAD | `a368cd7a937fc2b05b73f9998f4ef821af325027` |
| 提交说明 | `Complete first-act preparation reports and counterplay baseline` |
| 准备标签 | `checkpoint-2026-12-02-evidence` |
| 标签类型与目标 | 带注释标签；解析到上述 HEAD |
| 起点工作区 | 0 个已跟踪修改、0 个未跟踪文件 |
| 索引／未合并项 | 0 个已暂存路径、0 个未合并条目 |
| 索引大小 | 66,064 字节 |
| 索引 SHA-256 | `9c8c11ebdf00bc3775b71f2c46c3b114c3bbc480cdf01a43ea6cd61621f916ba` |
| 采样时顶层 Git 锁文件 | 0 个 |

现有备份 `D:/CodexForGame/exports/RogTry-checkpoint-20261202-evidence.bundle`：

- 实际大小 1,224,854 字节。
- SHA-256：`b0677f9e5dc8742f259f7473c40e071b340cb2fafac1455f81e1382958324567`，与准备阶段保存结果一致。
- 本次重新执行 `git bundle verify` 通过，声明完整历史；包含 `main`、准备标签及三个旧日期检查点。
- 它可恢复准备阶段提交，不包含本轮后续未提交实现，也不能据此宣称整合版本已备份。

本次后续状态查询设置进程级 `GIT_OPTIONAL_LOCKS=0`，并以 `core.fsmonitor=false` 读取状态；没有修改 Git 配置。起点状态是带时间的采样，其他线随后按授权正常写入不代表起点审计失败，不能用本文哈希覆盖其新工作。

## 3. 本轮文件责任

### N2：唯一章节接入负责人

| 权限 | 精确路径与边界 |
|---|---|
| 本轮专门授权的共享文件 | `scripts/run/act_definition.gd`、`scripts/run/act_map_generator.gd`、`data/run/first_act.tres` |
| 条件性共享修改 | `scripts/run/run_flow_state.gd`：仅在确有必要时统一敌池资格／一次缩放的最小修改；总协调与其他线不平行改写此文件 |
| N2 可调整的已有候选交付 | `scripts/run/first_act_enemy_candidates.gd`、`data/enemies/first_act_candidates.json`；先保持 N1 面板与技能 |
| N2 新增交付 | `tests/run_first_act_integration_tests.gd`、`docs/milestones/enemy-integration-20261202.md` |
| N2 回归读取／执行 | 地图、流程、候选、第一幕既有测试；“需要运行”不自动表示获准改写这些旧测试 |
| N2 机器结果 | `.godot/milestone-20261202/enemy-integration/` |

本轮接入重斩 6～10、回生 8～12、帷幕 10～15 层 I 档普通战；频率写明为测试值，II／III 档不进入正式投放。N2 负责合法集合与袋缓存、已知地图及问号解析后普通战同池、章节缩放一次、模板不污染、确定性及父节点避重。旧精英／首领先保留。

### 总协调：UI、威胁展示与最终验收

总协调负责 `scripts/run/adventure.gd`、商店 UI（现有入口 `scripts/ui/recruitment_shop_view.gd`）、消费前威胁展示及 S／小兵边界提示。N2／C2／E2／P2 不改这些实现。额外的展示辅助脚本、场景和 UI 专项测试由总协调单一维护，最终冻结时逐项列明；G2 不因目录相同而自行扩大可写或可提交范围。

总协调负责统一入口文档、当前里程碑与验收结论。N2 的章节共享文件与总协调的 UI 文件分开拥有；若 UI 接口需要 N2 条件性文件的配合，应由当前文件负责人交付接口，不能两边同时改同一文件。

### C2／E2／P2：独占路径

| 负责人 | 本轮可写精确路径 | 机器结果目录 |
|---|---|---|
| C2 角色对策 | 新增 `scripts/analysis/character_counterplay_report.gd`、`tests/run_character_counterplay_tests.gd`（及配套 UID）、`docs/milestones/character-counterplay-20261202.md` | `.godot/milestone-20261202/character-counterplay/` |
| E2 装备对策 | 新增 `scripts/analysis/equipment_counterplay_report.gd`、`tests/run_equipment_counterplay_tests.gd`（及配套 UID）、`docs/milestones/equipment-counterplay-20261202.md` | `.godot/milestone-20261202/equipment-counterplay/` |
| P2 节奏整合 | 唯一修改 `scripts/analysis/first_act_strategy_report.gd`、`tests/run_first_act_strategy_tests.gd`（及配套 UID）；新增 `docs/milestones/pacing-integration-20261202.md`；必要时新增 `scripts/analysis/first_act_integration_report.gd` 分析脚本 | `.godot/milestone-20261202/pacing-integration/` |
| G2 版本保护 | 当前仅新增 `docs/milestones/git-integration-20261202.md`；其他源码、文档及 Git 状态只读 | 本次不生成玩法机器结果 |

C2 不修改 C1 矩阵及旧角色测试；E2 不修改 E1 大矩阵、旧分析脚本和旧装备测试。两线复用工厂、真实商店 API 与既有运行代码只读验证，区分条件试验与自然供给，不通过注入宣称真实取得。

P2 先准备统计，不重跑已经通过的 `baseline`。只有总协调通知“运行文件稳定”后，才执行同五种子三策略的 `integrated` 最终十五局、确定性重放与逐文件指纹核对；N2 文首“章节接入已稳定”是章节就绪信号，不能替代总协调对全部运行文件的稳定通知。保留 `baseline`，不得在实现进行中用过期指纹认定整合已受测。

新增 `.gd.uid` 作为脚本配套元数据单列检查，并在最终冻结清单逐项纳入；自动生成不等于缓存，也不等于可以顺带全量暂存。

## 4. 起点关键文件指纹

这些指纹用于比对变更归属与受测版本，不是后续回滚指令。新结果须记录新样本，不能拿起点内容复位其他线成果。

| 路径 | 起点 SHA-256 |
|---|---|
| `docs/current-milestone.md` | `b5e7902039ddd7aea37f2138578aa741d0c16acdf04828401d8681ca3ef03c9a` |
| `docs/milestone-parallel-plan.md` | `f44428d3943c02dfb6106330b52599b2a7b614a24eb19a6482dc6e7586adfa56` |
| `data/run/first_act.tres` | `ecf62a5a9a7c1d237e7b01c148ec43332487a8a33ae6d54bba08ad6f15538780` |
| `data/enemies/first_act_candidates.json` | `65fccecf07a01e6b45369748278f52f9d7bebebcecaee04a8e78364bc77b8056` |
| `scripts/run/act_definition.gd` | `fd70440a3c9a1a139a2365fb3402188aa9344caf4512b362537d26e22e0be8b6` |
| `scripts/run/act_map_generator.gd` | `41c3d733d8737586e62926ec83897150b965d41e805c344c4e55ff0b62338a9c` |
| `scripts/run/first_act_enemy_candidates.gd` | `d3b012198da5d890b46a02668fd6ee35489324dad20f399bf7bb2866e2801277` |
| `scripts/run/run_flow_state.gd` | `6f0802c0ed1400c34795fbe75c61b9a6a8bfb33411cf1a131dacc1d46ebe2eef` |
| `scripts/run/adventure.gd` | `89830e5e87cd752145c67b988f7d75a5016c11ed598c37d20c2447482178d31b` |
| `scripts/ui/recruitment_shop_view.gd` | `13701423ca3bdcf3dd0ef22957b1ff5903cd64b2081cc514d97d497d51c9c811` |
| `scripts/ui/run_map_view.gd` | `0ec4d6d407a3695a60dcbb39248e997269b6066ca2a32be7c74c706aa86ed982` |
| `scripts/ui/equipment_view.gd` | `35524eb3410fc44d2987d9b548a953a88802fc820866b973cb156b8143f8624b` |
| `scenes/run/adventure.tscn` | `f1cf4147b3c092ecd44bac9ad72b605b1ff91802f24bbe1853f20f894941b931` |
| `scripts/analysis/character_capability_report.gd` | `a27a69d51d6f5c380396708fc006dddbe5ce56d27a175ee3b7535f078967ec5b` |
| `tests/run_character_capability_tests.gd` | `f73f8773aa5d012f6359331aae5c36dfb75f694ba9d52e1e002a29ee85fb795d` |
| `scripts/analysis/equipment_value_report.gd` | `38609121484cea7c841419a8368f031ff4eebbd81ac388eb8f1d7af74cd6b757` |
| `tests/run_equipment_value_tests.gd` | `2aa0357f1b2688a486ed47790664e5844baa228ee771bd226b76413356f52b5c` |
| `scripts/analysis/first_act_strategy_report.gd` | `7f5e8b9085b59bf470c8508f07bd7b76e251900d5026b04cc8a65437a4474576` |
| `tests/run_first_act_strategy_tests.gd` | `f9a1ab4ebe9b7f41c06bd7bc5f592aada6c273362312c152e9baacbb60007b0e` |
| `tests/run_first_act_enemy_candidate_tests.gd` | `df165e2495e345d519c515696f9e747abdb811c9cb3769a75a38376b997e1e0d` |
| `tests/run_map_tests.gd` | `e0186a2ceb0167c1b3ba41f671841e49b16d83e24f94318fb810af8ecd74bd93` |
| `tests/run_first_act_tests.gd` | `ff9bdeb8f97a9298299004910905b607e3c8df34a48afda708c963f56d98b97f` |

## 5. 最终收口检查表

以下均为后续条件，当前不标作已完成。G2 本次不执行玩法回归，也不据准备阶段 19 套／37,610 项通过认定整合已通过。

| 项目 | 收口时必须具有的实际证据 |
|---|---|
| 最终授权与冻结 | 总协调明确阶段完成边界、稳定运行版本、逐项冻结路径，以及本地提交／标签／bundle 的授权和名称 |
| 文件归属 | 对每个脏路径标注作者与任务；新增脚本、UID、资源、测试、文档一一对应；未知或进行中路径保留在工作区，不自动纳入 |
| 共享冲突 | 检查 N2 章节文件和总协调 UI 无并行覆盖；确认 `run_flow_state.gd` 如有修改仅属于 N2 的条件性授权；检查未合并项与锁文件 |
| 实际受测版本 | 逐文件指纹对应最终冻结运行文件；若源码在验证后有变，核定受影响验证，不能把旧日志贴给新版本 |
| 投放与隐私 | 合法层区间、频率样本、袋缓存切换、区间不泄漏、父节点避重、问号同池且未揭示不泄密、预览与开战同源、缩放一次及模板不污染 |
| 角色与装备对策 | C2／E2 的真实取得条件、启动时机、预算、技能／生存收益及反例；成长与任务区分完成和完成后首次受益；条件试验不冒充自然整幕 |
| 十五局对照 | 总协调稳定通知之后的 P2 `integrated` 五种子三策略、重放及指纹；保留失败和未启动；不调整供给或策略追求全赢 |
| 回归 | 19 套已有回归及本轮必要新增集成检查，记录实际套数、检查数、退出码与错误；引用检查记录实际文件数；不预填准备阶段数字 |
| 原生验收 | 总协调记录 F5 完整流程及 1280×720／1920×1080 的消费前入口、消费、布阵、战斗与结算；未测播放秒数不推算 |
| 文档一致 | UI 文案、候选层数／频率／奖励、实际参数、结果与未完成项一致；经验机制不回流，不以子任务完成代替整体完成 |
| 精确暂存 | 收到最终授权后使用 `git add -- <逐项路径>`，核对索引集合与冻结清单完全一致，执行 `git diff --cached --check`；不使用 `git add --all` |
| 新恢复点 | 授权后提交；使用与准备标签不同、且此前不存在的整合标签与 bundle 名；不覆盖现有 `checkpoint-2026-12-02-evidence` 及已有 bundle |
| 完整备份 | 授权后以 `git bundle create <新路径> --all` 保存，`git bundle verify` 成功；核对标签指向、历史引用、文件字节数与 SHA-256 |
| 保存后的状态 | 报告实际提交、标签、bundle、验证结果，以及未纳入的剩余路径；不清理、重置、切分工作树、自动登录或推送 |

忽略规则仍包括 `.godot/`、`/android/`、插件安装包和 `/tests/.*.log`。机器报告／日志不自动强制添加到 Git；最终报告要清楚说明 Git／bundle 的已提交恢复范围。2026-12-03 总协调已明确增加独立历史机器证据 ZIP，当前仅准备有限归档清单，最终冻结后再执行，见第 9～10 节；不擅自修改忽略规则。

## 6. 本次交付结果

G2 已核对准备提交、标签、完整历史 bundle、干净起点、索引与关键文件指纹，并建立本轮责任表和最终收口检查表。本次实际写入仅为本文；没有暂存、提交、新建标签或备份，没有运行 Godot 测试、改参数、覆盖其他线内容或向其他聊天发送消息。下一次版本保存依赖总协调给出最终冻结清单与明确授权，当前不执行最终保存，也不等待全部实现结束才交付本文。

## 7. 继续指令后的增量核对

在“继续，支线也继续”的本轮指令后复核磁盘：上一次本文补丁因格式错误未落盘，因此没有把未写成文档的中间状态记为交付完成。本次续用已经核验的准备提交、标签、bundle 和起点指纹，不重复玩法矩阵。

- HEAD 仍为 `a368cd7a937fc2b05b73f9998f4ef821af325027`，索引仍为空；索引 SHA-256 仍为 `9c8c11ebdf00bc3775b71f2c46c3b114c3bbc480cdf01a43ea6cd61621f916ba`。
- 进程核对：`Get-CimInstance Win32_Process` 的命令行查询被系统拒绝访问，不能将该失败解释为“没有遗留进程”。改用 `Get-Process` 只读查看到 Godot 4.7.2 进程 PID 1964，无法由此判定其所属支线或是否运行测试。G2 本轮及上轮没有启动玩法测试，不存在本线已知测试会话需要续接；未停止、重启或重用该全局 Godot 进程，也未动其他线输出。
- 此时工作区已有 20 个进行中路径（7 个已跟踪修改、13 个未跟踪文件），与 11:35:45 的干净起点属于不同采样时刻。没有将这些路径暂存或用起点内容复位。

| 采样归属 | 此时已出现的路径 | 数量 |
|---|---|---:|
| N2 已明确路径 | `data/run/first_act.tres`、`scripts/run/act_definition.gd`、`scripts/run/act_map_generator.gd`、`tests/run_first_act_integration_tests.gd` | 4 |
| 总协调 UI／威胁职责 | `scripts/run/adventure.gd`、`scripts/ui/recruitment_shop_view.gd`；新增 `scripts/run/public_threat_info.gd`、`scripts/ui/encounter_threat_view.gd` 及两者各自 UID | 6 |
| C2 独占新交付 | `scripts/analysis/character_counterplay_report.gd`、`tests/run_character_counterplay_tests.gd` 及两者各自 UID | 4 |
| P2 独占／配套 | `scripts/analysis/first_act_integration_report.gd` 及其 UID；`scripts/analysis/first_act_strategy_report.gd.uid`、`tests/run_first_act_strategy_tests.gd.uid` | 4 |
| 启动精确清单外的共享变化 | `scripts/battle/minimal_battle.gd`、`scripts/run/encounter_definition.gd` | 2 |

上述两份共享变化先保留，不仅凭文件名判为越界或代替作者解释。其最终归属、是否属于必要展示／遭遇接口及受影响验证，须由总协调在冻结清单中明确；G2 不自行扩大 N2 的精确授权，也不覆盖总协调可能正在进行的共享接入。E2 本次采样未出现文件，不能据此判定 E2 没有进展或已经失败。

本增量采样只说明落盘与归属，不表示任何支线已验收。最终暂存仍必须以总协调后续给出的冻结清单为准。

## 8. 2026-12-03 收口准备更新（尚未冻结）

本节依据总协调 2026-12-03 的继续指令更新；第 1～7 节保留前一日审计历史。本次只读核查 Git、已有报告、日志、历史输入与目录清单，仅更新本文，不运行玩法测试、不提交、不建标签、不创建最终备份。

### 8.1 已确认的归属与 Git 保护

总协调已明确确认下列文件均由其授权修改，不属于意外改动：

- `scripts/battle/minimal_battle.gd`、`scripts/run/encounter_definition.gd`；
- `scripts/run/public_threat_info.gd`、`scripts/ui/encounter_threat_view.gd`；
- `tests/native_first_act_smoke.gd`、`tests/run_public_threat_tests.gd`。

相应 UID 归各脚本所有者。第 7 节两项“启动精确清单外共享变化”的归属已解除待确认状态；总协调负责敌阵共用构造、消费前展示与原生验收，N2 负责章节池与校准，双方不并发改写同一文件。新增 `scripts/analysis/first_act_teaching_calibration.gd`、`tests/run_first_act_teaching_calibration_tests.gd` 归 N2。其他源码继续按 C2／E2／P2 的既定路径归属。

2026-12-03 13:09:25 +08:00 采样：

| 项目 | 实际状态 |
|---|---|
| HEAD／准备标签 | 均为 `a368cd7a937fc2b05b73f9998f4ef821af325027` |
| 索引／冲突／锁 | 已暂存 0、未合并 0、顶层锁文件 0 |
| 索引 | 66,064 字节；SHA-256 仍为 `9c8c11ebdf00bc3775b71f2c46c3b114c3bbc480cdf01a43ea6cd61621f916ba` |
| 工作区 | 46 路径：16 个已跟踪修改、30 个未跟踪文件，含本文 |
| 准备 bundle | SHA-256 仍为 `b0677f9e5dc8742f259f7473c40e071b340cb2fafac1455f81e1382958324567`；沿用此前完整历史验证结果 |
| 拟用整合标签 | `checkpoint-2026-12-03-counterplay` 尚不存在 |
| 拟用整合 bundle | `D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay.bundle` 尚不存在 |

此时 46 路径可按下列职责映射；这是进行中清单，不是获准提交清单。源码及报告后续合法更新应重新采样，不能以此时哈希强制覆盖。

| 负责人 | 采样路径范围 | 数量 |
|---|---|---:|
| 总协调 | 六份已跟踪汇总文档；新接入专题及 `integration-results-20261203.md`；`adventure.gd`、商店 UI、共用敌阵构造、战斗视图、公开威胁两脚本及 UID、原生烟测、公开威胁测试及 UID | 19 |
| N2 | 第一幕资源、章节定义、地图生成、候选工厂；接入测试及 UID；新增隔离校准分析／测试；敌人接入报告 | 9 |
| C2 | 角色对策分析／测试及 UID、角色对策报告 | 5 |
| E2 | 装备对策分析／测试及 UID、装备对策报告 | 5 |
| P2 | 原策略分析／测试、两者 UID、接入报告分析及 UID、节奏报告 | 7 |
| G2 | 本文 | 1 |

### 8.2 准备、首版整合与校准版分开记录

| 阶段 | 已有证据与本次复核 | 当前边界 |
|---|---|---|
| 准备阶段 | `a368cd7`、`checkpoint-2026-12-02-evidence` 及已验证 bundle；P1 baseline 原哈希未变 | 不含正式接入及校准代码 |
| 首版正式接入 | 集中 `regression-results.json` 实际含 23 套、78,096 项，所有退出码 0，失败标记／脚本错误 0，23 份引用日志均存在；P2 `integrated.json` 哈希与交付一致 | 这些是首版证据，不自动覆盖当前校准后的运行文件 |
| 首版原生验收 | `public-threat/native.log` 为 105 项、0 失败；`native-first-act/native.log` 为 49 项、14 战、0 失败，截图文件存在 | JSON 分别为保存检查前 104／48 项；未重新执行鼠标测试，也未测正常播放秒数 |
| N2 隔离建议 | 保留的 `isolated-v1-test.log` 为 1,349 项、24 战、0 失败；完成记录标明当时 `production_changed=false` | 仅主体生命 ×1.5 的快照试验不是正式校准版整幕验收 |
| 正式校准进行中 | 总协调要求只落地正式章节回生主体生命 ×1.5，通用 N1／II 档不变；P2 后续另用 `calibrated-20261203` | 尚无最终冻结通知，最终报告、受影响回归及精确路径须继续补齐 |

P2 首版 `integrated.json` SHA-256 为 `99067a115f644ab70ff88f45eea4573007dec8940c9816905fa2b22decaa6394`。其首版 `final-audit.json` 记录当时 151 源指纹一致。G2 本次读取报告确有 151 项；与当前进行中工作区比对，已变化的是：

- `data/run/first_act.tres`；
- `scripts/run/act_definition.gd`；
- `scripts/analysis/first_act_integration_report.gd`；
- `tests/run_first_act_strategy_tests.gd`。

这些变化与正式校准及报告扩展一致，应由各线形成新报告和新指纹，不能把旧首版“151 一致”记作当前校准版通过，也不能据此回滚正在进行的工作。首版回生 0／3 启动缺口继续保留，不被 ×1.5 隔离试验或首版全通关掩盖。

### 8.3 只读核实的恢复输入与快照

E2 代码明确读取 E1 `report.json` 与 P1 `baseline.json`；P2 分析读取 baseline，并以首版 `integrated.json` 做后续对照。它们位于忽略目录，单靠 bundle 无法恢复，必须进入独立机器证据 ZIP。

| 必需历史输入 | 字节数 | 本次实际 SHA-256 |
|---|---:|---|
| `.godot/milestone-20261201/equipment/report.json` | 8,299,289 | `5ab239e56b9b9dd524c161c52aef9c3e348331d7c795a2588682d67ad566b3c0` |
| `.godot/milestone-20261201/pacing/baseline.json` | 10,122,448 | `7e7f7fa2cff692e7b49984a608673aeab7242fe2cf09ca96ef986f802611e10a` |

`.godot/milestone-20261203/precalibration/manifest.json` 及五份快照均存在；五项文件的实际长度与 SHA-256 全部匹配该清单：

| 快照文件名（均在上述 precalibration 目录） | 字节数 | 本次实际 SHA-256 |
|---|---:|---|
| `pacing-integrated.json` | 10,328,615 | `99067a115f644ab70ff88f45eea4573007dec8940c9816905fa2b22decaa6394` |
| `character-counterplay.json` | 2,948,157 | `e50bc55b50a7664243c31937519bee38dba201ede8cc245635c688c7265ddf38` |
| `equipment-counterplay.json` | 9,548,118 | `1e0ae25fdf432cf4e1c97c1f07107cdee72b7e6eb6c3706e16eaca6a1500bd16` |
| `enemy-integration.json` | 237,628 | `91bfe0207243ffe07870fc95029941f10993a699951f254171c261c8a2080bf7` |
| `regression-results.json` | 7,746 | `13c4e2216ba532116da8275e3d54e163df78aaa7be91309064fe22664e3ecf9d` |

ZIP 恢复的是历史输入、快照与验证证据；五份 JSON 快照本身不是首版 151 份源码的完整副本。可在最终源码中读取它们做历史对照，不据此承诺能精确重建未单独提交过的每一份旧源码。

## 9. 历史机器证据 ZIP：有限归档清单草案

**当前只准备清单，不创建 ZIP 或最终 bundle。** 计划使用 `D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay-evidence.zip` 作为证据包名称，最终以总协调冻结通知为准；同名产物若已存在先核对，不覆盖旧备份。Git 不强制加入 `.godot/`，也不修改忽略规则。

已从指定证据目录逐文件枚举，草案选中 **134 个现有载荷文件、97,784,243 字节**，无重复路径；这是采样大小，不是最终压缩大小，也不包含尚未完成的校准产物或 ZIP 元数据。选择依据是下列有限文件名和有限种子／策略展开，最终不得改成整目录递归打包。

| 草案分组 | 已存在文件数 | 采样字节数 |
|---|---:|---:|
| 历史必需输入 | 2 | 18,421,737 |
| C2 当前报告与日志 | 2 | 2,948,503 |
| E2 当前报告与验证 | 6 | 9,549,749 |
| N2 当前接入证据 | 13 | 252,911 |
| N2 隔离与当前校准证据 | 6 | 2,495,842 |
| P2 首版证据 | 20 | 19,627,934 |
| 集中回归的独立策略报告 | 16 | 19,593,056 |
| 首版集中回归 | 48 | 71,954 |
| 原生威胁与整幕 | 15 | 1,751,180 |
| 校准前五快照及清单 | 6 | 23,071,377 |

### 9.1 逐组允许载荷

下列 `M` 仅为文字简写，精确表示 `.godot/milestone-20261202/`。ZIP 内实际成员保留完整项目相对路径，以 `.godot/` 开头，不加绝对盘符、不剥离中间目录。

| 分组／目录 | 有限文件名或展开规则 |
|---|---|
| 历史 E1／P1 | 第 8.3 节两条精确输入路径 |
| `M/character-counterplay/` | `counterplay.json`、`tests.log` |
| `M/equipment-counterplay/` | `report.json`、`closure-audit.json`、`validation.json`、`console.log`、`engine.log`、`exit-code.txt` |
| `M/enemy-integration/` | `completion.json`、`first_act.log`、`flow.log`、`focused-final.log`、`focused-recheck.json`、`focused.log`、`integration.log`、`map-contract-recheck.log`、`map.log`、`map_contract_recheck.gd`、`references.log`、`regression-exits.json`、`report.json` |
| `M/enemy-calibration/` | `isolated-v1-report.json`、`isolated-v1-completion.json`、`isolated-v1-test.log`；当前／最终 `report.json`、`completion.json`、`test.log`，逐项标明隔离或正式阶段 |
| `M/pacing-integration/` 首版 | `integrated.json`、`integrated.log`、`integrated-engine.log`、`integrated-exit-code.txt`、首版 `final-audit.json`；以及下述 15 份 `integrated` 逐局 JSON |
| 同目录集中策略 | `coordinator-integrated.json` 及下述 15 份 `coordinator-integrated` 逐局 JSON |
| `M/coordinator/` | `regression-results.json`、`run_regression.ps1`；下述 23 个测试前缀各自的 `.log` 与 `.engine.log` |
| `M/public-threat/` | `headless.json`、`headless.log`、`native.json`、`native.log`；`shop-1280x720.png`、`shop-1920x1080.png`、`threat-1280x720.png`、`threat-1920x1080.png`、`ward-skill-detail.png` |
| `M/native-first-act/` | `report.json`、`native.log`；`opening-threat.png`、`first-formation.png`、`first-result.png`、`terminal.png` |
| 校准前快照 | `.godot/milestone-20261203/precalibration/manifest.json` 及第 8.3 节五份精确快照 |

每一策略标签的 15 份逐局名，精确展开为：

```text
<label>-act-one-<seed>-<policy>.json
label ∈ { integrated, coordinator-integrated }
seed ∈ { 0, 1, 2, 3, 4 }
policy ∈ { recruitment, equipment, public_threat }
```

集中回归 23 个前缀如下；只展开各自 `.log` 与 `.engine.log`，不自动收进目录里的后来文件：

```text
run_adventure_tests
run_amy_promotion_tests
run_battle_tests
run_character_capability_tests
run_character_counterplay_tests
run_enemy_skill_tests
run_equipment_counterplay_tests
run_equipment_tests
run_equipment_value_tests
run_extra_action_tests
run_first_act_enemy_candidate_tests
run_first_act_integration_tests
run_first_act_strategy_tests
run_first_act_tests
run_flow_tests
run_map_tests
run_numeric_baseline_tests
run_promotion_tests
run_public_threat_tests
run_recruitment_tests
run_spirit_tests
run_starter_roster_tests
run_unit_model_tests
```

### 9.2 最终冻结前必须补齐的载荷

当前 134 项草案不等于最终包。最终还需按实际落盘路径补入并逐项核对：

- P2 `calibrated-20261203` 总报告、同 15 份逐局报告、日志、引擎日志、退出码及该标签专用最终审计。若审计仍复用 `final-audit.json`，须由负责人先保留首版审计的独立路径，不能静默覆盖首版。
- 正式采用 ×1.5 后 N2 最终报告、实际参数、受影响专项／回归和完成记录；`isolated-v1-*` 保持独立，不能被标记为正式整幕结果。
- C2／E2 的最终或沿用报告及明确版本边界；其首版已保存在 precalibration。若发生新的实战或重放，使用独立输出或先由负责人保留旧版，G2 不擅自搬动其文件。
- 总协调最终校准版验证清单、集中日志，以及新增的原生检查／画面（如实际执行）。首版 23 套日志和原生截图保留原路径，不能用同名覆盖后再声称两版均已归档。
- 各报告读取或引用的其他必要本地输入，按冻结版代码和报告中的路径再次扫描；未列明的强制输入先补清单，不能仅保存消费它的代码。

排除整个 `.godot` 缓存、导入／着色器数据、插件安装包、各线 `user/Godot/app_userdata/` 自动滚动日志，以及未明确选择的失败／中间探针。本次只列出有效首版、隔离校准与恢复所需材料，不把“同目录全部文件”作为包内容。

## 10. 授权后的归档核验与恢复顺序

以下是待最终冻结后执行的标准，当前没有执行打包或写入其他文件。

1. **冻结与身份。** 总协调给出精确完成源码路径、证据载荷清单、校准版状态和可沿用的首版验证。重新核对 HEAD／索引／工作区、源指纹与所有必需输入；静态报告不变不能代替受影响运行验证。正式整合标签计划为 `checkpoint-2026-12-03-counterplay`，bundle 计划为 `D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay.bundle`。
2. **有限载荷与逐项 SHA。** 将第 9 节规则实际展开为无重复的精确路径表；校验每条均在项目根内，使用原项目相对路径。ZIP 内附独立元数据成员 `_rogtry_evidence/manifest.json`，记录格式版本、最终提交／标签、每项相对路径、阶段／责任、字节数、SHA-256 和必要输入关系；该元数据不自列自身哈希。载荷写入前后各算一次 SHA，来源变动则本次备份不能认定有效。
3. **CRC 与成员核验。** 以“不覆盖”模式创建新包；完成后只读重开，完整读取每个成员验证 ZIP CRC（例如标准 `zipfile.testzip()` 无坏成员），同时核对成员集合与冻结表完全一致，并对解压字节逐项重算 SHA-256／长度。拒绝重复成员及大小写冲突；所有载荷路径保持相对目录，不含绝对路径或 `..`。检查截图、日志和 JSON 也列入逐项清单，不能只检验 ZIP 文件外层哈希。
4. **两类备份分别验收。** bundle 用 `--all` 保存并 `git bundle verify`，核对标签最终指向；ZIP 通过 CRC、成员集合和逐项 SHA 核验。最后记录两文件各自大小与整文件 SHA-256。旧 bundle／ZIP／标签均保留，不通过删除旧备份“清出”同名目标。G2 文档和版本记录使用稳定标签与文件名，备份实测哈希在执行结果给出，避免自引用。
5. **恢复。** 从 bundle 克隆到新的恢复目录，核对标签提交，再将证据 ZIP 的载荷按原相对路径恢复到该项目根，重算 manifest 中的逐项 SHA／长度。显式确认 E1 report、P1 baseline、P2 首版／校准版、precalibration 清单与五快照均可读取。复核不覆盖当前进行中检出；如需重跑分析，另用新输出标签或先保留历史结果，不能把复跑覆写当作历史证据恢复。

本次收口准备已形成归属、阶段边界、恢复输入和有限归档清单。最终完成仍依赖总协调的冻结通知；本次没有创建 `checkpoint-2026-12-03-counterplay`、新 bundle 或证据 ZIP，没有提交进行中源码、修改忽略规则或自动推送。

## 11. 最终十五局已完成后的补充准备（2026-12-03）

本节是当前状态；第 8～9 节的 13:09 采样及 134 项清单保留历史意义，不能继续据其称 E1 原始输入完好。最终冻结仍未下达。本次只读核对并编写本文及 G2 自有[机器可读候选清单](git-evidence-candidates-20261203.json)，没有复制源码、创建 ZIP、提交或建标签。

### 11.1 已通过与失败分开保存

- P2 正式 `calibrated-20261203` 已完成：日志 **2,190 项、0 失败**，退出码 0；JSON 的 `checks=2189` 为最后保存检查之前快照，不是漏测。报告 SHA-256 为 `a9999f7d5fb75886d3ac089de51c2650078802e6e949aef42fd1e543b32aa404`，配置指纹为 `b6cf4b5c0e974e5bcf7a38cc7e1ebd937a4855068ccd48fdf97e7754dba96e2e`。
- `.godot/milestone-20261203/coordinator/regression-results.json` 实际含 **24 套，23 套通过、E2 一套失败**。失败项为 `run_equipment_counterplay_tests`，实际退出 1，516 项／165 场／4 失败，并记录空遭遇等脚本错误。该原始记录不是“24 套全通过”，后续补测必须独立存在。
- E1 原路径 `.godot/milestone-20261201/equipment/report.json` 当前 SHA-256 为 `5ee25992a584f616c4b32c2abda0d43faba8e3be642feb622e20f2f7460715dc`，不同于历史验收值 `5ab239e56b9b9dd524c161c52aef9c3e348331d7c795a2588682d67ad566b3c0`。该文件仍存在，不代表历史输入已恢复。
- 当前 E2 `report.json`／`validation.json` 已是失败后的部分输出；不能把第 8.3 节保留的旧成功快照、旧 console 日志及当前部分报告混称为最终 E2 成功交付。原 E2 成功报告仍在 precalibration 五快照之内。
- E2 正在修复输出隔离和明确历史恢复来源，不涉及生产玩法。只有其给出明确输入来源、哈希及单独补测证据后，G2 才能解除输入阻塞；不能拿新报告直接冒充原历史 SHA，也不将新当前 E1 文件当作旧样本使用。

需要原样保留的首次 final24 关键成员，已在候选 JSON 写入 `preserve_sha256`；其余本次 final24 的 24 套标准／引擎日志也逐项列入：

| 原始成员 | 字节数 | 本次 SHA-256 |
|---|---:|---|
| `.godot/milestone-20261203/coordinator/regression-results.json` | 8,713 | `ffe101f4251ca76e0860abf6149c02a0e1ca26aae7c89f27ea424b0309816b9f` |
| `.godot/milestone-20261203/coordinator/run_equipment_counterplay_tests.log` | 6,463 | `342f2021f93fabfe5b0f0c2e640b4ef80ddb725db3085e175faee0ee6564a1d6` |
| `.godot/milestone-20261203/coordinator/run_equipment_counterplay_tests.engine.log` | 6,370 | `d72e70e9befeaa3538872f0025963c3cf7368c5fb21a26a7fec2f59f1098bbea` |
| `.godot/milestone-20261203/coordinator/source-before.json` | 19,887 | `ada90bb0b566c0129028e7c4f80595b23069bf8777e4e846af44c799d301f791` |

后续补测使用新的结果文件／目录或明确的独立前缀，不覆写上表及初次失败日志。最终汇总可说明“原始 23 套通过＋已验证补测”的实际组成，不能更改初始失败事实或无证据称重新执行全 24 套。

### 11.2 两次真实 F5 烟测均保留

| 阶段 | 精确报告与日志 | 实际证据 |
|---|---|---|
| 首版真实冒险 | `.godot/milestone-20261202/native-first-act/report.json`、`native.log`，及 `opening-threat.png`、`first-formation.png`、`first-result.png`、`terminal.png` | 日志 49 项、14 场、0 失败；JSON 保存前 48 项 |
| 校准回生真实冒险 | 同目录 `act-one-2-equipment-report.json`、`calibrated-seed2.log`，以及 `act-one-2-equipment-` 前缀的 `opening-threat.png`、`first-formation.png`、`first-result.png`、`healing-activated.png`、`terminal.png` | 日志 45 项、12 场、0 失败；JSON 保存前 44 项；记录实际治疗 7,650 |

两次都是额外原生烟测，战内快速推进，不增加独立十五局样本数，也不宣称已测正常播放秒数。两分辨率公开威胁的 `public-threat/native.json`、`native.log` 和原有五张截图继续保留。

### 11.3 更新后的有限候选清单

候选清单已实际展开到 G2 自有 JSON，采样时间 **2026-12-03 15:57:35 +08:00**，共 **385 个精确路径**：234 份机器证据、151 份校准源文件原始字节候选，合计采样 **138,324,433 字节**。这不是最终包大小或验收结论；其中明确含首次失败材料、被覆盖 E1 当前报告及失败 E2 部分输出，并在 JSON 中分别标记，不能未经处理作为最终有效输入。

第 9 节 134 项基础候选之外，本次新增的有限分组为：

| 新增分组 | 精确展开数量 |
|---|---:|
| final24首次失败原始回归 | 51 |
| P2正式calibrated | 20 |
| final24独立策略报告 | 16 |
| N2正式投放定向 | 3 |
| N2正式校准 | 3 |
| 第二次原生F5烟测 | 7 |
| P2校准源原始字节候选 | 151 |

具体新增文件规则如下，全部已展开为 JSON 内逐项路径／大小／SHA，不使用目录递归打包：

- final24 原始 51 项：`.godot/milestone-20261203/coordinator/` 的 `regression-results.json`、`run_regression.ps1`、`source-before.json`；第 9 节 23 个前缀加 `run_first_act_teaching_calibration_tests`，各取 `.log` 与 `.engine.log`。
- P2 正式 20 项：`pacing-integration/calibrated-20261203.json`、同前缀 `.log`／`-engine.log`／`-exit-code.txt`／`-audit.json`，加同五种子三策略 15 份逐局 JSON；根目录沿用 `.godot/milestone-20261202/`。
- final24 独立策略 16 项：同目录 `coordinator-final-20261203.json` 及同五种子三策略 15 份逐局 JSON。
- N2 正式投放 3 项：`enemy-integration/calibrated-20261203/report.json`、`targeted.json`、`targeted.log`；正式校准 3 项：`enemy-calibration/calibrated-20261203-report.json`、`calibrated-20261203-completion.json`、`calibrated-20261203.log`。
- 第二次真实 F5 的报告、日志及五张截图，精确路径见上表与 JSON。
- P2 `calibrated` 报告的 `source_sha256` 列出的 151 条源码／资源路径，一条对应一个原始字节候选。

仍须补入的条目在 JSON 的 `pending_additions` 明列：E2 独立成功补测、输出隔离验证、已验证历史输入恢复源及哈希、最终 E2 报告和指纹，以及总协调的最终汇合记录。其实际路径由负责人落盘后再加入；当前不能以“候选路径都存在”替代这些未完成项。

### 11.4 原始源码字节与 Git 恢复配套

本次逐项读取 P2 calibrated 的 151 个 `source_sha256`，**151／151 与当前磁盘原始 SHA 相符**。尚未复制这些字节或创建最终包；候选 JSON 为每项记录 `required_source_sha256`，最终冻结后须重新逐项核对。

`git ls-files --eol` 实际显示 `data/run/first_act.tres` 为索引 LF、工作区 CRLF，属性为 `text=auto eol=lf`。因此 Git 检出的语义内容一致，不等于磁盘 raw SHA 必然相同。证据 ZIP 应对这 151 文件直接按二进制读取，成员名使用原项目相对路径，例如 `data/run/first_act.tres`、`scripts/run/act_definition.gd`，不经 `Get-Content/Set-Content`、编码转换、换行转换或 `git show` 重写。

最终 ZIP manifest 将其标为 `kind=raw_source`，记录所属报告和期望 SHA；写包前、写包后及重开包读取出的字节均须匹配对应报告和 manifest。恢复到新目录时，bundle 提供历史与引用，ZIP 的 raw source 载荷补回受测原始字节，再验证 P2 源指纹。不要在当前进行中检出直接覆盖文件；也不声称这些 calibrated 字节能替代首版 integrated 已变化的源码。

G2 仅新增候选 JSON、更新本文；HEAD 与索引保持准备检查点状态。最终目标仍为 `checkpoint-2026-12-03-counterplay` 和 `D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay.bundle`。最终提交、标签、bundle 与证据 ZIP 均等待明确冻结授权，原准备 bundle 不覆盖。

## 12. 最终冻结授权、保存范围与恢复边界

总协调已明确授权最终提交、带注释标签、完整历史 bundle 和有限证据 ZIP。冻结依据为 `.godot/milestone-20261203/coordinator/freeze-paths.json`；实际 **52 路径**，以 JSON 为准，加上获准更新的 `docs/local-version-history.md` 共 **53 路径**。本线除自有本文、候选 JSON 和版本记录外，不改冻结源文件。保存前逐项 SHA 与冻结清单一致，索引为空、无冲突，起点仍为 `a368cd7a937fc2b05b73f9998f4ef821af325027`。

### 最终有效结果

- `final-verified-results.json` 实际列出 24 套、82,194 项、0 失败，检查数求和一致，所有实际退出为 0、无脚本错误、引用日志均存在。
- 汇合方法为 22 套未受影响的初次 final24 结果，加 E1、E2 修复后的顺序补测；没有重新执行全部 24 套。初次失败的 `regression-results.json` 和全部原始日志按原 SHA 保留。
- E1 为 6,421 项／1,440 场，E2 为 589 项／219 场；有效原 E2 与重建结果的 13 条、28 对后续战斗、72,477 标量字段零差异。额外全四段比较及来源审计保留在 `equipment-counterplay-regression/closure-audit.json`。
- 引用检查 577 文件、0 错误、0 警告；P2 校准十五局 2,190 项通过。原生两分辨率与两次真实 F5 的既有证据保留，本线不重新运行玩法或原生测试。

### E1 身份更正与有效输入

**原 E1 完整字节未恢复。** 有效原 E2 的 `source_sha256` 证明其实际消费的原 E1 SHA-256 为 `0119cdc44d05c84736275f4a8b5ca2461017f4517cea3c1120ee1bae39329061`。第 8.3／11 节的 `5ab239…` 是 G2 首次磁盘采样，不能再当作有效原 E2 所消费的原件身份；此前据其路径和存在性作“历史输入”的归类在此更正。

旧 `.godot/milestone-20261201/equipment/report.json` 现存字节只作覆盖事故证据。有效原 E2 身份仍为 `precalibration/equipment-counterplay.json`，SHA-256 `1e0ae25fdf432cf4e1c97c1f07107cdee72b7e6eb6c3706e16eaca6a1500bd16`。

最终 E2 使用 `.godot/milestone-20261203/equipment-history/e1-selected-reconstructed.json`，SHA-256 `31eeff9e9baed2ce17c5acab22534fae84e107d6aed9fc073c53c355c0e1a2ab`。它从 `a368cd7` 的旧章节配置重建 **13 条／156 场条件序列**，不是完整 90 条原 E1 文件，也不声称原 SHA 等价；来源、原 SHA、脚本与配置哈希、有效 E2 范围均进入证据包。对应五项为：

```text
.godot/milestone-20261203/equipment-history/e1-selected-reconstructed.json
.godot/milestone-20261203/equipment-history/manifest.json
.godot/milestone-20261203/equipment-history/reconstruct_selected.gd
.godot/milestone-20261203/equipment-history/reconstruction-console.log
.godot/milestone-20261203/equipment-history/reconstruction-engine.log
```

另加入 E1／E2 两个独立回归目录各自的 `console.log`、`engine.log`、`exit-code.txt`、`report.json`、`validation.json`，以及 E2 的 `closure-audit.json`；加入协调目录 `final-verified-results.json` 和 `freeze-paths.json`。旧失败输出与新成功补测按阶段分开保存。

### 有限载荷与原始字节

[载荷清单](git-evidence-candidates-20261203.json)已由草案更新为 `frozen_authorized_payload`：**438 个载荷**，252 份机器证据、186 份源码原始字节，载荷共 **157,177,586 字节**。证据 ZIP 另有 `_rogtry_evidence/manifest.json` 元数据，预期合计 439 个成员。所有载荷是精确路径，不递归收进缓存、插件或其他线用户日志。

源指纹并集按最终实际报告逐项校验：协调 186／186、P2 151／151、E1 `hashes` 130／130、E2 `source_sha256` 12／12 均匹配当前原始字节，无不匹配条目被新字节冒充。报告中作为输入的 `.godot` 文件仍归机器证据；并集中的实际源码／资源为 186 份，按二进制原字节入包。原 E1 缺失身份单独记录，不能从该“当前匹配”统计中推导原件已找回。

保存使用稳定标识，正文不预填本次提交或 bundle／ZIP 的自引用哈希：

```text
commit message: Complete first-act integration and counterplay validation
tag: checkpoint-2026-12-03-counterplay
bundle: D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay.bundle
evidence ZIP: D:/CodexForGame/exports/RogTry-checkpoint-20261203-counterplay-evidence.zip
```

按冻结清单精确暂存，核对 53 路径集合及 `git diff --cached --check`，提交后建立带注释标签。bundle 以 `--all` 创建并验证。ZIP 以不覆盖模式创建，逐成员 CRC、SHA-256、字节数与有限成员集合核对，载荷源文件在写包前后保持 SHA 不变；旧标签、旧 bundle 和准备检查点均保持。执行结果给出实际提交、包大小及 SHA，若任一步未通过则不能据本段计划认定保存成功。

### 恢复验证

从新 bundle 克隆到独立新目录，核对标签提交，再按原项目相对路径恢复 ZIP 的 438 份载荷；逐项重算 SHA／长度，复核 P2 151 指纹及并集中其他报告的源引用。验证 P1 baseline、P2 首版／校准版、重建 E1、来源 manifest、有效原 E2、最终 E1／E2 报告均可读取；校准前 manifest 与五快照、初次失败日志也必须保留。

该验证只检查恢复内容与 Git／证据身份，不重跑玩法，不在当前检出覆盖文件。复跑分析时使用独立输出或新标签，不能覆盖已归档历史。打包和验证脚本及机器执行记录位于忽略目录 `.godot/milestone-20261203/g2/`，不强制加入源码或整个 `.godot`。
