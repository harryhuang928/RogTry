# 轻纸艺 UI · 游戏资源

2026-12-29　当前运行版见[行军册](../journal/README.md)。用户已初步认可新版布阵方向，本文保留此前认可记录及原始素材。

2026-12-25完成首轮切图与接入。风格依据：[认可组件与布阵图](../approved-paper-ui/README.md)。

## 资源

2026-12-29 品质显示使用 [quality_frame.gd](../../../scripts/ui/quality_frame.gd) 绘制自适应边框和星饰。灰绿、蓝紫、玫红、金色主色依次为 `#92B398`、`#9288FF`、`#EB508F`、`#F6C357`。角色用本局阶级，装备和遗物用各自定义的品质，未增设 S 级道具。

- [金色卷叶角饰](quality/gold_corner.svg) 为 112 × 112 的原创矢量图，参考用户提供的金框效果，四角镜像复用。小尺寸装备格省略复杂装饰。
- [开锁](quality/lock_open.svg)、[闭锁](quality/lock_closed.svg) 和 [刷新](quality/refresh.svg) 为 48 × 48 的原创透明矢量图。图标由按钮着色，锁定态同时切换锁梁形状与底色。
- 图标和角饰均由项目代码和 SVG 制作，不依赖外部图库。运行时使用 Godot 导入的纹理，交互区域由原生控件决定。

- button_normal / button_hover / button_pressed.png：三态空白主按钮，156×41 RGBA；禁用使用透明度，焦点独立描边。
- panel_light / panel_dark.png：暖白／深炭九宫格底板，约348×177 RGBA。
- slot_normal / slot_selected.png：阵位底板及选中状态，126×127 RGBA。
- equipment_slot.png、nameplate.png：小尺寸装备格与姓名底板，约32×32 RGBA。
- woodland.png：1672×941林地背景。
- item_C01 / C02 / C03 / C04 / C06.png：由认可样稿提取的5个现有装备小图标。其余43件已补齐64×64透明PNG。见[全部48件预览](equipment-source/preview.png)。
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
- 地图／商店／背包等页面已于后续同日接入新切片，见下方补充素材；导出验收待办。未进行人工鼠标手感验收或整局数值评价；不以自动战果宣称体验达标。

## 其他界面补充素材

2026-12-25新增[地图／商店／背包／奖励切图 v1](other-screens-v1/README.md)：15张透明PNG、7个九宫格资源及引擎预览。已接入地图、商店、背包、遗物、事件和奖励／详情弹窗；见目录内实际运行截图。

## 2026-12-25 装备图标补齐

equipment-source/ 保留内置 imagegen 生成的 0～2 号透明原稿与同名提示词，.gdignore 排除导入。按 data/equipment/catalog.json 顺序跳过原有五件，逐行从左到右切分为 16、16、11 件，最后一格星星未使用。四列等宽，行边界分别为 [0,315,628,939,1254]、[0,306,608,909,1230]、[0,362,711,1086]。清除透明度低于 0.12 的杂点，按可见区域居中留边，Lanczos 缩至 64×64。预览按完整目录顺序排列。

Paper.equipment_icon 按编号读取 item_<ID>.png，装备格与布阵共用。缺图时保留名称缩写。tests/run_equipment_icons_tests.gd 核对全目录两处控件的纹理路径。首批五件仍带原底色，新增图标使用透明底，小尺寸实机效果待试玩。

## 2026-12-26 紧凑布局试版

[出战准备](compact-20261226/preview-1280.png) · [调整布阵](compact-20261226/editor-1280.png) · [敌阵详情](compact-20261226/enemy-1280.png)。以上为固定样例的 Godot 实渲，同目录有 1920 版本。前文首版截图留作对照。

本版沿用轻纸艺。出战准备左右各约320宽九宫格，中间显示速度、先手与本场强化，长内容可滚动。调整布阵左侧约430宽九宫格，右侧5列头像，可搜索、过滤，拖动已上阵角色时右侧临时显示下阵区。头像保留三装备槽，格位和出手信息可悬停查看。开战后恢复原有战斗布局。待实际试玩评价。
