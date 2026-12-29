--!strict

---> Typed Finite State Machine with guarded transitions, Pulse-driven OnUpdate ticks, Signal events, and Janitor cleanup.

local StateMachine = { };
StateMachine.__index = StateMachine;



export type StateDefinition<ContextType> = {
	CanEnter: ((Context: ContextType, PreviousState: string?, Payload: any?) -> (boolean))?,
	CanExit:  ((Context: ContextType, NextState: string, Payload: any?) -> (boolean))?,
	OnEnter:  ((Context: ContextType, PreviousState: string?, Payload: any?) -> ())?,
	OnUpdate: ((Context: ContextType, DeltaTime: number) -> ())?,
	OnExit:   ((Context: ContextType, NextState: string, Payload: any?) -> ())?,
};

export type StateMachineObject<ContextType> = {
	StateChanged:    any,
	Context:         ContextType,
	CurrentState:    string?,
	StateNames:      { string },
	IsTransitioning: boolean,
	Destroyed:       boolean,
	Raw:             any,
	GetState:        ((self: StateMachineObject<ContextType>) -> (string?)),
	GetStateNames:   ((self: StateMachineObject<ContextType>) -> ({ string })),
	IsInState:       ((self: StateMachineObject<ContextType>, StateName: string) -> (boolean)),
	CanTransition:   ((self: StateMachineObject<ContextType>, TargetState: string, Payload: any?) -> (boolean)),
	Transition:      ((self: StateMachineObject<ContextType>, TargetState: string, Payload: any?) -> (boolean)),
	Update:          ((self: StateMachineObject<ContextType>, DeltaTime: number) -> ()),
	StartUpdating:   ((self: StateMachineObject<ContextType>, SignalType: string?, IntervalSeconds: number?) -> (StateMachineObject<ContextType>)),
	StopUpdating:    ((self: StateMachineObject<ContextType>) -> (StateMachineObject<ContextType>)),
	Destroy:         ((self: StateMachineObject<ContextType>) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Nester = Library.Module.Nester;
local Janitor = Library.Module.Janitor;
local Signal = Library.Module.Signal;
local Pulse = Library.Module.Pulse;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;



function StateMachine.New<ContextType>(
	States:       { [string]: StateDefinition<ContextType> },
	Context:      ContextType,
	InitialState: string?
): (StateMachineObject<ContextType>)
	Ensurer.Rules({
		{ States, 'table' },
		{ InitialState, 'string?' },
	});

	local LifecycleJanitor = Janitor.New();
	local ChangedSignal = Signal.New();

	LifecycleJanitor:Add(ChangedSignal, 'Destroy');

	local InstanceObject = {
		StateChanged   = ChangedSignal,
		Context        = Context,
		_States        = States,
		_CurrentState  = nil :: string?,
		_Transitioning = false,
		_Janitor       = LifecycleJanitor,
		_Destroyed     = false,
	};

	setmetatable(InstanceObject, StateMachine);

	if InitialState then
		InstanceObject:Transition(InitialState, nil);
	end

	return (InstanceObject :: any) :: StateMachineObject<ContextType>;
end

function StateMachine:GetState(): (string?)
	return self._CurrentState;
end

function StateMachine:GetStateNames(): ({ string })
	local Names: { string } = { };

	for StateName: string in self._States do
		table.insert(Names, StateName);
	end

	table.sort(Names);

	return Names;
end

function StateMachine:IsInState(StateName: string): (boolean)
	return (self._CurrentState == StateName);
end

function StateMachine:CanTransition(TargetState: string, Payload: any?): (boolean)
	if self._Destroyed or self._Transitioning then
		return false;
	end

	local NextDefinition = self._States[TargetState];

	if not NextDefinition then
		return false;
	end

	local CurrentName: string? = self._CurrentState;

	if (CurrentName == TargetState) then
		return false;
	end

	if CurrentName then
		local CurrentDefinition = self._States[CurrentName];

		if CurrentDefinition and CurrentDefinition.CanExit then
			local Success: boolean, Allowed: any = Blunderer.Try(CurrentDefinition.CanExit, self.Context, TargetState, Payload);

			if not Success or not Allowed then
				return false;
			end
		end
	end

	if NextDefinition.CanEnter then
		local Success: boolean, Allowed: any = Blunderer.Try(NextDefinition.CanEnter, self.Context, CurrentName, Payload);

		if not Success or not Allowed then
			return false;
		end
	end

	return true;
end

function StateMachine:Transition(TargetState: string, Payload: any?): (boolean)
	Ensurer.Rules({
		{ TargetState, 'string' },
	});

	if not self._States[TargetState] then
		Logger.Warn(`Attempted transition to unregistered state '{TargetState}'.`, 'StateMachine');

		return false;
	end

	if not self:CanTransition(TargetState, Payload) then
		return false;
	end

	self._Transitioning = true;

	local PreviousName: string? = self._CurrentState;

	if PreviousName then
		local PreviousDefinition = self._States[PreviousName];

		if PreviousDefinition and PreviousDefinition.OnExit then
			Blunderer.Try(PreviousDefinition.OnExit, self.Context, TargetState, Payload);
		end
	end

	self._CurrentState = TargetState;
	self._Transitioning = false;

	local NextDefinition = self._States[TargetState];

	if NextDefinition.OnEnter then
		Blunderer.Try(NextDefinition.OnEnter, self.Context, PreviousName, Payload);
	end

	self.StateChanged:Fire(TargetState, PreviousName, Payload);

	return true;
end

function StateMachine:Update(DeltaTime: number): ()
	if self._Destroyed or self._Transitioning or not self._CurrentState then return end

	local Definition = self._States[self._CurrentState];

	if Definition and Definition.OnUpdate then
		Blunderer.Try(Definition.OnUpdate, self.Context, DeltaTime);
	end
end

function StateMachine:StartUpdating(SignalType: string?, IntervalSeconds: number?): (any)
	if self._Destroyed then
		return self;
	end

	local Handle = Pulse.Start({
		Method = function(DeltaTime: number): ()
			self:Update(DeltaTime);
		end,
		Await         = IntervalSeconds or 0.0,
		SignalType    = SignalType or 'Heartbeat',
		PassDeltaTime = { true },
	});

	self._Janitor:Add(Handle, 'Stop', 'UpdatePulse');

	return self;
end

function StateMachine:StopUpdating(): (any)
	self._Janitor:Remove('UpdatePulse');

	return self;
end

function StateMachine:Destroy(): ()
	if self._Destroyed then return end

	self._Destroyed = true;
	self:StopUpdating();

	if self._CurrentState then
		local Definition = self._States[self._CurrentState];

		if Definition and Definition.OnExit then
			Blunderer.Try(Definition.OnExit, self.Context, 'Destroyed', nil);
		end

		self._CurrentState = nil;
	end

	self._Janitor:Destroy();
end

local StateMachineRaw = { };

function StateMachineRaw:Transition(TargetState: string, Payload: any?): ()
	local Target = self._Target or self;
	local PreviousName: string? = Target._CurrentState;

	if PreviousName then
		local PreviousDefinition = Target._States[PreviousName];

		if PreviousDefinition and PreviousDefinition.OnExit then
			PreviousDefinition.OnExit(Target.Context, TargetState, Payload);
		end
	end

	Target._CurrentState = TargetState;

	local NextDefinition = Target._States[TargetState];

	if NextDefinition and NextDefinition.OnEnter then
		NextDefinition.OnEnter(Target.Context, PreviousName, Payload);
	end

	Target.StateChanged.Raw:Fire(TargetState, PreviousName, Payload);
end

function StateMachineRaw:Update(DeltaTime: number): ()
	local Target = self._Target or self;
	local ActiveState: string? = Target._CurrentState;

	if not ActiveState then return end

	local Definition = Target._States[ActiveState];

	if Definition and Definition.OnUpdate then
		Definition.OnUpdate(Target.Context, DeltaTime);
	end
end

Nester.AttachClassIndex(StateMachine, {
	RawMethods = StateMachineRaw,
	ComputedProperties = {
		CurrentState = function(Target: any): (string?)
			return Target._CurrentState;
		end,
		StateNames = function(Target: any): ({ string })
			return Target:GetStateNames();
		end,
		IsTransitioning = function(Target: any): (boolean)
			return Target._Transitioning;
		end,
		Destroyed = function(Target: any): (boolean)
			return Target._Destroyed;
		end,
	},
});



return StateMachine;