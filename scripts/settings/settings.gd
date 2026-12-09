extends Node

## Autoload Settings (bab 7.6). Menyimpan volume, bahasa, dan preset kualitas grafis.
## Pada peluncuran pertama, preset kualitas ("low", "medium", "high") dideteksi
## otomatis berdasarkan GPU/adapter perangkat.

signal quality_changed(preset: String)

const PATH := "user://settings.cfg"
const QUALITY_PRESETS := ["low", "medium", "high"]
const BG_FALLBACK_COLOR := Color(0.082, 0.098, 0.122, 1.0)

var cfg := ConfigFile.new()
var _detected_quality := ""

func _ready() -> void:
	cfg.load(PATH)   # tidak error jika file belum ada
	AudioServer.set_bus_volume_db(0, linear_to_db(get_value("audio", "master", 0.8)))
	TranslationServer.set_locale(get_value("ui", "locale", "id"))

	if not cfg.has_section_key("graphics", "quality"):
		_detected_quality = detect_recommended_quality()
		cfg.set_value("graphics", "quality", _detected_quality)
		cfg.save(PATH)
	else:
		_detected_quality = detect_recommended_quality()

	_apply_global_graphics(get_quality())
	get_tree().node_added.connect(_on_node_added)
	call_deferred("_apply_bg_shaders_in_tree")

func get_value(sec: String, key: String, default: Variant) -> Variant:
	return cfg.get_value(sec, key, default)

func set_value(sec: String, key: String, value: Variant) -> void:
	cfg.set_value(sec, key, value)
	cfg.save(PATH)

## Mengembalikan preset kualitas grafis aktif: "low", "medium", atau "high".
func get_quality() -> String:
	var q := String(get_value("graphics", "quality", "")).to_lower()
	if q in QUALITY_PRESETS:
		return q
	return detect_recommended_quality()

## Mengembalikan preset rekomendasi hasil deteksi GPU perangkat.
func get_recommended_quality() -> String:
	if _detected_quality == "":
		_detected_quality = detect_recommended_quality()
	return _detected_quality

## Mengubah preset kualitas grafis, menyimpan ke config, dan langsung menerapkan ke scene aktif.
func set_quality(preset: String) -> void:
	var q := preset.to_lower()
	if not (q in QUALITY_PRESETS):
		return
	if q == get_quality() and cfg.has_section_key("graphics", "quality"):
		return
	set_value("graphics", "quality", q)
	_apply_global_graphics(q)
	_apply_bg_shaders_in_tree()
	quality_changed.emit(q)

## Mendeteksi kemampuan GPU secara otomatis saat pertama kali dijalankan.
func detect_recommended_quality() -> String:
	if DisplayServer.get_name() == "headless":
		return "low"
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	var vendor := RenderingServer.get_video_adapter_vendor().to_lower()

	# Software renderer / VM / iGPU generasi sangat lama -> Low
	for kw in ["llvmpipe", "swiftshader", "basic render", "software", "vmware", "virtualbox", "gma "]:
		if gpu.contains(kw):
			return "low"
	if vendor.contains("intel") and (gpu.contains("hd graphics") or gpu.contains("celeron") or gpu.contains("pentium")):
		return "low"

	# GPU diskret modern (NVIDIA, AMD RX, Intel Arc, Apple Silicon) -> High
	for kw in ["rtx", "gtx", "geforce", "radeon rx", "quadro", "intel(r) arc", "intel arc", "apple m"]:
		if gpu.contains(kw):
			return "high"

	# iGPU modern (Intel UHD / Iris Xe, AMD Radeon Graphics / Vega) atau adapter tidak dikenal -> Medium
	if vendor.contains("intel") or vendor.contains("amd") or gpu.contains("uhd") or gpu.contains("iris") or gpu.contains("vega"):
		return "medium"

	return "medium"

func _apply_global_graphics(q: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	match q:
		"low":
			Engine.max_fps = 60
		"medium":
			Engine.max_fps = 60
		"high":
			Engine.max_fps = 0

func _on_node_added(node: Node) -> void:
	if node is ColorRect and node.name == "BgShader":
		_apply_bg_shader_to_node(node as ColorRect, get_quality())

func _apply_bg_shaders_in_tree() -> void:
	var root := get_tree().root
	if root == null:
		return
	for node in root.find_children("BgShader", "ColorRect", true, false):
		_apply_bg_shader_to_node(node as ColorRect, get_quality())

func _apply_bg_shader_to_node(rect: ColorRect, q: String) -> void:
	if rect == null:
		return
	if rect.material != null and not rect.has_meta("_saved_shader_mat"):
		rect.set_meta("_saved_shader_mat", rect.material)
	if q == "low":
		rect.material = null
		rect.color = BG_FALLBACK_COLOR
	else:
		if rect.has_meta("_saved_shader_mat"):
			rect.material = rect.get_meta("_saved_shader_mat")
