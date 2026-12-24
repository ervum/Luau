--!strict

---> Unified lazy-loading module, communication, Instance, CollectionService tag, and GUI locator.

local Library = { };



export type KeyInput = (string | { string });

type CachedModuleEntry = {
	TargetTable: { [string]: any },
	Key:         string,
};



local CollectionService = game:GetService('CollectionService');
local Players = game:GetService('Players');
local ReplicatedStorage = game:GetService('ReplicatedStorage');
local RunService = game:GetService('RunService');

local EnableDirectAccess: boolean = false;            ---> false: Library.Module.WindowManager; true: Library.WindowManager.
local EnableSubcategoryDirectAccess: boolean = true;  ---> false: Library.Module.Interface.WindowManager; true: skips folder subcategories.
local ResolveInstancesOnDirectAccess: boolean = true; ---> true: when EnableDirectAccess is on, Library.<Name> also resolves communication objects and Instances.
local SearchPlayerGUIOnDirectAccess: boolean = false; ---> true: when EnableDirectAccess is on, Library.<Name> falls back to LocalPlayer.PlayerGui on the client.

local DynamicRequire: any = require;

local CommunicationClasses: { [string]: boolean } = {
	RemoteEvent           = true,
	RemoteFunction        = true,
	UnreliableRemoteEvent = true,
	BindableEvent         = true,
	BindableFunction      = true,
};

local SearchRoots: { Instance } = { };
local ModuleMap: { [string]: ModuleScript } = { };
local CommunicationMap: { [string]: Instance } = { };
local InstanceCache: { [string]: Instance } = { };
local ModuleFolderNodes: { [Instance]: { [string]: any } } = { };
local CommunicationFolderNodes: { [Instance]: { [string]: any } } = { };
local CachedModuleEntries: { CachedModuleEntry } = { };

local ModuleNamespace: { [string]: any } = { };
local CommunicationNamespace: { [string]: any } = { };
local InstanceNamespace: { [string]: any } = { };
local TaggedNamespace: { [string]: any } = { };
local GUINamespace: { [string]: any } = { };



local function LogWarning(Message: string): ()
	local LoadedLogger: any = rawget(Library, 'Logger') or rawget(ModuleNamespace, 'Logger');

	if LoadedLogger and (typeof(LoadedLogger.Warn) == 'function') then
		LoadedLogger.Warn(Message, 'Library');
	else
		warn(`[Library] {Message}`);
	end
end

local function RecordCachedModule(TargetTable: { [string]: any }, Key: string, Value: any): ()
	rawset(TargetTable, Key, Value);

	table.insert(CachedModuleEntries, {
		TargetTable = TargetTable,
		Key         = Key,
	});
end

local function ParseModuleKey(Key: string): (string, boolean)
	local ManuallyRequire: boolean = (string.sub(Key, 1, 2) == '__') and (string.sub(Key, -2) == '__');
	local ModuleName: string = ManuallyRequire and string.sub(Key, 3, (#Key - 2)) or Key;

	return ModuleName, ManuallyRequire;
end

local function IsCommunicationInstance(Candidate: Instance): (boolean)
	return (CommunicationClasses[Candidate.ClassName] == true);
end

local function IsNonModuleInstance(Candidate: Instance): (boolean)
	return not Candidate:IsA('ModuleScript');
end

local function FindExactInList(
	Candidates:  { Instance },
	Key:         string,
	ClassFilter: string?,
	Predicate:   ((Instance) -> (boolean))?
): (Instance?)
	for _: number, Candidate in Candidates do
		if (Candidate.Name ~= Key) then continue end
		if ClassFilter and not Candidate:IsA(ClassFilter) then continue end
		if Predicate and not Predicate(Candidate) then continue end

		return Candidate;
	end

	return nil;
end

local function FindDirectChildInRoots(
	Key:         string,
	Roots:       { Instance },
	ClassFilter: string?,
	Predicate:   ((Instance) -> (boolean))?
): (Instance?)
	for _: number, RootContainer in Roots do
		local DirectChild = RootContainer:FindFirstChild(Key);

		if DirectChild then
			if ClassFilter and not DirectChild:IsA(ClassFilter) then continue end
			if Predicate and not Predicate(DirectChild) then continue end

			return DirectChild;
		end
	end

	return nil;
end

local function FindDescendantInRoots(
	Key:         string,
	Roots:       { Instance },
	ClassFilter: string?,
	Predicate:   ((Instance) -> (boolean))?
): (Instance?)
	for _: number, RootContainer in Roots do
		local Match = FindExactInList(RootContainer:GetDescendants(), Key, ClassFilter, Predicate);

		if Match then
			return Match;
		end
	end

	return nil;
end

local function ResolveFlatModuleInstance(ModuleName: string): (ModuleScript?)
	local DirectModule: ModuleScript? = ModuleMap[ModuleName];

	if DirectModule and (DirectModule.Parent ~= nil) then
		return DirectModule;
	end

	local TaggedMatch = FindExactInList(CollectionService:GetTagged('LibraryModule'), ModuleName, 'ModuleScript', nil);

	if TaggedMatch and TaggedMatch:IsA('ModuleScript') then
		ModuleMap[ModuleName] = TaggedMatch;

		return TaggedMatch;
	end

	return nil;
end

local function GetOrCreateModuleFolderNode(FolderInstance: Instance): ({ [string]: any })
	local ExistingNode = ModuleFolderNodes[FolderInstance];

	if ExistingNode then
		return ExistingNode;
	end

	local FolderNode: { [string]: any } = { };

	setmetatable(FolderNode, {
		__index = function(TargetTable: { [string]: any }, Key: string): (any)
			local TargetName, ManuallyRequire = ParseModuleKey(Key);
			local DirectChild = FolderInstance:FindFirstChild(TargetName);

			if DirectChild then
				if DirectChild:IsA('ModuleScript') then
					local Requested: any = ManuallyRequire and DirectChild or DynamicRequire(DirectChild);
					RecordCachedModule(TargetTable, Key, Requested);

					return Requested;
				elseif DirectChild:IsA('Folder') and not ManuallyRequire then
					return GetOrCreateModuleFolderNode(DirectChild);
				end
			end

			error(`[Library] '{TargetName}' was not found inside '{FolderInstance:GetFullName()}'.`, 2);
		end,
	});

	ModuleFolderNodes[FolderInstance] = FolderNode;

	return FolderNode;
end

local function GetOrCreateCommunicationFolderNode(FolderInstance: Instance): ({ [string]: any })
	local ExistingNode = CommunicationFolderNodes[FolderInstance];

	if ExistingNode then
		return ExistingNode;
	end

	local FolderNode: { [string]: any } = { };

	setmetatable(FolderNode, {
		__index = function(_TargetTable: { [string]: any }, Key: string): (any)
			local DirectChild = FolderInstance:FindFirstChild(Key);

			if DirectChild then
				if IsCommunicationInstance(DirectChild) then
					return DirectChild;
				elseif DirectChild:IsA('Folder') then
					return GetOrCreateCommunicationFolderNode(DirectChild);
				end
			end

			error(`[Library] Communication object or folder '{Key}' was not found inside '{FolderInstance:GetFullName()}'.`, 2);
		end,
	});

	CommunicationFolderNodes[FolderInstance] = FolderNode;

	return FolderNode;
end

local function ResolveFlatCommunication(Key: string, RootOverride: Instance?): (Instance?)
	if RootOverride then
		return FindExactInList(RootOverride:GetDescendants(), Key, nil, IsCommunicationInstance);
	end

	local Indexed: Instance? = CommunicationMap[Key];

	if Indexed and (Indexed.Parent ~= nil) then
		return Indexed;
	end

	local CacheKey: string = `Communication:{Key}`;
	local Cached: Instance? = InstanceCache[CacheKey];

	if Cached and (Cached.Parent ~= nil) then
		return Cached;
	end

	local TaggedMatch = FindExactInList(
		CollectionService:GetTagged('Boundary Communication'),
		Key,
		nil,
		IsCommunicationInstance
	);

	if TaggedMatch then
		InstanceCache[CacheKey] = TaggedMatch;

		return TaggedMatch;
	end

	local Found = FindDescendantInRoots(Key, SearchRoots, nil, IsCommunicationInstance);

	if Found then
		InstanceCache[CacheKey] = Found;
	end

	return Found;
end

local function ResolveFlatInstance(Key: string, ClassFilter: string?, RootOverride: Instance?): (Instance?)
	local Predicate: ((Instance) -> (boolean))? = (ClassFilter == nil) and IsNonModuleInstance or nil;

	if RootOverride then
		return FindExactInList(RootOverride:GetDescendants(), Key, ClassFilter, Predicate);
	end

	local CacheKey: string = `{ClassFilter or 'Any'}:{Key}`;
	local Cached: Instance? = InstanceCache[CacheKey];

	if Cached and (Cached.Parent ~= nil) then
		return Cached;
	end

	local Found = FindDescendantInRoots(Key, SearchRoots, ClassFilter, Predicate);

	if Found then
		InstanceCache[CacheKey] = Found;
	end

	return Found;
end

local function ResolveFlatGUIObject(TargetPlayer: Player, Key: string): (GuiObject?)
	local PlayerGUI = TargetPlayer:FindFirstChild('PlayerGui');

	if not PlayerGUI then
		return nil;
	end

	local CacheKey: string = `GUI:{TargetPlayer.UserId}:{Key}`;
	local Cached: Instance? = InstanceCache[CacheKey];

	if Cached and Cached:IsA('GuiObject') and Cached:IsDescendantOf(PlayerGUI) then
		return Cached;
	end

	local Found = FindExactInList(PlayerGUI:GetDescendants(), Key, 'GuiObject', nil);

	if Found and Found:IsA('GuiObject') then
		InstanceCache[CacheKey] = Found;

		return Found;
	end

	return nil;
end

local function IndexContainer(Container: Instance): ()
	for _: number, Child in Container:GetChildren() do
		if Child:IsA('ModuleScript') then
			if ModuleMap[Child.Name] then
				LogWarning(`Duplicate ModuleScript name '{Child.Name}' at '{Child:GetFullName()}'.`);
			else
				ModuleMap[Child.Name] = Child;
			end
		elseif IsCommunicationInstance(Child) then
			if CommunicationMap[Child.Name] then
				LogWarning(`Duplicate communication object '{Child.Name}' at '{Child:GetFullName()}'.`);
			else
				CommunicationMap[Child.Name] = Child;
			end
		elseif Child:IsA('Folder') then
			IndexContainer(Child);
		end
	end
end

local function RegisterRootInternal(Container: Instance): ()
	for _: number, ExistingRoot in SearchRoots do
		if (ExistingRoot == Container) then return end
	end

	table.insert(SearchRoots, Container);
end

local function ResolveModuleByIndex(TargetTable: { [string]: any }, Key: string): (boolean, any)
	local TargetName, ManuallyRequire = ParseModuleKey(Key);

	if EnableSubcategoryDirectAccess then
		local FlatModule = ResolveFlatModuleInstance(TargetName);

		if FlatModule then
			local Requested: any = ManuallyRequire and FlatModule or DynamicRequire(FlatModule);
			RecordCachedModule(TargetTable, Key, Requested);

			return true, Requested;
		end
	end

	local DirectChild = script:FindFirstChild(TargetName);

	if DirectChild then
		if DirectChild:IsA('ModuleScript') then
			local Requested: any = ManuallyRequire and DirectChild or DynamicRequire(DirectChild);
			RecordCachedModule(TargetTable, Key, Requested);

			return true, Requested;
		elseif DirectChild:IsA('Folder') and not ManuallyRequire then
			return true, GetOrCreateModuleFolderNode(DirectChild);
		end
	end

	return false, nil;
end

local function ResolveCommunicationByIndex(Key: string): (boolean, any)
	if EnableSubcategoryDirectAccess then
		local FlatObject = ResolveFlatCommunication(Key, nil);

		if FlatObject then
			return true, FlatObject;
		end
	end

	local DirectCommunication = FindDirectChildInRoots(Key, SearchRoots, nil, IsCommunicationInstance);

	if DirectCommunication then
		return true, DirectCommunication;
	end

	local DirectFolder = FindDirectChildInRoots(Key, SearchRoots, 'Folder', nil);

	if DirectFolder then
		return true, GetOrCreateCommunicationFolderNode(DirectFolder);
	end

	return false, nil;
end

local function ResolveInstanceByIndex(Key: string): (boolean, any)
	if EnableSubcategoryDirectAccess then
		local FlatInstance = ResolveFlatInstance(Key, nil, nil);

		if FlatInstance then
			return true, FlatInstance;
		end
	end

	local DirectInstance = FindDirectChildInRoots(Key, SearchRoots, nil, IsNonModuleInstance);

	if DirectInstance then
		return true, DirectInstance;
	end

	return false, nil;
end

local function ResolveGUIByIndex(Key: string): (boolean, any)
	local LocalPlayer = Players.LocalPlayer;

	if not LocalPlayer then
		return false, nil;
	end

	if EnableSubcategoryDirectAccess then
		local FlatGUI = ResolveFlatGUIObject(LocalPlayer, Key);

		if FlatGUI then
			return true, FlatGUI;
		end
	end

	local PlayerGUI = LocalPlayer:FindFirstChild('PlayerGui');

	if PlayerGUI then
		local DirectGUI = PlayerGUI:FindFirstChild(Key);

		if DirectGUI then
			return true, DirectGUI;
		end
	end

	return false, nil;
end



function Library.RegisterRoot(Container: Instance): ()
	if (typeof(Container) ~= 'Instance') then
		error(`[Library] Expected Instance in RegisterRoot, got <{typeof(Container)}>.`, 2);
	end

	RegisterRootInternal(Container);
end

function Library.ClearCache(ClearRequiredModules: boolean?): ()
	table.clear(InstanceCache);
	table.clear(ModuleFolderNodes);
	table.clear(CommunicationFolderNodes);

	if ClearRequiredModules then
		for _: number, Entry in CachedModuleEntries do
			rawset(Entry.TargetTable, Entry.Key, nil);
		end

		table.clear(CachedModuleEntries);
	end
end

function Library.Refresh(): ()
	table.clear(ModuleMap);
	table.clear(CommunicationMap);
	table.clear(InstanceCache);
	table.clear(ModuleFolderNodes);
	table.clear(CommunicationFolderNodes);
	IndexContainer(script);
end

function Library.Descendant(Key: string, ClassFilter: string?, RootOverride: Instance?): (Instance?)
	if (ClassFilter == 'ModuleScript') then
		if RootOverride then
			return FindExactInList(RootOverride:GetDescendants(), Key, 'ModuleScript', nil);
		end

		return ResolveFlatModuleInstance(Key);
	end

	return ResolveFlatInstance(Key, ClassFilter, RootOverride);
end



Library.Module        = ModuleNamespace;
Library.Communication = CommunicationNamespace;
Library.Instance      = InstanceNamespace;
Library.Tagged        = TaggedNamespace;
Library.GUI           = GUINamespace;

RegisterRootInternal(script);
RegisterRootInternal(ReplicatedStorage);

if RunService:IsServer() then
	RegisterRootInternal(game:GetService('ServerStorage'));
	RegisterRootInternal(game:GetService('ServerScriptService'));
end

IndexContainer(script);

setmetatable(ModuleNamespace, {
	__index = function(TargetTable: { [string]: any }, Key: string): (any)
		local Found, Resolved = ResolveModuleByIndex(TargetTable, Key);

		if Found then
			return Resolved;
		end

		error(`[Library.Module] '{Key}' was not found under '{script:GetFullName()}'.`, 2);
	end,

	__call = function(_TargetTable: { [string]: any }, Keys: KeyInput, RawInstance: boolean?): ( ... any)
		if (typeof(Keys) == 'string') then
			local TargetModule = ResolveFlatModuleInstance(Keys);

			if not TargetModule then
				LogWarning(`Unable to resolve ModuleScript '{Keys}'.`);

				return nil;
			end

			return RawInstance and TargetModule or DynamicRequire(TargetModule);
		end

		local KeyCount: number = #Keys;
		local Requested: { [number]: any } = { };

		for Index: number = 1, KeyCount do
			local Key: string = Keys[Index];
			local TargetModule = ResolveFlatModuleInstance(Key);

			if TargetModule then
				Requested[Index] = RawInstance and TargetModule or DynamicRequire(TargetModule);
			else
				LogWarning(`Unable to resolve ModuleScript '{Key}'.`);
			end
		end

		return table.unpack(Requested, 1, KeyCount);
	end,
});

setmetatable(CommunicationNamespace, {
	__index = function(_TargetTable: { [string]: any }, Key: string): (any)
		local Found, Resolved = ResolveCommunicationByIndex(Key);

		if Found then
			return Resolved;
		end

		error(`[Library.Communication] '{Key}' was not found across registered roots.`, 2);
	end,

	__call = function(_TargetTable: { [string]: any }, Keys: KeyInput, RootOverride: Instance?): ( ... any)
		if (typeof(Keys) == 'string') then
			return ResolveFlatCommunication(Keys, RootOverride);
		end

		local KeyCount: number = #Keys;
		local Requested: { [number]: Instance? } = { };

		for Index: number = 1, KeyCount do
			Requested[Index] = ResolveFlatCommunication(Keys[Index], RootOverride);
		end

		return table.unpack(Requested, 1, KeyCount);
	end,
});

setmetatable(InstanceNamespace, {
	__index = function(_TargetTable: { [string]: any }, Key: string): (any)
		local Found, Resolved = ResolveInstanceByIndex(Key);

		if Found then
			return Resolved;
		end

		error(`[Library.Instance] '{Key}' was not found across registered roots.`, 2);
	end,

	__call = function(_TargetTable: { [string]: any }, Keys: KeyInput, RootOverride: Instance?, ClassFilter: string?): ( ... any)
		if (typeof(Keys) == 'string') then
			return Library.Descendant(Keys, ClassFilter, RootOverride);
		end

		local KeyCount: number = #Keys;
		local Requested: { [number]: Instance? } = { };

		for Index: number = 1, KeyCount do
			Requested[Index] = Library.Descendant(Keys[Index], ClassFilter, RootOverride);
		end

		return table.unpack(Requested, 1, KeyCount);
	end,
});

setmetatable(TaggedNamespace, {
	__index = function(_TargetTable: { [string]: any }, TagName: string): ({ Instance })
		return CollectionService:GetTagged(TagName);
	end,

	__call = function(_TargetTable: { [string]: any }, TagName: string, Keys: KeyInput?): ( ... any)
		local TaggedList = CollectionService:GetTagged(TagName);

		if (Keys == nil) then
			return TaggedList;
		end

		if (typeof(Keys) == 'string') then
			return FindExactInList(TaggedList, Keys, nil, nil);
		end

		local KeyCount: number = #Keys;
		local Requested: { [number]: Instance? } = { };

		for Index: number = 1, KeyCount do
			Requested[Index] = FindExactInList(TaggedList, Keys[Index], nil, nil);
		end

		return table.unpack(Requested, 1, KeyCount);
	end,
});

setmetatable(GUINamespace, {
	__index = function(_TargetTable: { [string]: any }, Key: string): (any)
		local Found, Resolved = ResolveGUIByIndex(Key);

		if Found then
			return Resolved;
		end

		error(`[Library.GUI] '{Key}' was not found in LocalPlayer.PlayerGui.`, 2);
	end,

	__call = function(_TargetTable: { [string]: any }, PlayerOrKeys: (Player | KeyInput), OptionalKeys: KeyInput?): ( ... any)
		local TargetPlayer: Player?;
		local Keys: KeyInput?;

		if (typeof(PlayerOrKeys) == 'Instance') and PlayerOrKeys:IsA('Player') then
			TargetPlayer = PlayerOrKeys;
			Keys = OptionalKeys;
		else
			TargetPlayer = Players.LocalPlayer;
			Keys = PlayerOrKeys :: KeyInput;
		end

		if not TargetPlayer or (Keys == nil) then
			return nil;
		end

		if (typeof(Keys) == 'string') then
			return ResolveFlatGUIObject(TargetPlayer, Keys);
		end

		local KeyCount: number = #Keys;
		local Requested: { [number]: GuiObject? } = { };

		for Index: number = 1, KeyCount do
			Requested[Index] = ResolveFlatGUIObject(TargetPlayer, Keys[Index]);
		end

		return table.unpack(Requested, 1, KeyCount);
	end,
});

setmetatable(Library, {
	__index = function(TargetTable: { [string]: any }, Key: string): (any)
		if not EnableDirectAccess then
			error(`[Library] Direct access is disabled. Use Library.Module.{Key}, Library.Communication.{Key}, Library.Instance.{Key}, Library.Tagged.{Key}, or Library.GUI.{Key}.`, 2);
		end

		local FoundModule, ResolvedModule = ResolveModuleByIndex(TargetTable, Key);

		if FoundModule then
			return ResolvedModule;
		end

		if ResolveInstancesOnDirectAccess then
			local FoundCommunication, ResolvedCommunication = ResolveCommunicationByIndex(Key);

			if FoundCommunication then
				return ResolvedCommunication;
			end

			local FoundInstance, ResolvedInstance = ResolveInstanceByIndex(Key);

			if FoundInstance then
				return ResolvedInstance;
			end

			if SearchPlayerGUIOnDirectAccess and RunService:IsClient() then
				local FoundGUI, ResolvedGUI = ResolveGUIByIndex(Key);

				if FoundGUI then
					return ResolvedGUI;
				end
			end
		end

		error(`[Library] '{Key}' was not found across registered roots.`, 2);
	end,
});



return Library;