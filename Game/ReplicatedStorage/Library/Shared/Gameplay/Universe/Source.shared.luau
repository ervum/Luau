--!strict

---> World hierarchy metadata for Realms, Worlds, Zones, and zone music tracks with safe optional Workspace/Sound lookups.

export type LocationEntry = {
	Index:         number,
	Name:          string,
	Dangerousness: number?,
	Price:         number?,
	Currency:      ('Coins' | 'Diamond Coins')?,
	Song:          number?,
	Instance:      Instance?,
};

export type SongEntry = {
	Index:    number,
	Name:     string,
	Instance: Sound?,
};

export type UniverseType = {
	Zones:  { LocationEntry },
	Worlds: { LocationEntry },
	Realms: { LocationEntry },
	Map:    Instance?,
	Songs:  { SongEntry },
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Table = Library.Module.Table;

local Workspace = Services.Workspace;

local MapContainer: Instance? = Workspace:FindFirstChild('Map');
local RealmZero: Instance? = MapContainer and MapContainer:FindFirstChild('0') or nil;
local WorldZero: Instance? = RealmZero and RealmZero:FindFirstChild('0') or nil;



local function FindSoundByName(SoundName: string): (Sound?)
	local Found = Library.Instance(SoundName, nil, 'Sound');

	if Found and Found:IsA('Sound') then
		return Found;
	end

	return nil;
end

local function FindZoneInstance(ZoneName: string): (Instance?)
	return WorldZero and WorldZero:FindFirstChild(ZoneName) or nil;
end



local Songs: { SongEntry } = {
	{ Index = 0,  Name = 'Echoes of the Cascade', Instance = FindSoundByName('Echoes of the Cascade') },
	{ Index = 1,  Name = "Yggdrasil's Quest",     Instance = FindSoundByName("Yggdrasil's Quest")     },
	{ Index = -1, Name = 'Mystic Power',          Instance = FindSoundByName('Mystic Power')          },
};

local Realms: { LocationEntry } = {
	{ Index = 0, Name = "Prometheus' Sin", Instance = RealmZero },
};

local Worlds: { LocationEntry } = {
	{ Index = 0, Name = "Eden's Garden", Instance = WorldZero },
};

local Zones: { LocationEntry } = {
	{
		Index         = 0,
		Name          = "Irene's Falls",
		Dangerousness = 0.0,
		Price         = 0,
		Currency      = 'Coins',
		Song          = 0,
		Instance      = FindZoneInstance('0'),
	},
	{
		Index         = 1,
		Name          = "Demeter's Forest",
		Dangerousness = 0.2,
		Price         = 1e3,
		Currency      = 'Coins',
		Song          = 1,
		Instance      = FindZoneInstance('1'),
	},
	{
		Index         = 2,
		Name          = "Chloris' Field",
		Dangerousness = 0.3,
		Price         = 1e4,
		Currency      = 'Coins',
		Song          = 1,
		Instance      = FindZoneInstance('2'),
	},
	{
		Index         = 3,
		Name          = "Hermes' Gateway",
		Dangerousness = 0.5,
		Price         = 1e5,
		Currency      = 'Coins',
		Song          = 1,
		Instance      = FindZoneInstance('3'),
	},
	{
		Index    = -1,
		Name     = "Hephaestus' Hideout",
		Price    = 0,
		Currency = 'Coins',
		Song     = -1,
		Instance = FindZoneInstance('-1'),
	},
};

local Universe: UniverseType = {
	Zones  = Zones,
	Worlds = Worlds,
	Realms = Realms,
	Map    = MapContainer,
	Songs  = Songs,
};



Table.Freeze(Universe);



return Universe;