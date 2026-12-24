--!strict

---> Adapted from DebrisGobbler by verret001.
---> Modified by Ervum: fixed BinaryHeap module resolution, fixed ExpiryReferences cleanup key bug (ExpiryTime instead of Node), and enforced strict Luau typing.

---> Heap-backed replacement for Debris with cancellable lifetimes, multi-bucket frame draining, and idle Pulse shutdown.

local DebrisGobbler = {
	EarlyDestructionClearing = false,
	MaxFPS                   = 60,
	_PulseHandle             = nil :: any,
};



type HeapNode = {
	ExpiryTime: number,
	Count:      number,
	Instances:  { [Instance]: (boolean | RBXScriptConnection) },
};



local RS = game:GetService('ReplicatedStorage');
local Library = require(RS.Library);

local BinaryHeap = Library.Module.BinaryHeap;
local Ensurer = Library.Module.Ensurer;
local Pulse = Library.Module.Pulse;


local ExpiryReferences: { [number]: HeapNode } = { };
local InstanceReferences: { [Instance]: HeapNode } = { };

local DebrisHeap = BinaryHeap.New(function(First: number, Second: number): (boolean)
	return (First < Second);
end);



function DebrisGobbler:Stop(): ()
	if self._PulseHandle then
		self._PulseHandle:Stop();
		self._PulseHandle = nil;
	end
end

function DebrisGobbler:Init(): ()
	if self._PulseHandle and self._PulseHandle:IsRunning() then return end

	self._PulseHandle = Pulse.Start({
		Method = function(): ()
			if (DebrisHeap:Size() == 0) then
				self:Stop();

				return;
			end

			local ThresholdTime: number = (os.clock() + (1.0 / self.MaxFPS));
			local Node, NodeTime = DebrisHeap:Peek();

			while Node and NodeTime and (NodeTime <= ThresholdTime) do
				ExpiryReferences[NodeTime] = nil;
				DebrisHeap:Pop();

				for TargetInstance: Instance, EntryValue in table.clone(Node.Instances) do
					if self.EarlyDestructionClearing and (typeof(EntryValue) == 'RBXScriptConnection') then
						EntryValue:Disconnect();
					end

					TargetInstance:Destroy();
					Node.Instances[TargetInstance] = nil;
					InstanceReferences[TargetInstance] = nil;
				end

				Node, NodeTime = DebrisHeap:Peek();
			end

			if (DebrisHeap:Size() == 0) then
				self:Stop();
			end
		end,
		Await      = 0.0,
		SignalType = 'Heartbeat',
	});
end

function DebrisGobbler:AddItem(Item: Instance, LifetimeSeconds: number?): (number)
	Ensurer.Rules({
		{ Item, 'Instance' },
		{ LifetimeSeconds, 'number?' },
	});

	local MaxFPS: number = math.max(1, self.MaxFPS);
	local ExpiryTime: number = (math.ceil((os.clock() + (LifetimeSeconds or 7.0)) * MaxFPS) / MaxFPS);

	if InstanceReferences[Item] then
		local ExistingNode: HeapNode = InstanceReferences[Item];

		if (ExistingNode.ExpiryTime < ExpiryTime) then
			return ExistingNode.ExpiryTime;
		end

		self:RemoveItem(Item);
	end

	local Node: HeapNode? = ExpiryReferences[ExpiryTime];

	if (Node == nil) then
		local NewNode: HeapNode = {
			ExpiryTime = ExpiryTime,
			Count      = 0,
			Instances  = { },
		};

		ExpiryReferences[ExpiryTime] = NewNode;
		DebrisHeap:Insert(ExpiryTime, NewNode);
		Node = NewNode;
	end

	local ResolvedNode: HeapNode = Node :: HeapNode;

	if self.EarlyDestructionClearing then
		ResolvedNode.Instances[Item] = Item.Destroying:Connect(function(): ()
			self:RemoveItem(Item);
		end);
	else
		ResolvedNode.Instances[Item] = true;
	end

	InstanceReferences[Item] = ResolvedNode;
	ResolvedNode.Count += 1;

	self:Init();

	return ExpiryTime;
end

function DebrisGobbler:RemoveItem(Item: Instance): (boolean)
	Ensurer.Rules({
		{ Item, 'Instance' },
	});

	local Node: HeapNode? = InstanceReferences[Item];

	if Node then
		if self.EarlyDestructionClearing then
			local EntryValue = Node.Instances[Item];

			if (typeof(EntryValue) == 'RBXScriptConnection') then
				EntryValue:Disconnect();
			end
		end

		Node.Instances[Item] = nil;
		InstanceReferences[Item] = nil;
		Node.Count -= 1;

		if (Node.Count <= 0) then
			DebrisHeap:RemoveNode(Node);
			ExpiryReferences[Node.ExpiryTime] = nil;
		end

		if (DebrisHeap:Size() == 0) then
			self:Stop();
		end

		return true;
	end

	return false;
end



return DebrisGobbler;