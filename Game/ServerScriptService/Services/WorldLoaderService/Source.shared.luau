--!strict

---> Constructor.Service initializing world colour variations, tagged SurfaceGui/ScrollingFrame templates, and the Lighting day/night cycle.

export type ZoneInformationEntry = {
	Name:  string,
	Index: number,
	Price: number,
};

export type RarityInformationEntry = {
	Index:      number,
	Name:       string,
	Background: string,
	Chance:     number,
	Gradient:   ColorSequence,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local DayCycleService = Library.Module.DayCycleService;
local Observer = Library.Module.Observer;
local Mathematics = Library.Module.Mathematics;
local Typewriter = Library.Module.Typewriter;
local Logger = Library.Module.Logger;

local StarterGui = Services.StarterGui;
local Workspace = Services.Workspace;

local Universe: { [string]: any } = Library.Module('Universe') or { };
local Rarities: { RarityInformationEntry } = Library.Module('Rarities') or { };
local Zones: { ZoneInformationEntry } = Universe.Zones or { };

local ColourRanges: { [string]: { number } } = {
	Green = {
		85, -40, 40,
		255, 0, 0,
		140, -40, 40,
	},
};

local ColourVariatingGroups: { [string]: { { string } } } = {
	Green = {
		{ 'Grass', 'Grass Decoration' },
	},
};

local ActiveDayCycle: any = nil;



local function GetColourVariation(ColourIdentifier: string): (Color3?)
	local Range = ColourRanges[ColourIdentifier];

	if not Range then
		return nil;
	end

	return Color3.fromRGB(
		math.clamp((Range[1] + Mathematics.Raw.RandomInteger(Range[2], Range[3])), 0, 255),
		math.clamp((Range[4] + Mathematics.Raw.RandomInteger(Range[5], Range[6])), 0, 255),
		math.clamp((Range[7] + Mathematics.Raw.RandomInteger(Range[8], Range[9])), 0, 255)
	);
end

local function ApplyColourVariation(TargetInstance: Instance): ()
	local AttributeValue: any = TargetInstance:GetAttribute('ColourID');

	if (typeof(AttributeValue) ~= 'string') then return end

	local ObjectGroups = ColourVariatingGroups[AttributeValue];

	if not ObjectGroups then return end

	for _: number, ObjectGroup in ObjectGroups do
		local VariedColour: Color3? = GetColourVariation(AttributeValue);

		if not VariedColour then continue end

		for _: number, ChildName in ObjectGroup do
			local ChildObject = TargetInstance:FindFirstChild(ChildName);

			if ChildObject and ChildObject:IsA('BasePart') then
				ChildObject.Color = VariedColour;
			end
		end
	end
end

local function FindZoneByIndex(TargetIndex: number): (ZoneInformationEntry?)
	for _: number, CandidateZone in Zones do
		if (CandidateZone.Index == TargetIndex) then
			return CandidateZone;
		end
	end

	return nil;
end

local function PopulateGateInterface(ModifiableInterface: Instance): ()
	local GateIndex: number? = tonumber(ModifiableInterface.Name);

	if (GateIndex == nil) then return end

	---> Gate N unlocks Zone N + 1 (matches original Zones[GateIndex + 2] when Zone 0 is at array index 1).
	local TargetZone: ZoneInformationEntry? = FindZoneByIndex(GateIndex + 1) or Zones[GateIndex + 2];

	if not TargetZone then return end

	local Container = ModifiableInterface:FindFirstChild('Container');
	local TitleWrapper = Container and Container:FindFirstChild('00. Title') and Container['00. Title']:FindFirstChild('Wrapper') or nil;
	local ContentWrapper = Container and Container:FindFirstChild('01. Content') and Container['01. Content']:FindFirstChild('Wrapper') or nil;

	local NameLabel = TitleWrapper and TitleWrapper:FindFirstChild('00. Name') or nil;
	local IndexLabel = TitleWrapper and TitleWrapper:FindFirstChild('01. Index') or nil;
	local PriceLabel = ContentWrapper and ContentWrapper:FindFirstChild('00. Price') or nil;

	if NameLabel and NameLabel:IsA('TextLabel') then
		NameLabel.Text = TargetZone.Name;
	end

	if IndexLabel and IndexLabel:IsA('TextLabel') then
		IndexLabel.Text = `{Mathematics.ToOrdinal(TargetZone.Index, false)} Trial`;
	end

	if PriceLabel and PriceLabel:IsA('TextLabel') then
		PriceLabel.Text = Mathematics.Abbreviate(TargetZone.Price, 0);
	end
end

local function PopulateRarityIndex(ModifiableInterface: Instance): ()
	local Template = Library.Instance('RarityIndex', nil, nil);

	if not Template or not Template:IsA('Frame') then
		Logger.Warn('RarityIndex UI template was not found in registered roots.', 'WorldLoaderService');

		return;
	end

	for _: number, Child in ModifiableInterface:GetChildren() do
		if Child:IsA('Frame') then
			Child:Destroy();
		end
	end

	for _: number, Rarity in Rarities do
		local EntryFrame = Template:Clone();
		EntryFrame.Name = `{Typewriter.Pad(Rarity.Index, 2)}. {Rarity.Name}`;

		local ContentFolder = EntryFrame:FindFirstChild('Content');
		local NameObject = EntryFrame:FindFirstChild('Name');
		local BackgroundIcon = ContentFolder and ContentFolder:FindFirstChild('BackgroundIcon') or nil;
		local ChanceObject = ContentFolder and ContentFolder:FindFirstChild('Chance') or nil;

		if NameObject and NameObject:IsA('TextLabel') then
			NameObject.Text = Rarity.Name;
		end

		if BackgroundIcon and BackgroundIcon:IsA('ImageLabel') then
			BackgroundIcon.Image = Rarity.Background;
		end

		if ChanceObject and ChanceObject:IsA('TextLabel') then
			local RatioText: string = (Rarity.Chance > 0.0)
				and `1 in {Mathematics.Abbreviate((100.0 / Rarity.Chance), 1)}`
				or 'N/A';
			ChanceObject.Text = RatioText;
		end

		for _: number, TargetObject in { NameObject, BackgroundIcon, ChanceObject } do
			if TargetObject then
				local Gradient = TargetObject:FindFirstChildOfClass('UIGradient');

				if Gradient then
					Gradient.Color = Rarity.Gradient;
				end
			end
		end

		EntryFrame.Parent = ModifiableInterface;
	end
end

local InterfaceHandlers: { [string]: ((Instance) -> ()) } = {
	Gate        = PopulateGateInterface,
	RarityIndex = PopulateRarityIndex,
};



local WorldLoaderService = Constructor.Service({
	Name     = 'WorldLoaderService',
	Priority = 10,

	ComputedProperties = {
		DayCycle = function(_self: any): (any)
			return ActiveDayCycle;
		end,
		ZoneCount = function(_self: any): (number)
			return #Zones;
		end,
		RarityCount = function(_self: any): (number)
			return #Rarities;
		end,
	},

	Initialize = function(self: any): ()
		ActiveDayCycle = DayCycleService.New({
			StepIntervalSeconds  = 1.0,
			InGameSecondsPerStep = 48.0,
		});
		self._Janitor:Add(ActiveDayCycle, 'Destroy');
	end,

	Start = function(self: any): ()
		if ActiveDayCycle then
			ActiveDayCycle:Start();
		end

		self._Janitor:Add(Observer.ObserveTag('ColourVariating', function(TaggedInstance: Instance): ()
			ApplyColourVariation(TaggedInstance);
		end), true);

		self._Janitor:Add(Observer.ObserveTag('UIModifiable', function(TaggedInstance: Instance): ()
			local HandlerIdentifier: any = TaggedInstance:GetAttribute('ID');
			local Handler = (typeof(HandlerIdentifier) == 'string') and InterfaceHandlers[HandlerIdentifier] or nil;

			if Handler then
				Handler(TaggedInstance);
			end
		end, { Workspace, StarterGui }), true);
	end,

	Shutdown = function(_self: any): ()
		ActiveDayCycle = nil;
	end,
});

Registry.Register('WorldLoaderService', {
	Query = function(): ({ DayCycleRunning: boolean, ZoneCount: number, RarityCount: number })
		return {
			DayCycleRunning = (ActiveDayCycle ~= nil),
			ZoneCount       = #Zones,
			RarityCount     = #Rarities,
		};
	end,
	Properties = {
		ZoneCount = function(): (number)
			return #Zones;
		end,
		RarityCount = function(): (number)
			return #Rarities;
		end,
	},
});



return WorldLoaderService;
