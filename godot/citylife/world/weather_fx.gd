## Shows CityLife's weather: clouds and dimmer sun, fog, rain streaks or snow
## around the camera, wet glossy streets (global shader param cm_wet), wind in
## the trees and lightning with thunder. Runs after DayNight each frame and
## adjusts what DayNight set, so the two never fight.
class_name WeatherFX
extends Node3D

const SKY_RAIN := Color("#8D949B")

var day_night: Node
var rain: GPUParticles3D
var snow: GPUParticles3D
var _flash := 0.0
var _thunder: AudioStreamPlayer
var _thunder_delay := -1.0
var _wet := 0.0
var _w := {}
var _last_bolt := 0.0
var _base_fog := -1.0


func _ready() -> void:
	process_priority = 100   # after DayNight._process
	day_night = get_parent().get_parent().get_node_or_null("DayNight") if get_parent() else null
	rain = _make_particles(false)
	snow = _make_particles(true)
	_thunder = AudioStreamPlayer.new()
	_thunder.stream = CityAudioBank.thunder()
	_thunder.volume_db = -4.0
	add_child(_thunder)


func _make_particles(is_snow: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 1800 if not is_snow else 1200
	p.lifetime = 1.0 if not is_snow else 6.0
	p.visibility_aabb = AABB(Vector3(-25, -20, -25), Vector3(50, 40, 50))
	p.local_coords = false
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(20, 1, 20)
	pm.direction = Vector3(0.12, -1, 0.05)
	pm.spread = 3.0 if not is_snow else 25.0
	pm.initial_velocity_min = 16.0 if not is_snow else 0.6
	pm.initial_velocity_max = 20.0 if not is_snow else 1.2
	pm.gravity = Vector3(0, -9.8, 0) if not is_snow else Vector3(0.2, -0.5, 0.1)
	if is_snow:
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 0.6
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.55) if not is_snow else Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.75, 0.8, 0.88, 0.35) if not is_snow else Color(1, 1, 1, 0.9)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y if not is_snow else BaseMaterial3D.BILLBOARD_ENABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	p.draw_pass_1 = q
	p.position.y = 14.0
	add_child(p)
	return p


func _process(delta: float) -> void:
	var cl := get_node_or_null("/root/CityLife")
	if cl == null:
		return
	_w = cl.weather_now()
	var cloud: float = _w.cloud
	var r: float = _w.rain
	var fog: float = _w.fog
	var inside := _player_inside()
	# Particles follow the camera; none indoors.
	var cam := get_viewport().get_camera_3d()
	if cam:
		global_position = cam.global_position
	rain.emitting = r > 0.05 and not inside
	rain.amount_ratio = clampf(r, 0.1, 1.0)
	snow.emitting = float(_w.snow) > 0.5 and not inside
	# Streets get wet fast and dry slowly.
	var target := clampf(r * 1.4 + float(_w.snow) * 0.3, 0.0, 1.0)
	_wet = move_toward(_wet, target, delta * (0.08 if target > _wet else 0.01))
	RenderingServer.global_shader_parameter_set("cm_wet", _wet)
	_apply_to_day_night(cloud, r, fog)
	# Lightning
	if float(_w.lightning) > 0.5 and Time.get_ticks_msec() / 1000.0 - _last_bolt > 4.0:
		_last_bolt = Time.get_ticks_msec() / 1000.0
		_flash = 1.0
		_thunder_delay = randf_range(0.6, 3.0)
	if _thunder_delay > 0.0:
		_thunder_delay -= delta
		if _thunder_delay <= 0.0:
			_thunder.volume_db = -2.0 if not inside else -12.0
			_thunder.play()
	_flash = maxf(0.0, _flash - delta * 6.0)


func _apply_to_day_night(cloud: float, r: float, fog: float) -> void:
	if day_night == null or not is_instance_valid(day_night):
		return
	var sun: DirectionalLight3D = day_night.get("sun")
	var env: Environment = day_night.get("env")
	if sun:
		sun.light_energy *= 1.0 - 0.8 * smoothstep(0.3, 1.0, cloud)
		sun.shadow_opacity = 1.0 - 0.7 * smoothstep(0.5, 1.0, cloud)
	if env:
		env.ambient_light_energy *= 1.0 - 0.25 * cloud
		env.ambient_light_energy += _flash * 2.5
		if _base_fog < 0.0:
			_base_fog = env.fog_density
		env.fog_enabled = true
		env.fog_density = _base_fog + fog * 0.018 + r * 0.0025
		env.fog_light_color = env.fog_light_color.lerp(SKY_RAIN, clampf(cloud * 0.8, 0.0, 0.8))
		if env.volumetric_fog_enabled:
			env.volumetric_fog_density += fog * 0.03 + r * 0.004
	var sky_mat = day_night.get("sky_mat")
	if sky_mat is ShaderMaterial:
		sky_mat.set_shader_parameter("cloud_cover", clampf(0.15 + cloud * 0.85, 0.0, 1.0))
		var night := clampf(1.0 - float(sky_mat.get_shader_parameter("day")), 0.0, 1.0)
		var z: Color = sky_mat.get_shader_parameter("zenith_color")
		var h: Color = sky_mat.get_shader_parameter("horizon_color")
		var grey := SKY_RAIN.darkened(night * 0.85)
		var k := smoothstep(0.55, 1.0, cloud) * 0.85
		sky_mat.set_shader_parameter("zenith_color", z.lerp(grey, k).lightened(_flash * 0.6))
		sky_mat.set_shader_parameter("horizon_color", h.lerp(grey.lightened(0.1), k).lightened(_flash * 0.6))
	elif sky_mat is ProceduralSkyMaterial:
		var k2 := smoothstep(0.55, 1.0, cloud) * 0.85
		sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(SKY_RAIN, k2)
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(SKY_RAIN, k2)
	# Wind for trees and grass follows the weather.
	var wv: float = float(_w.get("wind", 3.0))
	var ct = day_night.get("_cloud_t")
	var t: float = float(ct) if ct != null else Time.get_ticks_msec() / 1000.0
	var gust := 0.7 + 0.3 * sin(t * 0.21) * sin(t * 0.067)
	RenderingServer.global_shader_parameter_set("cm_wind", Vector4(0.82, 0.35, gust * clampf(wv / 3.0, 0.4, 3.0), t))


func _player_inside() -> bool:
	var gs := get_node_or_null("/root/GameState")
	var p: Node3D = gs.get_player() if gs else null
	var cd := get_node_or_null("/root/CityData")
	if p == null or cd == null:
		return false
	return not cd.room_at(p.global_position).is_empty()
