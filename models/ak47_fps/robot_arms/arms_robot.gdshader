shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D base_color_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D specular_mask_texture : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float metallic = 1.0;
uniform float normal_strength = 1.0;

const vec3 RGB_TO_BW = vec3(0.2126, 0.7152, 0.0722);

void fragment() {
	vec3 base_color = texture(base_color_texture, UV).rgb;
	float specular_mask = dot(texture(specular_mask_texture, UV).rgb, RGB_TO_BW);
	float roughness_value = dot(texture(roughness_texture, UV).rgb, RGB_TO_BW);

	// Mirrors the AK47 Blender material: diffuse multiplied by the grayscale specular map.
	ALBEDO = base_color * specular_mask;
	METALLIC = metallic;
	ROUGHNESS = roughness_value;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
}
