class_name ContractDefinition
extends Resource


# ==================================================
# MISSION TYPES
# ==================================================

enum MissionType {
	SETTLEMENT_DEFENSE,
	ELIMINATION
}


# ==================================================
# IDENTITY
# ==================================================

@export_group("Identity")

@export var contract_id: StringName = &""

@export var display_name: String = "Contract"

@export_multiline var description: String = ""


# ==================================================
# MISSION
# ==================================================

@export_group("Mission")

@export var mission_type: MissionType = \
	MissionType.SETTLEMENT_DEFENSE

@export var battle_scene: PackedScene


# ==================================================
# REWARDS
# ==================================================

@export_group("Rewards")

@export_range(0, 9999, 1)
var salvage_reward: int = 0
