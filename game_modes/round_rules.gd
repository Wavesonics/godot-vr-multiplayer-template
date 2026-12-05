class_name RoundRules
extends RefCounted


## The peer with the single highest score; 0 when empty or tied for first.
static func leader(scores: Dictionary[int, int]) -> int:
	var best_peer := 0
	var best_score := 0
	var tied := false
	for peer: int in scores:
		var score: int = scores[peer]
		if best_peer == 0 or score > best_score:
			best_peer = peer
			best_score = score
			tied = false
		elif score == best_score:
			tied = true
	return 0 if tied else best_peer


## A kill limit of 0 or less means the round ends only on time, and a negative seconds_left means
## it has no clock.
static func is_over(scores: Dictionary[int, int], kill_limit: int, seconds_left: int) -> bool:
	if seconds_left == 0:
		return true
	if kill_limit <= 0:
		return false
	for peer: int in scores:
		if scores[peer] >= kill_limit:
			return true
	return false
