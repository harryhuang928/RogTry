extends SceneTree

const ROSTER := preload("res://data/characters/starter_roster.tres")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func show_card(shop: RecruitmentShop, index: int, grade: int) -> void:
	for card: Dictionary in shop.stock:
		if int(card.index) == index and int(card.grade) == grade:
			shop.offers = [card.duplicate(true), {}, {}, {}, {}]
			shop.offers[0].route = "A"
			shop.locked.clear()
			shop.revision += 1
			return

func run() -> void:
	var shop := RecruitmentShop.new()
	shop.initialize(ROSTER, RunRandom.create_rng("chapter-supply", &"test", &"recruitment"), null, 0)
	shop.open_shop(true)
	check(shop.offers.all(func(card: Dictionary) -> bool: return card.grade == 0), "All five opening offers are C")
	var stock := shop.stock.duplicate(true)
	shop.gold = 10000 # Transaction fixture only, not an adventure or economy evaluation.
	for iteration in range(8):
		check(shop.refresh(shop.revision), "C-only refresh succeeds")
		check(shop.offers.all(func(card: Dictionary) -> bool: return card.grade == 0), "Refresh never leaks B/A")
	check(stock == shop.stock, "Hidden B/A cards stay in finite stock")
	show_card(shop, 0, 1)
	var money := shop.gold
	check(shop.quote(0).is_empty() and not shop.buy(0, shop.revision), "Forged locked-tier offer rejected by purchase")
	check(shop.gold == money and shop.stock == stock, "Rejected purchase has no asset effects")
	show_card(shop, 0, 0)
	check(shop.buy(0, shop.revision), "First C recruited")
	show_card(shop, 0, 0)
	check(shop.buy(0, shop.revision, &"A") and shop.owned[0].grade == 1, "C+C yields B before B direct supply opens")
	shop.refresh(shop.revision)
	shop.toggle_lock(0, shop.revision)
	var locked_card := shop.offers[0].duplicate(true)
	shop.close_shop()
	var rng_state := shop._rng.state
	stock = shop.stock.duplicate(true)
	var old_revision := shop.revision
	shop.unlock_offer_grade(1)
	check(shop._rng.state == rng_state and shop.stock == stock, "Unlock consumes neither RNG nor cards")
	check(shop.revision > old_revision and shop.offers[0] == locked_card, "Unlock invalidates stale quotes and preserves reserved card")
	shop.open_shop()
	check(shop.offers[0] == locked_card and 0 in shop.locked, "Cross-act lock keeps same physical C card")
	check(shop.offers.all(func(card: Dictionary) -> bool: return card.is_empty() or card.grade <= 1), "Second act excludes A")
	show_card(shop, 0, 1)
	check(shop.buy(0, shop.revision) and shop.owned[0].grade == 2, "Second-act B merges into A")
	shop.unlock_offer_grade(2)
	show_card(shop, 0, 2)
	check(shop.buy(0, shop.revision) and shop.owned[0].grade == 3, "Third-act A merges into S")
	check(shop.event_recruit_candidates().all(func(card: Dictionary) -> bool: return card.grade == 0), "Event recruits remain C")
	var exhausted := RecruitmentShop.new()
	exhausted.initialize(ROSTER, RunRandom.create_rng("exhausted", &"test", &"shop"), null, 0)
	exhausted.stock = exhausted.stock.filter(func(card: Dictionary) -> bool: return card.grade > 0)
	exhausted.open_shop()
	check(exhausted.offers.all(func(card: Dictionary) -> bool: return card.is_empty()) and not exhausted.has_refresh_candidates(), "Exhausted C stock does not leak hidden grades")
	exhausted.unlock_offer_grade(1)
	check(exhausted.has_refresh_candidates() and exhausted.refresh(exhausted.revision), "Next chapter unlocks preserved B stock")
	check(exhausted.offers.all(func(card: Dictionary) -> bool: return card.is_empty() or card.grade == 1) and exhausted.offers.any(func(card: Dictionary) -> bool: return not card.is_empty()), "Unlocked stock draws B only")
	print("CHAPTER_SUPPLY_TESTS: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
