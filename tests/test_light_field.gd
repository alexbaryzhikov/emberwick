extends RefCounted

func test_modes(t) -> void:
	var f := LightField.new()
	t.eq(f.contains(Vector3.ZERO), false, "no light")
	f.radius = 4.0
	t.eq(f.contains(Vector3(4, 0, 0)), true, "edge")
	t.eq(f.contains(Vector3(4.1, 0, 0)), false, "outside")
	t.eq(f.exists(LightField.Mode.PAST_ONLY, Vector3.ZERO), true, "past, lit")
	t.eq(f.exists(LightField.Mode.PRESENT_ONLY, Vector3.ZERO), false, "present, lit")
	t.eq(f.exists(LightField.Mode.PRESENT_ONLY, Vector3(9, 0, 0)), true, "present, dark")
	t.eq(f.exists(LightField.Mode.BOTH, Vector3(9, 0, 0)), true, "both")

func test_bridge_needs_the_pillar(t) -> void:
	var f := LightField.new()
	f.radius = 4.0
	var lit := func(lantern: Vector3) -> Array:
		f.position = lantern
		return [0.75, 2.25, 3.75, 5.25].map(func(z): return f.contains(Vector3(1, 0, z)))
	t.eq(lit.call(Vector3(1, 0, 0)), [true, true, true, false], "near bank")
	t.eq(lit.call(Vector3(1, 0, 6)), [false, true, true, true], "far bank")
	t.eq(lit.call(Vector3(0, 0, 3)), [true, true, true, true], "pillar")
	t.eq(f.contains(Vector3(1, 0, 6.8)), true, "pillar also lights the gate")
