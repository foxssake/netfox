extends VestTest

func get_suite_name() -> String:
	return "NetworkIdentityServer"

var command_server: TestingCommandServer
var identity_server: _NetworkIdentityServer

var node: Node
var orphan_node: Node

func before_case(__):
	# Makes sure local peer is 1, otherwise identifiers get random local IDs
	Vest.get_tree().root.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

	command_server = TestingCommandServer.new()
	identity_server = _NetworkIdentityServer.new(command_server)

	node = Node.new()
	node.name = "Identified Node"

	orphan_node = Node.new()

	Vest.get_tree().root.add_child.call_deferred(node)
	Vest.get_tree().root.add_child.call_deferred(command_server)
	Vest.get_tree().root.add_child.call_deferred(identity_server)

	await node.ready
	await command_server.ready
	await identity_server.ready

func after_case(__):
	identity_server.queue_free()
	command_server.queue_free()
	node.queue_free()
	orphan_node.queue_free()

func suite() -> void:
	define("register_node()", func():
		test("should register", func():
			# Register node
			identity_server.register_node(node)

			# Assert for identifier
			var identifier := identity_server._get_identifier_of(node)
			expect_not_null(identifier)
			expect_equal(identifier.get_full_name(), "/root/Identified Node")
		)

		test("should fail on node node in tree", func():
			# Register node
			identity_server.register_node(orphan_node)

			# Assert for identifier
			var identifier := identity_server._get_identifier_of(orphan_node)
			expect_null(identifier)
		)
	)

	define("deregister_node()", func():
		test("should remove known", func():
			# Register node
			identity_server.register_node(node)
			expect_not_null(identity_server._get_identifier_of(node))

			# Deregister
			identity_server.deregister_node(node)
			expect_null(identity_server._get_identifier_of(node))
		)

		test("should do nothing on unknown", func():
			identity_server.deregister_node(orphan_node)
			expect_null(identity_server._get_identifier_of(orphan_node))
		)
	)

	define("flush_queue()", func():
		test("should send ids", func():
			# Register node
			identity_server.register_node(node)

			var identifier := identity_server._get_identifier_of(node)
			var full_name := identifier.get_full_name()

			# Try and resolve some unknown identities
			identity_server._resolve_reference(2, identifier.reference_for(2))
			identity_server._resolve_reference(3, identifier.reference_for(3))

			# Flush queue
			identity_server.flush_queue()

			# Check commands sent
			expect_equal(command_server.commands_sent.size(), 2)
			for i in command_server.commands_sent.size():
				var command := command_server.commands_sent[i]

				expect_equal(command[0], 0)							# Command id
				expect_equal(command[2], 2 + i)						# Peer
				expect_equal(command[3], MultiplayerPeer.TRANSFER_MODE_RELIABLE)
		)
	)

	define("_resolve_reference()", func():
		test("should return by id", func():
			# Register node
			identity_server.register_node(node)
			var identifier := identity_server._get_identifier_of(node)

			# Resolve
			var reference := _NetworkIdentityReference.of_id(identifier.get_local_id())
			expect_equal(identity_server._resolve_reference(1, reference), identifier)
		)

		test("should return by name", func():
			# Register node
			identity_server.register_node(node)
			var identifier := identity_server._get_identifier_of(node)

			# Resolve
			var reference := _NetworkIdentityReference.of_full_name(identifier.get_full_name())
			expect_equal(identity_server._resolve_reference(1, reference), identifier)
		)

		test("should return null on unknown", func():
			var reference := _NetworkIdentityReference.of_full_name("Unknown Node")
			expect_null(identity_server._resolve_reference(1, reference))
		)
	)


	define("re-created node", func():
		test("should keep the id sent to a peer", func():
			var id := send_id(2)
			var recreated := recreate_node()
			identity_server.register_node(recreated)
			var identifier := identity_server._get_identifier_of(recreated)
			expect_equal(identifier.get_local_id(), id)
			expect_equal(identity_server._resolve_reference(2, _NetworkIdentityReference.of_id(id)), identifier)
		)
		test("should get a new id once the peer left", func():
			var id := send_id(2)
			identity_server.erase_peer(2)
			var recreated := recreate_node()
			identity_server.register_node(recreated)
			expect_not_equal(identity_server._get_identifier_of(recreated).get_local_id(), id)
		)
		test("should stay known when the old node deregisters later", func():
			var id := send_id(2)
			var old := node
			var recreated := recreate_node(false)
			identity_server.register_node(recreated)
			identity_server.deregister_node(old)
			old.free()
			var identifier := identity_server._get_identifier_of(recreated)
			expect_equal(identity_server._get_identifier_by_name(recreated.get_path()), identifier)
			expect_equal(identity_server._get_identifier_by_local_id(id), identifier)
		)
	)
	define("reset()", func():
		test("should forget peer ids and keep nodes", func():
			identity_server.register_node(node)
			var identifier := identity_server._get_identifier_of(node)
			identifier.set_id_for(1, 4)
			identity_server.queue_identifier_for(node, 1)
			identity_server.reset()
			identity_server.flush_queue()
			expect_equal(identity_server._get_identifier_of(node), identifier)
			expect_not(identifier.has_id_for(1))
			expect_empty(command_server.commands_sent)
		)
		test("should run on NetworkTime.stop()", func():
			NetworkIdentityServer.register_node(node)
			var identifier := NetworkIdentityServer._get_identifier_of(node)
			identifier.set_id_for(1, 4)
			NetworkTime.stop()
			expect_not(identifier.has_id_for(1))
			NetworkIdentityServer.deregister_node(node)
		)
	)

# Register `node` and send its ID to `peer`
func send_id(peer: int) -> int:
	# Use a unique name, so the path stays the same when the node is re-created
	node.name = "Node %d" % node.get_instance_id()
	identity_server.register_node(node)
	identity_server.queue_identifier_for(node, peer)
	identity_server.flush_queue()
	return identity_server._get_identifier_of(node).get_local_id()
# Put a new node in the place of `node`, under the same path
func recreate_node(free_old: bool = true) -> Node:
	var recreated := Node.new()
	recreated.name = node.name
	var parent := node.get_parent()
	parent.remove_child(node)
	if free_old:
		identity_server.deregister_node(node)
		node.free()
	parent.add_child(recreated)
	node = recreated
	return recreated