--!strict

---> Action-based cross-platform input manager supporting keyboard, gamepad, mobile touch buttons, tap/hold detection, and rebinding.

local InputManager = { };



export type InputCode = (Enum.KeyCode | Enum.UserInputType);

export type ActionConfiguration = {
	Inputs:          { InputCode },
	CreateTouch:     boolean?,
	TouchTitle:      string?,
	TouchPosition:   UDim2?,
	HoldDuration:    number?,
	CooldownSeconds: number?,
	Priority:        number?,
};

export type ActionHandle = {
	Name:    string,
	Began:   any,
	Ended:   any,
	Tapped:  any,
	Held:    any,
	IsDown:  ((self: ActionHandle) -> (boolean)),
	Rebind:  ((self: ActionHandle, NewInputs: { InputCode }) -> ()),
	Destroy: ((self: ActionHandle) -> ()),
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Signal = Library.Module.Signal;
local Janitor = Library.Module.Janitor;
local Debouncer = Library.Module.Debouncer;
local Ensurer = Library.Module.Ensurer;
local Spawner = Library.Module.Spawner;
local Nester = Library.Module.Nester;
local Registry = Library.Module.Registry;

local ContextActionService = Services.ContextActionService;
local RunService = Services.RunService;

local BoundActions: { [string]: any } = { };



local function CountBoundActions(): (number)
	local Count: number = 0;

	for _ in BoundActions do
		Count += 1;
	end

	return Count;
end



local function RegisterContextAction(ActionRecord: any): ()
	local ContextName: string = `Action_{ActionRecord.Name}`;

	local function HandleInput(_ActionName: string, InputState: Enum.UserInputState, InputObject: InputObject): (Enum.ContextActionResult)
		if (InputState == Enum.UserInputState.Begin) then
			if (ActionRecord._CooldownSeconds > 0.0) and ActionRecord._Debouncer.Raw:Check('Trigger', ActionRecord._CooldownSeconds) then
				return Enum.ContextActionResult.Pass;
			end

			ActionRecord._IsDown = true;
			ActionRecord._PressTime = os.clock();
			ActionRecord._HoldTriggered = false;
			ActionRecord.Began:Fire(InputObject);

			if (ActionRecord._HoldDuration > 0.0) then
				local PressToken: number = (ActionRecord._PressToken + 1);
				ActionRecord._PressToken = PressToken;

				local HoldPromise = Spawner.Delay(ActionRecord._HoldDuration, function(): ()
					if ActionRecord._IsDown and (ActionRecord._PressToken == PressToken) then
						ActionRecord._HoldTriggered = true;
						ActionRecord.Held:Fire(InputObject);
					end
				end);

				ActionRecord._Janitor:Add(HoldPromise, 'Cancel', 'HoldTimer');
			end
		elseif (InputState == Enum.UserInputState.End) or (InputState == Enum.UserInputState.Cancel) then
			if not ActionRecord._IsDown then
				return Enum.ContextActionResult.Pass;
			end

			local HeldSeconds: number = (os.clock() - ActionRecord._PressTime);
			ActionRecord._IsDown = false;
			ActionRecord._PressToken += 1;
			ActionRecord._Janitor:Remove('HoldTimer');

			ActionRecord.Ended:Fire(InputObject, HeldSeconds);

			if (InputState == Enum.UserInputState.End) and not ActionRecord._HoldTriggered then
				ActionRecord.Tapped:Fire(InputObject, HeldSeconds);
			end
		end

		return Enum.ContextActionResult.Pass;
	end

	if ActionRecord._Priority then
		ContextActionService:BindActionAtPriority(
			ContextName,
			HandleInput,
			ActionRecord._CreateTouch,
			ActionRecord._Priority,
			table.unpack(ActionRecord._Inputs)
		);
	else
		ContextActionService:BindAction(
			ContextName,
			HandleInput,
			ActionRecord._CreateTouch,
			table.unpack(ActionRecord._Inputs)
		);
	end

	if ActionRecord._CreateTouch then
		if ActionRecord._TouchTitle then
			ContextActionService:SetTitle(ContextName, ActionRecord._TouchTitle);
		end

		if ActionRecord._TouchPosition then
			ContextActionService:SetPosition(ContextName, ActionRecord._TouchPosition);
		end
	end
end



function InputManager.BindAction(ActionName: string, Configuration: ActionConfiguration): (ActionHandle)
	Ensurer.Assert(RunService:IsClient(), 'InputManager.BindAction() may only be called on the client.');
	Ensurer.Rules({
		{ ActionName, 'string' },
		{ Configuration, 'table' },
		{ Configuration.Inputs, 'table' },
	});

	if BoundActions[ActionName] then
		BoundActions[ActionName]:Destroy();
	end

	local ActionJanitor = Janitor.New();
	local BeganSignal = Signal.New();
	local EndedSignal = Signal.New();
	local TappedSignal = Signal.New();
	local HeldSignal = Signal.New();

	ActionJanitor:Add(BeganSignal, 'Destroy');
	ActionJanitor:Add(EndedSignal, 'Destroy');
	ActionJanitor:Add(TappedSignal, 'Destroy');
	ActionJanitor:Add(HeldSignal, 'Destroy');

	local ActionRecord: any = {
		Name             = ActionName,
		Began            = BeganSignal,
		Ended            = EndedSignal,
		Tapped           = TappedSignal,
		Held             = HeldSignal,
		_Inputs          = table.clone(Configuration.Inputs),
		_CreateTouch     = (Configuration.CreateTouch == true),
		_TouchTitle      = Configuration.TouchTitle,
		_TouchPosition   = Configuration.TouchPosition,
		_HoldDuration    = Configuration.HoldDuration or 0.0,
		_CooldownSeconds = Configuration.CooldownSeconds or 0.0,
		_Priority        = Configuration.Priority,
		_Debouncer       = Debouncer.New(),
		_Janitor         = ActionJanitor,
		_IsDown          = false,
		_HoldTriggered   = false,
		_PressTime       = 0.0,
		_PressToken      = 0,
	};

	function ActionRecord:IsDown(): (boolean)
		return self._IsDown;
	end

	function ActionRecord:Rebind(NewInputs: { InputCode }): ()
		Ensurer.Rules({
			{ NewInputs, 'table' },
		});

		ContextActionService:UnbindAction(`Action_{ActionName}`);
		self._Inputs = table.clone(NewInputs);
		RegisterContextAction(self);
	end

	function ActionRecord:Destroy(): ()
		ContextActionService:UnbindAction(`Action_{ActionName}`);
		BoundActions[ActionName] = nil;
		ActionJanitor:Destroy();
	end

	RegisterContextAction(ActionRecord);
	BoundActions[ActionName] = ActionRecord;

	return ActionRecord;
end

function InputManager.GetAction(ActionName: string): (ActionHandle?)
	return BoundActions[ActionName];
end

function InputManager.UnbindAction(ActionName: string): ()
	local Record = BoundActions[ActionName];

	if Record then
		Record:Destroy();
	end
end

function InputManager.UnbindAll(): ()
	for _: string, Record in table.clone(BoundActions) do
		Record:Destroy();
	end
end

function InputManager.Actions(): ({ string })
	local Names: { string } = { };

	for ActionName: string in BoundActions do
		table.insert(Names, ActionName);
	end

	table.sort(Names);

	return Names;
end



Nester.AttachModuleProperties(InputManager, {
	ActionCount = CountBoundActions,
});

Registry.Register('InputManager', {
	Query = function(): ({ ActionCount: number, Actions: { string } })
		return {
			ActionCount = CountBoundActions(),
			Actions     = InputManager.Actions(),
		};
	end,
	Properties = {
		Count = CountBoundActions,
	},
});



return InputManager;