# RogTry 设计专题索引

当前开发基线为扩充游戏内容，提高复杂度和随机性。[本轮内容清单](content-expansion-20261231.md)列出新增词条、遗物、支援阵型、路线与事件选择。单局内按成员及技能组合去重，明牌与问号战斗共用记录。

12 月 31 日已更新三心结算、阵型记忆、商店、锻印与技能时机。当前规则见[三幕冒险、全局难度与整备](adventure-upgrade-20261230.md)。通关可解锁至本局挑战等级加剩余心数，保留历史最高，100 级封顶。战前只展示已知敌情，首轮推演只留作旧版分析。

[三幕难度调整](difficulty-20261230.md)的 240 个开局测于全局难度、通灵敌阵和新投放接入前，不能当作当前胜率。

调整前的[队伍战力估计](independent-power-20261230.md)与[三种打法的同场对照](decision-comparison-20261230.md)仅用于追溯。原模型在新配置上低估第一幕首领难度。

旧版战前估计见[31 场首领漏报复盘](missed-boss-20261230.md)。只用已有首战重训，43 场首领失利中识别出 15 场，误报 3 场。

三幕依次为 13、12、11 关，合计 36 关。首领计入关数，幕首整备不计。各幕第 9 关仍是固定宝箱。第一幕首领起每场敌阵恰有 1 名通灵师，含问号揭晓的战斗。

三幕共用 3 颗心。战败或平局扣 1 颗心，该关通过，照常发放奖励。余心大于零时继续前进，含首领战和跨幕。最后一颗心耗尽时先结算本关奖励，再结束本局。即使是最终首领也判本局失败，不解锁难度。新开局恢复 3 颗。

改版前的战前判断与成长收益见[四部分数值模型](four-models-20261230.md)。路线、重打和首领增益对照见[三颗心下的换人换位实测](party-strength-20261230.md)。两者共用 240 个独立开局，177 次通关。[三心前的 80 组开局](strength-model-20261230.md)只供历史对照。

更新于 2026-12-31。旧版对照见[队伍联动与同局对照](team-links-20261230.md)、[后两幕布阵与首领压力](late-acts-20261230.md)。另有[传令与蓄势试玩](opening-play-20261230.md)。正式冒险有 17 个角色、34 条晋升路线、44 件遗物。现有装备中使用 6 件散件与 21 件成装。

- [头两站补给与后续掉落](opening-rewards-20261230.md)、[合成图谱与锻造交互](recipe-interface-20261230.md)、[九种锻印与连续出手](imprint-synergy-20261230.md)。
- [视频时间点与机核文章](opening-references-20261230.md)、[敌方号令与轮换](formation-counterplay-20261230.md)、[三幕工坊初版](expedition-workshop-20261230.md)、[当前里程碑](current-milestone.md)。

日常先读 [记忆库](memory/README.md) 和 [当前状态](memory/current-state.md)，再按任务查下表。每次开发简述必须追加到月志。

| 主题 | 文档 |
|---|---|
| 现行界面 | [行军册美术与操作](../art/ui/journal/README.md)、[布阵设计与离线预览](../art/ui/formation-journal/README.md) |
| 当前交付 | [里程碑](current-milestone.md)、[支线](milestone-parallel-plan.md)、[概览](project-overview.md) |
| 反馈待办 | [试玩反馈](playtest-feedback-20261208.md)、[数值风险](current-numeric-gaps.md) |
| 角色招募 | [角色库](starter-roster.md)、[晋升](roster-promotions-implementation.md)、[购买](character-purchase-implementation.md)、[艾米](amy-promotions.md) |
| 装备遗物 | [装备](equipment-implementation.md)、[遗物](relics.md)、[构筑遗物](build-relics-20261214.md) |
| 章节事件 | [第一幕](first-act-content.md)、[第二幕](second-act-content.md)、[第三幕](third-act-content.md)、[选择事件](choice-events.md)、[后幕事件](chapter-choice-events-20261211.md) |
| 新增角色 | [缄言使／护航员与4路线](response-characters-20261221.md) |
| 整备选择 | [2事件与配装对照](supply-choices-20261218.md) |
| 新普通战 | [交付](next-milestone-ordinary-20261215.md)、[第二幕](second-act-ordinary-20261217.md)、[第三幕](third-act-ordinary-20261217.md) |
| 精英首领 | [精英扩充](next-milestone-elites-20261214.md)、[首领扩充](chapter-enemy-expansion-20261211.md)、[本场BUFF](encounter-buffs.md) |
| 角色敌人美术 | [奶蛙参考与生成规范](naiwa-art-direction-20261222.md)／[17职业图册](../art/concepts/naiwa/index.html)／[头像评估与试改](naiwa-portrait-review-20261223.md)／[六名最新修订](../art/concepts/naiwa/identity-refinements.html)（母版v2与修订已认可并接入，12月29日行军册沿用职业形象） |
| UI视觉标准 | [认可组件库／布阵效果图](../art/ui/approved-paper-ui/README.md)、[固定提示词](../art/ui/approved-paper-ui/prompts.md)／[切图与游戏接入](paper-ui-integration-20261225.md)（2026-12-25定版并完成布阵接入，待试玩） |
| 交互 | [商店、配装及晋升试版](market-ui-20261226.md)、[地图](map-interaction-20261216.md)、[布阵](formation-interaction-20261216.md)、[出战准备UI方向修正](prebattle-ui-direction-20261223.md) |
| 战斗 | [三幕敌阵与难度试调](enemy-lineup-20261227.md)、[最小战斗](minimal-battle-implementation.md)、[敌人技能](enemy-skill-implementation.md)、[速度与HTK](combat-readability-and-htk.md) |
| 环境 | [运行与开发](../README.md#开发方向与运行) |

已确认需求、当前实现、建议和历史证据须区分；旧样本不覆盖新版体验。完整旧索引保留于 [历史全文](history-readme-20261218.md)，不默认加载。

- [其他界面轻纸艺切图接入（2026-12-25）](other-paper-ui-integration-20261225.md)：地图、商店、背包、遗物、事件与奖励弹窗的正式接入与验证。
- [战斗表现录像对照（2026-12-27）](battle-review-20261227.html) · 13段原片定位与展示建议。[战斗播放试版与实机画面](battle-stage-20261227.md)已接入，待试玩。
