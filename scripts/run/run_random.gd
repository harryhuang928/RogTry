class_name RunRandom
extends RefCounted

const VERSION := "run_flow_v1"


static func create_rng(seed_text: String, act_id: StringName, stream: StringName, node_id: StringName = &"") -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = derive_seed(seed_text, act_id, stream, node_id)
	return rng


static func derive_seed(seed_text: String, act_id: StringName, stream: StringName, node_id: StringName = &"") -> int:
	var payload := "%s\n%s\n%s\n%s\n%s" % [VERSION, seed_text, act_id, stream, node_id]
	var digest := payload.sha256_buffer()
	# PackedByteArray.decode_s64 uses little-endian two's-complement.
	return digest.decode_s64(0)


static func valid_token(value: String) -> bool:
	return not value.is_empty() and not value.contains("\n") and not value.contains("\r")


static func shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var item: Variant = values[index]
		values[index] = values[other]
		values[other] = item
