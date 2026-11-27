extends SceneTree


func _init() -> void:
	var bt := AnimationNodeBlendTree.new()
	print("nodes ", bt.get_node_list())
	bt.add_node(&"a", AnimationNodeAnimation.new())
	print("connect output")
	bt.connect_node(&"output", 0, &"a")
	print("done")
	var r := CharacterRig.new()
	root.add_child.call_deferred(r)
	await process_frame
	await process_frame
	for i in 30:
		await process_frame
	print("hand_r ", r.hand_r.global_position, " hand_l ", r.hand_l.global_position)
	var sk := r.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var names := []
	for i in sk.get_bone_count():
		names.append(sk.get_bone_name(i))
	print(names)
	var tr := r.find_children("*", "AnimationTree", true, false)[0] as AnimationTree
	print("tree active ", tr.active, " root ", tr.root_node, " lib ", tr.get_animation_list().slice(0, 5), " hand pose ", sk.get_bone_global_pose(sk.find_bone("RightHand")).origin, " base ", tr.get(&"parameters/base/current_state"))
	r.move_speed = 3.0
	for i in 30:
		await process_frame
	print("walk hand_r ", r.hand_r.global_position)
	r.play(&"punch", 0.6)
	for i in 15:
		await process_frame
	print("punch hand_r ", r.hand_r.global_position)
	quit()
