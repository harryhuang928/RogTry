# 轻纸艺 UI · 游戏资源

2026-12-25完成首轮切图与接入。风格依据：[认可组件与布阵图](../approved-paper-ui/README.md)。

## 资源

- button_normal / button_hover / button_pressed.png：三态空白主按钮，156×41 RGBA；禁用使用透明度，焦点独立描边。
- panel_light / panel_dark.png：暖白／深炭九宫格底板，约348×177 RGBA。
- slot_normal / slot_selected.png：阵位底板及选中状态，126×127 RGBA。
- equipment_slot.png、nameplate.png：小尺寸装备格与姓名底板，约32×32 RGBA。
- woodland.png：1672×941林地背景。
- item_C01 / C02 / C03 / C04 / C06.png：由认可样稿提取的5个现有装备小图标。其他装备暂显示实际名称前两字，悬停／点击查看完整名称与当前效果；没有伪造独立图标。
- [切片坐标与规格](slices.json)、[生成来源](provenance.json)。原始合成素材 source-sheet.png 保留追溯，运行时只加载切片。
- [实际布阵截图](runtime-formation-1280.png)、[实际双方预览截图](runtime-prebattle-1280.png)：Godot D3D12渲染，固定测试阵容，并非自然试玩存档。

生成底图仍含底色，因此切片时按测量轮廓规范透明边角，再缩至组件密度。面板／按钮采用 StyleBoxTexture 九宫格边距；未把整屏图作为可点击背景。文字、数值、选中和装备信息均由游戏绘制。

## 接入

F5正式冒险进入战斗关卡：双方预览 → 调整布阵 → 完成布阵 → 双方预览 → 开始战斗。独立战斗场景共用同一实现。

角色复用现有17职业认可版本，阵位展示半身，角色库使用锁骨以上 AtlasTexture 区域；不修改原图，也不随装备改变职业外形。游戏里的真实格位方向和2／4／5／6／8开放规则保持；四角明确封闭，区别于概念图中的示意加号。

实现：scripts/ui/paper_ui.gd、portrait_card.gd、battle_slot.gd、formation_interaction.gd；scripts/battle/minimal_battle.gd消费。tools/slice_paper_ui.gd为离线切片工具，可用Godot --headless --script重新生成切片；切片后须编辑器重新导入。工具不在游戏运行时调用。

## 验证与边界

- UI专项、原生Control输入链布阵专项、正式冒险集成回归通过；D3D12实际渲染核查1280×720和1920×1080的预览、布阵、角色／装备弹窗、战斗和结果。
- 装备槽读取真实owner／slot并显示现有效果；换位携带装备，点击装备不触发角色拖动或资料。
- 地图／商店／背包等页面已于后续同日接入新切片，见下方补充素材；其余43枚装备插画与导出验收仍未包含。未进行人工鼠标手感验收或整局数值评价；不以自动战果宣称体验达标。

## 其他界面补充素材

2026-12-25新增[地图／商店／背包／奖励切图 v1](other-screens-v1/README.md)：15张透明PNG、7个九宫格资源及引擎预览。已接入地图、商店、背包、遗物、事件和奖励／详情弹窗；见目录内实际运行截图。
