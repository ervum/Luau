--!strict

---> Declarative nested Roblox Instance hierarchy builder on top of Cacher supporting attributes, tags, event connections, named references, off-tree batch construction, Janitor cleanup, and tree capture.

local Stocker = { };

local BlueprintMarker = table.freeze({ });



export type NodeBlueprint = {
	ClassName:  string,
	Name:       string?,
	Reference:  string?,
	Properties: { [string]: any }?,
	Attributes: { [string]: any }?,
	Tags:       { string }?,
	Events:     { [string]: (( ... any) -> ()) }?,
	Children:   { [any]: (NodeBlueprint | Instance) }?,
};

export type BuildOptions = {
	UsePool:          boolean?,
	WasteBinOverride: Instance?,
	Janitor:          any?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Cacher = Library.Module.Cacher;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

local TotalBuilds: number = 0;

local ReservedPropertyKeys: { [string]: boolean } = {
	Parent     = true,
	Attributes = true,
	Tags       = true,
	Events     = true,
	Children   = true,
	Reference  = true,
};



local function IsBlueprint(Candidate: any): (boolean)
	return (typeof(Candidate) == 'table') and (Candidate._BlueprintMarker == BlueprintMarker);
end

local function NormalizeChildren(
	PropertiesTable: { [string]: any }?,
	ExplicitChildren: { [any]: any }?
): ({ [any]: any }?)
	if ExplicitChildren then
		return ExplicitChildren;
	end

	if PropertiesTable and (typeof(PropertiesTable.Children) == 'table') then
		return PropertiesTable.Children;
	end

	return nil;
end

local function BuildNodeRaw(
	Blueprint:      NodeBlueprint,
	ParentInstance: Instance?,
	References:     { [string]: Instance },
	NameOverride:   string?
): (Instance)
	local Created: Instance = Instance.new(Blueprint.ClassName);
	local ResolvedName: string? = Blueprint.Name or NameOverride;

	if ResolvedName then
		Created.Name = ResolvedName;
	end

	if Blueprint.Properties then
		for PropertyName: string, PropertyValue: any in Blueprint.Properties do
			(Created :: any)[PropertyName] = PropertyValue;
		end
	end

	if Blueprint.Attributes then
		for AttributeName: string, AttributeValue: any in Blueprint.Attributes do
			Created:SetAttribute(AttributeName, AttributeValue);
		end
	end

	if Blueprint.Tags then
		for _: number, TagName: string in Blueprint.Tags do
			Created:AddTag(TagName);
		end
	end

	if Blueprint.Events then
		for EventName: string, Handler in Blueprint.Events do
			local EventSignal: any = (Created :: any)[EventName];

			if EventSignal and (typeof(EventSignal.Connect) == 'function') then
				EventSignal:Connect(Handler);
			end
		end
	end

	if Blueprint.Reference then
		References[Blueprint.Reference] = Created;
	end

	if Blueprint.Children then
		for ChildKey: any, ChildEntry: any in Blueprint.Children do
			local ChildNameOverride: string? = (typeof(ChildKey) == 'string') and ChildKey or nil;

			if IsBlueprint(ChildEntry) then
				BuildNodeRaw(ChildEntry :: NodeBlueprint, Created, References, ChildNameOverride);
			elseif (typeof(ChildEntry) == 'Instance') then
				if ChildNameOverride then
					ChildEntry.Name = ChildNameOverride;
				end

				ChildEntry.Parent = Created;
			end
		end
	end

	if ParentInstance then
		Created.Parent = ParentInstance;
	end

	return Created;
end

local function BuildNodeManaged(
	Blueprint:        NodeBlueprint,
	ParentInstance:   Instance?,
	References:       { [string]: Instance },
	NameOverride:     string?,
	UsePool:          boolean?,
	WasteBinOverride: Instance?,
	TargetJanitor:    any?
): (Instance)
	local ResolvedName: string? = Blueprint.Name or NameOverride;
	local CacherProperties: { [string]: any } = { };

	if Blueprint.Properties then
		for PropertyName: string, PropertyValue: any in Blueprint.Properties do
			CacherProperties[PropertyName] = PropertyValue;
		end
	end

	if Blueprint.Attributes then
		CacherProperties.Attributes = Blueprint.Attributes;
	end

	if Blueprint.Tags then
		CacherProperties.Tags = Blueprint.Tags;
	end

	---> Construct off-tree first (Parent = nil), then attach root once after all descendants are mounted.
	local Created: Instance = Cacher.Create(
		Blueprint.ClassName,
		ResolvedName,
		nil,
		CacherProperties,
		UsePool,
		WasteBinOverride
	);

	if Blueprint.Events then
		for EventName: string, Handler in Blueprint.Events do
			local EventSignal: any = (Created :: any)[EventName];

			if EventSignal and (typeof(EventSignal.Connect) == 'function') then
				local Connection: RBXScriptConnection = EventSignal:Connect(Handler);

				if TargetJanitor then
					TargetJanitor:Add(Connection, 'Disconnect');
				else
					Cacher.TrackConnection(Created, Connection);
				end
			end
		end
	end

	if Blueprint.Reference then
		References[Blueprint.Reference] = Created;
	end

	if Blueprint.Children then
		for ChildKey: any, ChildEntry: any in Blueprint.Children do
			local ChildNameOverride: string? = (typeof(ChildKey) == 'string') and ChildKey or nil;

			if IsBlueprint(ChildEntry) then
				BuildNodeManaged(
					ChildEntry :: NodeBlueprint,
					Created,
					References,
					ChildNameOverride,
					UsePool,
					WasteBinOverride,
					TargetJanitor
				);
			elseif (typeof(ChildEntry) == 'Instance') then
				if ChildNameOverride then
					ChildEntry.Name = ChildNameOverride;
				end

				ChildEntry.Parent = Created;
			end
		end
	end

	if ParentInstance then
		Created.Parent = ParentInstance;
	end

	return Created;
end



function Stocker.IsBlueprint(Candidate: any): (boolean)
	return IsBlueprint(Candidate);
end

function Stocker.Node(
	ClassName:  string,
	Properties: { [string]: any }?,
	Children:   { [any]: (NodeBlueprint | Instance) }?
): (NodeBlueprint)
	Ensurer.Rules({
		{ ClassName, 'string' },
		{ Properties, 'table?' },
		{ Children, 'table?' },
	});

	local FilteredProperties: { [string]: any }? = nil;
	local NodeName: string? = nil;
	local ReferenceName: string? = nil;
	local AttributesTable: { [string]: any }? = nil;
	local TagsList: { string }? = nil;
	local EventsMap: { [string]: (( ... any) -> ()) }? = nil;

	if Properties then
		for Key: string, Value: any in Properties do
			if (Key == 'Name') then
				NodeName = tostring(Value);
			elseif (Key == 'Reference') then
				ReferenceName = tostring(Value);
			elseif (Key == 'Attributes') and (typeof(Value) == 'table') then
				AttributesTable = table.clone(Value);
			elseif (Key == 'Tags') and (typeof(Value) == 'table') then
				TagsList = table.clone(Value);
			elseif (Key == 'Events') and (typeof(Value) == 'table') then
				EventsMap = table.clone(Value);
			elseif not ReservedPropertyKeys[Key] then
				if not FilteredProperties then
					FilteredProperties = { };
				end

				(FilteredProperties :: { [string]: any })[Key] = Value;
			end
		end
	end

	local ResolvedChildren = NormalizeChildren(Properties, Children);

	local Blueprint: any = {
		_BlueprintMarker = BlueprintMarker,
		ClassName        = ClassName,
		Name             = NodeName,
		Reference        = ReferenceName,
		Properties       = FilteredProperties,
		Attributes       = AttributesTable,
		Tags             = TagsList,
		Events           = EventsMap,
		Children         = ResolvedChildren,
	};

	return Blueprint :: NodeBlueprint;
end

Stocker.Build = Nester.Wrap(
	function(
		Blueprint:      NodeBlueprint,
		ParentInstance: Instance?,
		Options:        BuildOptions?
	): (Instance, { [string]: Instance })
		Ensurer.Assert(IsBlueprint(Blueprint), 'Stocker.Build() expects a NodeBlueprint created by Stocker.Node().');
		Ensurer.Rules({
			{ ParentInstance, 'Instance?' },
			{ Options, 'table?' },
		});

		local ResolvedOptions: BuildOptions = Options or { };
		local References: { [string]: Instance } = { };

		local RootInstance: Instance = BuildNodeManaged(
			Blueprint,
			ParentInstance,
			References,
			nil,
			ResolvedOptions.UsePool,
			ResolvedOptions.WasteBinOverride,
			ResolvedOptions.Janitor
		);

		if ResolvedOptions.Janitor then
			if ResolvedOptions.UsePool then
				ResolvedOptions.Janitor:Add(function(): ()
					Stocker.Release(RootInstance, ResolvedOptions.WasteBinOverride);
				end, true);
			else
				ResolvedOptions.Janitor:Add(RootInstance, 'Destroy');
			end
		end

		TotalBuilds += 1;

		return RootInstance, References;
	end,
	{
		ResetCount = function(): ()
			TotalBuilds = 0;
		end,
	},
	{
		Count = function(): (number)
			return TotalBuilds;
		end,
	}
);

function Stocker.Mount(
	ParentInstance: Instance,
	ChildrenTree:   { [any]: (NodeBlueprint | Instance) },
	Options:        BuildOptions?
): ({ Instance }, { [string]: Instance })
	Ensurer.Rules({
		{ ParentInstance, 'Instance' },
		{ ChildrenTree, 'table' },
		{ Options, 'table?' },
	});

	local ResolvedOptions: BuildOptions = Options or { };
	local MountedInstances: { Instance } = { };
	local References: { [string]: Instance } = { };

	for ChildKey: any, ChildEntry: any in ChildrenTree do
		local ChildNameOverride: string? = (typeof(ChildKey) == 'string') and ChildKey or nil;

		if IsBlueprint(ChildEntry) then
			local Built: Instance = BuildNodeManaged(
				ChildEntry :: NodeBlueprint,
				ParentInstance,
				References,
				ChildNameOverride,
				ResolvedOptions.UsePool,
				ResolvedOptions.WasteBinOverride,
				ResolvedOptions.Janitor
			);

			if ResolvedOptions.Janitor then
				if ResolvedOptions.UsePool then
					ResolvedOptions.Janitor:Add(function(): ()
						Stocker.Release(Built, ResolvedOptions.WasteBinOverride);
					end, true);
				else
					ResolvedOptions.Janitor:Add(Built, 'Destroy');
				end
			end

			TotalBuilds += 1;
			table.insert(MountedInstances, Built);
		elseif (typeof(ChildEntry) == 'Instance') then
			if ChildNameOverride then
				ChildEntry.Name = ChildNameOverride;
			end

			ChildEntry.Parent = ParentInstance;
			table.insert(MountedInstances, ChildEntry);
		end
	end

	return MountedInstances, References;
end

function Stocker.Capture(RootInstance: Instance, IncludeDescendants: boolean?): (NodeBlueprint)
	Ensurer.Rules({
		{ RootInstance, 'Instance' },
		{ IncludeDescendants, 'boolean?' },
	});

	local Attributes = RootInstance:GetAttributes();
	local Tags = RootInstance:GetTags();
	local CapturedChildren: { NodeBlueprint }? = nil;

	if (IncludeDescendants ~= false) then
		local DirectChildren = RootInstance:GetChildren();

		if (#DirectChildren > 0) then
			CapturedChildren = table.create(#DirectChildren);

			for Index: number, ChildInstance in DirectChildren do
				(CapturedChildren :: { NodeBlueprint })[Index] = Stocker.Capture(ChildInstance, true);
			end
		end
	end

	local Blueprint: any = {
		_BlueprintMarker = BlueprintMarker,
		ClassName        = RootInstance.ClassName,
		Name             = RootInstance.Name,
		Attributes       = next(Attributes) and Attributes or nil,
		Tags             = (#Tags > 0) and Tags or nil,
		Children         = CapturedChildren,
	};

	return Blueprint :: NodeBlueprint;
end

function Stocker.Release(RootInstance: Instance, WasteBinOverride: Instance?): ()
	Ensurer.Rules({
		{ RootInstance, 'Instance' },
		{ WasteBinOverride, 'Instance?' },
	});

	local Descendants = RootInstance:GetDescendants();

	for Index: number = #Descendants, 1, -1 do
		local ChildInstance = Descendants[Index];

		Blunderer.Try(function(): ()
			Cacher.Release(ChildInstance, WasteBinOverride, false);
		end);
	end

	Cacher.Release(RootInstance, WasteBinOverride, true);
end



Stocker.Raw = table.freeze({
	Build = function(Blueprint: NodeBlueprint, ParentInstance: Instance?): (Instance, { [string]: Instance })
		local References: { [string]: Instance } = { };
		local Built: Instance = BuildNodeRaw(Blueprint, ParentInstance, References, nil);

		return Built, References;
	end,
});



setmetatable(Stocker, {
	__call = function(
		_TargetTable: any,
		ClassName:    string,
		Properties:   { [string]: any }?,
		Children:     { [any]: (NodeBlueprint | Instance) }?
	): (NodeBlueprint)
		return Stocker.Node(ClassName, Properties, Children);
	end,
});



Registry.Register('Stocker', {
	Query = function(): ({ TotalBuilds: number })
		return {
			TotalBuilds = TotalBuilds,
		};
	end,
	Members = {
		ResetCount = function(): ()
			TotalBuilds = 0;
		end,
	},
	Properties = {
		Count = function(): (number)
			return TotalBuilds;
		end,
	},
});



return Stocker;
