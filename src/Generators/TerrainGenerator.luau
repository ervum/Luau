--!strict

---> Seeded multi-octave fractal Brownian motion (fBm) grid terrain generator with biome thresholds and frame-budgeted chunk yielding.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local UtilityFolder: Instance = RootFolder:FindFirstChild('Utility') :: Instance;

local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Types = require(SharedFolder:FindFirstChild('Types') :: ModuleScript);
local Janitor = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript);



local WS: Workspace = (Services.WS);

export type TerrainSample = {
	Height:   number,
	Material: Enum.Material,
	Color:    Color3,
};

export type TerrainGeneratorObject = {
	Seed:         number,
	SampleHeight: ((self: TerrainGeneratorObject, GridX: number, GridZ: number) -> (number)),
	SampleBiome:  ((self: TerrainGeneratorObject, NormalizedHeight: number) -> (Enum.Material, Color3)),
	Generate:     ((self: TerrainGeneratorObject, SeedOverride: number?) -> (Model)),
	Clear:        ((self: TerrainGeneratorObject) -> ()),
	Destroy:      ((self: TerrainGeneratorObject) -> ()),
};

local TerrainGenerator: { [string?]: any } = { };
TerrainGenerator.__index = TerrainGenerator;



local function DeriveSeedOffsets(Seed: number): (number, number)
	local RNG: Random = Random.new(Seed);
	local OffsetX: number = RNG:NextNumber(-50000.0, 50000.0);
	local OffsetZ: number = RNG:NextNumber(-50000.0, 50000.0);

	return OffsetX, OffsetZ;
end



function TerrainGenerator.new(Config: Types.TerrainConfig?): (TerrainGeneratorObject)
	local ResolvedConfig: Types.TerrainConfig = Config or { };
	local InitialSeed: number = (ResolvedConfig.Seed) or math.random(1, 999999);
	local OffsetX: number, OffsetZ: number = DeriveSeedOffsets(InitialSeed);

	local InstanceObject: { [string?]: any } = {
		Seed       = InitialSeed,
		_Config    = ResolvedConfig,
		_OffsetX   = OffsetX,
		_OffsetZ   = OffsetZ,
		_Janitor   = Janitor.new(),
		_Model     = nil,
		_Destroyed = false,
	};

	setmetatable(InstanceObject, TerrainGenerator);

	return (InstanceObject :: any) :: TerrainGeneratorObject;
end

function TerrainGenerator:SampleHeight(GridX: number, GridZ: number): (number)
	local Config: Types.TerrainConfig = (self._Config);
	local Scale: number = math.max((Config.Scale) or 28.0, 0.001);
	local Amplitude: number = (Config.Amplitude) or 24.0;
	local Octaves: number = math.max(1, math.floor((Config.Octaves) or 4));
	local Persistence: number = (Config.Persistence) or 0.5;
	local Lacunarity: number = (Config.Lacunarity) or 2.0;

	local Frequency: number = 1.0;
	local OctaveAmplitude: number = 1.0;
	local NoiseTotal: number = 0.0;
	local MaxPossibleAmplitude: number = 0.0;

	for _: number = 1, Octaves do
		local SampleX: number = (((GridX / Scale) * Frequency) + (self._OffsetX));
		local SampleZ: number = (((GridZ / Scale) * Frequency) + (self._OffsetZ));
		local OctaveValue: number = math.noise(SampleX, SampleZ, 0.5);

		NoiseTotal += (OctaveValue * OctaveAmplitude);
		MaxPossibleAmplitude += OctaveAmplitude;

		OctaveAmplitude *= Persistence;
		Frequency *= Lacunarity;
	end

	local NormalizedNoise: number = ((NoiseTotal / math.max(MaxPossibleAmplitude, 0.001)) + 0.5);
	local ClampedNormalized: number = math.clamp(NormalizedNoise, 0.0, 1.0);

	return (ClampedNormalized * Amplitude);
end

function TerrainGenerator:SampleBiome(NormalizedHeight: number): (Enum.Material, Color3)
	if (NormalizedHeight <= 0.25) then
		return (Enum.Material.Sand), Color3.fromRGB(218, 198, 146);
	elseif (NormalizedHeight <= 0.58) then
		return (Enum.Material.Grass), Color3.fromRGB(82, 156, 86);
	elseif (NormalizedHeight <= 0.80) then
		return (Enum.Material.Rock), Color3.fromRGB(118, 120, 128);
	end

	return (Enum.Material.Snow), Color3.fromRGB(238, 244, 255);
end

function TerrainGenerator:Clear(): ()
	(self._Janitor :: Janitor.JanitorObject):Cleanup();
	self._Model = nil;
end

function TerrainGenerator:Generate(SeedOverride: number?): (Model)
	self:Clear();

	local ActiveSeed: number = SeedOverride or (self.Seed);
	local OffsetX: number, OffsetZ: number = DeriveSeedOffsets(ActiveSeed);

	self.Seed = ActiveSeed;
	self._OffsetX = OffsetX;
	self._OffsetZ = OffsetZ;

	local Config: Types.TerrainConfig = (self._Config);
	local Width: number = math.max(1, math.floor((Config.Width) or 48));
	local Length: number = math.max(1, math.floor((Config.Length) or 48));
	local CellSize: number = (Config.CellSize) or 4.0;
	local BaseHeight: number = (Config.BaseHeight) or 2.0;
	local Amplitude: number = math.max((Config.Amplitude) or 24.0, 0.001);
	local Origin: Vector3 = (Config.Origin) or Vector3.new(0.0, 0.0, 0.0);
	local BatchSize: number = math.max(1, math.floor((Config.BatchSize) or 64));
	local ParentContainer: Instance = (Config.ParentModel) or WS;

	local TerrainModel: Model = Instance.new('Model');
	TerrainModel.Name = `Terrain_{ActiveSeed}`;
	TerrainModel.Parent = ParentContainer;

	self._Model = TerrainModel;
	(self._Janitor :: Janitor.JanitorObject):Add(TerrainModel, 'Destroy');

	local SpawnedCount: number = 0;

	for GridX: number = 1, Width do
		for GridZ: number = 1, Length do
			local ColumnHeight: number = math.max(1.0, (BaseHeight + self:SampleHeight(GridX, GridZ)));
			local Normalized: number = math.clamp(((ColumnHeight - BaseHeight) / Amplitude), 0.0, 1.0);
			local ColumnMaterial: Enum.Material, ColumnColor: Color3 = self:SampleBiome(Normalized);

			local ColumnPart: Part = Instance.new('Part');
			ColumnPart.Name = `Cell_{GridX}_{GridZ}`;
			ColumnPart.Anchored = true;
			ColumnPart.Size = Vector3.new(CellSize, ColumnHeight, CellSize);
			ColumnPart.Position = Vector3.new(
				((Origin.X) + ((GridX - 1) * CellSize)),
				((Origin.Y) + (ColumnHeight * 0.5)),
				((Origin.Z) + ((GridZ - 1) * CellSize))
			);
			ColumnPart.Material = ColumnMaterial;
			ColumnPart.Color = ColumnColor;
			ColumnPart.TopSurface = (Enum.SurfaceType.Smooth);
			ColumnPart.BottomSurface = (Enum.SurfaceType.Smooth);
			ColumnPart.Parent = TerrainModel;

			SpawnedCount += 1;

			if ((SpawnedCount % BatchSize) == 0) then
				task.wait();
			end
		end
	end

	return TerrainModel;
end

function TerrainGenerator:Destroy(): ()
	if (self._Destroyed) then return end

	self._Destroyed = true;
	self:Clear();
end



return TerrainGenerator :: {
	new: ((Config: Types.TerrainConfig?) -> (TerrainGeneratorObject)),
};
