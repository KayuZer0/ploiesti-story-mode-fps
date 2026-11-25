extends Camera3D

var shakeDecay: float = 5.0
var maxShakeOffset: Vector2 = Vector2(0.5, 0.5)
var shakeStrength: float = 0.0

func _process(delta: float) -> void:
	if shakeStrength > 0.0:
		shakeStrength = move_toward(shakeStrength, 0.0, shakeDecay * delta)
		_apply_shake()
	else:
		h_offset = 0.0
		v_offset = 0.0

func _apply_shake() -> void:
	var hOffset: float = Global.RNG.randf_range(-1.0, 1.0) * maxShakeOffset.x * shakeStrength
	var vOffset: float = Global.RNG.randf_range(-1.0, 1.0) * maxShakeOffset.y * shakeStrength

	h_offset = hOffset
	v_offset = vOffset

func Shake(strength: float) -> void:
	shakeStrength = clamp(shakeStrength + strength, 0.0, 1.0)
