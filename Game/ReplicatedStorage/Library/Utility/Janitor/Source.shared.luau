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
	TaskCount:         number,
	ChildCount:        number,
	Raw:               any,
	Add:               ((self: JanitorObject, Object: CleanupItem, MethodName: (string | boolean)?, Index: any?) -> (CleanupItem)),
	Get:               ((self: JanitorObject, Index: any) -> (CleanupItem?)),
	Remove:            ((self: JanitorObject, Index: any) -> (JanitorObject)),
	RemoveNoClean:     ((self: JanitorObject, Index: any) -> (JanitorObject)),
	CreateChild:       ((self: JanitorObject, Key: any?) -> (JanitorObject)),
	AddChild:          ((self: JanitorObject, ChildJanitor: JanitorObject, Key: any?) -> (JanitorObject)),
	GetTaskCount:      ((self: JanitorObject) -> (number)),
	GetChildCount:     ((self: JanitorObject) -> (number)),
	LinkToInstance:    ((self: JanitorObject, TargetInstance: Instance, AllowMultiple: boolean?, CleanOnNilParent: boolean?) -> (RBXScriptConnection)),
	Cleanup:           ((self: JanitorObject) -> ()),
	Destroy:           ((self: JanitorObject) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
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



local function CleanSingleObjectRaw(Object: any, MethodName: (string | boolean)): ()
	if (MethodName == true) then
		local ObjectType: string = typeof(Object);

		if (ObjectType == 'function') then
			Object();
		elseif (ObjectType == 'thread') then
			if (coroutine.running() ~= Object) and (coroutine.status(Object) ~= 'dead') then
				task.cancel(Object);
			end
		end
	elseif (typeof(MethodName) == 'string') then
		Object[MethodName](Object);
	end
end

local function CountTableEntries(SourceTable: { [any]: any }): (number)
	local Total: number = 0;

	for _: any in SourceTable do
		Total += 1;
	end

	return Total;
end

function Janitor.New(): (JanitorObject)
	local InstanceObject = {
		CurrentlyCleaning = false,
		_Tasks            = { },
		_Methods          = { },
		_Children         = { },
		_ParentJanitor    = nil :: any,
		_ParentKey        = nil :: any,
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
	local RemovedObject: any = self._Tasks[Index];

	if (RemovedObject ~= nil) and self._Children[RemovedObject] then
		self._Children[RemovedObject] = nil;
		RemovedObject._ParentJanitor = nil;
		RemovedObject._ParentKey = nil;
	end

	self._Tasks[Index] = nil;
	self._Methods[Index] = nil;

	return self;
end

function Janitor:Remove(Index: any): (JanitorObject)
	local Object: any = self._Tasks[Index];

	if (Object == nil) then
		return self;
	end

	if self._Children[Object] then
		self._Children[Object] = nil;
		Object._ParentJanitor = nil;
		Object._ParentKey = nil;
	end

	local MethodName: (string | boolean) = self._Methods[Index];

	self._Tasks[Index] = nil;
	self._Methods[Index] = nil;

	CleanSingleObject(Object, MethodName);

	return self;
end

function Janitor:AddChild(ChildJanitor: JanitorObject, Key: any?): (JanitorObject)
	Ensurer.Assert(Janitor.Is(ChildJanitor), 'Janitor:AddChild() expects a JanitorObject.');
	Ensurer.Assert((ChildJanitor :: any) ~= self, 'Janitor:AddChild() cannot attach a Janitor to itself.');

	local ChildAny: any = ChildJanitor;

	if ChildAny._ParentJanitor and (ChildAny._ParentJanitor ~= self) then
		ChildAny._ParentJanitor:RemoveNoClean(ChildAny._ParentKey);
	end

	local AssignedKey: any = Key;

	if (AssignedKey == nil) then
		AssignedKey = self._NextIndex;
		self._NextIndex += 1;
	end

	self:Add(ChildJanitor, 'Destroy', AssignedKey);
	self._Children[ChildAny] = true;
	ChildAny._ParentJanitor = self;
	ChildAny._ParentKey = AssignedKey;

	return ChildJanitor;
end

function Janitor:CreateChild(Key: any?): (JanitorObject)
	return self:AddChild(Janitor.New(), Key);
end

function Janitor:GetTaskCount(): (number)
	return CountTableEntries(self._Tasks);
end

function Janitor:GetChildCount(): (number)
	return CountTableEntries(self._Children);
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

		if self._Children[Object] then
			self._Children[Object] = nil;
			Object._ParentJanitor = nil;
			Object._ParentKey = nil;
		end

		self._Tasks[Index] = nil;
		self._Methods[Index] = nil;

		CleanSingleObject(Object, MethodName);
	end

	table.clear(self._Children);
	self._NextIndex = 1;
	self.CurrentlyCleaning = false;
end

function Janitor:Destroy(): ()
	if self._ParentJanitor then
		local Parent = self._ParentJanitor;
		local ParentKey = self._ParentKey;
		self._ParentJanitor = nil;
		self._ParentKey = nil;
		Parent:RemoveNoClean(ParentKey);
	end

	self:Cleanup();
	table.clear(self._Tasks);
	table.clear(self._Methods);
	table.clear(self._Children);
end

local JanitorRaw = { };

function JanitorRaw:Add(Object: CleanupItem, MethodName: (string | boolean), Index: any?): (CleanupItem)
	local Target = self._Target or self;
	local AssignedIndex: any = Index;

	if (AssignedIndex == nil) then
		AssignedIndex = Target._NextIndex;
		Target._NextIndex += 1;
	end

	Target._Tasks[AssignedIndex] = Object;
	Target._Methods[AssignedIndex] = MethodName;

	return Object;
end

function JanitorRaw:Remove(Index: any): (JanitorObject)
	local Target = self._Target or self;
	local Object: any = Target._Tasks[Index];

	if (Object == nil) then
		return Target;
	end

	local MethodName: (string | boolean) = Target._Methods[Index];
	Target._Tasks[Index] = nil;
	Target._Methods[Index] = nil;

	CleanSingleObjectRaw(Object, MethodName);

	return Target;
end

function JanitorRaw:Cleanup(): ()
	local Target = self._Target or self;

	if Target.CurrentlyCleaning then return end

	Target.CurrentlyCleaning = true;

	while true do
		local Index: any, Object: any = next(Target._Tasks);

		if (Index == nil) then break end

		local MethodName: (string | boolean) = Target._Methods[Index];
		Target._Tasks[Index] = nil;
		Target._Methods[Index] = nil;

		CleanSingleObjectRaw(Object, MethodName);
	end

	table.clear(Target._Children);
	Target._NextIndex = 1;
	Target.CurrentlyCleaning = false;
end

Nester.AttachClassIndex(Janitor, {
	RawMethods = JanitorRaw,
	ComputedProperties = {
		TaskCount = function(Target: any): (number)
			return CountTableEntries(Target._Tasks);
		end,
		ChildCount = function(Target: any): (number)
			return CountTableEntries(Target._Children);
		end,
	},
});



return Janitor;