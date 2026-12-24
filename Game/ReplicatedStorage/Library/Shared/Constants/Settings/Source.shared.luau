--!strict

---> Centralized immutable configuration defaults for  runtime systems.

local Settings = {
	ShutdownSettings = {
		MigrationPlaceName  = 'Migration',
		CloseTimeoutSeconds = 25.0,
		PollIntervalSeconds = 0.25,
		ShutdownTopic       = 'Soft Shutdown',
		BroadcastTopic      = 'Broadcast Service',
	},
};



export type ShutdownSettingsType = {
	MigrationPlaceName:  string,
	CloseTimeoutSeconds: number,
	PollIntervalSeconds: number,
	ShutdownTopic:       string,
	BroadcastTopic:      string,
};

export type SettingsType = {
	ShutdownSettings: ShutdownSettingsType,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;



Table.Freeze(Settings);



return Settings;