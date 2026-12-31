extends "res://tools/clips/clip_base.gd"
func run() -> void:
	await tick(5)
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	await setup("fire", Vector3(100, 30, -60), PI, 0.0)
	free_camera(Vector3(80, 40, -130), Vector3(113, 10, -85), 60)
	await tick(3)
	await shot(out + "/probe_dune_n.png")
	free_camera(Vector3(150, 30, -70), Vector3(112, 9, -92), 60)
	await tick(3)
	await shot(out + "/probe_dune_e.png")
	free_camera(Vector3(0, 220, 1), Vector3(0, 0, 0), 75)
	await tick(3)
	await shot(out + "/probe_top.png")
	finish()
