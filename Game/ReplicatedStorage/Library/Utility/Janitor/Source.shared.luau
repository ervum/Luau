--!strict

---> Lifecycle resource manager supporting Instances, connections, threads, callbacks, PulseHandles, and destroyable objects.

local Janitor = { };
Janitor.__index = Janitor;



export type CleanupItem = (
	Instance
	| RBXScriptConnection
	| thread
	| (( ... any) -> ( ... any))
	| { [string]: any }
);

export type JanitorObject = {
	CurrentlyCleaning: boolean,
	Add:               ((self: JanitorObject, Object: CleanupItem, MethodName: (string | boolean)?, Index: any?) -> (CleanupItem)),
	Get:               ((self: JanitorObject, Index: any) -> (CleanupItem?)),
	Remove:            ((self: JanitorObject, Index: any) -> (JanitorObject)),
	RemoveNoClean:     ((self: JanitorObject, Index: any) -> (JanitorObject)),
	LinkToInstance:    ((self: JanitorObject, TargetInstance: Instance, AllowMultiple: boolean?, CleanOnNilParent: boolean?) -> (RBXScriptConnection)),
	Cleanup:           ((self: JanitorObject) -> ()),
	Destroy:           ((self: JanitorObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local LinkKeySentinel = { };

local MethodDefaults: { [string]: (string | boolean) } = {
	['Instance']            = 'Destroy',
	['RBXScriptConnection'] = 'Disconnect',
	['function']            = true,
	['thread']              = true,
};



local function CleanSingleObject(Object: any, MethodName: (string | boolean)): ()
	if (MethodName == true) then
		local ObjectType: string = typeof(Object);

		if (ObjectType == 'function') then
			Blunderer.Try(Object);
		elseif (ObjectType == 'thread') then
			if (coroutine.running() ~= Object) and (coroutine.status(Object) ~= 'dead') then
				pcall(task.cancel, Object);
			end
		end
	elseif (typeof(MethodName) == 'string') then
		local Method: any = Object[MethodName];

		if (typeof(Method) == 'function') then
			Blunderer.Try(Method, Object);
		end
	end
end

local function InferCleanupMethod(Object: any): ((string | boolean)?)
	local ObjectType: string = typeof(Object);

	if (MethodDefaults[ObjectType] ~= nil) then
		return MethodDefaults[ObjectType];
	end

	if (ObjectType == 'table') then
		if (typeof(Object.Destroy) == 'function') then
			return 'Destroy';
		elseif (typeof(Object.Disconnect) == 'function') then
			return 'Disconnect';
		elseif (typeof(Object.Stop) == 'function') then
			return 'Stop';
		elseif (typeof(Object.Cancel) == 'function') then
			return 'Cancel';
		elseif (typeof(Object.Cleanup) == 'function') then
			return 'Cleanup';
		end
	end

	return nil;
end



function Janitor.New(): (JanitorObject)
	local InstanceObject = {
		CurrentlyCleaning = false,
		_Tasks            = { },
		_Methods          = { },
		_NextIndex        = 1,
	};

	setmetatable(InstanceObject, Janitor);

	return (InstanceObject :: any) :: JanitorObject;
end

function Janitor.Is(Candidate: any): (boolean)
	return (typeof(Candidate) == 'table') and (getmetatable(Candidate) == Janitor);
end

function Janitor:Add(Object: CleanupItem, MethodName: (string | boolean)?, Index: any?): (CleanupItem)
	local AssignedIndex: any = Index;

	if (AssignedIndex == nil) then
		AssignedIndex = self._NextIndex;
		self._NextIndex += 1;
	elseif (self._Tasks[AssignedIndex] ~= nil) then
		self:Remove(AssignedIndex);
	end

	local ResolvedMethod: (string | boolean)? = MethodName;

	if (ResolvedMethod == nil) then
		ResolvedMethod = InferCleanupMethod(Object);
	end

	if (ResolvedMethod == nil) then
		Logger.Warn(`No valid cleanup method found for object of type <{typeof(Object)}>.`, 'Janitor');

		return Object;
	end

	self._Tasks[AssignedIndex] = Object;
	self._Methods[AssignedIndex] = ResolvedMethod;

	return Object;
end

function Janitor:Get(Index: any): (CleanupItem?)
	return self._Tasks[Index];
end

function Janitor:RemoveNoClean(Index: any): (JanitorObject)
	self._Tasks[Index] = nil;
	self._Methods[Index] = nil;

	return self;
end

function Janitor:Remove(Index: any): (JanitorObject)
	local Object: any = self._Tasks[Index];

	if (Object == nil) then
		return self;
	end

	local MethodName: (string | boolean) = self._Methods[Index];

	self._Tasks[Index] = nil;
	self._Methods[Index] = nil;

	CleanSingleObject(Object, MethodName);

	return self;
end

function Janitor:LinkToInstance(
	TargetInstance:   Instance,
	AllowMultiple:    boolean?,
	CleanOnNilParent: boolean?
): (RBXScriptConnection)
	Ensurer.Rules({
		{ TargetInstance, 'Instance' },
		{ AllowMultiple, 'boolean?' },
		{ CleanOnNilParent, 'boolean?' },
	});

	local LinkIndex: any = AllowMultiple and { } or LinkKeySentinel;
	local DestroyConnection: RBXScriptConnection;

	DestroyConnection = TargetInstance.Destroying:Connect(function(): ()
		if DestroyConnection.Connected then
			self:Destroy();
		end
	end);

	self:Add(DestroyConnection, 'Disconnect', LinkIndex);

	if CleanOnNilParent then
		local AncestryIndex: any = AllowMultiple and { } or 'LinkAncestry';
		local AncestryConnection = TargetInstance.AncestryChanged:Connect(function(_Child: Instance, NewParent: Instance?): ()
			if (NewParent == nil) then
				self:Cleanup();
			end
		end);

		self:Add(AncestryConnection, 'Disconnect', AncestryIndex);
	end

	return DestroyConnection;
end

function Janitor:Cleanup(): ()
	if self.CurrentlyCleaning then return end

	self.CurrentlyCleaning = true;

	while true do
		local Index: any, Object: any = next(self._Tasks);

		if (Index == nil) then break end

		local MethodName: (string | boolean) = self._Methods[Index];
		self._Tasks[Index] = nil;
		self._Methods[Index] = nil;

		CleanSingleObject(Object, MethodName);
	end

	self._NextIndex = 1;
	self.CurrentlyCleaning = false;
end

function Janitor:Destroy(): ()
	self:Cleanup();
	table.clear(self._Tasks);
	table.clear(self._Methods);
end



return Janitor;