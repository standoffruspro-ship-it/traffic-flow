extends Node3D

const ROAD_LENGTH := 240.0
const TRAFFIC_COUNT := 16
const LANES := [-5.4, -1.8, 1.8, 5.4]

var car: Node3D
var camera: Camera3D
var speed_kmh := 0.0
var camera_inside := false
var traffic: Array[Node3D] = []
var left_pressed := false
var right_pressed := false
var gas_pressed := false
var brake_pressed := false
var speed_label: Label
var gear_label: Label
var steering_visual := 0.0
var wheel_nodes: Array[MeshInstance3D] = []
var road_material: StandardMaterial3D
var sun: DirectionalLight3D
var rain: GPUParticles3D
var weather_mode := 0
var day_clock := 0.0
var steering_wheel: MeshInstance3D
var gauge_speed_label: Label3D
var weather_button: Button
var world_env: Environment

func _ready() -> void:
    randomize()
    _build_world()
    _build_car()
    _build_traffic()
    _build_hud()
    _build_weather_effects()

func _physics_process(delta: float) -> void:
    var left := left_pressed or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
    var right := right_pressed or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
    var gas := gas_pressed or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var brake := brake_pressed or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)

    # Simplified road-car response: stronger pull at low speed, gradual drag when coasting.
    if brake:
        speed_kmh = maxf(0.0, speed_kmh - 145.0 * delta)
    elif gas:
        var acceleration := lerpf(31.0, 13.0, clampf(speed_kmh / 170.0, 0.0, 1.0))
        speed_kmh = move_toward(speed_kmh, 170.0, acceleration * delta)
    else:
        speed_kmh = move_toward(speed_kmh, 0.0, 3.2 * delta)

    var steer_input := float(right) - float(left)
    steering_visual = move_toward(steering_visual, steer_input, 3.8 * delta)
    var steering_effect := steering_visual * lerpf(2.2, 5.2, clampf(speed_kmh / 150.0, 0.0, 1.0))
    car.position.x = clampf(car.position.x + steering_effect * delta, -6.1, 6.1)
    car.rotation_degrees.z = -steering_visual * clampf(speed_kmh / 95.0, 0.0, 1.0) * 4.0
    if steering_wheel != null:
        steering_wheel.rotation.z = -steering_visual * 0.58
    if gauge_speed_label != null:
        gauge_speed_label.text = str(int(speed_kmh)) + " km/h"

    var wheel_spin := deg_to_rad(speed_kmh / 3.6 / 0.36) * delta
    for wheel in wheel_nodes:
        wheel.rotate_x(wheel_spin)

    day_clock += delta * 0.012
    sun.rotation_degrees = Vector3(-28.0 - sin(day_clock) * 38.0, -25.0, 0.0)
    if rain != null:
        rain.global_position = car.global_position + Vector3(0.0, 7.0, -12.0)

    var travel := speed_kmh / 3.6 * delta
    for vehicle in traffic:
        vehicle.position.z += travel * 0.85
        if vehicle.position.z > 18.0:
            vehicle.position.z = -ROAD_LENGTH * randf_range(0.55, 0.98)
            vehicle.position.x = LANES[randi_range(0, LANES.size() - 1)]

    speed_label.text = "%03d km/h" % int(speed_kmh)
    gear_label.text = "D" if speed_kmh < 125.0 else "S"
    camera.position = Vector3(0.0, 1.58 if camera_inside else 4.2, 0.45 if camera_inside else 8.5)
    camera.rotation_degrees = Vector3(-2.0 if camera_inside else -12.0, 0.0, 0.0)

func _build_world() -> void:
    sun = DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-42, -25, 0)
    sun.light_energy = 1.25
    sun.shadow_enabled = true
    add_child(sun)

    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    world_env = env
    env.background_mode = Environment.BG_SKY
    env.sky = Sky.new()
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env_node.environment = env
    add_child(env_node)

    # Mobile-friendly atmosphere and color grading.
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.18, 0.34, 0.52)
    sky_material.sky_horizon_color = Color(0.68, 0.76, 0.82)
    sky_material.ground_bottom_color = Color(0.12, 0.16, 0.13)
    sky_material.ground_horizon_color = Color(0.48, 0.54, 0.52)
    env.sky.sky_material = sky_material
    env.ambient_light_energy = 0.72
    env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
    env.adjustment_enabled = true
    env.adjustment_brightness = 1.03
    env.adjustment_contrast = 1.08
    env.adjustment_saturation = 1.12
    env.glow_enabled = true
    env.glow_intensity = 0.35
    env.glow_strength = 0.55
    env.glow_bloom = 0.08

    road_material = StandardMaterial3D.new()
    road_material.albedo_color = Color(0.105, 0.115, 0.125)
    road_material.roughness = 0.82
    road_material.metallic = 0.04
    var road := MeshInstance3D.new()
    var road_mesh := BoxMesh.new()
    road_mesh.size = Vector3(15, 0.2, ROAD_LENGTH)
    road.mesh = road_mesh
    road.position = Vector3(0, -0.15, -100)
    road.material_override = road_material
    add_child(road)
    _box("Left shoulder", Vector3(1.0, 0.12, ROAD_LENGTH), Vector3(-8.0, -0.12, -100), Color(0.25, 0.26, 0.27))
    _box("Right shoulder", Vector3(1.0, 0.12, ROAD_LENGTH), Vector3(8.0, -0.12, -100), Color(0.25, 0.26, 0.27))

    # Broad terrain gives the highway a believable setting beyond the shoulders.
    _box("Roadside terrain", Vector3(220, 0.45, ROAD_LENGTH + 30.0), Vector3(0, -0.48, -100), Color(0.16, 0.22, 0.16))
    _build_environment_details()

    # Bright edge lines and lane separators.
    for edge_x in [-7.05, 7.05]:
        _box("Road edge line", Vector3(0.10, 0.035, ROAD_LENGTH), Vector3(edge_x, -0.015, -100), Color(0.82, 0.84, 0.81))

    for x in [-3.6, 0.0, 3.6]:
        for z in range(-220, 20, 12):
            _box("Lane marking", Vector3(0.12, 0.025, 5.5), Vector3(x, -0.025, z), Color(0.88, 0.89, 0.86))

    for x in [-7.55, 7.55]:
        _box("Guardrail", Vector3(0.16, 0.75, ROAD_LENGTH), Vector3(x, 0.38, -100), Color(0.42, 0.45, 0.48))
        for z in range(-220, 20, 12):
            _box("Guardrail post", Vector3(0.2, 0.9, 0.2), Vector3(x, 0.35, z), Color(0.32, 0.35, 0.38))


func _build_environment_details() -> void:
    # Low-cost roadside trees and distant terrain silhouettes.
    for i in range(34):
        var side := -1.0 if i % 2 == 0 else 1.0
        var z := -220.0 + float(i) * 7.0 + randf_range(-2.0, 2.0)
        var x := side * randf_range(13.0, 25.0)
        var scale_factor := randf_range(0.8, 1.45)

        var trunk := MeshInstance3D.new()
        var trunk_mesh := CylinderMesh.new()
        trunk_mesh.top_radius = 0.12 * scale_factor
        trunk_mesh.bottom_radius = 0.2 * scale_factor
        trunk_mesh.height = 1.8 * scale_factor
        trunk.mesh = trunk_mesh
        trunk.position = Vector3(x, 0.55 * scale_factor, z)
        var trunk_mat := StandardMaterial3D.new()
        trunk_mat.albedo_color = Color(0.20, 0.13, 0.085)
        trunk_mat.roughness = 0.96
        trunk.material_override = trunk_mat
        add_child(trunk)

        var crown := MeshInstance3D.new()
        var crown_mesh := SphereMesh.new()
        crown_mesh.radius = 1.05 * scale_factor
        crown_mesh.height = 2.1 * scale_factor
        crown.mesh = crown_mesh
        crown.position = Vector3(x, 1.9 * scale_factor, z)
        var crown_mat := StandardMaterial3D.new()
        crown_mat.albedo_color = Color(0.12 + randf() * 0.06, 0.24 + randf() * 0.08, 0.13)
        crown_mat.roughness = 0.95
        crown.material_override = crown_mat
        add_child(crown)

    # Soft hills at the horizon break up the flat background without costly terrain meshes.
    for i in range(10):
        var hill := MeshInstance3D.new()
        var hill_mesh := SphereMesh.new()
        hill_mesh.radius = randf_range(12.0, 22.0)
        hill_mesh.height = randf_range(10.0, 19.0)
        hill.mesh = hill_mesh
        var side := -1.0 if i % 2 == 0 else 1.0
        hill.position = Vector3(side * randf_range(42.0, 95.0), -1.0, -170.0 - float(i) * 9.0)
        var hill_mat := StandardMaterial3D.new()
        hill_mat.albedo_color = Color(0.19, 0.27, 0.20)
        hill_mat.roughness = 1.0
        hill.material_override = hill_mat
        add_child(hill)

func _build_car() -> void:
    car = Node3D.new()
    car.name = "Audi_A6_C6_Prototype"
    add_child(car)

    _add_vehicle_body(car, Color(0.12, 0.17, 0.22), true)
    _add_box_to(car, Vector3(1.72, 0.55, 1.15), Vector3(0, 1.13, -1.55), Color(0.13, 0.17, 0.2))
    _add_box_to(car, Vector3(1.62, 0.58, 1.65), Vector3(0, 1.42, 0.18), Color(0.045, 0.075, 0.095))
    _add_box_to(car, Vector3(1.72, 0.5, 1.05), Vector3(0, 1.1, 1.65), Color(0.12, 0.16, 0.2))
    _add_box_to(car, Vector3(1.5, 0.035, 0.06), Vector3(0, 0.98, -2.31), Color(0.55, 0.58, 0.62))
    _add_box_to(car, Vector3(1.5, 0.035, 0.06), Vector3(0, 0.98, 2.31), Color(0.65, 0.035, 0.025))
    _add_emissive_box(car, Vector3(0.38, 0.16, 0.035), Vector3(-0.55, 1.0, -2.33), Color(0.72, 0.86, 1.0), 1.8)
    _add_emissive_box(car, Vector3(0.38, 0.16, 0.035), Vector3(0.55, 1.0, -2.33), Color(0.72, 0.86, 1.0), 1.8)
    _build_exterior_details()
    _build_headlight_beams()
    _add_wheels(car, 1.9, 4.6, 0.95)
    _build_interior()

    camera = Camera3D.new()
    camera.current = true
    camera.fov = 72.0
    camera.near = 0.08
    camera.far = 320.0
    car.add_child(camera)



func _build_exterior_details() -> void:
    # Front grille and chrome surround.
    _add_box_to(car, Vector3(0.82, 0.42, 0.055), Vector3(0.0, 0.79, -2.36), Color(0.025, 0.03, 0.035))
    _add_box_to(car, Vector3(0.88, 0.48, 0.035), Vector3(0.0, 0.79, -2.39), Color(0.48, 0.51, 0.55))
    _add_box_to(car, Vector3(0.78, 0.37, 0.045), Vector3(0.0, 0.79, -2.415), Color(0.018, 0.022, 0.028))
    for bar_y in [0.66, 0.75, 0.84, 0.93]:
        _add_box_to(car, Vector3(0.72, 0.018, 0.012), Vector3(0.0, bar_y, -2.445), Color(0.52, 0.55, 0.58))
    # Audi-style four-ring emblem approximation.
    for ring_x in [-0.105, -0.035, 0.035, 0.105]:
        var emblem := MeshInstance3D.new()
        var emblem_mesh := TorusMesh.new()
        emblem_mesh.inner_radius = 0.025
        emblem_mesh.outer_radius = 0.034
        emblem_mesh.rings = 8
        emblem_mesh.ring_segments = 16
        emblem.mesh = emblem_mesh
        emblem.position = Vector3(ring_x, 1.02, -2.405)
        var chrome := StandardMaterial3D.new()
        chrome.albedo_color = Color(0.72, 0.75, 0.78)
        chrome.metallic = 0.85
        chrome.roughness = 0.22
        emblem.material_override = chrome
        car.add_child(emblem)

    # Headlight lenses, side mirrors and door handles.
    for side in [-1.0, 1.0]:
        _add_box_to(car, Vector3(0.42, 0.13, 0.045), Vector3(side * 0.62, 1.02, -2.34), Color(0.72, 0.83, 0.92))
        _add_box_to(car, Vector3(0.23, 0.16, 0.28), Vector3(side * 1.0, 1.45, -0.78), Color(0.055, 0.065, 0.075))
        _add_box_to(car, Vector3(0.18, 0.035, 0.035), Vector3(side * 0.96, 1.04, -0.25), Color(0.65, 0.67, 0.68))
        _add_box_to(car, Vector3(0.18, 0.035, 0.035), Vector3(side * 0.96, 1.04, 0.72), Color(0.65, 0.67, 0.68))
        _add_box_to(car, Vector3(0.08, 0.08, 0.04), Vector3(side * 0.97, 0.93, 2.22), Color(0.7, 0.035, 0.025))

    # Lower front air intake and rear exhaust finishers.
    _add_box_to(car, Vector3(1.05, 0.16, 0.055), Vector3(0.0, 0.48, -2.34), Color(0.018, 0.022, 0.026))
    for exhaust_x in [-0.58, 0.58]:
        var exhaust := MeshInstance3D.new()
        var exhaust_mesh := CylinderMesh.new()
        exhaust_mesh.top_radius = 0.075
        exhaust_mesh.bottom_radius = 0.075
        exhaust_mesh.height = 0.09
        exhaust.mesh = exhaust_mesh
        exhaust.rotation_degrees.x = 90.0
        exhaust.position = Vector3(exhaust_x, 0.48, 2.34)
        var exhaust_mat := StandardMaterial3D.new()
        exhaust_mat.albedo_color = Color(0.5, 0.53, 0.56)
        exhaust_mat.metallic = 0.9
        exhaust_mat.roughness = 0.25
        exhaust.material_override = exhaust_mat
        car.add_child(exhaust)

func _build_headlight_beams() -> void:
    # Forward low beams; shadows stay disabled for mobile performance.
    for side in [-1.0, 1.0]:
        var beam := SpotLight3D.new()
        beam.name = "LowBeam_%s" % str(side)
        beam.position = Vector3(side * 0.58, 0.98, -2.22)
        beam.rotation_degrees = Vector3(-2.0, 0.0, 0.0)
        beam.light_color = Color(0.78, 0.86, 1.0)
        beam.light_energy = 2.8
        beam.spot_range = 42.0
        beam.spot_angle = 31.0
        beam.spot_attenuation = 1.25
        beam.shadow_enabled = false
        car.add_child(beam)
        _add_emissive_box(car, Vector3(0.34, 0.14, 0.045), Vector3(side * 0.62, 1.0, 2.34), Color(1.0, 0.018, 0.012), 2.2)
func _build_interior() -> void:
    # Dashboard and center console, placed inside the cabin for the cockpit camera.
    _add_box_to(car, Vector3(1.62, 0.28, 0.62), Vector3(0.0, 1.28, -0.82), Color(0.035, 0.042, 0.05))
    _add_box_to(car, Vector3(0.48, 0.42, 0.58), Vector3(0.0, 1.02, -0.18), Color(0.055, 0.06, 0.065))
    _add_box_to(car, Vector3(0.34, 0.22, 0.035), Vector3(0.0, 1.34, -1.14), Color(0.012, 0.018, 0.022))
    _add_box_to(car, Vector3(0.38, 0.035, 0.28), Vector3(0.0, 0.82, 0.28), Color(0.07, 0.075, 0.08))

    # Driver and passenger seats.
    for seat_x in [-0.57, 0.57]:
        _add_box_to(car, Vector3(0.62, 0.82, 0.62), Vector3(seat_x, 1.0, 0.88), Color(0.045, 0.052, 0.06))
        _add_box_to(car, Vector3(0.62, 0.38, 0.2), Vector3(seat_x, 1.48, 1.05), Color(0.055, 0.062, 0.07))

    # Steering wheel: a dark ring with a metallic center and three spokes.
    steering_wheel = MeshInstance3D.new()
    var steering_ring := steering_wheel
    var ring_mesh := TorusMesh.new()
    ring_mesh.inner_radius = 0.145
    ring_mesh.outer_radius = 0.19
    ring_mesh.rings = 12
    ring_mesh.ring_segments = 24
    steering_ring.mesh = ring_mesh
    steering_ring.position = Vector3(-0.55, 1.34, -0.48)
    var wheel_mat := StandardMaterial3D.new()
    wheel_mat.albedo_color = Color(0.018, 0.022, 0.027)
    wheel_mat.roughness = 0.72
    steering_ring.material_override = wheel_mat
    car.add_child(steering_ring)

    _add_box_to(car, Vector3(0.045, 0.28, 0.045), Vector3(-0.55, 1.34, -0.48), Color(0.025, 0.03, 0.035))
    _add_box_to(car, Vector3(0.28, 0.045, 0.045), Vector3(-0.55, 1.34, -0.48), Color(0.025, 0.03, 0.035))
    _add_box_to(car, Vector3(0.12, 0.12, 0.055), Vector3(-0.55, 1.34, -0.48), Color(0.42, 0.44, 0.47))
    _add_box_to(car, Vector3(0.42, 0.22, 0.035), Vector3(-0.55, 1.47, -0.88), Color(0.008, 0.014, 0.018))
    _add_box_to(car, Vector3(0.36, 0.035, 0.03), Vector3(0.0, 1.1, -0.48), Color(0.28, 0.3, 0.32))

    # Illuminated instrument cluster with two circular dials.
    for gauge_x in [-0.48, 0.02]:
        var gauge_ring := MeshInstance3D.new()
        var gauge_mesh := TorusMesh.new()
        gauge_mesh.inner_radius = 0.105
        gauge_mesh.outer_radius = 0.125
        gauge_mesh.rings = 10
        gauge_mesh.ring_segments = 24
        gauge_ring.mesh = gauge_mesh
        gauge_ring.position = Vector3(gauge_x, 1.48, -0.91)
        var rim_mat := StandardMaterial3D.new()
        rim_mat.albedo_color = Color(0.52, 0.57, 0.62)
        rim_mat.metallic = 0.75
        rim_mat.roughness = 0.3
        gauge_ring.material_override = rim_mat
        car.add_child(gauge_ring)

        var gauge_face := MeshInstance3D.new()
        var face_mesh := CylinderMesh.new()
        face_mesh.top_radius = 0.105
        face_mesh.bottom_radius = 0.105
        face_mesh.height = 0.012
        face_mesh.radial_segments = 32
        gauge_face.mesh = face_mesh
        gauge_face.rotation_degrees.x = 90.0
        gauge_face.position = Vector3(gauge_x, 1.48, -0.9)
        var face_mat := StandardMaterial3D.new()
        face_mat.albedo_color = Color(0.006, 0.012, 0.016)
        face_mat.roughness = 0.35
        gauge_face.material_override = face_mat
        car.add_child(gauge_face)

    var gauge_text := Label3D.new()
    gauge_text.text = "RPM x1000      km/h"
    gauge_text.font_size = 24
    gauge_text.pixel_size = 0.0018
    gauge_text.modulate = Color(0.55, 0.9, 1.0)
    gauge_text.position = Vector3(-0.49, 1.31, -0.88)
    car.add_child(gauge_text)

    gauge_speed_label = Label3D.new()
    gauge_speed_label.text = "0 km/h"
    gauge_speed_label.font_size = 30
    gauge_speed_label.pixel_size = 0.0018
    gauge_speed_label.modulate = Color(0.25, 0.95, 1.0)
    gauge_speed_label.position = Vector3(-0.04, 1.49, -0.875)
    car.add_child(gauge_speed_label)

    # Center multimedia screen with a subtle blue backlight.
    var display := MeshInstance3D.new()
    var display_mesh := BoxMesh.new()
    display_mesh.size = Vector3(0.34, 0.19, 0.018)
    display.mesh = display_mesh
    display.position = Vector3(0.0, 1.36, -0.51)
    var display_mat := StandardMaterial3D.new()
    display_mat.albedo_color = Color(0.015, 0.12, 0.17)
    display_mat.emission_enabled = true
    display_mat.emission = Color(0.015, 0.16, 0.22)
    display_mat.emission_energy_multiplier = 0.65
    display.material_override = display_mat
    car.add_child(display)

    var display_text := Label3D.new()
    display_text.text = "MMI  AUDIO"
    display_text.font_size = 22
    display_text.pixel_size = 0.0014
    display_text.modulate = Color(0.35, 0.85, 1.0)
    display_text.position = Vector3(-0.13, 1.36, -0.495)
    car.add_child(display_text)


func _build_traffic() -> void:
    for i in TRAFFIC_COUNT:
        var vehicle := Node3D.new()
        vehicle.name = "Traffic_vehicle_%02d" % i
        add_child(vehicle)
        var color := Color.from_hsv(randf(), 0.48, randf_range(0.48, 0.82))
        _add_vehicle_body(vehicle, color, false)
        vehicle.position = Vector3(LANES[i % LANES.size()], 0, -18.0 - i * 13.5)
        traffic.append(vehicle)

func _add_vehicle_body(parent: Node3D, color: Color, detailed: bool) -> void:
    var length := 4.6 if detailed else 4.2
    var width := 1.9 if detailed else 1.82
    if detailed:
        _add_lofted_body(parent, width, length, color)
        _add_cabin_glass(parent, width, length)
    else:
        _add_box_to(parent, Vector3(width, 0.62, length), Vector3(0, 0.82, 0), color)
        _add_box_to(parent, Vector3(width * 0.82, 0.62, length * 0.48), Vector3(0, 1.42, 0.05), Color(0.055, 0.085, 0.105))
    _add_box_to(parent, Vector3(width * 0.9, 0.12, 0.5), Vector3(0, 0.53, -length * 0.42), color.lightened(0.08))
    _add_box_to(parent, Vector3(width * 0.9, 0.12, 0.45), Vector3(0, 0.53, length * 0.43), color.darkened(0.12))
    _add_box_to(parent, Vector3(0.35, 0.12, 0.035), Vector3(-0.55, 0.88, -length * 0.505), Color(0.9, 0.92, 1.0))
    _add_box_to(parent, Vector3(0.35, 0.12, 0.035), Vector3(0.55, 0.88, -length * 0.505), Color(0.9, 0.92, 1.0))
    _add_box_to(parent, Vector3(0.35, 0.12, 0.035), Vector3(-0.55, 0.88, length * 0.505), Color(0.7, 0.025, 0.02))
    _add_box_to(parent, Vector3(0.35, 0.12, 0.035), Vector3(0.55, 0.88, length * 0.505), Color(0.7, 0.025, 0.02))
    _add_wheels(parent, width, length, 0.9)

func _add_wheels(parent: Node3D, width: float, length: float, wheel_radius: float) -> void:
    for x in [-width * 0.5, width * 0.5]:
        for z in [-length * 0.32, length * 0.32]:
            var wheel := MeshInstance3D.new()
            var mesh := CylinderMesh.new()
            mesh.top_radius = 0.36
            mesh.bottom_radius = 0.36
            mesh.height = 0.22
            mesh.radial_segments = 16
            wheel.mesh = mesh
            wheel.rotation_degrees.z = 90
            wheel.position = Vector3(x, 0.42, z)
            var rubber := StandardMaterial3D.new()
            rubber.albedo_color = Color(0.025, 0.028, 0.032)
            rubber.roughness = 0.95
            wheel.material_override = rubber
            parent.add_child(wheel)
            if parent == car:
                wheel_nodes.append(wheel)

            var hub := MeshInstance3D.new()
            var hub_mesh := CylinderMesh.new()
            hub_mesh.top_radius = 0.19
            hub_mesh.bottom_radius = 0.19
            hub_mesh.height = 0.235
            hub.mesh = hub_mesh
            hub.rotation_degrees.z = 90
            hub.position = Vector3(x * 1.015, 0.42, z)
            var metal := StandardMaterial3D.new()
            metal.albedo_color = Color(0.48, 0.51, 0.55)
            metal.metallic = 0.8
            metal.roughness = 0.28
            hub.material_override = metal
            parent.add_child(hub)

            # Sport alloy rim with five paired spokes and a visible brake assembly.
            var rim := MeshInstance3D.new()
            var rim_mesh := TorusMesh.new()
            rim_mesh.inner_radius = 0.235
            rim_mesh.outer_radius = 0.285
            rim_mesh.rings = 12
            rim_mesh.ring_segments = 32
            rim.mesh = rim_mesh
            rim.rotation_degrees.y = 90.0
            rim.position = Vector3(x * 1.03, 0.42, z)
            var rim_mat := StandardMaterial3D.new()
            rim_mat.albedo_color = Color(0.58, 0.61, 0.65)
            rim_mat.metallic = 0.92
            rim_mat.roughness = 0.24
            rim.material_override = rim_mat
            parent.add_child(rim)

            for spoke_index in range(5):
                var angle := TAU * float(spoke_index) / 5.0
                var spoke := MeshInstance3D.new()
                var spoke_mesh := BoxMesh.new()
                spoke_mesh.size = Vector3(0.045, 0.34, 0.055)
                spoke.mesh = spoke_mesh
                spoke.position = Vector3(x * 1.04, 0.42 + sin(angle) * 0.145, z + cos(angle) * 0.145)
                spoke.rotation_degrees = Vector3(rad_to_deg(angle), 0.0, 0.0)
                spoke.material_override = metal
                parent.add_child(spoke)

            var brake_disc := MeshInstance3D.new()
            var disc_mesh := CylinderMesh.new()
            disc_mesh.top_radius = 0.245
            disc_mesh.bottom_radius = 0.245
            disc_mesh.height = 0.035
            disc_mesh.radial_segments = 32
            brake_disc.mesh = disc_mesh
            brake_disc.rotation_degrees.z = 90.0
            brake_disc.position = Vector3(x * 0.91, 0.42, z)
            var disc_mat := StandardMaterial3D.new()
            disc_mat.albedo_color = Color(0.34, 0.36, 0.38)
            disc_mat.metallic = 0.82
            disc_mat.roughness = 0.4
            brake_disc.material_override = disc_mat
            parent.add_child(brake_disc)

            var caliper := MeshInstance3D.new()
            var caliper_mesh := BoxMesh.new()
            caliper_mesh.size = Vector3(0.09, 0.2, 0.13)
            caliper.mesh = caliper_mesh
            caliper.position = Vector3(x * 0.98, 0.56, z - 0.12)
            var caliper_mat := StandardMaterial3D.new()
            caliper_mat.albedo_color = Color(0.62, 0.075, 0.035)
            caliper_mat.roughness = 0.48
            caliper.material_override = caliper_mat
            parent.add_child(caliper)


func _build_weather_effects() -> void:
    rain = GPUParticles3D.new()
    rain.name = "RainParticles"
    rain.amount = 700
    rain.lifetime = 1.15
    rain.emitting = false
    rain.local_coords = false
    rain.visibility_aabb = AABB(Vector3(-12, -10, -35), Vector3(24, 22, 46))

    var process := ParticleProcessMaterial.new()
    process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
    process.emission_box_extents = Vector3(9.0, 5.0, 22.0)
    process.direction = Vector3(0.0, -1.0, 0.0)
    process.spread = 5.0
    process.initial_velocity_min = 17.0
    process.initial_velocity_max = 23.0
    process.gravity = Vector3(0.0, -9.8, 0.0)
    process.scale_min = 0.025
    process.scale_max = 0.045
    rain.process_material = process

    var drop_mesh := BoxMesh.new()
    drop_mesh.size = Vector3(0.018, 0.24, 0.018)
    var drop_material := StandardMaterial3D.new()
    drop_material.albedo_color = Color(0.65, 0.78, 0.9, 0.72)
    drop_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    drop_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    drop_mesh.material = drop_material
    rain.draw_pass_1 = drop_mesh
    add_child(rain)

func _cycle_weather() -> void:
    weather_mode = (weather_mode + 1) % 3
    match weather_mode:
        0:
            rain.emitting = false
            road_material.albedo_color = Color(0.105, 0.115, 0.125)
            road_material.roughness = 0.88
            sun.light_energy = 1.25
            sun.light_color = Color(1.0, 0.96, 0.88)
            world_env.fog_enabled = false
            weather_button.text = "WEATHER: CLEAR"
        1:
            rain.emitting = false
            road_material.albedo_color = Color(0.12, 0.13, 0.15)
            road_material.roughness = 0.62
            sun.light_energy = 0.78
            sun.light_color = Color(0.72, 0.78, 0.86)
            world_env.fog_enabled = true
            world_env.fog_light_color = Color(0.62, 0.68, 0.76)
            world_env.fog_density = 0.008
            weather_button.text = "WEATHER: CLOUDY"
        2:
            rain.emitting = true
            road_material.albedo_color = Color(0.055, 0.065, 0.08)
            road_material.roughness = 0.24
            sun.light_energy = 0.48
            sun.light_color = Color(0.62, 0.7, 0.82)
            world_env.fog_enabled = true
            world_env.fog_light_color = Color(0.48, 0.55, 0.64)
            world_env.fog_density = 0.014
            weather_button.text = "WEATHER: RAIN"

func _build_hud() -> void:
    var hud := CanvasLayer.new()
    add_child(hud)
    speed_label = Label.new()
    speed_label.position = Vector2(30, 25)
    speed_label.add_theme_font_size_override("font_size", 32)
    hud.add_child(speed_label)
    gear_label = Label.new()
    gear_label.position = Vector2(32, 68)
    gear_label.text = "D"
    gear_label.add_theme_font_size_override("font_size", 24)
    hud.add_child(gear_label)
    _add_hold_button(hud, "◀", Vector2(35, 560), Vector2(78, 78), "left")
    _add_hold_button(hud, "▶", Vector2(125, 560), Vector2(78, 78), "right")
    _add_hold_button(hud, "BRAKE", Vector2(900, 560), Vector2(125, 90), "brake")
    _add_hold_button(hud, "GAS", Vector2(1050, 560), Vector2(125, 90), "gas")
    weather_button = Button.new()
    weather_button.text = "WEATHER: CLEAR"
    weather_button.position = Vector2(900, 25)
    weather_button.size = Vector2(185, 48)
    weather_button.pressed.connect(_cycle_weather)
    hud.add_child(weather_button)
    var cam_button := Button.new()
    cam_button.text = "CAM"
    cam_button.position = Vector2(1100, 25)
    cam_button.size = Vector2(110, 48)
    cam_button.pressed.connect(_toggle_camera)
    hud.add_child(cam_button)

func _add_hold_button(hud: CanvasLayer, caption: String, pos: Vector2, button_size: Vector2, action: String) -> void:
    var button := Button.new()
    button.text = caption
    button.position = pos
    button.size = button_size
    hud.add_child(button)
    button.button_down.connect(func(): _set_action(action, true))
    button.button_up.connect(func(): _set_action(action, false))

func _set_action(action: String, pressed: bool) -> void:
    match action:
        "left": left_pressed = pressed
        "right": right_pressed = pressed
        "gas": gas_pressed = pressed
        "brake": brake_pressed = pressed

func _toggle_camera() -> void:
    camera_inside = not camera_inside



func _add_lofted_body(parent: Node3D, width: float, length: float, color: Color) -> void:
    # Rounded longitudinal body profile: narrower bumpers, fuller doors and softly curved shoulders.
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sections := 20
    var around := 20
    for i in range(sections):
        var t0 := float(i) / float(sections)
        var t1 := float(i + 1) / float(sections)
        var z0 := lerpf(-length * 0.5, length * 0.5, t0)
        var z1 := lerpf(-length * 0.5, length * 0.5, t1)
        var taper0 := 0.84 + 0.16 * sin(PI * t0)
        var taper1 := 0.84 + 0.16 * sin(PI * t1)
        for j in range(around):
            var a0 := TAU * float(j) / float(around)
            var a1 := TAU * float(j + 1) / float(around)
            var p00 := Vector3(cos(a0) * width * 0.5 * taper0, 0.82 + sin(a0) * 0.31, z0)
            var p01 := Vector3(cos(a1) * width * 0.5 * taper0, 0.82 + sin(a1) * 0.31, z0)
            var p10 := Vector3(cos(a0) * width * 0.5 * taper1, 0.82 + sin(a0) * 0.31, z1)
            var p11 := Vector3(cos(a1) * width * 0.5 * taper1, 0.82 + sin(a1) * 0.31, z1)
            surface.add_vertex(p00)
            surface.add_vertex(p10)
            surface.add_vertex(p01)
            surface.add_vertex(p01)
            surface.add_vertex(p10)
            surface.add_vertex(p11)
    surface.generate_normals()
    var body := MeshInstance3D.new()
    body.mesh = surface.commit()
    var paint := StandardMaterial3D.new()
    paint.albedo_color = color
    paint.metallic = 0.72
    paint.roughness = 0.2
    paint.clearcoat_enabled = true
    paint.clearcoat = 0.9
    paint.clearcoat_roughness = 0.13
    body.material_override = paint
    parent.add_child(body)

func _add_cabin_glass(parent: Node3D, width: float, length: float) -> void:
    # Sloped glasshouse silhouette built from a tapered rounded cabin mesh.
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sections := 12
    var around := 16
    var cabin_length := length * 0.48
    for i in range(sections):
        var t0 := float(i) / float(sections)
        var t1 := float(i + 1) / float(sections)
        var z0 := lerpf(-cabin_length * 0.5, cabin_length * 0.5, t0) + 0.05
        var z1 := lerpf(-cabin_length * 0.5, cabin_length * 0.5, t1) + 0.05
        var taper0 := 0.78 + 0.22 * sin(PI * t0)
        var taper1 := 0.78 + 0.22 * sin(PI * t1)
        for j in range(around):
            var a0 := TAU * float(j) / float(around)
            var a1 := TAU * float(j + 1) / float(around)
            var p00 := Vector3(cos(a0) * width * 0.41 * taper0, 1.42 + sin(a0) * 0.29, z0)
            var p01 := Vector3(cos(a1) * width * 0.41 * taper0, 1.42 + sin(a1) * 0.29, z0)
            var p10 := Vector3(cos(a0) * width * 0.41 * taper1, 1.42 + sin(a0) * 0.29, z1)
            var p11 := Vector3(cos(a1) * width * 0.41 * taper1, 1.42 + sin(a1) * 0.29, z1)
            surface.add_vertex(p00)
            surface.add_vertex(p10)
            surface.add_vertex(p01)
            surface.add_vertex(p01)
            surface.add_vertex(p10)
            surface.add_vertex(p11)
    surface.generate_normals()
    var glass := MeshInstance3D.new()
    glass.mesh = surface.commit()
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.035, 0.075, 0.095, 0.82)
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    material.metallic = 0.3
    material.roughness = 0.12
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    glass.material_override = material
    parent.add_child(glass)

func _add_glossy_body(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
    var body := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    body.mesh = mesh
    body.position = pos
    var paint := StandardMaterial3D.new()
    paint.albedo_color = color
    paint.metallic = 0.72
    paint.roughness = 0.23
    paint.clearcoat_enabled = true
    paint.clearcoat = 0.85
    paint.clearcoat_roughness = 0.16
    paint.metallic_specular = 0.9
    body.material_override = paint
    parent.add_child(body)

func _add_glass_box(parent: Node3D, size: Vector3, pos: Vector3) -> void:
    var glass := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    glass.mesh = mesh
    glass.position = pos
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.035, 0.075, 0.095, 0.78)
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    material.metallic = 0.35
    material.roughness = 0.12
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    glass.material_override = material
    parent.add_child(glass)

func _add_emissive_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, power: float) -> void:
    var lamp := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    lamp.mesh = mesh
    lamp.position = pos
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.emission_enabled = true
    material.emission = color
    material.emission_energy_multiplier = power
    material.roughness = 0.2
    lamp.material_override = material
    parent.add_child(lamp)

func _add_box_to(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
    var instance := _mesh_box(size, color)
    instance.position = pos
    parent.add_child(instance)

func _box(node_name: String, size: Vector3, pos: Vector3, color: Color) -> void:
    var instance := _mesh_box(size, color)
    instance.name = node_name
    instance.position = pos
    add_child(instance)

func _mesh_box(size: Vector3, color: Color) -> MeshInstance3D:
    var instance := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    instance.mesh = mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.metallic = 0.25
    material.roughness = 0.55
    instance.material_override = material
    return instance
