extends VoiceChat

## Records who called _from_server before VoiceChat's own checks run.

var from_server_senders: Array[int] = []


@rpc("any_peer", "call_remote", "unreliable", VoiceChat.CHANNEL)
func _from_server(speaker: int, sequence: int, packet: PackedByteArray) -> void:
	from_server_senders.append(multiplayer.get_remote_sender_id())
	super(speaker, sequence, packet)
