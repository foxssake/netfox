extends VestTest
func get_suite_name() -> String:
	return "NetworkTimeSynchronizerRestart"
var synchronizer: _NetworkTimeSynchronizer
var command_server: TestingCommandServer
func before_case(__):
	# Only clients sample the host's clock
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", 48621)
	Vest.get_tree().root.multiplayer.multiplayer_peer = peer
	command_server = TestingCommandServer.new()
	synchronizer = _NetworkTimeSynchronizer.new()
	Vest.get_tree().root.add_child.call_deferred(command_server)
	Vest.get_tree().root.add_child.call_deferred(synchronizer)
	await command_server.ready
	await synchronizer.ready
	var command := command_server.register_command(func(__, ___): pass)
	synchronizer._cmd_ping = command
	synchronizer._cmd_req_time = command
func after_case(__):
	synchronizer.stop()
	synchronizer.queue_free()
	command_server.queue_free()
	Vest.get_tree().root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
func suite() -> void:
	test("should keep a single sample loop after a restart", func():
		synchronizer.start()
		receive_timestamp()
		synchronizer.stop()
		synchronizer.start()
		receive_timestamp()
		await expect_single_loop()
	)
	test("should keep a single sample loop after two timestamps", func():
		synchronizer.start()
		synchronizer.stop()
		synchronizer.start()
		receive_timestamp()
		receive_timestamp()
		await expect_single_loop()
	)
func receive_timestamp() -> void:
	synchronizer._handle_set_timestamp(1, var_to_bytes(1.))
func expect_single_loop() -> void:
	command_server.commands_sent.clear()
	await Vest.sleep(synchronizer.sync_interval * 1.5)
	expect_equal(command_server.commands_sent.size(), 1)