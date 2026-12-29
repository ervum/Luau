--!strict

---> Centralized immutable configuration defaults for runtime systems.

local Settings = {
	ShutdownSettings = {
		MigrationPlaceName  = 'Migration',
		CloseTimeoutSeconds = 25.0,
		PollIntervalSeconds = 0.25,
		ShutdownTopic       = 'Soft Shutdown',
		BroadcastTopic      = 'Broadcast Service',
	},

	EnemySettings = {
		MinimumPerZone                  = 6,
		MaximumPerZone                  = 12,
		InitialSpawnStaggerSeconds      = 0.12,
		ReplenishDelayMinimumSeconds    = 1.25,
		ReplenishDelayMaximumSeconds    = 2.75,
		MinimumSpacing                  = 6.0,
		MaximumSpawnAttempts            = 16,

		---> PSX-style sky-drop entrance animation settings.
		DropHeight                      = 55.0,
		DropDurationMinimumSeconds      = 0.45,
		DropDurationMaximumSeconds      = 0.65,
		LandingSquashXZ                 = 1.28,
		LandingSquashY                  = 0.72,

		---> Subtle organic skin & size variations.
		ColorHueShift                   = 0.055,
		ColorSaturationShift            = 0.10,
		ColorValueShift                 = 0.08,
		ScaleVariationMinimum           = 0.90,
		ScaleVariationMaximum           = 1.12,

		---> Dangerous (elite/boss) enemy modifiers.
		DangerousBaseChance        = 0.05, ---> 5% base chance + scaled by Universe Zone.Dangerousness
		DangerousZoneChanceScale   = 0.15, ---> e.g. Dangerousness 0.5 adds +7.5% chance
		DangerousHealthMultiplier  = 10.0,
		DangerousRewardMultiplier  = 10.0,
		DangerousScaleMultiplier   = 1.45,
		DangerousTitle             = 'Dangerous',
		DangerousHighlightFill     = Color3.fromRGB(239, 68, 68),
		DangerousHighlightOutline  = Color3.fromRGB(251, 191, 36),

		---> Per-zone enemy stats keyed by "Realm.World.Zone" (matches Workspace.Map.<Realm>.<World>.<Zone>).
		ZoneStats = {
			['0.0.0'] = {
				Name          = 'Cascade Slime',
				MinimumHealth = 100,
				MaximumHealth = 1500,
				BaseReward    = 25,
			},
			['0.0.1'] = {
				Name          = 'Forest Slime',
				MinimumHealth = 1500,
				MaximumHealth = 12000,
				BaseReward    = 150,
			},
			['0.0.2'] = {
				Name          = 'Field Slime',
				MinimumHealth = 12000,
				MaximumHealth = 95000,
				BaseReward    = 900,
			},
			['0.0.3'] = {
				Name          = 'Gateway Slime',
				MinimumHealth = 95000,
				MaximumHealth = 750000,
				BaseReward    = 5500,
			},
		},
	},
};



export type ShutdownSettingsType = {
	MigrationPlaceName:  string,
	CloseTimeoutSeconds: number,
	PollIntervalSeconds: number,
	ShutdownTopic:       string,
	BroadcastTopic:      string,
};

export type ZoneEnemyStatsType = {
	Name:          string,
	MinimumHealth: number,
	MaximumHealth: number,
	BaseReward:    number,
};

export type EnemySettingsType = {
	MinimumPerZone:               number,
	MaximumPerZone:               number,
	InitialSpawnStaggerSeconds:   number,
	ReplenishDelayMinimumSeconds: number,
	ReplenishDelayMaximumSeconds: number,
	MinimumSpacing:               number,
	MaximumSpawnAttempts:         number,
	DropHeight:                   number,
	DropDurationMinimumSeconds:   number,
	DropDurationMaximumSeconds:   number,
	LandingSquashXZ:              number,
	LandingSquashY:               number,
	ColorHueShift:                number,
	ColorSaturationShift:         number,
	ColorValueShift:              number,
	ScaleVariationMinimum:        number,
	ScaleVariationMaximum:        number,
	DangerousBaseChance:        number,
	DangerousZoneChanceScale:   number,
	DangerousHealthMultiplier:  number,
	DangerousRewardMultiplier:  number,
	DangerousScaleMultiplier:   number,
	DangerousTitle:             string,
	DangerousHighlightFill:     Color3,
	DangerousHighlightOutline:  Color3,
	ZoneStats:                  { [string]: ZoneEnemyStatsType },
};

export type SettingsType = {
	ShutdownSettings: ShutdownSettingsType,
	EnemySettings:    EnemySettingsType,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(Settings);



return Settings;