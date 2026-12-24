--!strict

---> Adapted from Cacher (formerly Dispeller) by ToldFable.
---> Modified by Ervum: fixed metatable __index/__newindex metamethod names, decoupled _G.Services dependency, added safe auto-created WasteBin fallback, and strict Luau typing.

---> Real-Instance factory and object pool with safe property application, Attributes, Tags, and isolated server/client wastebins.

local Cacher = { };



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

local RunService = Services.RunService;
local ServerStorage = Services.ServerStorage;

local ActiveConnections: { [Instance]: { RBXScriptConnection } } = setmetatable({ }, { __mode = 'k' }) :: any;
local DefaultWasteBin: Folder? = nil;



local function EnsureWasteBin(WasteBinOverride: Instance?): (Folder)
	if WasteBinOverride and WasteBinOverride:IsA('Folder') then
		return WasteBinOverride;
	end

	if DefaultWasteBin and (DefaultWasteBin.Parent ~= nil) then
		return DefaultWasteBin;
	end

	local StorageRoot: Instance = RunService:IsServer() and ServerStorage or ReplicatedStorage;
	local RootCacheFolder = StorageRoot:FindFirstChild('Cache');

	if not RootCacheFolder then
		local CreatedRoot = Instance.new('Folder');
		CreatedRoot.Name = 'Cache';
		CreatedRoot.Parent = StorageRoot;
		RootCacheFolder = CreatedRoot;
	end

	local BinFolder = RootCacheFolder:FindFirstChild('Wastebin');

	if not BinFolder or not BinFolder:IsA('Folder') then
		local CreatedBin = Instance.new('Folder');
		CreatedBin.Name = 'Wastebin';
		CreatedBin.Parent = RootCacheFolder;
		BinFolder = CreatedBin;
	end

	DefaultWasteBin = BinFolder :: Folder;

	return DefaultWasteBin :: Folder;
end

local function ApplyProperties(TargetInstance: Instance, Properties: { [string]: any }): ()
	for PropertyName: string, PropertyValue: any in Properties do
		if (PropertyName == 'Parent') then
			continue;
		elseif (PropertyName == 'Attributes') and (typeof(PropertyValue) == 'table') then
			for AttributeName: string, AttributeValue: any in PropertyValue do
				TargetInstance:SetAttribute(AttributeName, AttributeValue);
			end
		elseif (PropertyName == 'Tags') and (typeof(PropertyValue) == 'table') then
			for _: number, TagName: string in PropertyValue do
				TargetInstance:AddTag(TagName);
			end
		else
			Blunderer.Try(function(): ()
				(TargetInstance :: any)[PropertyName] = PropertyValue;
			end);
		end
	end
end



function Cacher.Create(
	ClassName:          string,
	InstanceName:       string?,
	ParentInstance:     Instance?,
	Properties:         { [string]: any }?,
	UsePool:            boolean?,
	WasteBinOverride: Instance?
): (Instance)
	Ensurer.Rules({
		{ ClassName, 'string' },
		{ InstanceName, 'string?' },
		{ ParentInstance, 'Instance?' },
		{ Properties, 'table?' },
		{ UsePool, 'boolean?' },
		{ WasteBinOverride, 'Instance?' },
	});

	local CreatedObject: Instance;

	if UsePool then
		local WasteBin = EnsureWasteBin(WasteBinOverride);
		local PooledObject = WasteBin:FindFirstChild(ClassName);
		CreatedObject = PooledObject or Instance.new(ClassName);
		CreatedObject.Parent = nil;
	else
		CreatedObject = Instance.new(ClassName);
	end

	if InstanceName then
		CreatedObject.Name = InstanceName;
	end

	if Properties then
		ApplyProperties(CreatedObject, Properties);
	end

	local FinalParent: Instance? = ParentInstance or (Properties and Properties.Parent);

	if FinalParent then
		CreatedObject.Parent = FinalParent;
	end

	return CreatedObject;
end

function Cacher.TrackConnection(TargetInstance: Instance, Connection: RBXScriptConnection): (RBXScriptConnection)
	Ensurer.Rules({
		{ TargetInstance, 'Instance' },
		{ Connection, 'RBXScriptConnection' },
	});

	local ConnectionList = ActiveConnections[TargetInstance];

	if not ConnectionList then
		ConnectionList = { };
		ActiveConnections[TargetInstance] = ConnectionList;
	end

	table.insert(ConnectionList, Connection);

	return Connection;
end

function Cacher.Release(TargetInstance: Instance, WasteBinOverride: Instance?, ClearChildren: boolean?): ()
	Ensurer.Rules({
		{ TargetInstance, 'Instance' },
		{ WasteBinOverride, 'Instance?' },
		{ ClearChildren, 'boolean?' },
	});

	local TrackedList = ActiveConnections[TargetInstance];

	if TrackedList then
		for _: number, Connection in TrackedList do
			if Connection.Connected then
				Connection:Disconnect();
			end
		end

		ActiveConnections[TargetInstance] = nil;
	end

	for AttributeName: string in TargetInstance:GetAttributes() do
		TargetInstance:SetAttribute(AttributeName, nil);
	end

	for _: number, TagName: string in TargetInstance:GetTags() do
		TargetInstance:RemoveTag(TagName);
	end

	if (ClearChildren ~= false) then
		TargetInstance:ClearAllChildren();
	end

	local WasteBin = EnsureWasteBin(WasteBinOverride);

	Blunderer.Try(function(): ()
		TargetInstance.Name = TargetInstance.ClassName;
		TargetInstance.Parent = WasteBin;
	end);
end

function Cacher.ClearPool(WasteBinOverride: Instance?): ()
	local WasteBin = EnsureWasteBin(WasteBinOverride);
	WasteBin:ClearAllChildren();
end



setmetatable(Cacher, {
	__call = function(
		_TargetTable:       any,
		ClassName:          string,
		InstanceName:       string?,
		ParentInstance:     Instance?,
		Properties:         { [string]: any }?,
		UsePool:            boolean?,
		WasteBinOverride: Instance?
	): (Instance)
		return Cacher.Create(ClassName, InstanceName, ParentInstance, Properties, UsePool, WasteBinOverride);
	end,
});



return Cacher;