extends SceneTree
## Inventory and recipe invariants. Active combat effects are exercised by run_expedition_tests.
const Patterns := preload("res://scripts/skills/workshop_patterns.gd")
const Guide := preload("res://scripts/ui/recipe_guide.gd")
const OWNERS := {1:{},2:{}}
var failures := 0

func _initialize() -> void:
	_recipes()
	_rejections()
	_sale()
	print("BOOT_RECIPES: %d failures" % failures)
	quit(1 if failures > 0 else 0)

func _check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	push_error(message)

func _recipes() -> void:
	var bag := EquipmentInventory.new()
	var glove: EquipmentDefinition = bag.catalog["C07"]
	_check(glove.stats.size()==1 and glove.stats.crit==10 and glove.entry_morale()==20,"Gloves grant only 10% crit and 20 starting morale")
	var seen := {}
	for i in Patterns.PARTS.size():
		for j in range(i,Patterns.PARTS.size()):
			var a: String = Patterns.PARTS[i]
			var b: String = Patterns.PARTS[j]
			var id := EquipmentInventory.recipe(a,b)
			_check(not seen.has(id) and Patterns.GEAR.has(id) and EquipmentInventory.recipe(b,a)==id,"Unique symmetric recipe "+a+" + "+b)
			seen[id] = true
			_check(Guide.components(id)==[a,b],"Reverse lookup "+id)
			var one := bag.acquire(a)
			var two := bag.acquire(b)
			var product := bag.combine(one,two,bag.revision)
			_check(product>0 and bag.instances[product].definition==id,"Craft "+id)
			var definition: EquipmentDefinition = bag.catalog[id]
			var is_boot := b=="C12"
			_check(("额外出手" in definition.description)==is_boot,"Extra actions belong to boots "+id)
			if is_boot:
				_check(id=="B%02d" % (i+1) and not definition.shop_allowed,"Boot is a crafted product "+id)
	_check(seen.size()==21 and bag.instances.size()==21,"Six ingredients make 21 distinct products")

func _rejections() -> void:
	var bag := EquipmentInventory.new()
	var first := bag.acquire("B01")
	var copy := bag.acquire("B01")
	var sword := bag.acquire("C01")
	var shoe := bag.acquire("C12")
	_check(bag.move(first,1,0,OWNERS,bag.revision,true),"Equip first product")
	_check(not bag.move(copy,1,1,OWNERS,bag.revision,true),"Cannot equip a second copy from the bag")
	_check(bag.move(copy,2,0,OWNERS,bag.revision,true),"Same product on different heroes is legal")
	_check(bag.move(sword,1,1,OWNERS,bag.revision,true),"Equip a sword")
	_check(bag.move(shoe,2,1,OWNERS,bag.revision,true),"Equip a boot component")
	var before := bag.snapshot()
	var rev := bag.revision
	_check(not bag.move(copy,1,2,OWNERS,rev),"Direct transfer cannot duplicate")
	_check(not bag.move(copy,1,1,OWNERS,rev,true,sword),"Replacement cannot leave a second product")
	for slot in [0,1,2]:
		_check(not bag.conflict_for_move(shoe,1,slot,true).is_empty(),"Show why automatic fusion was rejected")
		_check(bag.move_plan(shoe,1,slot,OWNERS,rev,true).is_empty(),"Do not preview a forbidden product")
		_check(not bag.move(shoe,1,slot,OWNERS,rev,true),"Implicit and explicit fusion both reject duplicates")
	_check(bag.snapshot()==before and bag.revision==rev,"Rejected operations lose no materials or progress")
	_check(bag.move(copy,1,0,OWNERS,rev,true,first) and bag.instances[first].owner==-1,"Replacing the only copy leaves exactly one worn")
	_check(bag.move(copy,-1,-1,OWNERS,bag.revision),"Unequip")
	_check(bag.move(shoe,1,1,OWNERS,bag.revision,true,sword),"Fusion works once the duplicate has been removed")
	_check(bag.instances[bag.at(1,1)].definition=="B01","The equipped product matches its preview")

func _sale() -> void:
	var bag := EquipmentInventory.new()
	var growth := bag.acquire("G01")
	var quest := bag.acquire("T01")
	var keep := bag.acquire("R06")
	_check(bag.move(growth,1,0,OWNERS,bag.revision) and bag.move(quest,1,2,OWNERS,bag.revision),"Wear growth and quest equipment")
	_check(bag.move(keep,2,0,OWNERS,bag.revision),"Wear unrelated gear")
	bag.instances[growth].layers = 4
	bag.instances[quest].progress = 2
	var rev := bag.revision
	bag.release_owner(1)
	_check(bag.revision==rev+1 and bag.at(2,0)==keep,"Sale changes only its owner's equipment in one revision")
	_check(bag.instances[growth].owner==-1 and bag.instances[growth].slot==-1 and bag.instances[growth].layers==4,"Growth retained")
	_check(bag.instances[quest].owner==-1 and bag.instances[quest].slot==-1 and bag.instances[quest].progress==2,"Quest progress retained")
	_check(not bag.move(growth,2,1,OWNERS,rev),"A stale drag from before the sale cannot commit")
