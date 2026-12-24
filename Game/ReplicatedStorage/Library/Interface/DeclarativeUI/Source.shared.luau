--!strict

---> Fine-grained reactive UI framework (Vide/Fusion alternative) with auto-tracked Atoms, Computed values, Effects, Show, and ForEach.

local DeclarativeUI = { };



export type CleanupFunction = (() -> ());
export type ReactiveSource<T> = ((NewValue: T?) -> (T));
export type ReactiveReader<T> = (() -> (T));

type ReactiveNode = {
	IsReactive:  boolean,
	Subscribers: { [ReactiveEffect]: boolean },
	Read:        (() -> (any)),
};

type ReactiveEffect = {
	Run:          (() -> ()),
	Dependencies: { [ReactiveNode]: boolean },
	Active:       boolean,
	Cleanup:      CleanupFunction?,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Cacher = Library.Module.Cacher;
local Janitor = Library.Module.Janitor;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

local ReactiveNodesByFunction: { [any]: ReactiveNode } = setmetatable({ }, { __mode = 'k' }) :: any;
local ActiveEffectStack: { ReactiveEffect } = { };



local function TrackDependency(Node: ReactiveNode): ()
	local CurrentEffect: ReactiveEffect? = ActiveEffectStack[#ActiveEffectStack];

	if CurrentEffect and CurrentEffect.Active then
		Node.Subscribers[CurrentEffect] = true;
		CurrentEffect.Dependencies[Node] = true;
	end
end

local function UnlinkEffect(TargetEffect: ReactiveEffect): ()
	for DependencyNode in TargetEffect.Dependencies do
		DependencyNode.Subscribers[TargetEffect] = nil;
	end

	table.clear(TargetEffect.Dependencies);
end

local function NotifySubscribers(Node: ReactiveNode): ()
	local Snapshot: { ReactiveEffect } = { };

	for Subscriber in Node.Subscribers do
		table.insert(Snapshot, Subscriber);
	end

	for _: number, Subscriber in Snapshot do
		if Subscriber.Active then
			Subscriber.Run();
		end
	end
end

local function IsReactive(Candidate: any): (boolean)
	return (ReactiveNodesByFunction[Candidate] ~= nil);
end



function DeclarativeUI.Atom<T>(InitialValue: T): (ReactiveSource<T>)
	local CurrentValue: T = InitialValue;

	local Node: ReactiveNode = {
		IsReactive  = true,
		Subscribers = { },
		Read        = function(): (any)
			return CurrentValue;
		end,
	};

	local function Accessor( ...: any): (T)
		if (select('#', ... ) > 0) then
			local NextValue: T = select(1, ... );

			if (NextValue ~= CurrentValue) then
				CurrentValue = NextValue;
				NotifySubscribers(Node);
			end

			return CurrentValue;
		end

		TrackDependency(Node);

		return CurrentValue;
	end

	ReactiveNodesByFunction[Accessor] = Node;

	return Accessor :: any;
end

function DeclarativeUI.Effect(Callback: (() -> (CleanupFunction?))): (CleanupFunction)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	local EffectRecord: ReactiveEffect;

	EffectRecord = {
		Dependencies = { },
		Active       = true,
		Cleanup      = nil,
		Run          = function(): ()
			if not EffectRecord.Active then return end

			if EffectRecord.Cleanup then
				local PreviousCleanup = EffectRecord.Cleanup;
				EffectRecord.Cleanup = nil;
				Blunderer.Try(PreviousCleanup);
			end

			UnlinkEffect(EffectRecord);
			table.insert(ActiveEffectStack, EffectRecord);

			local Success: boolean, Result: any = Blunderer.Try(Callback);

			table.remove(ActiveEffectStack);

			if Success and (typeof(Result) == 'function') then
				if EffectRecord.Active then
					EffectRecord.Cleanup = Result;
				else
					Blunderer.Try(Result);
				end
			end
		end,
	};

	EffectRecord.Run();

	return function(): ()
		if not EffectRecord.Active then return end

		EffectRecord.Active = false;
		UnlinkEffect(EffectRecord);

		if EffectRecord.Cleanup then
			local FinalCleanup = EffectRecord.Cleanup;
			EffectRecord.Cleanup = nil;
			Blunderer.Try(FinalCleanup);
		end
	end :: CleanupFunction;
end

function DeclarativeUI.Computed<T>(ComputeCallback: (() -> (T))): (ReactiveReader<T>)
	Ensurer.Rules({
		{ ComputeCallback, 'function' },
	});

	local InternalAtom = DeclarativeUI.Atom(nil :: any);
	local StopEffect = DeclarativeUI.Effect(function(): ()
		InternalAtom(ComputeCallback());
	end);

	local Node = ReactiveNodesByFunction[InternalAtom];

	local function Reader(): (T)
		TrackDependency(Node);

		return InternalAtom();
	end

	ReactiveNodesByFunction[Reader] = Node;
	local _KeepAlive = StopEffect;

	return Reader;
end

function DeclarativeUI.Element(ClassName: string, Properties: { [string]: any }?): (Instance)
	Ensurer.Rules({
		{ ClassName, 'string' },
		{ Properties, 'table?' },
	});

	local ResolvedProperties: { [string]: any } = Properties or { };
	local StaticProperties: { [string]: any } = { };
	local ReactiveProperties: { [string]: (() -> (any)) } = { };

	local EventsTable: { [string]: (( ... any) -> ()) }? = ResolvedProperties.Events;
	local ChildrenList: { any }? = ResolvedProperties.Children;
	local ReferenceCallback: ((Instance) -> ())? = ResolvedProperties.Reference;
	local TargetParent: Instance? = ResolvedProperties.Parent;

	for PropertyName: string, PropertyValue: any in ResolvedProperties do
		if (PropertyName == 'Events')
			or (PropertyName == 'Children')
			or (PropertyName == 'Reference')
			or (PropertyName == 'Parent')
			or (PropertyName == 'Name')
		then
			continue;
		end

		if IsReactive(PropertyValue) then
			ReactiveProperties[PropertyName] = PropertyValue;
		else
			StaticProperties[PropertyName] = PropertyValue;
		end
	end

	local CreatedInstance = Cacher(ClassName, ResolvedProperties.Name, nil, StaticProperties);
	local ElementJanitor = Janitor.New();
	ElementJanitor:LinkToInstance(CreatedInstance, true);

	for PropertyName: string, Reader in ReactiveProperties do
		local StopBinding = DeclarativeUI.Effect(function(): ()
			local NextValue: any = Reader();

			Blunderer.Try(function(): ()
				(CreatedInstance :: any)[PropertyName] = NextValue;
			end);
		end);

		ElementJanitor:Add(StopBinding, true);
	end

	if EventsTable then
		for EventName: string, Handler in EventsTable do
			local SignalProperty: any = (CreatedInstance :: any)[EventName];

			if (typeof(SignalProperty) == 'RBXScriptSignal') then
				ElementJanitor:Add(SignalProperty:Connect(Handler), 'Disconnect');
			end
		end
	end

	if ChildrenList then
		for _: number, ChildEntry: any in ChildrenList do
			if (typeof(ChildEntry) == 'Instance') then
				ChildEntry.Parent = CreatedInstance;
			elseif (typeof(ChildEntry) == 'function') then
				local StopChild = ChildEntry(CreatedInstance);

				if (typeof(StopChild) == 'function') then
					ElementJanitor:Add(StopChild, true);
				end
			end
		end
	end

	if ReferenceCallback then
		Blunderer.Try(ReferenceCallback, CreatedInstance);
	end

	if TargetParent then
		CreatedInstance.Parent = TargetParent;
	end

	return CreatedInstance;
end

function DeclarativeUI.Show(
	ConditionReader: ReactiveReader<any>,
	RenderCallback:  (() -> (Instance?))
): ((ParentContainer: Instance) -> (CleanupFunction))
	Ensurer.Rules({
		{ ConditionReader, 'function' },
		{ RenderCallback, 'function' },
	});

	return function(ParentContainer: Instance): (CleanupFunction)
		local MountedInstance: Instance? = nil;

		return DeclarativeUI.Effect(function(): (CleanupFunction)
			local ShouldRender: boolean = (ConditionReader() and true or false);

			if ShouldRender then
				local Created = RenderCallback();

				if Created then
					Created.Parent = ParentContainer;
					MountedInstance = Created;
				end
			end

			return function(): ()
				if MountedInstance then
					MountedInstance:Destroy();
					MountedInstance = nil;
				end
			end;
		end);
	end :: ((ParentContainer: Instance) -> (CleanupFunction));
end

function DeclarativeUI.ForEach<T>(
	ListReader:     ReactiveReader<{ T }>,
	RenderCallback: ((Item: T, Index: number) -> (Instance?))
): ((ParentContainer: Instance) -> (CleanupFunction))
	Ensurer.Rules({
		{ ListReader, 'function' },
		{ RenderCallback, 'function' },
	});

	return function(ParentContainer: Instance): (CleanupFunction)
		local MountedItems: { Instance } = { };

		return DeclarativeUI.Effect(function(): (CleanupFunction)
			local Items: { T } = ListReader() or { };

			for Index: number, Item in Items do
				local Created = RenderCallback(Item, Index);

				if Created then
					Created.Parent = ParentContainer;
					table.insert(MountedItems, Created);
				end
			end

			return function(): ()
				for _: number, Mounted in MountedItems do
					Mounted:Destroy();
				end

				table.clear(MountedItems);
			end;
		end);
	end :: ((ParentContainer: Instance) -> (CleanupFunction));
end

function DeclarativeUI.Mount(RootElement: Instance, ParentContainer: Instance): (CleanupFunction)
	Ensurer.Rules({
		{ RootElement, 'Instance' },
		{ ParentContainer, 'Instance' },
	});

	RootElement.Parent = ParentContainer;

	return function(): ()
		if RootElement.Parent then
			RootElement:Destroy();
		end
	end :: CleanupFunction;
end



return DeclarativeUI;