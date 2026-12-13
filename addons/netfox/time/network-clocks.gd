extends Object
class_name NetworkClocks

# @private class

class SystemClock:
	var offset: float = 0.

	# High resolution and never jumps, unlike the system time
	func get_raw_time() -> float:
		return Time.get_ticks_usec() / 1000000.0

	func get_time() -> float:
		return get_raw_time() + offset

	func adjust(p_offset: float) -> void:
		offset += p_offset

	func set_time(p_time: float) -> void:
		offset = p_time - get_raw_time()

class SteppingClock:
	var time: float = 0.

	func get_time() -> float:
		return time

	func adjust(p_offset: float) -> void:
		time += p_offset

	func set_time(p_time: float) -> void:
		time = p_time

	# Advances by the given frame time, times the clock stretch
	func advance(p_seconds: float, p_multiplier: float = 1.) -> void:
		time += p_seconds * p_multiplier
