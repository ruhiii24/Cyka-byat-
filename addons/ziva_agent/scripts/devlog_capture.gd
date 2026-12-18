extends Node

const STATE_PATH := "user://ziva/extensions/godot-gamedev/devlog/state.json"
const SEGMENT_SECONDS := 10
const MIX_CHUNK_FRAMES := 512
const MAX_AUDIO_LAG_S := 0.05

var _fps := 30
var _pid := -1
var _pipe: FileAccess
var _audio_pid := -1
var _audio_pipe: FileAccess
var _capture := AudioEffectCapture.new()
var _audio_lost := 0
var _audio_pos := 0
var _audio_frames := 0
var _audio_t0_usec := 0
var _speaker_pairs := AudioServer.get_speaker_mode() + 1
var _writer: Thread
var _queue: Array[Array] = []
var _video_queued := 0
var _last_video: Array = []
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _stopping := false
var _next_ms := 0.0
var _size := Vector2i.ZERO
var _async := false

func _ready() -> void:
	if OS.has_feature("template") or DisplayServer.get_name() == "headless" or not FileAccess.file_exists(STATE_PATH):
		queue_free()
		return
	var state = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
	if typeof(state) != TYPE_DICTIONARY or not state.get("enabled", false) or state.get("paused", false):
		queue_free()
		return
	var dir: String = state.get("recordings", "")
	var ffmpeg: String = state.get("ffmpeg", "")
	if dir.is_empty() or ffmpeg.is_empty():
		push_error("Ziva Devlog: recording is on but %s names no folder or no encoder; this run is not recorded." % STATE_PATH)
		queue_free()
		return
	_async = RenderingServer.get_rendering_device() != null
	_fps = 30 if _async else 15
	var out := dir.path_join("game/%d" % int(Time.get_unix_time_from_system()))
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().process_frame
	_size = Vector2i(get_viewport().get_texture().get_size())
	if not _start_encoder(ffmpeg, out):
		queue_free()
		return
	_capture.buffer_length = 4.0
	AudioServer.add_bus_effect(0, _capture)
	_writer = Thread.new()
	_writer.start(_write_loop)
	RenderingServer.frame_post_draw.connect(_on_post_draw)

func _start_encoder(ffmpeg: String, out: String) -> bool:
	var args := PackedStringArray(["-hide_banner", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgba",
		"-s", "%dx%d" % [_size.x, _size.y], "-framerate", str(_fps), "-i", "-", "-an",
		"-vf", "scale='min(1280,iw)':-2", "-c:v", "libopenh264", "-rc_mode", "bitrate", "-b:v", "4M",
		"-pix_fmt", "yuv420p", "-g", str(_fps * 2),
		"-f", "segment", "-segment_time", str(SEGMENT_SECONDS), "-reset_timestamps", "1", "-segment_format", "mp4",
		"-segment_format_options", "movflags=+frag_keyframe+empty_moov+default_base_moof", out.replace("%", "%%").path_join("seg_%04d.mp4")])
	var audio_args := PackedStringArray(["-hide_banner", "-loglevel", "error", "-f", "f64le" if OS.has_feature("double") else "f32le",
		"-ar", str(int(AudioServer.get_mix_rate())), "-ac", "2", "-i", "-", "-c:a", "aac", "-b:a", "160k",
		"-f", "mp4", "-frag_duration", "1000000", "-movflags", "+delay_moov+default_base_moof", out.path_join("audio.mp4")])
	var p := _spawn(ffmpeg, args, out.path_join("ffmpeg.log"))
	var a := _spawn(ffmpeg, audio_args, out.path_join("ffmpeg-audio.log"))
	if p.is_empty() or a.is_empty():
		push_error("Ziva Devlog: the encoder at %s could not start, so this run is not recorded." % ffmpeg)
		return false
	_pipe = p["stdio"]
	_pid = p["pid"]
	_audio_pipe = a["stdio"]
	_audio_pid = a["pid"]
	var meta := FileAccess.open(out.path_join("meta.json"), FileAccess.WRITE)
	meta.store_string(JSON.stringify({"start_unix": Time.get_unix_time_from_system(), "fps": _fps,
		"size": [_size.x, _size.y], "segment_s": SEGMENT_SECONDS, "async_readback": _async}))
	meta.close()
	return true

func _spawn(ffmpeg: String, args: PackedStringArray, report: String) -> Dictionary:
	OS.set_environment("FFREPORT", "file=%s:level=24" % report.replace("%", "%%").replace("\\", "/").replace(":", "\\:"))
	var p := OS.execute_with_pipe(ffmpeg, args)
	OS.unset_environment("FFREPORT")
	return p

func _write_loop() -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		if _queue.is_empty():
			_mutex.unlock()
			if _stopping:
				return
			continue
		var item: Array = _queue.pop_front()
		var copies: int = item[2]
		if item[0] == _pipe:
			_video_queued -= 1
		_mutex.unlock()
		for i in copies:
			item[0].store_buffer(item[1])

func _enqueue(buf: PackedByteArray, copies: int) -> void:
	if _stopping:
		return
	if buf.size() != _size.x * _size.y * 4:
		push_error("Ziva Devlog: the game's frames changed size or format (%d bytes, expected %d); recording of this run stopped." % [buf.size(), _size.x * _size.y * 4])
		_finish.call_deferred()
		return
	_mutex.lock()
	if _video_queued < 8:
		_last_video = [_pipe, buf, copies]
		_queue.push_back(_last_video)
		_video_queued += 1
		_sem.post()
	else:
		_last_video[2] += copies
	_mutex.unlock()

func _enqueue_audio() -> void:
	var lost := _capture.get_discarded_frames() - _audio_lost
	_audio_lost += lost
	var frames := _capture.get_buffer(_capture.get_frames_available())
	var front := PackedVector2Array()
	var i := 0
	while i < frames.size():
		var end := mini(frames.size(), i + MIX_CHUNK_FRAMES - _audio_pos % MIX_CHUNK_FRAMES)
		if (_audio_pos / MIX_CHUNK_FRAMES) % _speaker_pairs == 0:
			front.append_array(frames.slice(i, end))
		_audio_pos += end - i
		i = end
	_audio_pos += lost
	_audio_frames += front.size()
	var mix_rate := AudioServer.get_mix_rate()
	var behind := int((Time.get_ticks_usec() - _audio_t0_usec) * mix_rate / 1000000.0) - _audio_frames
	if behind > mix_rate * MAX_AUDIO_LAG_S:
		front.resize(front.size() + behind)
		_audio_frames += behind
	if front.is_empty():
		return
	var buf := front.to_byte_array()
	_mutex.lock()
	_queue.push_back([_audio_pipe, buf, 1])
	_sem.post()
	_mutex.unlock()

func _on_post_draw() -> void:
	var now := Time.get_ticks_msec()
	if _next_ms == 0.0:
		_next_ms = now
		AudioServer.lock()
		_capture.clear_buffer()
		_audio_lost = _capture.get_discarded_frames()
		_audio_t0_usec = Time.get_ticks_usec()
		AudioServer.unlock()
	_enqueue_audio()
	if now < _next_ms:
		return
	var ticks := int((now - _next_ms) / (1000.0 / _fps)) + 1
	_next_ms += ticks * (1000.0 / _fps)
	var tex := get_viewport().get_texture()
	if _async:
		RenderingServer.get_rendering_device().texture_get_data_async(RenderingServer.texture_get_rd_texture(tex.get_rid()), 0,
			_enqueue.bind(ticks))
	else:
		var img := tex.get_image()
		img.convert(Image.FORMAT_RGBA8)
		_enqueue(img.get_data(), ticks)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_finish()

func _exit_tree() -> void:
	_finish()

func _finish() -> void:
	if _pipe == null or _stopping:
		return
	_stopping = true
	if RenderingServer.frame_post_draw.is_connected(_on_post_draw):
		RenderingServer.frame_post_draw.disconnect(_on_post_draw)
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) == _capture:
			AudioServer.remove_bus_effect(0, i)
			break
	_sem.post()
	_writer.wait_to_finish()
	_pipe.close()
	_audio_pipe.close()
	var deadline := Time.get_ticks_msec() + 3000
	while (OS.is_process_running(_pid) or OS.is_process_running(_audio_pid)) and Time.get_ticks_msec() < deadline:
		OS.delay_msec(20)
