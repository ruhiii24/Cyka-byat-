# What: Plays a sound effect with tiny random pitch
# and volume changes (and can randomly pick from a list of sounds, like 3 different sword swings!).

# Why: If you play the exact same gunshot or coin sound 20 times in a row,
# your ears get tired—it sounds like a broken robot (audio fatigue).
# Shifting pitch slightly by ±10% makes ONE sound file feel like 20 organic variations!

# When: Every punch, jump, coin pickup, footstep, or UI button click.

# How: Works two ways:

# Point to an existing node (audio_player_path)
# if you want 2D/3D positional sound (louder when close, quieter when far).

# Drop audio files into streams and leave audio_player_path empty—it spawns
# a clean one-shot player that deletes itself the moment the sound finishes (even if the enemy
# dies first!).

# Drawback: Spawning 100 one-shot audio nodes in a single frame can clip audio—use
# GodFeelFeedback.cooldown
#  (e.g., 0.04s) on rapid-fire lasers to keep the mix crisp.

@tool
class_name GFAudio
extends GodFeelFeedback
## One-shot SFX player with random pitch/volume variance and bus routing.

## One or more AudioStreams; when multiple are set, one is picked at random.
@export var streams: Array[AudioStream] = []
## Base playback volume in decibels.
@export_range(-60.0, 12.0, 0.5) var volume_db: float = 0.0
## Random +/- volume spread in decibels to avoid repetitive sound fatigue.
@export_range(0.0, 12.0, 0.25) var volume_variance_db: float = 1.0
## Base pitch scale (1.0 = normal speed/pitch).
@export_range(0.1, 4.0, 0.05) var pitch_scale: float = 1.0
## Random +/- pitch spread (e.g., 0.1 varies pitch between 0.9 and 1.1).
@export_range(0.0, 1.0, 0.01) var pitch_variance: float = 0.08
## Target Godot AudioBus name (e.g., "Master", "SFX", "UI").
@export var bus_name: StringName = &"Master"
## Optional existing AudioStreamPlayer / 2D / 3D node to reuse instead of spawning.
@export var audio_player_path: NodePath = NodePath("")


func get_estimated_duration() -> float:
	var chosen: AudioStream = _pick_stream()
	if chosen != null:
		return maxf(chosen.get_length(), 0.0)
	return 0.0


func _execute(context: GodFeelContext) -> float:
	var chosen: AudioStream = _pick_stream()
	var vol: float = volume_db + randf_range(-volume_variance_db, volume_variance_db)
	var pitch: float = clampf(
		pitch_scale + randf_range(-pitch_variance, pitch_variance), 0.1, 4.0
	)

	if not audio_player_path.is_empty():
		var node: Node = context.resolve_target(audio_player_path)
		if _play_existing_player(node, chosen, vol, pitch):
			return chosen.get_length() if chosen != null else 0.0

	if chosen == null:
		return 0.0

	if context.service != null and not context.is_editor_preview:
		context.service.play_audio_one_shot(chosen, vol, pitch, bus_name)
		return chosen.get_length() / pitch

	var host: Node = context.get_tween_host()
	if host == null:
		return 0.0
	var temp_player: AudioStreamPlayer = AudioStreamPlayer.new()
	temp_player.stream = chosen
	temp_player.volume_db = vol
	temp_player.pitch_scale = pitch
	temp_player.bus = bus_name
	host.add_child(temp_player)
	temp_player.finished.connect(
		func() -> void:
			if is_instance_valid(temp_player):
				temp_player.queue_free(),
		CONNECT_ONE_SHOT
	)
	temp_player.play()
	return chosen.get_length() / pitch


func _pick_stream() -> AudioStream:
	var valid: Array[AudioStream] = []
	for item: AudioStream in streams:
		if item != null:
			valid.append(item)
	if valid.is_empty():
		return null
	return valid[randi() % valid.size()]


func _play_existing_player(
	node: Node,
	chosen: AudioStream,
	vol: float,
	pitch: float
) -> bool:
	if node is AudioStreamPlayer:
		var p: AudioStreamPlayer = node as AudioStreamPlayer
		if chosen != null:
			p.stream = chosen
		p.volume_db = vol
		p.pitch_scale = pitch
		p.play()
		return true
	if node is AudioStreamPlayer2D:
		var p2: AudioStreamPlayer2D = node as AudioStreamPlayer2D
		if chosen != null:
			p2.stream = chosen
		p2.volume_db = vol
		p2.pitch_scale = pitch
		p2.play()
		return true
	if node is AudioStreamPlayer3D:
		var p3: AudioStreamPlayer3D = node as AudioStreamPlayer3D
		if chosen != null:
			p3.stream = chosen
		p3.volume_db = vol
		p3.pitch_scale = pitch
		p3.play()
		return true
	return false
