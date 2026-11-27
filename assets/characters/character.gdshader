shader_type spatial;
// Shared cast shader. Single albedo map → PBR-ish response + kinesis trim/rim/flash.
// Near-white, low-sat texels are emissive trim when trim_mask > 0.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float trim_mask = 0.0;
uniform float roughness_base = 0.55;
uniform float detail_strength = 0.35;
uniform float skin_softness = 0.22;

instance uniform vec4 trim_color : source_color = vec4(1.0);
instance uniform float trim_energy = 0.0;
instance uniform vec4 rim_color : source_color = vec4(1.0);
instance uniform float rim_energy = 0.0;
instance uniform vec4 flash_color : source_color = vec4(1.0);
instance uniform float flash_energy = 0.0;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	float mx = max(c.r, max(c.g, c.b));
	float mn = min(c.r, min(c.g, c.b));
	float sat = mx - mn;

	// Skin: warm mid-sat peachy hues get soft SSS + higher roughness.
	float skin = smoothstep(0.08, 0.22, sat) * smoothstep(0.25, 0.55, lum)
		* smoothstep(0.08, 0.0, abs(c.r - c.g) - 0.02) * step(c.r, c.g + 0.18) * step(c.b, c.r);

	// Armor / plastic: darker desaturated → more metal, lower roughness.
	float armor = (1.0 - sat) * smoothstep(0.15, 0.55, lum) * (1.0 - skin);

	float trim = trim_mask * smoothstep(0.55, 0.82, lum) * (1.0 - smoothstep(0.08, 0.22, sat));
	trim *= step(0.001, trim_energy);

	vec3 albedo = mix(c, trim_color.rgb, trim * 0.78);
	ALBEDO = albedo;
	METALLIC = clamp(armor * 0.45, 0.0, 0.55);
	ROUGHNESS = clamp(
		mix(roughness_base, 0.78, skin)
		- armor * 0.28
		- trim * 0.35
		+ (1.0 - lum) * 0.08,
		0.18, 0.92
	);
	SPECULAR = mix(0.45, 0.2, skin);

	// Cheap detail normals from albedo luminance (reads fabric/panel edges at distance).
	float l_dx = dFdx(lum);
	float l_dy = dFdy(lum);
	vec3 detail_n = normalize(vec3(-l_dx * detail_strength * 8.0, -l_dy * detail_strength * 8.0, 1.0));
	NORMAL_MAP = detail_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(detail_strength, detail_strength * 0.35, skin);

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 sss = albedo * skin * skin_softness * (0.35 + 0.65 * lum);
	EMISSION = trim_color.rgb * trim * trim_energy
		+ rim_color.rgb * fres * rim_energy
		+ flash_color.rgb * (0.28 + fres) * flash_energy
		+ sss;
}
