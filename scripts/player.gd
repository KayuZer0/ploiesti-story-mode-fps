extends CharacterBody3D

@onready var Scene: Node = get_tree().get_current_scene()
@onready var UI: CanvasLayer = Scene.find_child("CanvasLayer") as CanvasLayer
@onready var GunLabel: Label = UI.find_child("Gun") as Label if UI != null else null

@onready var Camera: Camera3D = $Head/Camera
@onready var ViewmodelCamera: Camera3D = $"Head/Camera/Viewport Container/Viewport/Viewmodel Camera"
@onready var Viewmodel: Node3D = $"Head/Camera/Viewport Container/Viewport/Guns"
@onready var Head: Node3D = $Head
@onready var CollisionShape: CollisionShape3D = $CollisionShape3D
@onready var GunController: Node = $"Gun Controller"

enum STATES {
	GROUND,
	WALKING,
	RUNNING,
	CROUCHING,
	CROUCH_WALKING,
	AIRBORNE,
	FREEZE,
	DIE
}

var state: STATES = STATES.AIRBORNE
var health = 100
var mouseSensitivity = 0.05
var is_crouching: bool = false

var _capsule: CapsuleShape3D
var _standing_shape: CapsuleShape3D
var _standing_height: float
var _standing_collision_transform: Transform3D
var _standing_head_y: float
var _crouch_height: float

@export var speed: float = 6.0
@export var run_speed: float = 12.0
@export var crouch_speed: float = 4.0
@export var accel: float = 75.0
@export var decel: float = 75.0
@export var gravity: float = 20.0
@export var jump: float = 8.0
@export var crouch_height: float = 1.2
@export var crouch_head_offset: float = 0.55
@export var crouch_transition_speed: float = 5.0
@export var controller_look_sensitivity: float = 180.0
@export_group("Weapon Sway")
@export var sway_look: float = 0.014
@export var sway_return: float = 11.0
@export var sway_strafe_roll: float = 1.15
@export var sway_strafe_shift: float = 0.006

const SWAY_POSITION_PER_DEG := 0.0045
const SWAY_ROLL_SCALE := 1.15
const SWAY_MAX_DEG := 2.4
const SWAY_MAX_ROLL_DEG := 3.2
const SWAY_MAX_POSITION := 0.012
const SWAY_ATTACK_OMEGA := 16.0

var _viewmodel_rest := Transform3D.IDENTITY
var _sway_yaw_deg := 0.0
var _sway_pitch_deg := 0.0
var _sway_yaw_vel := 0.0
var _sway_pitch_vel := 0.0
var _sway_strafe_roll := 0.0
var _sway_strafe_shift := 0.0
var _sway_strafe_roll_vel := 0.0
var _sway_strafe_shift_vel := 0.0
var _look_delta_frame := Vector2.ZERO

func _ready() -> void:
	if Viewmodel != null:
		_viewmodel_rest = Viewmodel.transform
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	if GunLabel == null:
		push_warning("Player HUD label 'Gun' was not found; weapon text will be hidden.")

	_capsule = CollisionShape.shape as CapsuleShape3D
	if _capsule == null:
		push_error("Player crouching requires a CapsuleShape3D on CollisionShape3D.")
		return
	_capsule = _capsule.duplicate() as CapsuleShape3D
	CollisionShape.shape = _capsule
	_standing_shape = _capsule.duplicate() as CapsuleShape3D
	_standing_height = _capsule.height
	_standing_collision_transform = CollisionShape.transform
	_standing_head_y = Head.position.y
	_crouch_height = clampf(crouch_height, _capsule.radius * 2.0, _standing_height)


func _input(event: InputEvent) -> void:
	if not _is_locked_state() and event is InputEventMouseMotion:
		RotateCamera(event.relative * mouseSensitivity)

func _process(delta: float) -> void:
	UpdateGunLabel()
	ViewmodelCamera.transform = Camera.transform
	_apply_weapon_sway(delta)

	if not _is_locked_state():
		SwitchGun()
		Firearm()

func UpdateGunLabel() -> void:
	if GunLabel == null or GunController == null:
		return

	var weaponData: WeaponData = GunController.GetWeaponData(GunController.current_weapon_id)
	if weaponData == null:
		return

	var labelText: String = "Gun: " + weaponData.display_name
	if weaponData.magazine_size > 0:
		var ammoState: Dictionary = GunController.GetWeaponState(GunController.current_weapon_id)
		labelText += " | Ammo: %d / %d" % [int(ammoState.get("mag", 0)), int(ammoState.get("reserve", 0))]

	if GunLabel.text != labelText:
		GunLabel.text = labelText


func _physics_process(delta: float) -> void:
	var movementInput := Vector2.ZERO
	if not _is_locked_state():
		var lookInput = Input.get_vector("look_left", "look_right", "look_up", "look_down")
		RotateCamera(lookInput * controller_look_sensitivity * delta)

	match state:
		STATES.GROUND, STATES.WALKING, STATES.RUNNING, STATES.CROUCHING, STATES.CROUCH_WALKING:
			movementInput = Input.get_vector("left", "right", "forward", "backward")
			_update_crouch(Input.is_action_pressed("crouch"))
			velocity.y = 0.0
			if Input.is_action_just_pressed("jump") and not is_crouching:
				velocity.y = jump
				ChangeState(STATES.AIRBORNE)
			Move(delta, movementInput)
			if state != STATES.AIRBORNE:
				_update_ground_state(movementInput)
		STATES.AIRBORNE:
			movementInput = Input.get_vector("left", "right", "forward", "backward")
			Move(delta, movementInput)
			ApplyGravity(delta)
		STATES.FREEZE, STATES.DIE:
			velocity = Vector3.ZERO
			return

	Head.position.y = move_toward(Head.position.y, _standing_head_y - (crouch_head_offset if is_crouching else 0.0), crouch_transition_speed * delta)
	move_and_slide()

	if state == STATES.AIRBORNE and is_on_floor() and velocity.y <= 0.0:
		velocity.y = 0.0
		ChangeState(STATES.CROUCHING if is_crouching else STATES.GROUND)
	elif _is_grounded_state(state) and not is_on_floor():
		ChangeState(STATES.AIRBORNE)

func ChangeState(to: STATES) -> void:
	if state == to:
		return
	state = to
	if GunController != null:
		GunController.PlayMovementAnimation(GetLocomotionAnimationKey())

func GetLocomotionAnimationKey() -> StringName:
	match state:
		STATES.WALKING:
			return &"walk"
		STATES.RUNNING:
			return &"run"
		STATES.CROUCHING:
			return &"idle"
		STATES.CROUCH_WALKING:
			return &"crouch_walk"
		_:
			return &"idle"

func _update_ground_state(input_vector: Vector2) -> void:
	var nextState: STATES = STATES.GROUND
	if is_crouching:
		nextState = STATES.CROUCH_WALKING if input_vector != Vector2.ZERO else STATES.CROUCHING
	elif input_vector != Vector2.ZERO:
		nextState = STATES.RUNNING if Input.is_action_pressed("run") else STATES.WALKING
	ChangeState(nextState)

func _update_crouch(wants_to_crouch: bool) -> void:
	if wants_to_crouch == is_crouching:
		return
	if not wants_to_crouch and not _can_stand_up():
		return

	is_crouching = wants_to_crouch
	var newHeight: float = _crouch_height if is_crouching else _standing_height
	_capsule.height = newHeight
	CollisionShape.transform = _standing_collision_transform
	CollisionShape.position.y -= (_standing_height - newHeight) * 0.5

func _can_stand_up() -> bool:
	if _standing_shape == null or not is_inside_tree():
		return true

	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _standing_shape
	query.transform = global_transform * _standing_collision_transform
	query.transform.origin += Vector3.UP * 0.05
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _is_grounded_state(checkState: STATES) -> bool:
	return checkState in [STATES.GROUND, STATES.WALKING, STATES.RUNNING, STATES.CROUCHING, STATES.CROUCH_WALKING]

func _is_locked_state() -> bool:
	return state in [STATES.FREEZE, STATES.DIE]

func Move(delta: float, input_vector: Vector2) -> void:
	var direction = global_basis * Vector3(input_vector.x, 0.0, input_vector.y)
	direction.y = 0.0
	var isRunning: bool = _is_grounded_state(state) and Input.is_action_pressed("run")
	var movementSpeed: float = crouch_speed if is_crouching else (run_speed if isRunning else speed)
	var targetVelocity = direction * movementSpeed
	var movementRate = accel if input_vector != Vector2.ZERO else decel
	var horizontalVelocity = Vector3(velocity.x, 0.0, velocity.z)
	horizontalVelocity = horizontalVelocity.move_toward(targetVelocity, movementRate * delta)
	velocity.x = horizontalVelocity.x
	velocity.z = horizontalVelocity.z

func ApplyGravity(delta: float) -> void:
	velocity.y -= gravity * delta

func RotateCamera(look_delta: Vector2) -> void:
	rotate_y(deg_to_rad(-look_delta.x))
	Head.rotate_x(deg_to_rad(-look_delta.y))
	Head.rotation.x = clamp(Head.rotation.x, deg_to_rad(-89), deg_to_rad(89))
	_look_delta_frame += look_delta

# Positive look x looks right and positive look y looks down. sway_look is degrees
# of lag per degree/second of look. The spring eases out when the look stops.
func _apply_weapon_sway(delta: float) -> void:
	if Viewmodel == null:
		_look_delta_frame = Vector2.ZERO
		return

	var look_rate := _look_delta_frame / maxf(delta, 0.001)
	_look_delta_frame = Vector2.ZERO
	var yaw_target := clampf(-look_rate.x * sway_look, -SWAY_MAX_DEG, SWAY_MAX_DEG)
	var pitch_target := clampf(-look_rate.y * sway_look, -SWAY_MAX_DEG, SWAY_MAX_DEG)
	var release_omega := maxf(sway_return, 0.01)
	var yaw_omega := SWAY_ATTACK_OMEGA if absf(yaw_target) > absf(_sway_yaw_deg) else release_omega
	var pitch_omega := SWAY_ATTACK_OMEGA if absf(pitch_target) > absf(_sway_pitch_deg) else release_omega
	var yaw_state := _spring_toward(_sway_yaw_deg, _sway_yaw_vel, yaw_target, yaw_omega, delta)
	var pitch_state := _spring_toward(_sway_pitch_deg, _sway_pitch_vel, pitch_target, pitch_omega, delta)
	_sway_yaw_deg = yaw_state.x
	_sway_yaw_vel = yaw_state.y
	_sway_pitch_deg = pitch_state.x
	_sway_pitch_vel = pitch_state.y

	var local_velocity := global_basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	var lateral := clampf(local_velocity.x / maxf(run_speed, 0.001), -1.0, 1.0)
	var roll_state := _spring_toward(_sway_strafe_roll, _sway_strafe_roll_vel, -lateral * sway_strafe_roll, release_omega, delta)
	var shift_state := _spring_toward(_sway_strafe_shift, _sway_strafe_shift_vel, -lateral * sway_strafe_shift, release_omega, delta)
	_sway_strafe_roll = roll_state.x
	_sway_strafe_roll_vel = roll_state.y
	_sway_strafe_shift = shift_state.x
	_sway_strafe_shift_vel = shift_state.y

	var roll_deg := clampf(_sway_yaw_deg * SWAY_ROLL_SCALE + _sway_strafe_roll, -SWAY_MAX_ROLL_DEG, SWAY_MAX_ROLL_DEG)
	var offset := Vector3(
		clampf(_sway_yaw_deg * SWAY_POSITION_PER_DEG + _sway_strafe_shift, -SWAY_MAX_POSITION, SWAY_MAX_POSITION),
		clampf(-_sway_pitch_deg * SWAY_POSITION_PER_DEG, -SWAY_MAX_POSITION, SWAY_MAX_POSITION),
		0.0
	)
	var sway_basis := Basis.from_euler(Vector3(
		deg_to_rad(-_sway_pitch_deg),
		deg_to_rad(-_sway_yaw_deg),
		deg_to_rad(roll_deg)
	))
	Viewmodel.transform = Transform3D(sway_basis * _viewmodel_rest.basis, _viewmodel_rest.origin + offset)

func _spring_toward(current: float, velocity: float, target: float, omega: float, delta: float) -> Vector2:
	var decay := exp(-omega * delta)
	var offset := current - target
	var slope := velocity + omega * offset
	var next_offset := (offset + slope * delta) * decay
	var next_velocity := (slope - omega * (offset + slope * delta)) * decay
	return Vector2(target + next_offset, next_velocity)

func SwitchGun() -> void:
	var direction := 0
	if Input.is_action_just_pressed("gun_next"):
		direction = 1
	elif Input.is_action_just_pressed("gun_prev"):
		direction = -1
	else:
		return

	var playerWeapons: Array[StringName] = Global.PLAYER_WEAPONS
	if playerWeapons.is_empty():
		return

	var currentIndex: int = playerWeapons.find(GunController.current_weapon_id)
	if currentIndex == -1:
		GunController.SetWeapon(playerWeapons[0])
		return

	var nextIndex: int = posmod(currentIndex + direction, playerWeapons.size())
	GunController.SetWeapon(playerWeapons[nextIndex])

func Firearm() -> void:
	if Input.is_action_pressed("shoot"):
		GunController.Shoot()
	if Input.is_action_just_released("shoot"):
		GunController.StopShoot()
	if Input.is_action_just_pressed("reload"):
		GunController.Reload(GunController.current_weapon_id)
