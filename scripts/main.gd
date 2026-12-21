extends Node3D

const ROAD_LENGTH := 240.0
const TRAFFIC_COUNT := 12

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

func _ready() -> void:
    _build_world()
    _build_car()
    _build_traffic()
    _build_hud()

func _physics_process(delta: float) -> void:
    var left := left_pressed or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
    var right := right_pressed or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
    var gas := gas_pressed or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var brake := brake_pressed or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)

    if brake:
        speed_kmh = maxf(0.0, speed_kmh - 115.0 * delta)
    elif gas:
        speed_kmh = move_toward(speed_kmh, 170.0, 24.0 * delta)
    else:
        speed_kmh = move_toward(speed_kmh, 0.0, 7.0 * delta)

    var steer := float(right) - float(left)
    car.position.x = clampf(car.position.x - steer * 5.0 * clampf(speed_kmh / 80.0, 0.25, 1.5) * delta, -5.0, 5.0)

    var travel := speed_kmh / 3.6 * delta
    for vehicle in traffic:
        vehicle.position.z += travel * 0.85
        if vehicle.position.z > 18.0:
            vehicle.position.z = -ROAD_LENGTH * randf_range(0.55, 0.95)
            vehicle.position.x = [-3.6, 0.0, 3.6][randi_range(0, 2)]

    speed_label.text = "%03d km/h" % int(speed_kmh)
    gear_label.text = "D" if speed_kmh < 125.0 else "S"
    camera.position = Vector3(0.0, 1.65 if camera_inside else 4.2, 0.1 if camera_inside else 8.5)
    camera.rotation_degrees = Vector3(-3.0 if camera_inside else -12.0, 180.0, 0.0)

func _build_world() -> void:
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-42, -25, 0)
    sun.light_energy = 1.2
    add_child(sun)

    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    env.sky = Sky.new()
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env_node.environment = env
    add_child(env_node)

    _box("Road", Vector3(15, 0.2, ROAD_LENGTH), Vector3(0, -0.15, -100), Color(0.12, 0.13, 0.14))
    for x in [-1.8, 1.8]:
        for z in range(-220, 20, 12):
            _box("Lane marking", Vector3(0.12, 0.025, 5), Vector3(x, -0.025, z), Color(0.92, 0.92, 0.84))
    for x in [-7.6, 7.6]:
        _box("Guardrail", Vector3(0.18, 0.8, ROAD_LENGTH), Vector3(x, 0.45, -100), Color(0.42, 0.45, 0.48))

func _build_car() -> void:
    car = Node3D.new()
    car.name = "Audi_A6_C6_Prototype"
    add_child(car)
    var body := _mesh_box(Vector3(1.9, 0.65, 4.6), Color(0.12, 0.16, 0.2))
    body.position.y = 0.85
    car.add_child(body)
    var cabin := _mesh_box(Vector3(1.55, 0.65, 2.15), Color(0.08, 0.12, 0.16))
    cabin.position = Vector3(0, 1.48, 0.05)
    car.add_child(cabin)
    camera = Camera3D.new()
    camera.current = true
    car.add_child(camera)

func _build_traffic() -> void:
    for i in TRAFFIC_COUNT:
        var vehicle := Node3D.new()
        add_child(vehicle)
        var body := _mesh_box(Vector3(1.75, 1.25, 4), Color.from_hsv(randf(), 0.55, 0.75))
        body.position.y = 0.65
        vehicle.add_child(body)
        vehicle.position = Vector3([-3.6, 0.0, 3.6][i % 3], 0, -18.0 - i * 17.0)
        traffic.append(vehicle)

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
