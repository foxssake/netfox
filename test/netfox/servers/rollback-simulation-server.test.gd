extends VestTest

func get_suite_name() -> String:
	return "RollbackSimulationServer"

var testing_servers: TestingServers
var simulation_server: RollbackSimulationServer

func before_case(__):
	# Makes sure local peer is 1, otherwise identifiers get random local IDs
	Vest.get_tree().root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

	testing_servers = await TestingServers.create()
	simulation_server = testing_servers.simulation_server()

func after_case(__):
	testing_servers.queue_free()

func suite() -> void:
	define("is_predicting()", func():
		test("should predict non-owned node", func():
			var state_node := await get_node()
			var input_node := await get_node()
			var input_snapshot := _Snapshot.of(1, [[input_node, "name", "Input"]], [])

			state_node.set_multiplayer_authority(2)
			simulation_server.register_rollback_input_for(state_node, input_node)

			expect(simulation_server._is_predicting(input_snapshot, state_node))
		)

		test("should predict owned node without input", func():
			var input_snapshot := _Snapshot.new(0)
			var state_node := await get_node()
			var input_node := await get_node()

			simulation_server.register_rollback_input_for(state_node, input_node)

			expect(simulation_server._is_predicting(input_snapshot, state_node))
		)

		test("should predict non-owned inputless", func():
			var input_snapshot := _Snapshot.new(0)
			var state_node := await get_node()

			state_node.set_multiplayer_authority(2)

			expect(simulation_server._is_predicting(input_snapshot, state_node))
		)

		test("should not predict owned inputless", func():
			var input_snapshot := _Snapshot.new(0)
			var state_node := await get_node()

			expect_not(simulation_server._is_predicting(input_snapshot, state_node))
		)

		test("should not predict owned with input", func():
			var state_node := await get_node()
			var input_node := await get_node()
			var input_snapshot := _Snapshot.of(1, [[input_node, "name", "Input"]], [input_node])

			simulation_server.register_rollback_input_for(state_node, input_node)

			expect_not(simulation_server._is_predicting(input_snapshot, state_node))
		)
	)

	define("get_nodes_to_simulate()", func():
		test("should not simulate without input", func():
			var node := await get_rewindable_node()
			var input_node := await get_node()

			simulation_server.register(node._rollback_tick)
			simulation_server.register_rollback_input_for(node, input_node)

			var snapshot := _Snapshot.new(1)

			expect_empty(simulation_server._get_nodes_to_simulate(snapshot, 1))
		)

		test("should simulate with input", func():
			var node := await get_rewindable_node()
			var input_node := await get_node()

			simulation_server.register(node._rollback_tick)
			simulation_server.register_rollback_input_for(node, input_node)

			var snapshot := _Snapshot.new(1)
			snapshot.set_property(input_node, "editor_description", "Test input node")
			snapshot.set_auth(input_node, true)

			expect_equal(simulation_server._get_nodes_to_simulate(snapshot, 1), [node])
		)

		test("should simulate mutated", func():
			var node := await get_rewindable_node()
			var input_node := await get_node()

			simulation_server.register(node._rollback_tick)
			simulation_server.register_rollback_input_for(node, input_node)

			var snapshot := _Snapshot.new(1)
			NetworkRollback.mutate(node)

			expect_equal(simulation_server._get_nodes_to_simulate(snapshot, 1), [node])
		)
	)

	define("simulate() without input snapshot", func():
		test("should simulate node that takes no input", func():
			var node := await get_rewindable_node()
			simulation_server.register(node._rollback_tick)
			simulation_server.simulate(0.1, 1)
			expect_equal(node.ticks, [1])
		)
		test("should simulate node with prediction enabled", func():
			var node := await get_rewindable_node()
			var input_node := await get_node()
			simulation_server.register(node._rollback_tick)
			simulation_server.register_rollback_input_for(node, input_node)
			simulation_server.set_prediction_enabled_for(node, true)
			simulation_server.simulate(0.1, 1)
			expect_equal(node.ticks, [1])
		)
		test("should not simulate node that takes input", func():
			var node := await get_rewindable_node()
			var input_node := await get_node()
			simulation_server.register(node._rollback_tick)
			simulation_server.register_rollback_input_for(node, input_node)
			simulation_server.simulate(0.1, 1)
			expect_empty(node.ticks)
		)
	)

	define("simulate() with a node leaving mid-tick", func():
		for free_node in [false, true]:
			test("should simulate the rest after %s" % ("free()" if free_node else "remove_child()"), func():
				var nodes := [] as Array[RewindableNode]
				for i in 3:
					var node := await get_rewindable_node()
					node.tree_exiting.connect(simulation_server.deregister_node.bind(node))
					simulation_server.register(node._rollback_tick)
					nodes.append(node)
				var leaving := nodes[1]
				nodes[0].on_tick = func():
					leaving.get_parent().remove_child(leaving)
					if free_node:
						leaving.free()
				simulation_server.simulate(0.1, 1)
				expect_equal(nodes[0].ticks, [1])
				expect_equal(nodes[2].ticks, [1])
				if not free_node:
					expect_empty(leaving.ticks)
					leaving.free()
			)
	)

	define("reset()", func():
		test("should forget simulated ticks", func():
			var node := await get_node()
			simulation_server._set_tick_simulated_for(node, 8)
			expect_not(simulation_server._is_tick_fresh_for(node, 8))

			simulation_server.reset()

			expect(simulation_server._is_tick_fresh_for(node, 8))
		)
	)

class RewindableNode extends Node:
	var ticks := []
	var on_tick := func(): pass

	func _rollback_tick(_dt, t, _if) -> void:
		ticks.append(t)
		on_tick.call()

	func _to_vest():
		return "RewindableNode#" + str(get_instance_id())

func get_node() -> Node:
	var node := Node.new()

	Vest.get_tree().root.add_child.call_deferred(node)
	await node.ready

	return node

func get_rewindable_node() -> RewindableNode:
	var node := RewindableNode.new()

	Vest.get_tree().root.add_child.call_deferred(node)
	await node.ready

	return node
