--!strict

---> Adapted from BinaryHeap (paired with DebrisGobbler by verret001).
---> Modified by Ervum: converted to strict Luau typing and formatted to project conventions.

export type ComparatorFunction = ((number, number) -> (boolean));

export type BinaryHeapObject = {
	values:       { [number?]: number },
	nodes:        { [number?]: any },
	reverse:      { [any]: number },
	lt:           ComparatorFunction,
	erase:        ((self: BinaryHeapObject, Position: number) -> ()),
	swap:         ((self: BinaryHeapObject, FirstPos: number, SecondPos: number) -> ()),
	bubbleUp:     ((self: BinaryHeapObject, Position: number) -> ()),
	sinkDown:     ((self: BinaryHeapObject, Position: number) -> ()),
	peek:         ((self: BinaryHeapObject) -> (any?, number?)),
	peekValue:    ((self: BinaryHeapObject) -> (number?)),
	valueByNode:  ((self: BinaryHeapObject, Node: any) -> (number?)),
	remove:       ((self: BinaryHeapObject, Position: number) -> (number?)),
	pop:          ((self: BinaryHeapObject) -> (any?, number?)),
	size:         ((self: BinaryHeapObject) -> (number)),
	removeNode:   ((self: BinaryHeapObject, Node: any) -> (number?, any?)),
	insert:       ((self: BinaryHeapObject, Value: number, Node: any) -> ()),
	update:       ((self: BinaryHeapObject, Node: any, NewValue: number) -> ()),
};

local BinaryHeap: { [string?]: any } = { };
BinaryHeap.__index = BinaryHeap;



function BinaryHeap.new(LessThanComparator: ComparatorFunction): (BinaryHeapObject)
	local InstanceObject: { [string?]: any } = {
		values  = { },
		lt      = LessThanComparator,
		nodes   = { },
		reverse = { },
	};

	setmetatable(InstanceObject, BinaryHeap);

	return (InstanceObject :: any) :: BinaryHeapObject;
end

function BinaryHeap:erase(Position: number): ()
	local Node: any = (self.nodes[Position]);

	if (Node ~= nil) then
		self.reverse[Node] = nil;
	end

	self.nodes[Position] = nil;
	self.values[Position] = nil;
end

function BinaryHeap:swap(FirstPos: number, SecondPos: number): ()
	local NodeA: any = (self.nodes[FirstPos]);
	local NodeB: any = (self.nodes[SecondPos]);

	self.reverse[NodeA] = SecondPos;
	self.reverse[NodeB] = FirstPos;
	self.nodes[FirstPos] = NodeB;
	self.nodes[SecondPos] = NodeA;

	self.values[FirstPos], self.values[SecondPos] = (self.values[SecondPos]), (self.values[FirstPos]);
end

function BinaryHeap:bubbleUp(Position: number): ()
	local Values: { [number?]: number } = (self.values);
	local Cursor: number = Position;

	while (Cursor > 1) do
		local ParentIndex: number = math.floor(Cursor / 2);

		if not (self.lt)(Values[Cursor], Values[ParentIndex]) then break end

		self:swap(ParentIndex, Cursor);
		Cursor = ParentIndex;
	end
end

function BinaryHeap:sinkDown(Position: number): ()
	local Values: { [number?]: number } = (self.values);
	local LastIndex: number = #Values;
	local Cursor: number = Position;

	while true do
		local MinIndex: number = Cursor;
		local FirstChild: number = (2 * Cursor);

		for Candidate: number = FirstChild, (FirstChild + 1) do
			if ((Candidate <= LastIndex) and (self.lt)(Values[Candidate], Values[MinIndex])) then
				MinIndex = Candidate;
			end
		end

		if (MinIndex == Cursor) then break end

		self:swap(Cursor, MinIndex);
		Cursor = MinIndex;
	end
end

function BinaryHeap:peek(): (any?, number?)
	return (self.nodes[1]), (self.values[1]);
end

function BinaryHeap:peekValue(): (number?)
	return (self.values[1]);
end

function BinaryHeap:valueByNode(Node: any): (number?)
	local Pos: number? = (self.reverse[Node]);

	return Pos and (self.values[Pos]) or nil;
end

function BinaryHeap:remove(Position: number): (number?)
	local LastIndex: number = #(self.values);

	if ((Position < 1) or (Position > LastIndex)) then
		return nil;
	end

	if (Position < LastIndex) then
		local RemovedValue: number = (self.values[Position]);
		self:swap(Position, LastIndex);
		self:erase(LastIndex);
		self:bubbleUp(Position);
		self:sinkDown(Position);

		return RemovedValue;
	end

	local RemovedValue: number = (self.values[Position]);
	self:erase(LastIndex);

	return RemovedValue;
end

function BinaryHeap:pop(): (any?, number?)
	if (self.values[1] ~= nil) then
		local TopNode: any = (self.nodes[1]);
		local TopValue: number? = self:remove(1);

		return TopNode, TopValue;
	end

	return nil, nil;
end

function BinaryHeap:size(): (number)
	return #(self.values);
end

function BinaryHeap:removeNode(Node: any): (number?, any?)
	local Position: number? = (self.reverse[Node]);

	if (Position ~= nil) then
		return self:remove(Position), Node;
	end

	return nil, nil;
end

function BinaryHeap:insert(Value: number, Node: any): ()
	assert((self.reverse[Node] == nil), 'Node already exists');
	assert((Value ~= nil), 'Inserted value is nil');

	local Position: number = (#(self.values) + 1);
	self.reverse[Node] = Position;
	self.nodes[Position] = Node;
	self.values[Position] = Value;

	self:bubbleUp(Position);
end

function BinaryHeap:update(Node: any, NewValue: number): ()
	local Position: number? = (self.reverse[Node]);
	assert((Position ~= nil and Position >= 1 and Position <= #(self.values)), 'Position is invalid');
	assert((NewValue ~= nil), 'Updated value is nil');

	local ResolvedPosition: number = Position :: number;
	self.values[ResolvedPosition] = NewValue;

	if (ResolvedPosition > 1) then
		self:bubbleUp(ResolvedPosition);
	end

	if (ResolvedPosition < #(self.values)) then
		self:sinkDown(ResolvedPosition);
	end
end



return BinaryHeap :: {
	new: ((LessThanComparator: ComparatorFunction) -> (BinaryHeapObject)),
};
