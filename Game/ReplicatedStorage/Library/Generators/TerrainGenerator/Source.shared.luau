--!strict

---> Seeded multi-octave fractal Brownian motion grid terrain generator with configurable biomes, cancellation-safe batching, Cacher construction, and optional Cacher pooling.

local TerrainGenerator = { };
TerrainGenerator.__index = TerrainGenerator;



export type BiomeDefinition = {
	MaximumNormalizedHeight: number,
	Material:                Enum.Material,
	Color:                   Color3,
};

export type TerrainConfiguration = {
	Seed:        number?,
	Width:       number?,
	Length:      number?,
	CellSize:    number?,
	Scale:       number?,
	Amplitude:   number?,
	Octaves:     number?,
	Persistence: number?,
	Lacunarity:  number?,
	BaseHeight:  number?,
	BatchSize:   number?,
	Origin:      Vector3?,
	ParentModel: Instance?,
	Biomes:      { BiomeDefinition }?,
	UsePool:     boolean?,
};

export type TerrainSample = {
	Height:   number,
	Material: Enum.Material,
	Color:    Color3,
};

export type TerrainGeneratorObject = {
	Seed:                   number,
	SampleHeight:           ((self: TerrainGeneratorObject, GridX: number, GridZ: number) -> (number)),
	SampleBiome:            ((self: TerrainGeneratorObject, NormalizedHeight: number) -> (Enum.Material, Color3)),
	Generate:               ((self: TerrainGeneratorObject, SeedOverride: number?) -> (Model)),
	GenerateAsynchronously: ((self: TerrainGeneratorObject, SeedOverride: number?) -> (any)),
	Clear:                  ((self: TerrainGeneratorObject) -> (TerrainGeneratorObject)),
	Destroy:                ((self: TerrainGeneratorObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Janitor = Library.Module.Janitor;
local Promiser = Library.Module.Promiser;
local Mathematics = Library.Module.Mathematics;
local Cacher = Library.Module.Cacher;
local Ensurer = Library.Module.Ensurer;

local Workspace = Services.Workspace;

local DefaultBiomes: { BiomeDefinition } = {
	{ MaximumNormalizedHeight = 0.25, Material = Enum.Material.Sand,  Color = Color3.fromRGB(218, 198, 146) },
	{ MaximumNormalizedHeight = 0.58, Material = Enum.Material.Grass, Color = Color3.fromRGB(82, 156, 86) },
	{ MaximumNormalizedHeight = 0.80, Material = Enum.Material.Rock,  Color = Color3.fromRGB(118, 120, 128) },
	{ MaximumNormalizedHeight = 1.00, Material = Enum.Material.Snow,  Color = Color3.fromRGB(238, 244, 255) },
};



local function DeriveSeedOffsets(Seed: number): (number, number)
	local RandomGenerator = Mathematics.CreateSeeded(Seed);
	local OffsetX: number = RandomGenerator:NextNumber(-50000.0, 50000.0);
	local OffsetZ: number = RandomGenerator:NextNumber(-50000.0, 50000.0);

	return OffsetX, OffsetZ;
end



function TerrainGenerator.New(Configuration: TerrainConfiguration?): (TerrainGeneratorObject)
	local ResolvedConfiguration: TerrainConfiguration = Configuration or { };

	Ensurer.Rules({
		{ ResolvedConfiguration.Seed, 'number?' },
		{ ResolvedConfiguration.Width, 'number?' },
		{ ResolvedConfiguration.Length, 'number?' },
		{ ResolvedConfiguration.CellSize, 'number?' },
		{ ResolvedConfiguration.BatchSize, 'number?' },
		{ ResolvedConfiguration.Biomes, 'table?' },
	});

	local InitialSeed: number = ResolvedConfiguration.Seed or Mathematics.RandomInteger(1, 999999);
	local OffsetX, OffsetZ = DeriveSeedOffsets(InitialSeed);

	local InstanceObject = {
		Seed             = InitialSeed,
		_Configuration   = ResolvedConfiguration,
		_Biomes          = ResolvedConfiguration.Biomes or DefaultBiomes,
		_OffsetX         = OffsetX,
		_OffsetZ         = OffsetZ,
		_Janitor         = Janitor.New(),
		_Model           = nil,
		_PooledColumns   = { },
		_GenerationToken = 0,
		_Destroyed       = false,
	};

	setmetatable(InstanceObject, TerrainGenerator);

	return (InstanceObject :: any) :: TerrainGeneratorObject;
end

function TerrainGenerator:SampleHeight(GridX: number, GridZ: number): (number)
	local Configuration: TerrainConfiguration = self._Configuration;
	local Scale: number = math.max((Configuration.Scale or 28.0), 0.001);
	local Amplitude: number = Configuration.Amplitude or 24.0;
	local Octaves: number = math.max(1, math.floor(Configuration.Octaves or 4));
	local Persistence: number = Configuration.Persistence or 0.5;
	local Lacunarity: number = Configuration.Lacunarity or 2.0;

	local Frequency: number = 1.0;
	local OctaveAmplitude: number = 1.0;
	local NoiseTotal: number = 0.0;
	local MaximumPossibleAmplitude: number = 0.0;

	for _: number = 1, Octaves do
		local SampleX: number = (((GridX / Scale) * Frequency) + self._OffsetX);
		local SampleZ: number = (((GridZ / Scale) * Frequency) + self._OffsetZ);
		local OctaveValue: number = math.noise(SampleX, SampleZ, 0.5);

		NoiseTotal += (OctaveValue * OctaveAmplitude);
		MaximumPossibleAmplitude += OctaveAmplitude;

		OctaveAmplitude *= Persistence;
		Frequency *= Lacunarity;
	end

	local NormalizedNoise: number = ((NoiseTotal / math.max(MaximumPossibleAmplitude, 0.001)) + 0.5);
	local ClampedNormalized: number = math.clamp(NormalizedNoise, 0.0, 1.0);

	return (ClampedNormalized * Amplitude);
end

function TerrainGenerator:SampleBiome(NormalizedHeight: number): (Enum.Material, Color3)
	local Biomes: { BiomeDefinition } = self._Biomes;

	for _: number, Biome in Biomes do
		if (NormalizedHeight <= Biome.MaximumNormalizedHeight) then
			return Biome.Material, Biome.Color;
		end
	end

	local FallbackBiome: BiomeDefinition = Biomes[#Biomes] or DefaultBiomes[#DefaultBiomes];

	return FallbackBiome.Material, FallbackBiome.Color;
end

function TerrainGenerator:Clear(): (TerrainGeneratorObject)
	self._GenerationToken += 1;

	if (#self._PooledColumns > 0) then
		for _: number, ColumnPart in self._PooledColumns do
			if ColumnPart.Parent then
				Cacher.Release(ColumnPart, nil, false);
			end
		end

		table.clear(self._PooledColumns);
	end

	self._Janitor:Cleanup();
	self._Model = nil;

	return (self :: any) :: TerrainGeneratorObject;
end

function TerrainGenerator:GenerateAsynchronously(SeedOverride: number?): (any)
	return Promiser.New(function(Resolve: ((Model) -> ()), Reject: ((any) -> ()), OnCancel: ((() -> ()) -> (boolean))): ()
		local Cancelled: boolean = false;

		OnCancel(function(): ()
			Cancelled = true;
			self:Clear();
		end);

		local Success: boolean, Result: any = pcall(function(): (Model)
			return self:Generate(SeedOverride);
		end);

		if Cancelled then return end

		if Success then
			Resolve(Result);
		else
			Reject(Result);
		end
	end);
end

function TerrainGenerator:Generate(SeedOverride: number?): (Model)
	Ensurer.Assert(not self._Destroyed, 'Cannot generate terrain on a destroyed TerrainGenerator.');

	self:Clear();

	local ActiveToken: number = self._GenerationToken;
	local ActiveSeed: number = SeedOverride or self.Seed;
	local OffsetX, OffsetZ = DeriveSeedOffsets(ActiveSeed);

	self.Seed = ActiveSeed;
	self._OffsetX = OffsetX;
	self._OffsetZ = OffsetZ;

	local Configuration: TerrainConfiguration = self._Configuration;
	local Width: number = math.max(1, math.floor(Configuration.Width or 48));
	local Length: number = math.max(1, math.floor(Configuration.Length or 48));
	local CellSize: number = Configuration.CellSize or 4.0;
	local BaseHeight: number = Configuration.BaseHeight or 2.0;
	local Amplitude: number = math.max((Configuration.Amplitude or 24.0), 0.001);
	local Origin: Vector3 = Configuration.Origin or Vector3.zero;
	local BatchSize: number = math.max(1, math.floor(Configuration.BatchSize or 64));
	local ParentContainer: Instance = Configuration.ParentModel or Workspace;
	local UsePool: boolean = (Configuration.UsePool == true);

	local TerrainModel = Cacher('Model', `Terrain_{ActiveSeed}`, ParentContainer) :: Model;
	self._Model = TerrainModel;
	self._Janitor:Add(TerrainModel, 'Destroy');

	local CenterGridX: number = math.ceil(Width * 0.5);
	local CenterGridZ: number = math.ceil(Length * 0.5);
	local SpawnedCount: number = 0;

	for GridX: number = 1, Width do
		for GridZ: number = 1, Length do
			if self._Destroyed or (self._GenerationToken ~= ActiveToken) then
				return TerrainModel;
			end

			local ColumnHeight: number = math.max(1.0, (BaseHeight + self:SampleHeight(GridX, GridZ)));
			local NormalizedHeight: number = math.clamp(((ColumnHeight - BaseHeight) / Amplitude), 0.0, 1.0);
			local ColumnMaterial, ColumnColor = self:SampleBiome(NormalizedHeight);

			local ColumnPart = Cacher('Part', `Cell_{GridX}_{GridZ}`, TerrainModel, {
				Anchored      = true,
				Size          = Vector3.new(CellSize, ColumnHeight, CellSize),
				Position      = Vector3.new(
					(Origin.X + ((GridX - 1) * CellSize)),
					(Origin.Y + (ColumnHeight * 0.5)),
					(Origin.Z + ((GridZ - 1) * CellSize))
				),
				Material      = ColumnMaterial,
				Color         = ColumnColor,
				TopSurface    = Enum.SurfaceType.Smooth,
				BottomSurface = Enum.SurfaceType.Smooth,
			}, UsePool) :: Part;

			if UsePool then
				table.insert(self._PooledColumns, ColumnPart);
			end

			if (GridX == CenterGridX) and (GridZ == CenterGridZ) then
				TerrainModel.PrimaryPart = ColumnPart;
			end

			SpawnedCount += 1;

			if ((SpawnedCount % BatchSize) == 0) then
				task.wait();
			end
		end
	end

	return TerrainModel;
end

function TerrainGenerator:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:Clear();
	self._Janitor:Destroy();
end



return TerrainGenerator;