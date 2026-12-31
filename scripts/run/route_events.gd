extends RefCounted
## Each chapter has its own set of dilemmas. Random outcomes are fixed on entry.
const RELICS := preload("res://scripts/relics/relic_catalog.gd")
const DATA := {
	&"road_mill": [1, "倒转的水车", "溪水逆着山坡往上跑。磨坊主指着水底，那里还卡着上周的工钱。",
		["拧紧轮轴", "gold", 17], ["潜入水底", "risk", 55, 35, 2], ["拆下轴钉", "part", "C01"]],
	&"road_courier": [1, "雨燕邮局", "一只湿透的雨燕叼着急信。前哨愿意为平安抵达的消息付双份邮费。",
		["送到村口", "gold", 14], ["直送前哨", "win", 33], ["收下雨靴", "part", "C12"]],
	&"road_porcelain": [1, "裂口瓷器铺", "店主拿出一只修补过的小匣子。夹层里露出半枚旧印。",
		["整理货架", "gold", 16], ["买下夹层", "relic", "common", 13], ["挑一只新匣", "box", 1, 2]],
	&"road_dew": [1, "露珠集市", "荷叶上滚着亮晶晶的水珠。摊主按你队伍的人数收货。",
		["合力采露", "party", 5, 4], ["留下露瓶", "part", "C07"], ["承包整池", "risk", 40, 49, 6]],
	&"road_rook": [1, "迷路的黑车", "岔路口的棋子挡住去路。替它找回敌方的旗手，或带走一件护具。",
		["取走护具", "part", "C03"], ["沿路探查", "gold", 18], ["追踪旗手", "elite", 46]],
	&"road_pond": [1, "许愿池底", "井壁刻着两行字。捞一枚就走，或投下十枚再许愿。",
		["捡起零钱", "gold", 15], ["投入十枚", "risk", 45, 56, 3, 10], ["赎回旧物", "relic", "rare", 28]],
	&"road_barge": [1, "最后一趟渡船", "船上只剩一处空位。接下整段护航，船主就把封存的货箱交给你。",
		["撑篙过河", "gold", 19], ["卸下货箱", "box", 1, 0], ["护航到幕末", "boss", 43]],
	&"road_almanac": [1, "蛙历的缺页", "抄书匠在寻找失散的藏品。他愿意按随队遗物的数量结算稿费。",
		["誊写图鉴", "collection", 9, 6], ["取走墨石", "part", "C02"], ["认购抄本", "relic", "common", 9]],
	&"road_beacon": [2, "三色烽火", "信号塔只能再亮一次。蓝火召来补给车，红火则将赏金送往前线。",
		["点蓝火", "box", 1, 0], ["点红火", "win", 44], ["拆取火油", "gold", 22]],
	&"road_mint": [2, "月光铸局", "铸币工把整袋钱压在秤上。现场兑付按本金计息，试铸则要自担损耗。",
		["验资取息", "savings", 13, 4], ["试铸新币", "risk", 50, 69, 5, 12], ["收下铸模", "relic", "rare", 22]],
	&"road_lantern": [2, "漂灯阵", "纸灯在暗渠里打转。每捞起一盏，都能看见一张走失者的脸。",
		["分头搜寻", "party", 6, 3], ["借灯追猎", "elite", 58], ["换取灯芯", "part", "C14"]],
	&"road_caravan": [2, "无主的驼队", "领头的骆驼在两只箱子间徘徊。一只装着成套货物，另一只没写货单。",
		["押回驿站", "gold", 24], ["买断两箱", "box", 2, 23], ["认领封箱", "relic", "rare", 25]],
	&"road_echo": [2, "回声矿道", "岩壁将脚步声放大了三倍。安静开采能拿到现钱，深入矿道则要赌一赌。",
		["浅层开采", "gold", 23], ["深入矿道", "risk", 35, 65, 4], ["买矿工遗珍", "relic", "epic", 46]],
	&"road_tower": [2, "风向标的约定", "守塔人只想知道城外是否安全。他把报酬拆成短程和长程两份。",
		["先报平安", "gold", 20], ["递交战报", "win", 41], ["送往关隘", "boss", 54]],
	&"road_apothecary": [2, "灯下问诊", "老药师愿意按受伤的次数贴补路费，或拿药柜里的货物抵账。",
		["领取慰问金", "hearts", 16, 12], ["搬走药箱", "box", 1, 0], ["收购秘方", "relic", "common", 8]],
	&"road_sealhouse": [2, "过期当票", "掌柜肯收下当票，若能出示其他藏品，还会再加一笔鉴定费。",
		["协助鉴定", "collection", 6, 6], ["赎回当物", "relic", "rare", 20], ["转卖当票", "risk", 65, 38, 5]],
	&"road_drum": [3, "断鼓关", "破鼓里传来微弱的应答。城头还在等一支队伍冲破包围。",
		["接应突围", "win", 51], ["深入敌营", "elite", 72], ["带走军饷", "gold", 26]],
	&"road_glass": [3, "镜中军械库", "镜中的武器会在天亮时消失。唯有封在箱里的东西可以带走。",
		["封存一箱", "box", 1, 0], ["封存两箱", "box", 2, 17], ["取走镜心", "relic", "epic", 40]],
	&"road_stars": [3, "坠星的轨迹", "一颗流星落在城外。看守人愿意给现金，也愿意让你自己去找。",
		["卖掉方位", "gold", 28], ["循光寻找", "risk", 45, 71, 2], ["换取星图", "relic", "rare", 18]],
	&"road_courtyard": [3, "失落的庭院", "庭院里的小门会随遗物发亮。集齐的藏品越多，开出的赏钱也越多。",
		["开启小门", "collection", 8, 6], ["翻找花圃", "part", "C07"], ["开启内庭", "relic", "epic", 42]],
	&"road_ferry": [3, "逆流摆渡", "水势凶猛。渡工给伤员留了路费，也在招募敢去对岸的护卫。",
		["领取路费", "hearts", 18, 15], ["掩护渡船", "win", 48], ["购入船具", "box", 2, 21]],
	&"road_archive": [3, "失火的藏书阁", "火正往楼上烧。独自抄近道找珍本，或让所有人抢救散页。",
		["抢救散页", "party", 7, 4], ["直奔顶楼", "risk", 40, 79, 0], ["买下珍本", "relic", "epic", 38]],
	&"road_sundial": [3, "日晷银行", "银行将在日落前关门。账房接受存款凭证，也受理最后一次竞拍。",
		["核算利息", "savings", 18, 5], ["竞拍藏品", "relic", "rare", 16], ["竞拍武备", "box", 2, 18]],
	&"road_watch": [3, "守夜人的晚餐", "最后一锅热汤端上了桌。守夜人把自己的盔甲放在空椅上，等你给出答复。",
		["守住下一战", "win", 53], ["接过护具", "part", "C03"], ["分享晚餐", "hearts", 20, 12]],
}


static func for_act(act_id: StringName) -> Array[NeutralEventDefinition]:
	var chapter := [&"first_act", &"second_act", &"third_act"].find(act_id) + 1
	var result: Array[NeutralEventDefinition] = []
	for id: StringName in DATA:
		var entry: Array = DATA[id]
		if entry[0] != chapter: continue
		var event := NeutralEventDefinition.new()
		event.id = id
		event.display_name = entry[1]
		event.description = entry[2]
		event.choice_kind = &"journey"
		result.append(event)
	return result


static func prepare(id: StringName, flow: RefCounted, rng: RandomNumberGenerator, offers: RefCounted) -> void:
	for option: Array in DATA[id].slice(3):
		var title: String = option[0]
		var key := StringName("choice_%d" % offers.proposals.size())
		var deal := {"id":key, "title":title, "kind":&"expedition", "cost":0, "gain":0}
		match option[1]:
			"gold":
				offers.add_gold(key, title, option[2])
				continue
			"part":
				offers.add_equipment(key, title, option[2], 0, flow)
				continue
			"box":
				deal.cost = option[3]
				deal.parts = option[2]
				deal.description = "获得 %d 个散件装备箱，可在备战席中自选。" % option[2]
			"relic":
				var pool := RELICS.run_ids().filter(func(item: StringName) -> bool:
					return item not in flow.relic_ids and RELICS.quality_of(item) == StringName(option[2]))
				if pool.is_empty(): continue
				var relic: StringName = pool[rng.randi_range(0, pool.size() - 1)]
				deal.cost = option[3]
				deal.kind = &"cache"
				deal.new_relic = relic
				deal.description = RELICS.name_of(relic) + " · " + RELICS.description_of(relic)
			"risk":
				deal.cost = option[5] if option.size() > 5 else 0
				deal.draw = option[3] if rng.randi_range(1, 100) <= int(option[2]) else option[4]
				deal.description = "%d%% 获得 %d 金币，否则获得 %d 金币。" % [option[2], option[3], option[4]]
			"win", "elite", "boss":
				if option[1] == "elite" and not flow.workshop.can_reach_elite(flow): continue
				var terms := {"win":"下一场战斗获胜", "elite":"本幕下次通过精英关", "boss":"通过本幕首领关"}
				deal.contract = option[1]
				deal.payment = option[2]
				deal.description = "%s时额外获得 %d 金币。未达成则无报酬。" % [terms[option[1]], option[2]]
			_:
				var count := 0
				var label := ""
				match option[1]:
					"party":
						count = mini(flow.shop.owned.size(), 5)
						label = "已招募角色数，最多计 5 人"
					"collection":
						count = mini(flow.relic_ids.size(), 6)
						label = "持有遗物数，最多计 6 件"
					"hearts":
						count = flow.MAX_HEARTS - flow.hearts
						label = "损失的爱心数"
					"savings":
						count = mini(5, floori(flow.shop.gold / 20.0))
						label = "每满 20 金币，最多计 5 份"
				deal.gain = int(option[2]) + int(option[3]) * count
				deal.description = "%s。基础 %d 金币，另加 %d × %d 金币。" % [label, option[2], count, option[3]]
		offers.proposals.append(deal)
	if offers.proposals.size() < 2:
		offers.add_gold(&"salvage", "回收余料", 15)
