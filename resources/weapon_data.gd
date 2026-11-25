extends Resource
class_name WeaponData

enum WeaponType {
	MELEE,
	HITSCAN
}

enum ReloadModes {
	MAGAZINE,
	SINGLE
}

@export var id: StringName
@export var display_name: String = ""
@export var model_node: StringName
@export var weapon_type: WeaponType = WeaponType.HITSCAN
@export var reload_mode: ReloadModes = ReloadModes.MAGAZINE

@export_group("Firing")
@export var automatic: bool = false
@export var fire_interval: float = 0.1
@export var camera_shake: float = 0.1
@export var sound_folder: String = ""
@export var fire_sounds: PackedStringArray = PackedStringArray()
@export var dryfire_sound: String = ""
@export var reload_sounds: PackedStringArray = PackedStringArray()

@export_group("Ammo")
@export var magazine_size: int = 0
@export var starting_magazine: int = 0
@export var starting_reserve: int = 0
@export var reload_duration: float = 0.0

@export_group("Ballistics")
@export var pellet_count: int = 1
@export var range: float = 0.0
@export var vertical_spread: float = 0.0
@export var horizontal_spread: float = 0.0
@export var damage_range: Vector2i = Vector2i.ONE

@export_group("Animations")
@export var weapon_animations: Dictionary = {}
@export var arms_animations: Dictionary = {}
@export var movement_animations: Dictionary = {}
