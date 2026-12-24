--!strict

---> Adapted from BinaryHeap (paired with DebrisGobbler by verret001).
---> Modified by Ervum: converted to strict Luau typing and formatted to project conventions.

---> Indexed binary heap priority queue supporting O(log n) insert, pop, update, and arbitrary node removal.

local RS = game:GetService('ReplicatedStorage');
local Library = require(RS.Library);

local Ensurer = Library.Module.Ensurer;

export type ComparatorFunction = ((number, number) -> (boolean));

export type BinaryHeapObject = {
	Values:      { number },
	Nodes:       { any },
	Reverse:     { [any]: number },
	Comparator:  ComparatorFunction,
	Erase:       ((self: BinaryHeapObject, Position: number) -> ()),
	Swap:        ((self: BinaryHeapObject, FirstPos: number, SecondPos: number) -> ()),
	BubbleUp:    ((self: BinaryHeapObject, Position: number) -> ()),
	SinkDown:    ((self: BinaryHeapObject, Position: number) -> ()),
	Peek:        ((self: BinaryHeapObject) -> (any?, number?)),
	PeekValue:   ((self: BinaryHeapObject) -> (number?)),
	ValueByNode: ((self: BinaryHeapObject, Node: any) -> (number?)),
	Remove:      ((self: BinaryHeapObject, Position: number) -> (number?)),
	Pop:         ((self: BinaryHeapObject) -> (any?, number?)),
	Size:        ((self: BinaryHeapObject) -> (number)),
	RemoveNode:  ((self: BinaryHeapObject, Node: any) -> (number?, any?)),
	Insert:      ((self: BinaryHeapObject, Value: number, Node: any) -> ()),
	Update:      ((self: BinaryHeapObject, Node: any, NewValue: number) -> ()),
};

local BinaryHeap = { };
BinaryHeap.__index = BinaryHeap;



function BinaryHeap.New(LessThanComparator: ComparatorFunction): (BinaryHeapObject)
	Ensurer.Rules({
		{ LessThanComparator, 'function' },
	});

	local InstanceObject = {
		Values     = { },
		Nodes      = { },
		Reverse    = { },
		Comparator = LessThanComparator,
	};

	setmetatable(InstanceObject, BinaryHeap);

	return (InstanceObject :: any) :: BinaryHeapObject;
end

function BinaryHeap:Erase(Position: number): ()
	local Node = self.Nodes[Position];

	if (Node ~= nil) then
		self.Reverse[Node] = nil;
	end

	self.Nodes[Position] = nil;
	self.Values[Position] = nil;
end

function BinaryHeap:Swap(FirstPos: number, SecondPos: number): ()
	local NodeA = self.Nodes[FirstPos];
	local NodeB = self.Nodes[SecondPos];

	self.Reverse[NodeA] = SecondPos;
	self.Reverse[NodeB] = FirstPos;
	self.Nodes[FirstPos] = NodeB;
	self.Nodes[SecondPos] = NodeA;

	self.Values[FirstPos], self.Values[SecondPos] = self.Values[SecondPos], self.Values[FirstPos];
end

function BinaryHeap:BubbleUp(Position: number): ()
	local Values = self.Values;
	local Cursor: number = Position;

	while (Cursor > 1) do
		local ParentIndex: number = (Cursor // 2);

		if not self.Comparator(Values[Cursor], Values[ParentIndex]) then break end

		self:Swap(ParentIndex, Cursor);
		Cursor = ParentIndex;
	end
end

function BinaryHeap:SinkDown(Position: number): ()
	local Values = self.Values;
	local LastIndex: number = #Values;
	local Cursor: number = Position;
	local FirstChild: number = (2 * Cursor);

	while (FirstChild <= LastIndex) do
		local BestIndex: number = Cursor;

		if self.Comparator(Values[FirstChild], Values[BestIndex]) then
			BestIndex = FirstChild;
		end

		local SecondChild: number = (FirstChild + 1);

		if (SecondChild <= LastIndex) and self.Comparator(Values[SecondChild], Values[BestIndex]) then
			BestIndex = SecondChild;
		end

		if (BestIndex == Cursor) then break end

		self:Swap(Cursor, BestIndex);
		Cursor = BestIndex;
		FirstChild = (2 * Cursor);
	end
end

function BinaryHeap:Peek(): (any?, number?)
	return self.Nodes[1], self.Values[1];
end

function BinaryHeap:PeekValue(): (number?)
	return self.Values[1];
end

function BinaryHeap:ValueByNode(Node: any): (number?)
	local Pos: number? = self.Reverse[Node];

	return Pos and self.Values[Pos] or nil;
end

function BinaryHeap:Remove(Position: number): (number?)
	local LastIndex: number = #self.Values;

	if (Position < 1) or (Position > LastIndex) then
		return nil;
	end

	local RemovedValue: number = self.Values[Position];

	if (Position < LastIndex) then
		self:Swap(Position, LastIndex);
		self:Erase(LastIndex);
		self:BubbleUp(Position);
		self:SinkDown(Position);

		return RemovedValue;
	end

	self:Erase(LastIndex);

	return RemovedValue;
end

function BinaryHeap:Pop(): (any?, number?)
	if (self.Values[1] ~= nil) then
		local TopNode = self.Nodes[1];
		local TopValue: number? = self:Remove(1);

		return TopNode, TopValue;
	end

	return nil, nil;
end

function BinaryHeap:Size(): (number)
	return #self.Values;
end

function BinaryHeap:RemoveNode(Node: any): (number?, any?)
	local Position: number? = self.Reverse[Node];

	if (Position ~= nil) then
		return self:Remove(Position), Node;
	end

	return nil, nil;
end

function BinaryHeap:Insert(Value: number, Node: any): ()
	Ensurer.Rules({
		{ self.Reverse[Node], nil, '==', 'Node already exists in BinaryHeap.' },
		{ Value, 'number' },
	});

	local Position: number = (#self.Values + 1);
	self.Reverse[Node] = Position;
	self.Nodes[Position] = Node;
	self.Values[Position] = Value;

	self:BubbleUp(Position);
end

function BinaryHeap:Update(Node: any, NewValue: number): ()
	local Position: number? = self.Reverse[Node];

	Ensurer.Rules({
		{ Position, 'number', 'Type', 'Node does not exist in BinaryHeap.' },
		{ NewValue, 'number' },
	});

	local ResolvedPosition: number = Position :: number;
	Ensurer.Assert((ResolvedPosition >= 1) and (ResolvedPosition <= #self.Values), 'Heap position is out of bounds.');

	self.Values[ResolvedPosition] = NewValue;

	if (ResolvedPosition > 1) then
		self:BubbleUp(ResolvedPosition);
	end

	if (ResolvedPosition < #self.Values) then
		self:SinkDown(ResolvedPosition);
	end
end



return BinaryHeap;