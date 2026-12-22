--!strict

---> Adapted from Cacher (formerly Dispeller) by ToldFable.
---> Modified by Ervum: fixed metatable __index/__newindex metamethod names, decoupled _G.Services dependency, added safe auto-created RecycleBin fallback, and strict Luau typing.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);



local RSS: ReplicatedStorage = (Services.RSS);

export type CachedWrapper = {
	Real:    Instance,
	Destroy: ((self: CachedWrapper) -> ()),
	[string?]: any,
};

local ActiveConnections: { [Instance]: { [number?]: RBXScriptConnection } } = { };
local DefaultRecycleBin: Folder? = nil;
local DefaultRestored: Folder? = nil;

local Cacher: { [string?]: any } = { };



local function EnsureCacheFolders(RecycleParent: Instance?): (Folder, Folder)
	if (RecycleParent and RecycleParent:IsA('Folder')) then
		local RestoredSub: Instance? = RecycleParent:FindFirstChild('Restored');

		if (RestoredSub and RestoredSub:IsA('Folder')) then
			return RecycleParent, RestoredSub;
		end

		local CreatedSub: Folder = Instance.new('Folder');
		CreatedSub.Name = 'Restored';
		CreatedSub.Parent = RecycleParent;

		return RecycleParent, CreatedSub;
	end

	if (DefaultRecycleBin and (DefaultRecycleBin.Parent ~= nil) and DefaultRestored and (DefaultRestored.Parent ~= nil)) then
		return DefaultRecycleBin, DefaultRestored;
	end

	local WorkspaceContainer: Instance? = RSS:FindFirstChild('LuauSystemsCache');

	if not WorkspaceContainer then
		local RootCacheFolder: Folder = Instance.new('Folder');
		RootCacheFolder.Name = 'LuauSystemsCache';
		RootCacheFolder.Parent = RSS;
		WorkspaceContainer = RootCacheFolder;
	end

	local BinFolder: Folder = Instance.new('Folder');
	BinFolder.Name = 'Wastebin';
	BinFolder.Parent = WorkspaceContainer;

	local RestoredFolder: Folder = Instance.new('Folder');
	RestoredFolder.Name = 'Restored';
	RestoredFolder.Parent = BinFolder;

	DefaultRecycleBin = BinFolder;
	DefaultRestored = RestoredFolder;

	return BinFolder, RestoredFolder;
end

local function TrackConnection(TargetInstance: Instance, Connection: RBXScriptConnection): ()
	if not ActiveConnections[TargetInstance] then
		ActiveConnections[TargetInstance] = { };
	end

	table.insert(ActiveConnections[TargetInstance], Connection);
end

local function WrapSignal(SignalObject: RBXScriptSignal, OwnerInstance: Instance): ({ [string?]: any })
	return {
		Connect = function(_: any, Callback: (( ... any) -> ())): (RBXScriptConnection)
			local Connection: RBXScriptConnection = SignalObject:Connect(Callback);
			TrackConnection(OwnerInstance, Connection);

			return Connection;
		end,

		Wait = function(_: any): ( ... any)
			return SignalObject:Wait();
		end,
	};
end

local function CreateWrapper(RealInstance: Instance, RecycleBin: Folder): (CachedWrapper)
	local Wrapper: { [string?]: any } = {
		Real = RealInstance,
	};

	function Wrapper:Destroy(): ()
		local TrackedList: { [number?]: RBXScriptConnection }? = ActiveConnections[RealInstance];

		if TrackedList then
			for _: number, Connection: RBXScriptConnection? in TrackedList do
				if Connection then
					Connection:Disconnect();
				end
			end

			ActiveConnections[RealInstance] = nil;
		end

		RealInstance.Name = (RealInstance.ClassName);
		RealInstance.Parent = RecycleBin;
	end

	setmetatable(Wrapper, {
		__index = function(SelfTable: { [string?]: any }, KeyName: string): (any)
			local Direct: any = rawget(SelfTable, KeyName);

			if (Direct ~= nil) then
				return Direct;
			end

			local Success: boolean, PropertyValue: any = pcall(function(): (any)
				return (RealInstance :: any)[KeyName];
			end);

			if not Success then
				return nil;
			end

			if (typeof(PropertyValue) == 'RBXScriptSignal') then
				return WrapSignal(PropertyValue, RealInstance);
			end

			return PropertyValue;
		end,

		__newindex = function(_SelfTable: { [string?]: any }, KeyName: string, AssignedValue: any): ()
			pcall(function(): ()
				(RealInstance :: any)[KeyName] = AssignedValue;
			end);
		end,
	});

	return (Wrapper :: any) :: CachedWrapper;
end



function Cacher.Get(
	InstanceClass:      string,
	ParentOrProperties: ({ [string?]: any } | Instance)?,
	RecycleBinOverride: Instance?
): (CachedWrapper)
	local RecycleBin: Folder, RestoredFolder: Folder = EnsureCacheFolders(RecycleBinOverride);
	local PooledObject: Instance? = RecycleBin:FindFirstChild(InstanceClass);

	if not PooledObject then
		PooledObject = Instance.new(InstanceClass);
	end

	local RealObject: Instance = PooledObject :: Instance;
	RealObject.Parent = RestoredFolder;

	if (typeof(ParentOrProperties) == 'table') then
		for PropertyName: string?, PropertyValue: any in ParentOrProperties do
			if (PropertyName and (PropertyName ~= 'Parent')) then
				pcall(function(): ()
					(RealObject :: any)[PropertyName] = PropertyValue;
				end);
			end
		end

		if (ParentOrProperties.Parent) then
			RealObject.Parent = (ParentOrProperties.Parent);
		end
	elseif (typeof(ParentOrProperties) == 'Instance') then
		RealObject.Parent = ParentOrProperties;
	end

	return CreateWrapper(RealObject, RecycleBin);
end



return Cacher;
