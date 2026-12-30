extends VestTest

func get_suite_name() -> String:
	return "NetworkTime"

var network_time: _NetworkTime

func before_case(__):
	network_time = _NetworkTime.new()

func after_case(__):
	network_time.queue_free()	
	NetworkTimeSynchronizer.stop()
	Vest.get_tree().root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func suite() -> void:
	define("_loop()", func():
		test("should re-anchor whole clock after stall", func():
			# Given
			var reference_time := NetworkTimeSynchronizer.get_time()
			network_time._clock.set_time(reference_time - 10.)
			network_time._last_process_time = reference_time - 10.
			network_time._next_tick_time = reference_time - 10.
			network_time._was_paused = true

			# When
			network_time._loop()

			# Then
			var clock_time := network_time._clock.get_time()
			expect(absf(NetworkTimeSynchronizer.get_time() - clock_time) < 1., "Clock was left behind!")
			expect_equal(network_time._next_tick_time, clock_time)
			expect_equal(network_time.tick, network_time.seconds_to_ticks(clock_time))
		)
	)

	define("start()", func():
		test("should only finish the latest start after a restart", func():
			# Given
			var peer := ENetMultiplayerPeer.new()
			peer.create_client("127.0.0.1", 48620)
			Vest.get_tree().root.multiplayer.multiplayer_peer = peer
			Vest.get_tree().root.add_child.call_deferred(network_time)
			await network_time.ready
			var results := []
			var syncs := [0]
			var start := func(): results.append(await network_time.start())
			network_time.after_sync.connect(func(): syncs[0] += 1)
			# When
			start.call()
			network_time.stop()
			start.call()
			NetworkTimeSynchronizer.on_initial_sync.emit()
			# Then
			expect_equal(results, [ERR_ALREADY_IN_USE, OK])
			expect_equal(syncs[0], 1)
			network_time.stop()
		)
	)