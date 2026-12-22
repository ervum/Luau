--!strict

local SharedFolder: Instance = script:FindFirstChild('Shared') :: Instance;
local ConstantsFolder: Instance = SharedFolder:FindFirstChild('Constants') :: Instance;
local UtilityFolder: Instance = script:FindFirstChild('Utility') :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local InstancesFolder: Instance = UtilityFolder:FindFirstChild('Instances') :: Instance;
local MathFolder: Instance = UtilityFolder:FindFirstChild('Math') :: Instance;
local MiscellaneousFolder: Instance = UtilityFolder:FindFirstChild('Miscellaneous') :: Instance;
local InterfaceFolder: Instance = script:FindFirstChild('Interface') :: Instance;
local GeneratorsFolder: Instance = script:FindFirstChild('Generators') :: Instance;
local GameplayFolder: Instance = script:FindFirstChild('Gameplay') :: Instance;
local AdaptedFolder: Instance = script:FindFirstChild('Adapted') :: Instance;



return {
	Shared = {
		Services  = require(SharedFolder:FindFirstChild('Services') :: ModuleScript),
		Types     = require(SharedFolder:FindFirstChild('Types') :: ModuleScript),
		Fetcher   = require(SharedFolder:FindFirstChild('Fetcher') :: ModuleScript),
		Constants = {
			CoordinateFrames = require(ConstantsFolder:FindFirstChild('CoordinateFrames') :: ModuleScript),
			Dimensions       = require(ConstantsFolder:FindFirstChild('Dimensions') :: ModuleScript),
			NumberNames      = require(ConstantsFolder:FindFirstChild('NumberNames') :: ModuleScript),
			NumberOrdinals   = require(ConstantsFolder:FindFirstChild('NumberOrdinals') :: ModuleScript),
			NumberSuffixes   = require(ConstantsFolder:FindFirstChild('NumberSuffixes') :: ModuleScript),
			TimeSuffixes     = require(ConstantsFolder:FindFirstChild('TimeSuffixes') :: ModuleScript),
		},
	},

	Utility = {
		Signal          = require(UtilityFolder:FindFirstChild('Signal') :: ModuleScript),
		Janitor         = require(UtilityFolder:FindFirstChild('Janitor') :: ModuleScript),
		Promiser        = require(UtilityFolder:FindFirstChild('Promiser') :: ModuleScript),
		Serializer      = require(UtilityFolder:FindFirstChild('Serializer') :: ModuleScript),
		DataConstructor = require(UtilityFolder:FindFirstChild('DataConstructor') :: ModuleScript),
		Constructor     = require(UtilityFolder:FindFirstChild('Constructor') :: ModuleScript),
		Table           = require(UtilityFolder:FindFirstChild('Table') :: ModuleScript),
		Functions       = {
			Blunderer   = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript),
			Pulse       = require(FunctionsFolder:FindFirstChild('Pulse') :: ModuleScript),
			Benchmarker = require(FunctionsFolder:FindFirstChild('Benchmarker') :: ModuleScript),
			Caller      = require(FunctionsFolder:FindFirstChild('Caller') :: ModuleScript),
			Ensurer     = require(FunctionsFolder:FindFirstChild('Ensurer') :: ModuleScript),
			Wrapper     = require(FunctionsFolder:FindFirstChild('Wrapper') :: ModuleScript),
		},
		Instances       = {
			Creator   = require(InstancesFolder:FindFirstChild('Creator') :: ModuleScript),
			Debouncer = require(InstancesFolder:FindFirstChild('Debouncer') :: ModuleScript),
			GetPlayer = require(InstancesFolder:FindFirstChild('GetPlayer') :: ModuleScript),
			Raycast   = require(InstancesFolder:FindFirstChild('Raycast') :: ModuleScript),
		},
		Math            = {
			NumberManager = require(MathFolder:FindFirstChild('NumberManager') :: ModuleScript),
			Randomizer    = require(MathFolder:FindFirstChild('Randomizer') :: ModuleScript),
		},
		Miscellaneous   = {
			Checker = require(MiscellaneousFolder:FindFirstChild('Checker') :: ModuleScript),
			Padder  = require(MiscellaneousFolder:FindFirstChild('Padder') :: ModuleScript),
			Printer = require(MiscellaneousFolder:FindFirstChild('Printer') :: ModuleScript),
		},
	},

	Interface = {
		WindowManager       = require(InterfaceFolder:FindFirstChild('WindowManager') :: ModuleScript),
		TweenManager        = require(InterfaceFolder:FindFirstChild('TweenManager') :: ModuleScript),
		VFX                 = require(InterfaceFolder:FindFirstChild('VFX') :: ModuleScript),
		PerformanceHUD      = require(InterfaceFolder:FindFirstChild('PerformanceHUD') :: ModuleScript),
		ProximityController = require(InterfaceFolder:FindFirstChild('ProximityController') :: ModuleScript),
	},

	Generators = {
		ObbyMapGenerator = require(GeneratorsFolder:FindFirstChild('ObbyMapGenerator') :: ModuleScript),
		TerrainGenerator = require(GeneratorsFolder:FindFirstChild('TerrainGenerator') :: ModuleScript),
	},

	Gameplay = {
		DatabaseManager           = require(GameplayFolder:FindFirstChild('DatabaseManager') :: ModuleScript),
		DataManager               = require(GameplayFolder:FindFirstChild('DataManager') :: ModuleScript),
		SummonService             = require(GameplayFolder:FindFirstChild('SummonService') :: ModuleScript),
		IngredientsSpawnerService = require(GameplayFolder:FindFirstChild('IngredientsSpawnerService') :: ModuleScript),
		CodesService              = require(GameplayFolder:FindFirstChild('CodesService') :: ModuleScript),
		SoftShutdownService       = require(GameplayFolder:FindFirstChild('SoftShutdownService') :: ModuleScript),
		DayCycleService           = require(GameplayFolder:FindFirstChild('DayCycleService') :: ModuleScript),
	},

	Adapted = {
		HugeInteger    = require(AdaptedFolder:FindFirstChild('HugeInteger') :: ModuleScript),
		Cacher         = require(AdaptedFolder:FindFirstChild('Cacher') :: ModuleScript),
		ViewportFitter = require(AdaptedFolder:FindFirstChild('ViewportFitter') :: ModuleScript),
		DebrisGobbler  = require(AdaptedFolder:FindFirstChild('DebrisGobbler') :: ModuleScript),
		BinaryHeap     = require(AdaptedFolder:FindFirstChild('BinaryHeap') :: ModuleScript),
		Typewriter     = require(AdaptedFolder:FindFirstChild('Typewriter') :: ModuleScript),
	},
};
