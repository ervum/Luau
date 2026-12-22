--!strict

---> Adapted from DebrisGobbler by verret001.
---> Modified by Ervum: fixed BinaryHeap module resolution, fixed ExpiryReferences cleanup key bug (ExpiryTime instead of Node), and enforced strict Luau typing.

local RootFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = RootFolder:FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local BinaryHeap = require((script.Parent :: Instance):FindFirstChild('BinaryHeap') :: ModuleScript);



local RS: RunService = (Services.RS);

type HeapNode = {
	ExpiryTime: number,
	Count:      number,
	Instances:  { [Instance]: (boolean | RBXScriptConnection) },
};

local ExpiryReferences: { [number?]: HeapNode } = { };
local InstanceReferences: { [Instance]: HeapNode } = { };

local DebrisHeap = BinaryHeap.new(function(First: number, Second: number): (boolean)
	return (First < Second);
end);

local DebrisGobbler: { [string?]: any } = {
	EARLY_DESTRUCTION_CLEARING = false,
	MAX_FPS                    = 60,
	Connection                 = nil,
};



function DebrisGobbler:Init(): ()
	if (self.Connection) then
		(self.Connection :: RBXScriptConnection):Disconnect();
	end

	self.Connection = RS.Heartbeat:Connect(function(): ()
		local Node: HeapNode? = nil;
		local NodeTime: number? = nil;
		Node, NodeTime = DebrisHeap:peek();

		local ThresholdTime: number = (os.clock() + (1.0 / (self.MAX_FPS)));

		if (Node and NodeTime and (NodeTime < ThresholdTime)) then
			ExpiryReferences[NodeTime] = nil;
			DebrisHeap:pop();

			for TargetInstance: Instance, EntryValue: (boolean | RBXScriptConnection) in pairs(table.clone(Node.Instances)) do
				if ((self.EARLY_DESTRUCTION_CLEARING) and (typeof(EntryValue) == 'RBXScriptConnection')) then
					EntryValue:Disconnect();
				end

				TargetInstance:Destroy();
				Node.Instances[TargetInstance] = nil;
				InstanceReferences[TargetInstance] = nil;
			end
		end
	end);
end

function DebrisGobbler:AddItem(Item: Instance, LifetimeSeconds: number?): (number)
	assert((typeof(Item) == 'Instance'), 'Invalid argument #1, expected type Instance');
	assert(((typeof(LifetimeSeconds) == 'number') or (LifetimeSeconds == nil)), 'Invalid argument #2, expected type number?');

	if (not (self.Connection) or not ((self.Connection :: RBXScriptConnection).Connected)) then
		self:Init();
	end

	local MaxFPS: number = (self.MAX_FPS);
	local ExpiryTime: number = (math.ceil((os.clock() + (LifetimeSeconds or 7.0)) * MaxFPS) / MaxFPS);

	if InstanceReferences[Item] then
		local ExistingNode: HeapNode = InstanceReferences[Item];

		if ((ExistingNode.ExpiryTime) < ExpiryTime) then
			return (ExistingNode.ExpiryTime);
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
		DebrisHeap:insert(ExpiryTime, NewNode);
		Node = NewNode;
	end

	local ResolvedNode: HeapNode = Node :: HeapNode;

	if (self.EARLY_DESTRUCTION_CLEARING) then
		ResolvedNode.Instances[Item] = Item.Destroying:Connect(function(): ()
			self:RemoveItem(Item);
		end);
	else
		ResolvedNode.Instances[Item] = true;
	end

	InstanceReferences[Item] = ResolvedNode;
	ResolvedNode.Count += 1;

	return ExpiryTime;
end

function DebrisGobbler:RemoveItem(Item: Instance): (boolean)
	assert((typeof(Item) == 'Instance'), 'Invalid argument #1, expected type Instance');

	local Node: HeapNode? = InstanceReferences[Item];

	if Node then
		if (self.EARLY_DESTRUCTION_CLEARING) then
			local EntryValue: (boolean | RBXScriptConnection)? = Node.Instances[Item];

			if (typeof(EntryValue) == 'RBXScriptConnection') then
				EntryValue:Disconnect();
			end
		end

		Node.Instances[Item] = nil;
		InstanceReferences[Item] = nil;
		Node.Count -= 1;

		if ((Node.Count) <= 0) then
			DebrisHeap:removeNode(Node);
			ExpiryReferences[Node.ExpiryTime] = nil;
		end

		return true;
	end

	return false;
end



return DebrisGobbler;
