--!strict

export type CleanupItem = (
	Instance
	| RBXScriptConnection
	| thread
	| (( ... any) -> ( ... any))
	| { [string?]: any }
);

export type JanitorObject = {
	Add:            ((self: JanitorObject, Object: CleanupItem, MethodName: (string | boolean)?, Index: any?) -> (CleanupItem)),
	Get:            ((self: JanitorObject, Index: any) -> (CleanupItem?)),
	Remove:         ((self: JanitorObject, Index: any) -> (JanitorObject)),
	RemoveNoClean:  ((self: JanitorObject, Index: any) -> (JanitorObject)),
	LinkToInstance: ((self: JanitorObject, TargetInstance: Instance, AllowMultiple: boolean?) -> (RBXScriptConnection)),
	Cleanup:        ((self: JanitorObject) -> ()),
	Destroy:        ((self: JanitorObject) -> ()),
};

local LinkKeySentinel: { [string?]: any } = { };

local MethodDefaults: { [string?]: (string | boolean) } = {
	['Instance']            = 'Destroy',
	['RBXScriptConnection'] = 'Disconnect',
	['function']            = true,
	['thread']              = true,
};

local Janitor: { [string?]: any } = { };
Janitor.__index = Janitor;



local function CleanSingleObject(Object: any, MethodName: (string | boolean)): ()
	if (MethodName == true) then
		local ObjectType: string = typeof(Object);

		if (ObjectType == 'function') then
			Object();
		elseif (ObjectType == 'thread') then
			if (coroutine.running() ~= Object) then
				pcall(task.cancel, Object);
			end
		end
	elseif (typeof(MethodName) == 'string') then
		local Method: any = Object[MethodName];

		if (typeof(Method) == 'function') then
			Method(Object);
		end
	end
end

local function InferCleanupMethod(Object: any): ((string | boolean)?)
	local ObjectType: string = typeof(Object);

	if (MethodDefaults[ObjectType] ~= nil) then
		return (MethodDefaults[ObjectType]);
	end

	if (ObjectType == 'table') then
		if (typeof(Object.Destroy) == 'function') then
			return 'Destroy';
		elseif (typeof(Object.Disconnect) == 'function') then
			return 'Disconnect';
		elseif (typeof(Object.Cancel) == 'function') then
			return 'Cancel';
		elseif (typeof(Object.Cleanup) == 'function') then
			return 'Cleanup';
		elseif (typeof(Object.cancel) == 'function') then
			return 'cancel';
		end
	end

	return nil;
end



function Janitor.new(): (JanitorObject)
	local InstanceObject: { [string?]: any } = {
		CurrentlyCleaning = false,
		_Tasks            = { },
		_Methods          = { },
		_NextIndex        = 1,
	};

	setmetatable(InstanceObject, Janitor);

	return (InstanceObject :: any) :: JanitorObject;
end

function Janitor.Is(Candidate: any): (boolean)
	return ((typeof(Candidate) == 'table') and (getmetatable(Candidate) == Janitor));
end

function Janitor:Add(Object: CleanupItem, MethodName: (string | boolean)?, Index: any?): (CleanupItem)
	local AssignedIndex: any = Index;

	if (AssignedIndex == nil) then
		AssignedIndex = (self._NextIndex);
		self._NextIndex += 1;
	elseif (self._Tasks[AssignedIndex] ~= nil) then
		self:Remove(AssignedIndex);
	end

	local ResolvedMethod: (string | boolean)? = MethodName;

	if (ResolvedMethod == nil) then
		ResolvedMethod = InferCleanupMethod(Object);
	end

	if (ResolvedMethod == nil) then
		warn(`[Luau-Systems Janitor] No valid cleanup method found for object of type <{typeof(Object)}>.`);

		return Object;
	end

	self._Tasks[AssignedIndex] = Object;
	self._Methods[AssignedIndex] = ResolvedMethod;

	return Object;
end

function Janitor:Get(Index: any): (CleanupItem?)
	return (self._Tasks[Index]);
end

function Janitor:RemoveNoClean(Index: any): (JanitorObject)
	self._Tasks[Index] = nil;
	self._Methods[Index] = nil;

	return self;
end

function Janitor:Remove(Index: any): (JanitorObject)
	local Object: any = (self._Tasks[Index]);

	if (Object == nil) then
		return self;
	end

	local MethodName: (string | boolean) = (self._Methods[Index]);

	self._Tasks[Index] = nil;
	self._Methods[Index] = nil;

	CleanSingleObject(Object, MethodName);

	return self;
end

function Janitor:LinkToInstance(TargetInstance: Instance, AllowMultiple: boolean?): (RBXScriptConnection)
	local LinkIndex: any = AllowMultiple and { } or LinkKeySentinel;
	local Connection: RBXScriptConnection;

	Connection = TargetInstance.Destroying:Connect(function(): ()
		if (Connection.Connected) then
			self:Destroy();
		end
	end);

	local AncestryConnection: RBXScriptConnection = TargetInstance.AncestryChanged:Connect(function(_: Instance, NewParent: Instance?): ()
		if (NewParent == nil) then
			self:Cleanup();
		end
	end);

	self:Add(Connection, 'Disconnect', LinkIndex);
	self:Add(AncestryConnection, 'Disconnect');

	return Connection;
end

function Janitor:Cleanup(): ()
	if (self.CurrentlyCleaning) then return end

	self.CurrentlyCleaning = true;

	for Index: any, Object: any in (self._Tasks) do
		local MethodName: (string | boolean) = (self._Methods[Index]);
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



return Janitor :: {
	new: (() -> (JanitorObject)),
	Is:  ((Candidate: any) -> (boolean)),
};
