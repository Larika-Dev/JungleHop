## The CityLife layer in the city scene (added by the CityLife autoload on
## GameState.world_ready): traffic, weather effects, ambient audio, interior
## lighting, NPC behaviour near the player and street event props.
class_name CityLifeWorld
extends Node3D

var traffic: Traffic
var weather_fx: WeatherFX
var audio: CityAudio
var interior_lights: InteriorLights
var ambient: AmbientLife
var event_props: EventProps


func _ready() -> void:
	traffic = Traffic.new()
	traffic.name = "Traffic"
	add_child(traffic)
	weather_fx = WeatherFX.new()
	weather_fx.name = "WeatherFX"
	add_child(weather_fx)
	audio = CityAudio.new()
	audio.name = "Audio"
	add_child(audio)
	interior_lights = InteriorLights.new()
	interior_lights.name = "InteriorLights"
	add_child(interior_lights)
	ambient = AmbientLife.new()
	ambient.name = "AmbientLife"
	add_child(ambient)
	event_props = EventProps.new()
	event_props.name = "EventProps"
	add_child(event_props)
