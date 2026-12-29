--!strict

---> Declarative self-cleaning lifecycle observers for CollectionService tags, Players, Characters, Attributes, Properties, and Children.

local Observer = { };



export type CleanupFunction = (() -> ());
export type DisconnectFunction = (() -> ());



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;

local CollectionService = Services.CollectionService;
local Players = Services.Players;

local ActiveObserverCount: number = 0;



local function InvokeCleanup(Cleanup: CleanupFunction?): ()
	if (typeof(Cleanup) == 'function') then
		Blunderer.Try(Cleanup);
	end
end

local function TrackActiveObserver(DisconnectCallback: DisconnectFunction): (DisconnectFunction)
	ActiveObserverCount += 1;

	local Released: boolean = false;

	return function(): ()
		if Released then return end

		Released = true;
		ActiveObserverCount = math.max(0, (ActiveObserverCount - 1));
		DisconnectCallback();
	end :: DisconnectFunction;
end



function Observer.ObserveTag(
	TagName:        string,
	Callback:       ((TargetInstance: Instance) -> (CleanupFunction?)),
	AncestorFilter: { Instance }?
): (DisconnectFunction)
	Ensurer.Rules({
		{ TagName, 'string' },
		{ Callback, 'function' },
		{ AncestorFilter, 'table?' },
	});

	local Disconnected: boolean = false;
	local Cleanups: { [Instance]: CleanupFunction } = { };
	local AncestryConnections: { [Instance]: RBXScriptConnection } = { };

	local function IsAllowedAncestor(TargetInstance: Instance): (boolean)
		if not AncestorFilter or (#AncestorFilter == 0) then
			return true;
		end

		for _: number, Ancestor in AncestorFilter do
			if TargetInstance:IsDescendantOf(Ancestor) then
				return true;
			end
		end

		return false;
	end

	local function CleanupInstance(TargetInstance: Instance): ()
		local Cleanup = Cleanups[TargetInstance];

		if Cleanup then
			Cleanups[TargetInstance] = nil;
			InvokeCleanup(Cleanup);
		end
	end

	local function TryAttach(TargetInstance: Instance): ()
		if Disconnected or Cleanups[TargetInstance] then return end
		if not IsAllowedAncestor(TargetInstance) then return end

		local Success: boolean, CleanupResult: any = Blunderer.Try(Callback, TargetInstance);

		if not Success then return end

		if Disconnected or not CollectionService:HasTag(TargetInstance, TagName) or not IsAllowedAncestor(TargetInstance) then
			InvokeCleanup(CleanupResult);

			return;
		end

		if (typeof(CleanupResult) == 'function') then
			Cleanups[TargetInstance] = CleanupResult;
		end
	end

	local function TrackInstance(TargetInstance: Instance): ()
		if Disconnected then return end

		if AncestorFilter and (#AncestorFilter > 0) and not AncestryConnections[TargetInstance] then
			AncestryConnections[TargetInstance] = TargetInstance.AncestryChanged:Connect(function(): ()
				if IsAllowedAncestor(TargetInstance) then
					TryAttach(TargetInstance);
				else
					CleanupInstance(TargetInstance);
				end
			end);
		end

		task.spawn(TryAttach, TargetInstance);
	end

	local function UntrackInstance(TargetInstance: Instance): ()
		local AncestryConnection = AncestryConnections[TargetInstance];

		if AncestryConnection then
			AncestryConnections[TargetInstance] = nil;
			AncestryConnection:Disconnect();
		end

		CleanupInstance(TargetInstance);
	end

	local AddedConnection = CollectionService:GetInstanceAddedSignal(TagName):Connect(TrackInstance);
	local RemovedConnection = CollectionService:GetInstanceRemovedSignal(TagName):Connect(UntrackInstance);

	for _: number, TaggedInstance in CollectionService:GetTagged(TagName) do
		TrackInstance(TaggedInstance);
	end

	return TrackActiveObserver(function(): ()
		if Disconnected then return end

		Disconnected = true;
		AddedConnection:Disconnect();
		RemovedConnection:Disconnect();

		for TargetInstance: Instance, Connection in AncestryConnections do
			Connection:Disconnect();
			AncestryConnections[TargetInstance] = nil;
		end

		for TargetInstance: Instance in table.clone(Cleanups) do
			CleanupInstance(TargetInstance);
		end
	end :: DisconnectFunction);
end

function Observer.ObservePlayer(
	Callback: ((TargetPlayer: Player) -> (CleanupFunction?))
): (DisconnectFunction)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	local Disconnected: boolean = false;
	local Cleanups: { [Player]: CleanupFunction } = { };

	local function HandlePlayerAdded(TargetPlayer: Player): ()
		if Disconnected then return end

		task.spawn(function(): ()
			local Success: boolean, CleanupResult: any = Blunderer.Try(Callback, TargetPlayer);

			if not Success then return end

			if Disconnected or not TargetPlayer:IsDescendantOf(Players) then
				InvokeCleanup(CleanupResult);

				return;
			end

			if (typeof(CleanupResult) == 'function') then
				Cleanups[TargetPlayer] = CleanupResult;
			end
		end);
	end

	local function HandlePlayerRemoving(TargetPlayer: Player): ()
		local Cleanup = Cleanups[TargetPlayer];

		if Cleanup then
			Cleanups[TargetPlayer] = nil;
			InvokeCleanup(Cleanup);
		end
	end

	local AddedConnection = Players.PlayerAdded:Connect(HandlePlayerAdded);
	local RemovingConnection = Players.PlayerRemoving:Connect(HandlePlayerRemoving);

	for _: number, ActivePlayer in Players:GetPlayers() do
		HandlePlayerAdded(ActivePlayer);
	end

	return TrackActiveObserver(function(): ()
		if Disconnected then return end

		Disconnected = true;
		AddedConnection:Disconnect();
		RemovingConnection:Disconnect();

		for TargetPlayer: Player in table.clone(Cleanups) do
			HandlePlayerRemoving(TargetPlayer);
		end
	end :: DisconnectFunction);
end

function Observer.ObserveCharacter(
	Callback: ((TargetPlayer: Player, Character: Model) -> (CleanupFunction?))
): (DisconnectFunction)
	Ensurer.Rules({
		{ Callback, 'function' },
	});

	return Observer.ObservePlayer(function(TargetPlayer: Player): (CleanupFunction)
		local ActiveCleanup: CleanupFunction? = nil;
		local ActiveCharacter: Model? = nil;
		local Released: boolean = false;

		local function CleanupCurrent(): ()
			local Cleanup = ActiveCleanup;
			ActiveCleanup = nil;
			ActiveCharacter = nil;
			InvokeCleanup(Cleanup);
		end

		local function HandleCharacterAdded(Character: Model): ()
			if Released then return end

			CleanupCurrent();
			ActiveCharacter = Character;

			task.spawn(function(): ()
				local Success: boolean, CleanupResult: any = Blunderer.Try(Callback, TargetPlayer, Character);

				if not Success then return end

				if Released or (ActiveCharacter ~= Character) or not Character.Parent then
					InvokeCleanup(CleanupResult);

					return;
				end

				if (typeof(CleanupResult) == 'function') then
					ActiveCleanup = CleanupResult;
				end
			end);
		end

		local AddedConnection = TargetPlayer.CharacterAdded:Connect(HandleCharacterAdded);
		local RemovingConnection = TargetPlayer.CharacterRemoving:Connect(function(RemovingCharacter: Model): ()
			if (ActiveCharacter == RemovingCharacter) then
				CleanupCurrent();
			end
		end);

		if TargetPlayer.Character then
			HandleCharacterAdded(TargetPlayer.Character);
		end

		return function(): ()
			Released = true;
			AddedConnection:Disconnect();
			RemovingConnection:Disconnect();
			CleanupCurrent();
		end;
	end);
end

function Observer.ObserveAttribute(
	TargetInstance: Instance,
	AttributeName:  string,
	Callback:       ((Value: any) -> (CleanupFunction?))
): (DisconnectFunction)
	Ensurer.Rules({
		{ TargetInstance, 'Instance' },
		{ AttributeName, 'string' },
		{ Callback, 'function' },
	});

	local Disconnected: boolean = false;
	local ActiveCleanup: CleanupFunction? = nil;

	local function Dispatch(): ()
		if Disconnected then return end

		InvokeCleanup(ActiveCleanup);
		ActiveCleanup = nil;

		local CurrentValue: any = TargetInstance:GetAttribute(AttributeName);
		local Success: boolean, CleanupResult: any = Blunderer.Try(Callback, CurrentValue);

		if not Success then return end

		if Disconnected then
			InvokeCleanup(CleanupResult);

			return;
		end

		if (typeof(CleanupResult) == 'function') then
			ActiveCleanup = CleanupResult;
		end
	end

	local ChangedConnection = TargetInstance:GetAttributeChangedSignal(AttributeName):Connect(Dispatch);
	task.spawn(Dispatch);

	return TrackActiveObserver(function(): ()
		if Disconnected then return end

		Disconnected = true;
		ChangedConnection:Disconnect();
		InvokeCleanup(ActiveCleanup);
		ActiveCleanup = nil;
	end :: DisconnectFunction);
end

function Observer.ObserveProperty(
	TargetInstance: Instance,
	PropertyName:   string,
	Callback:       ((Value: any) -> (CleanupFunction?))
): (DisconnectFunction)
	Ensurer.Rules({
		{ TargetInstance, 'Instance' },
		{ PropertyName, 'string' },
		{ Callback, 'function' },
	});

	local Disconnected: boolean = false;
	local ActiveCleanup: CleanupFunction? = nil;

	local function Dispatch(): ()
		if Disconnected then return end

		InvokeCleanup(ActiveCleanup);
		ActiveCleanup = nil;

		local CurrentValue: any = (TargetInstance :: any)[PropertyName];
		local Success: boolean, CleanupResult: any = Blunderer.Try(Callback, CurrentValue);

		if not Success then return end

		if Disconnected then
			InvokeCleanup(CleanupResult);

			return;
		end

		if (typeof(CleanupResult) == 'function') then
			ActiveCleanup = CleanupResult;
		end
	end

	local ChangedConnection = TargetInstance:GetPropertyChangedSignal(PropertyName):Connect(Dispatch);
	task.spawn(Dispatch);

	return TrackActiveObserver(function(): ()
		if Disconnected then return end

		Disconnected = true;
		ChangedConnection:Disconnect();
		InvokeCleanup(ActiveCleanup);
		ActiveCleanup = nil;
	end :: DisconnectFunction);
end

function Observer.ObserveChildren(
	Container: Instance,
	Callback:  ((Child: Instance) -> (CleanupFunction?)),
	Predicate: ((Child: Instance) -> (boolean))?
): (DisconnectFunction)
	Ensurer.Rules({
		{ Container, 'Instance' },
		{ Callback, 'function' },
		{ Predicate, 'function?' },
	});

	local Disconnected: boolean = false;
	local Cleanups: { [Instance]: CleanupFunction } = { };

	local function HandleAdded(Child: Instance): ()
		if Disconnected or Cleanups[Child] then return end
		if Predicate and not Predicate(Child) then return end

		task.spawn(function(): ()
			local Success: boolean, CleanupResult: any = Blunderer.Try(Callback, Child);

			if not Success then return end

			if Disconnected or (Child.Parent ~= Container) then
				InvokeCleanup(CleanupResult);

				return;
			end

			if (typeof(CleanupResult) == 'function') then
				Cleanups[Child] = CleanupResult;
			end
		end);
	end

	local function HandleRemoved(Child: Instance): ()
		local Cleanup = Cleanups[Child];

		if Cleanup then
			Cleanups[Child] = nil;
			InvokeCleanup(Cleanup);
		end
	end

	local AddedConnection = Container.ChildAdded:Connect(HandleAdded);
	local RemovedConnection = Container.ChildRemoved:Connect(HandleRemoved);

	for _: number, ExistingChild in Container:GetChildren() do
		HandleAdded(ExistingChild);
	end

	return TrackActiveObserver(function(): ()
		if Disconnected then return end

		Disconnected = true;
		AddedConnection:Disconnect();
		RemovedConnection:Disconnect();

		for Child: Instance in table.clone(Cleanups) do
			HandleRemoved(Child);
		end
	end :: DisconnectFunction);
end

function Observer.GetActiveCount(): (number)
	return ActiveObserverCount;
end

Nester.AttachModuleProperties(Observer, {
	ActiveCount = function(): (number)
		return ActiveObserverCount;
	end,
});

Registry.Register('Observer', {
	Query = function(): ({ ActiveCount: number })
		return {
			ActiveCount = ActiveObserverCount,
		};
	end,
	Properties = {
		Count = function(): (number)
			return ActiveObserverCount;
		end,
		ActiveCount = function(): (number)
			return ActiveObserverCount;
		end,
	},
});



return Observer;