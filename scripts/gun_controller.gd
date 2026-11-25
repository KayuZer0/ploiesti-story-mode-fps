extends Node

const SWITCH_DELAY : float = 0.1
const MAX_BULLET_HOLES: int = 128
const LOCOMOTION_ROLES: Array[StringName] = [&"idle", &"walk", &"run", &"crouch_walk", &"crouch_idle"]

@onready var Player: CharacterBody3D = get_parent() as CharacterBody3D
@onready var PlayerCamera: Camera3D = Player.get_node_or_null("Head/Camera") as Camera3D
@onready var Arms : Node3D = Player.get_node_or_null("Head/Camera/Viewport Container/Viewport/Arms") as Node3D
@onready var GunAttachment: BoneAttachment3D = Player.get_node_or_null("Head/Camera/Viewport Container/Viewport/Arms/Hands/Skeleton3D/GunAttachment") as BoneAttachment3D
@onready var ArmsAnimPlayer: AnimationPlayer = Player.get_node_or_null("Head/Camera/Viewport Container/Viewport/Arms/AnimationPlayer") as AnimationPlayer
@onready var GunAnimPlayer: AnimationPlayer
@onready var ShootRay : RayCast3D = Player.get_node_or_null("Head/ShootRay") as RayCast3D

var weapon_definitions: Dictionary = {}
var weapon_states: Dictionary = {}
var current_weapon_id: StringName = &""
var locomotion_key: StringName = &"idle"
var tryingToShoot : bool = false
var canSwitch :bool = true
var dryfirePlayed : bool = false
var rng : RandomNumberGenerator = RandomNumberGenerator.new()
var bullet_holes: Array[Decal] = []
var bullet_hole_texture: Texture2D
var smoke_texture: Texture2D

func _ready() -> void:
	rng.randomize()

	for weaponData: WeaponData in Global.WEAPON_DEFINITIONS:
		weapon_definitions[weaponData.id] = weaponData

	PrepareEquippedWeapons()
	if current_weapon_id.is_empty():
		push_error("Gun Controller has no equipped weapons.")
		return

	if Arms == null:
		push_error("Gun controller could not find player Arms component.")
		return
	if GunAttachment == null:
		push_error("Gun Controller could not find the player's GunAttachment.")
		return

	for gun in GunAttachment.get_children():
		if gun is Node3D:
			gun.hide()

	for gunID: StringName in weapon_states:
		var equippedWeapon: WeaponData = GetWeaponData(gunID)
		var equippedModel: Node3D = _GetGunModel(gunID)
		if equippedWeapon.model_node.is_empty() or equippedModel != null:
			continue
		var missingModel := "Equipped weapon '%s' model '%s' was not found." % [equippedWeapon.display_name, equippedWeapon.model_node]
		if gunID == current_weapon_id:
			push_error(missingModel)
		else:
			push_warning(missingModel)

	var currentGunModel: Node3D = _GetGunModel(current_weapon_id)
	if currentGunModel != null:
		currentGunModel.show()

	if ArmsAnimPlayer == null:
		push_error("Gun Controller could not find the arms AnimationPlayer.")
		return
	ArmsAnimPlayer.animation_finished.connect(_OnArmsAnimationFinished)

	GunAnimPlayer = _GetGunAnimationPlayer(current_weapon_id)
	PlaySyncAnims(current_weapon_id, "idle")

func PrepareEquippedWeapons() -> void:
	var equippedIDs: Array[StringName] = []
	for gunID in Global.PLAYER_WEAPONS:
		if equippedIDs.has(gunID):
			continue
		var weaponData: WeaponData = GetWeaponData(gunID)
		if weaponData == null:
			push_warning("Equipped weapon '%s' has no weapon data." % gunID)
			continue
		equippedIDs.append(gunID)
		weapon_states[gunID] = {
			"mag": weaponData.starting_magazine,
			"reserve": weaponData.starting_reserve,
			"can_shoot": true,
			"is_reloading": false,
		}

	current_weapon_id = equippedIDs[0] if not equippedIDs.is_empty() else &""

func GetWeaponData(weaponID: StringName) -> WeaponData:
	return weapon_definitions.get(weaponID) as WeaponData

func GetWeaponState(weaponID: StringName) -> Dictionary:
	var weaponState: Variant = weapon_states.get(weaponID, {})
	if weaponState is Dictionary:
		return weaponState
	return {}

func SetWeapon(gunID: StringName) -> void:
	if not canSwitch or tryingToShoot:
		return
	if not weapon_definitions.has(gunID):
		push_warning("Cannot switch to unknown weapon ID '%s'." % gunID)
		return
	if gunID == current_weapon_id:
		return
	if GunAttachment == null:
		push_error("Cannot switch weapons because GunAttachment is missing.")
		return

	var currentWeapon: WeaponData = GetWeaponData(current_weapon_id)
	var nextWeapon: WeaponData = GetWeaponData(gunID)
	if currentWeapon == null or nextWeapon == null:
		return

	var currentGunModel: Node3D = _GetGunModel(current_weapon_id)
	var nextGunModel: Node3D = _GetGunModel(gunID)
	if not currentWeapon.model_node.is_empty() and currentGunModel == null:
		push_error("Current weapon model '%s' was not found." % currentWeapon.model_node)
		return
	if not nextWeapon.model_node.is_empty() and nextGunModel == null:
		push_warning("Cannot switch to '%s': model '%s' was not found." % [nextWeapon.display_name, nextWeapon.model_node])
		return

	SwitchDelay()

	var drawAnimation: String = str(nextWeapon.arms_animations.get("draw", ""))
	var canPlaySwitchAnims := not drawAnimation.is_empty()
	canPlaySwitchAnims = canPlaySwitchAnims and ArmsAnimPlayer.has_animation(drawAnimation)

	if currentGunModel != null:
		currentGunModel.hide()
	if nextGunModel != null:
		nextGunModel.show()

	current_weapon_id = gunID
	GunAnimPlayer = _GetGunAnimationPlayer(gunID)
	if canPlaySwitchAnims:
		await PlayArmAnimation(drawAnimation)

	_PlayGunAnimation(gunID, "idle")
	_ResumeLocomotion(0.15)

func SwitchDelay():
	if canSwitch:
		canSwitch = false
	await get_tree().create_timer(SWITCH_DELAY).timeout
	if !canSwitch:
		canSwitch = true

func _GetGunModel(gunID: StringName) -> Node3D:
	var weaponData: WeaponData = GetWeaponData(gunID)
	if weaponData == null or GunAttachment == null or weaponData.model_node.is_empty():
		return null
	return GunAttachment.get_node_or_null(NodePath(weaponData.model_node)) as Node3D

func _GetGunAnimationPlayer(gunID: StringName) -> AnimationPlayer:
	var gunModel: Node3D = _GetGunModel(gunID)
	if gunModel == null:
		return null
	return gunModel.get_node_or_null("AnimationPlayer") as AnimationPlayer

func PlayArmAnimation(animationName: String) -> void:
	if ArmsAnimPlayer == null or animationName.is_empty() or not ArmsAnimPlayer.has_animation(animationName):
		return

	ArmsAnimPlayer.stop(true)
	ArmsAnimPlayer.play(animationName)
	await ArmsAnimPlayer.animation_finished

func PlayMovementAnimation(movement: StringName) -> void:
	locomotion_key = movement
	if _IsArmsBusy():
		return
	_ResumeLocomotion(0.15)

# Reload, fire, and draw own the arms until they finish. Walking only stores
# the clip to play afterwards, so it cannot replace the action mid-way.
func _IsArmsBusy() -> bool:
	if _IsReloading():
		return true
	if ArmsAnimPlayer == null or not ArmsAnimPlayer.is_playing():
		return false
	var current := str(ArmsAnimPlayer.current_animation)
	return not current.is_empty() and not _IsLocomotionClip(current)

func _IsReloading() -> bool:
	return bool(GetWeaponState(current_weapon_id).get("is_reloading", false))

func _IsLocomotionClip(animationName: String) -> bool:
	var weaponData := GetWeaponData(current_weapon_id)
	if weaponData == null:
		return false
	for role: StringName in LOCOMOTION_ROLES:
		var clip := str(weaponData.arms_animations.get(role, ""))
		if not clip.is_empty() and clip == animationName:
			return true
	return false

func _ResumeLocomotion(blend: float = 0.15) -> void:
	if ArmsAnimPlayer == null or _IsReloading():
		return
	var weaponData := GetWeaponData(current_weapon_id)
	if weaponData == null:
		return
	var clip := str(weaponData.arms_animations.get(locomotion_key, ""))
	if clip.is_empty() or not ArmsAnimPlayer.has_animation(clip):
		return
	if ArmsAnimPlayer.is_playing() and str(ArmsAnimPlayer.current_animation) == clip:
		return
	ArmsAnimPlayer.play(clip, blend)

func _PlayGunAnimation(gunID: StringName, animationRole: String, blend: float = 0.0) -> void:
	var weaponData := GetWeaponData(gunID)
	if weaponData == null or GunAnimPlayer == null:
		return
	var gunAnimation := str(weaponData.weapon_animations.get(animationRole, ""))
	if gunAnimation.is_empty() or not GunAnimPlayer.has_animation(gunAnimation):
		return
	GunAnimPlayer.stop(true)
	GunAnimPlayer.play(gunAnimation, blend)

func Shoot() -> void:
	var weaponData: WeaponData = GetWeaponData(current_weapon_id)
	if not canSwitch or weaponData == null:
		return

	var weaponState: Dictionary = GetWeaponState(current_weapon_id)
	if not weaponState.get("can_shoot", false):
		return
	if not weaponData.automatic and tryingToShoot:
		return
	var emptiedMagazine := false
	if weaponData.weapon_type != WeaponData.WeaponType.MELEE and weaponData.magazine_size > 0:
		if weaponState.get("is_reloading", false):
			return
		if int(weaponState.get("mag", 0)) <= 0:
			if !dryfirePlayed:
				Global.PlaySound("SFX", str(weaponData.dryfire_sound))
				dryfirePlayed = true
			Reload(current_weapon_id)
			return
		weaponState["mag"] = int(weaponState.get("mag", 0)) - 1
		emptiedMagazine = int(weaponState.get("mag", 0)) == 0

	tryingToShoot = true
	ShootDelay(current_weapon_id)

	if not weaponData.fire_sounds.is_empty():
		var soundIndex: int = Global.RNG.randi_range(0, weaponData.fire_sounds.size() - 1)
		Global.PlaySound("SFX", weaponData.fire_sounds[soundIndex])

	if PlayerCamera != null:
		PlayerCamera.Shake(weaponData.camera_shake)

	PlaySyncAnims(current_weapon_id, "fire")

	match weaponData.weapon_type:
		WeaponData.WeaponType.HITSCAN:
			for _bullet in range(maxi(0, weaponData.pellet_count)):
				Hitscan()
		WeaponData.WeaponType.MELEE:
			Melee()

	if emptiedMagazine:
		CheckEmptyMag(current_weapon_id)

func StopShoot() -> void:
	tryingToShoot = false
	dryfirePlayed = false
	
	ShootRay.rotation_degrees.x = 0.0
	ShootRay.rotation_degrees.y = 0.04

func Hitscan() -> void:
	var weaponData: WeaponData = GetWeaponData(current_weapon_id)
	if weaponData == null:
		return
	
	if ShootRay == null:
		push_error("ShootRay not found")
		return
	
	var angleV : float = rng.randf_range(-weaponData.vertical_spread, weaponData.vertical_spread)
	var angleH : float = rng.randf_range(-weaponData.horizontal_spread, weaponData.horizontal_spread)
	
	ShootRay.rotation_degrees.x = angleV
	ShootRay.rotation_degrees.y = angleH
	ShootRay.force_raycast_update()
	
	if ShootRay.is_colliding():
		var collider := ShootRay.get_collider() as CollisionObject3D
		if collider == null:
			return
		var hit_position: Vector3 = ShootRay.get_collision_point()
		var hit_normal: Vector3 = ShootRay.get_collision_normal()
		print("Shot: %s" % collider.name)
		SpawnImpact(hit_position, hit_normal, collider)

func SpawnImpact(hit_position: Vector3, hit_normal: Vector3, collider: CollisionObject3D) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return

	var normal := hit_normal.normalized()
	if normal.is_zero_approx():
		normal = Vector3.UP

	var impact_parent: Node = world
	if collider.is_inside_tree():
		impact_parent = collider

	var bullet_hole := Decal.new()
	if bullet_hole_texture == null:
		bullet_hole_texture = CreateBulletHoleTexture()
	bullet_hole.texture_albedo = bullet_hole_texture
	bullet_hole.size = Vector3(0.13, 0.13, 0.10)
	bullet_hole.lower_fade = 0.0
	bullet_hole.upper_fade = 0.0
	impact_parent.add_child(bullet_hole)
	bullet_hole.global_transform = Transform3D(
		SurfaceBasis(-normal),
		hit_position + normal * 0.006
	)
	bullet_holes.append(bullet_hole)
	while bullet_holes.size() > MAX_BULLET_HOLES:
		var oldest_hole: Decal = bullet_holes.pop_front()
		if is_instance_valid(oldest_hole):
			oldest_hole.queue_free()

	SpawnSmoke(hit_position + normal * 0.015, normal, world)

func SurfaceBasis(forward: Vector3) -> Basis:
	var direction := forward.normalized()
	var up := Vector3.UP
	if absf(direction.dot(up)) > 0.98:
		up = Vector3.RIGHT
	return Basis.looking_at(direction, up)

func CreateBulletHoleTexture() -> Texture2D:
	const TEXTURE_SIZE := 64
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var uv := Vector2((float(x) + 0.5) / TEXTURE_SIZE, (float(y) + 0.5) / TEXTURE_SIZE)
			var radius := (uv - Vector2(0.5, 0.5)).length() * 2.0
			var color := Color(0.0, 0.0, 0.0, 0.0)
			if radius < 0.58:
				color = Color(0.035, 0.025, 0.02, 0.95)
			elif radius < 0.88:
				var edge_alpha := 1.0 - smoothstep(0.58, 0.88, radius)
				color = Color(0.12, 0.075, 0.045, edge_alpha * 0.75)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)

func CreateSmokeTexture() -> Texture2D:
	const TEXTURE_SIZE := 64
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var uv := Vector2((float(x) + 0.5) / TEXTURE_SIZE, (float(y) + 0.5) / TEXTURE_SIZE)
			var radius := (uv - Vector2(0.5, 0.5)).length() * 2.0
			var alpha := 1.0 - smoothstep(0.15, 1.0, radius)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(image)

func SpawnSmoke(position: Vector3, normal: Vector3, world: Node) -> void:
	var particles := CPUParticles3D.new()
	particles.name = "ImpactSmoke"
	particles.amount = 10
	particles.lifetime = 0.55
	particles.one_shot = true
	particles.emitting = false
	particles.explosiveness = 1.0
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.012
	particles.direction = Vector3(0.0, 0.0, -1.0)
	particles.spread = 40.0
	particles.initial_velocity_min = 0.25
	particles.initial_velocity_max = 0.65
	particles.gravity = Vector3.ZERO
	particles.damping_min = 0.3
	particles.damping_max = 0.7
	particles.scale_amount_min = 0.55
	particles.scale_amount_max = 1.0
	particles.local_coords = true

	var smoke_gradient := Gradient.new()
	smoke_gradient.set_color(0, Color(0.58, 0.58, 0.58, 0.55))
	smoke_gradient.add_point(0.6, Color(0.58, 0.58, 0.58, 0.28))
	smoke_gradient.add_point(1.0, Color(0.58, 0.58, 0.58, 0.0))
	particles.color_ramp = smoke_gradient

	var smoke_material := StandardMaterial3D.new()
	smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smoke_material.vertex_color_use_as_albedo = true
	smoke_material.albedo_color = Color(0.72, 0.72, 0.72, 1.0)
	if smoke_texture == null:
		smoke_texture = CreateSmokeTexture()
	smoke_material.albedo_texture = smoke_texture
	var smoke_quad := QuadMesh.new()
	smoke_quad.size = Vector2(0.15, 0.15)
	smoke_quad.material = smoke_material
	particles.mesh = smoke_quad

	world.add_child(particles)
	particles.global_transform = Transform3D(SurfaceBasis(normal), position)
	particles.finished.connect(particles.queue_free)
	particles.emitting = true

func Melee() -> void:
	print("Melee")

func Reload(gunID: StringName) -> void:
	if not canSwitch or gunID != current_weapon_id:
		return

	var weaponData: WeaponData = GetWeaponData(gunID)
	var weaponState: Dictionary = GetWeaponState(gunID)
	
	if weaponData == null or weaponData.magazine_size <= 0 or weaponState.is_empty():
		return
	if weaponState.get("is_reloading", false):
		return
	if int(weaponState.get("mag", 0)) >= weaponData.magazine_size or int(weaponState.get("reserve", 0)) <= 0:
		return

	weaponState["is_reloading"] = true
	canSwitch = false
	
	match weaponData.reload_mode:
		WeaponData.ReloadModes.MAGAZINE:
			var reloadRole := "reload2" if int(weaponState.get("mag", 0)) > 0 else "reload_full"
			var reloadAnimationDuration: float = maxf(
				_GetAnimationDuration(GunAnimPlayer, str(weaponData.weapon_animations.get(reloadRole, ""))),
				_GetAnimationDuration(ArmsAnimPlayer, str(weaponData.arms_animations.get(reloadRole, "")))
			)
			var reloadWaitTime: float = maxf(weaponData.reload_duration, reloadAnimationDuration)
			if reloadAnimationDuration > 0.0:
				reloadWaitTime += 0.05
			
			PlaySyncAnims(gunID, reloadRole)
			
			await get_tree().create_timer(maxf(0.0, reloadWaitTime)).timeout

			if not is_inside_tree():
				return

			var needed: int = maxi(0, weaponData.magazine_size - int(weaponState.get("mag", 0)))
			var bulletsToReload: int = mini(needed, int(weaponState.get("reserve", 0)))
			weaponState["mag"] = int(weaponState.get("mag", 0)) + bulletsToReload
			weaponState["reserve"] = int(weaponState.get("reserve", 0)) - bulletsToReload
			weaponState["is_reloading"] = false
			canSwitch = true
			_ResumeLocomotion(0.15)
		WeaponData.ReloadModes.SINGLE:
			var wpReloadStep = weaponData.weapon_animations.get("reload_step")
			var wpReloadEnd = weaponData.weapon_animations.get("reload_end")
			var armReloadStart = weaponData.arms_animations.get("reload_start")
			var armReloadStep = weaponData.arms_animations.get("reload_step")
			var armReloadEnd = weaponData.arms_animations.get("reload_end")
			
			if wpReloadStep == null or wpReloadEnd == null or armReloadStart == null or armReloadStep == null or armReloadEnd == null:
				weaponState["is_reloading"] = false
				canSwitch = true
				return
			if ArmsAnimPlayer == null or not ArmsAnimPlayer.has_animation(armReloadStart) or not ArmsAnimPlayer.has_animation(armReloadStep) or not ArmsAnimPlayer.has_animation(armReloadEnd):
				weaponState["is_reloading"] = false
				canSwitch = true
				return
			
			ArmsAnimPlayer.stop()
			ArmsAnimPlayer.play(armReloadStart)
			await ArmsAnimPlayer.animation_finished
			ReloadShell(gunID)

func ReloadShell(gunID: StringName):
	var weaponData: WeaponData = GetWeaponData(gunID)
	var weaponState: Dictionary = GetWeaponState(gunID)
	
	var wpReloadStep = weaponData.weapon_animations.get("reload_step")
	var wpReloadEnd = weaponData.weapon_animations.get("reload_end")
	
	var armReloadStep = weaponData.arms_animations.get("reload_step")
	var armReloadEnd = weaponData.arms_animations.get("reload_end")
	
	if int(weaponState.get("mag", 0)) >= weaponData.magazine_size:
		PlaySyncAnims(gunID, "reload_end")
		var animDuration = maxf(GunAnimPlayer.get_animation(wpReloadEnd).length, ArmsAnimPlayer.get_animation(armReloadEnd).length)
		await get_tree().create_timer(animDuration).timeout
		weaponState["is_reloading"] = false
		canSwitch = true
		_ResumeLocomotion(0.15)
	else:
		PlaySyncAnims(gunID, "reload_step")
		weaponState.mag += 1
		weaponState.reserve -= 1
		var animDuration = maxf(GunAnimPlayer.get_animation(wpReloadStep).length, ArmsAnimPlayer.get_animation(armReloadStep).length)
		await get_tree().create_timer(animDuration).timeout
		ReloadShell(gunID)

func _GetAnimationDuration(animationPlayer: AnimationPlayer, animationName: String) -> float:
	if animationPlayer == null or animationName.is_empty() or not animationPlayer.has_animation(animationName):
		return 0.0

	var animation: Animation = animationPlayer.get_animation(animationName)
	if animation == null or animation.loop_mode != Animation.LOOP_NONE:
		return 0.0
	var playbackSpeed: float = absf(animationPlayer.speed_scale)
	if is_zero_approx(playbackSpeed):
		return 0.0
	return animation.length / playbackSpeed

func PlaySyncAnims(gunID: StringName, animationRole: String, blend: float = 0.0) -> void:
	var weaponData: WeaponData = GetWeaponData(gunID)
	if weaponData == null:
		return

	var gunAnimation: String = str(weaponData.weapon_animations.get(animationRole, ""))
	if GunAnimPlayer != null and not gunAnimation.is_empty() and GunAnimPlayer.has_animation(gunAnimation):
		GunAnimPlayer.stop(true)
		GunAnimPlayer.play(gunAnimation, blend)

	var armsAnimation: String = str(weaponData.arms_animations.get(animationRole, ""))
	if ArmsAnimPlayer != null and not armsAnimation.is_empty() and ArmsAnimPlayer.has_animation(armsAnimation):
		if str(ArmsAnimPlayer.current_animation) == armsAnimation and ArmsAnimPlayer.is_playing():
			ArmsAnimPlayer.stop(true)
		ArmsAnimPlayer.play(armsAnimation, blend)

func _OnArmsAnimationFinished(animationName: StringName) -> void:
	if _IsReloading() or _IsLocomotionClip(str(animationName)):
		return
	_ResumeLocomotion(0.15)

func CheckEmptyMag(gunID: StringName) -> void:
	var weaponData: WeaponData = GetWeaponData(gunID)
	var weaponState: Dictionary = GetWeaponState(gunID)
	if weaponData != null and weaponData.magazine_size > 0 and int(weaponState.get("mag", 0)) <= 0:
		PlaySyncAnims(gunID, "empty")

func Anim_PlaySound(sound: String) -> void:
	var weaponData: WeaponData = GetWeaponData(current_weapon_id)
	if weaponData == null or weaponData.sound_folder.is_empty():
		return
	Global.PlaySound("SFX", weaponData.sound_folder + sound)

func ShootDelay(gunID: StringName, extraDelay: float = 0.0) -> void:
	var weaponData: WeaponData = GetWeaponData(gunID)
	var weaponState: Dictionary = GetWeaponState(gunID)
	if weaponData == null or weaponState.is_empty() or not weaponState.get("can_shoot", false):
		return

	weaponState["can_shoot"] = false
	canSwitch = false
	await get_tree().create_timer(maxf(0.0, weaponData.fire_interval + extraDelay)).timeout
	canSwitch = true
	if is_inside_tree() and weapon_states.has(gunID):
		weaponState["can_shoot"] = true
