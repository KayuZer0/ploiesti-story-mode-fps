extends Node3D

const WEAPON_DEFINITIONS: Array[WeaponData] = [
	preload("res://resources/weapons/fist.tres"),
	preload("res://resources/weapons/pistol.tres"),
	preload("res://resources/weapons/rifle.tres"),
	preload("res://resources/weapons/smg.tres"),
	preload("res://resources/weapons/shotgun.tres"),
]

var PLAYER_WEAPONS: Array[StringName] = [&"rifle", &"pistol"]
var RNG: RandomNumberGenerator = RandomNumberGenerator.new()
var SoundCache: Dictionary = {}

func PlaySound(category: String, sound: String, source: Node = self, pitch: float = 1.0) -> void:
	if not is_instance_valid(source) or category.is_empty() or sound.is_empty():
		return
	if not source.is_inside_tree():
		return

	var soundPath: String = "res://sounds/" + category.to_lower() + "/" + sound + ".wav"
	var soundStream: AudioStream = SoundCache.get(soundPath) as AudioStream
	if soundStream == null:
		if not ResourceLoader.exists(soundPath):
			push_warning("Sound file was not found: %s" % soundPath)
			return
		soundStream = load(soundPath) as AudioStream
		if soundStream == null:
			push_warning("Sound file could not be loaded: %s" % soundPath)
			return
		SoundCache[soundPath] = soundStream

	var busName: String = category.to_upper()
	if AudioServer.get_bus_index(busName) < 0:
		push_warning("Audio bus was not found: %s" % busName)
		return

	var sfxpl = AudioStreamPlayer.new() if source == self else AudioStreamPlayer3D.new()
	sfxpl.stream = soundStream
	sfxpl.bus = busName
	sfxpl.pitch_scale = pitch
	sfxpl.finished.connect(sfxpl.queue_free)

	source.add_child(sfxpl)
	sfxpl.play()

	await sfxpl.finished
	if sfxpl:
		sfxpl.queue_free()
