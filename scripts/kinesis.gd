class_name Kinesis
extends RefCounted
## Static data for each selectable power set. Slot ids are shared so HUD and unlocks stay generic.

const ORDER: Array[StringName] = [&"tk", &"pyro", &"cryo", &"electro"]

const NAMES: Dictionary[StringName, String] = {
	&"tk": "TELEKINESIS", &"pyro": "PYROKINESIS", &"cryo": "CRYOKINESIS", &"electro": "ELECTROKINESIS",
}

const COLORS: Dictionary[StringName, Color] = {
	&"tk": Color(0.45, 0.82, 1.0),
	&"pyro": Color(1.0, 0.45, 0.12),
	&"cryo": Color(0.7, 0.95, 1.0),
	&"electro": Color(1.0, 0.9, 0.3),
}

const BLURBS: Dictionary[StringName, String] = {
	&"tk": "Move the world with your mind. Hurl people, cars and bullets.",
	&"pyro": "Become the fire. Burn crowds, detonate everything, rain meteors.",
	&"cryo": "Freeze, lock down and shatter. Raise walls of ice at will.",
	&"electro": "Lightning that chains between enemies. Blink faster than bullets.",
}

const SLOT_NAMES: Dictionary[StringName, Dictionary] = {
	&"tk": {&"push": "PUSH", &"grab": "GRAB", &"fly": "FLIGHT", &"lift": "LIFT", &"slam": "METEOR SLAM", &"shield": "BULLET SHIELD"},
	&"pyro": {&"push": "FIREBALL", &"grab": "FLAMETHROWER", &"fly": "JET FLIGHT", &"lift": "RING OF FIRE", &"slam": "MOLTEN SLAM", &"shield": "HEAT SHIELD"},
	&"cryo": {&"push": "ICE SHARDS", &"grab": "FREEZE RAY", &"fly": "FROST FLIGHT", &"lift": "GLACIAL SPIKES", &"slam": "FROST SLAM", &"shield": "ICE WALL"},
	&"electro": {&"push": "LIGHTNING", &"grab": "ARC BEAM", &"fly": "BOLT DASH", &"lift": "STORM FIELD", &"slam": "THUNDERSTRIKE", &"shield": "STATIC SHIELD"},
}

const HINTS: Dictionary[StringName, Dictionary] = {
	&"tk": {
		&"start": "LMB: tap to Push, hold to charge a Force Wave.   RMB: hold to Grab, release to Throw.\nThrow enemies into each other. Using powers makes you stronger.",
		&"fly": "Press F (or double-tap SPACE in the air) to fly. SPACE/CTRL to rise and sink, hold SHIFT to boost.",
		&"lift": "Press R to levitate everything around you. Pushing floating targets deals double damage.",
		&"slam": "Press Q to slam down. The higher you fall from, the bigger the crater.",
		&"shield": "Hold E to catch bullets. Release E or Push to send them back.",
	},
	&"pyro": {
		&"start": "LMB: tap for Fireball, hold to charge a bigger blast.   RMB: hold for Flamethrower.\nFireballs on burning enemies cause COMBUSTION. Red barrels love fire.",
		&"fly": "Press F (or double-tap SPACE in the air) to jet-fly. SPACE/CTRL rise and sink, hold SHIFT to boost.",
		&"lift": "Press R for a Ring of Fire: blasts enemies away and leaves the ground burning.",
		&"slam": "Press Q to dive. Higher falls leave bigger pools of lava.",
		&"shield": "Hold E for a Heat Shield that melts bullets. Release to unleash a flare scaled by what you melted.",
	},
	&"cryo": {
		&"start": "LMB: tap for Ice Shards, hold to charge a piercing Ice Lance.   RMB: hold Freeze Ray.\nEnough cold FREEZES enemies. Hit frozen enemies hard to SHATTER them.",
		&"fly": "Press F (or double-tap SPACE in the air) to fly on frost. SPACE/CTRL rise and sink, hold SHIFT to boost.",
		&"lift": "Press R to erupt a line of Glacial Spikes that launches everything in its path.",
		&"slam": "Press Q to Frost Slam: freezes everything around where you land.",
		&"shield": "Press E to raise an Ice Wall where you aim. It blocks bullets and launches anyone standing on it.",
	},
	&"electro": {
		&"start": "LMB: tap for a Lightning bolt that chains, hold to charge more chains.   RMB: hold Arc Beam.\nStunned enemies take double damage from Thunderstrike.",
		&"fly": "Press F to Bolt Dash where you aim, frying everyone you pass through.",
		&"lift": "Press R for a Storm Field that auto-zaps nearby enemies.",
		&"slam": "Press Q to call a Thunderstrike on your crosshair.",
		&"shield": "Hold E for a Static Shield. Every bullet that hits it zaps its shooter.",
	},
}


static func color(id: StringName) -> Color:
	return COLORS.get(id, COLORS[&"tk"])


static func slot_name(id: StringName, slot: StringName) -> String:
	var names: Dictionary = SLOT_NAMES.get(id, SLOT_NAMES[&"tk"])
	return names.get(slot, String(slot).to_upper())


static func hint(id: StringName, key: StringName) -> String:
	var h: Dictionary = HINTS.get(id, HINTS[&"tk"])
	return h.get(key, "")


static func create_powers(id: StringName) -> Powers:
	match id:
		&"pyro":
			return PyroPowers.new()
		&"cryo":
			return CryoPowers.new()
		&"electro":
			return ElectroPowers.new()
	return Powers.new()
