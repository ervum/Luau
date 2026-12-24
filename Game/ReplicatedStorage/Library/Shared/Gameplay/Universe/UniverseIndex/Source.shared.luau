--!strict

---> Non-mutating index-keyed view over Universe (Zones, Worlds, Realms, and Songs keyed by numeric Index).

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local Universe = Library.Module.Universe;

local IndexedUniverse: { [string]: any } = {
	Zones  = { },
	Worlds = { },
	Realms = { },
	Songs  = { },
	Map    = Universe.Map,
};



for _: number, CategoryName: string in { 'Zones', 'Worlds', 'Realms', 'Songs' } do
	local SourceEntries = (Universe :: any)[CategoryName];

	if (typeof(SourceEntries) ~= 'table') then continue end

	for _: number, Entry in SourceEntries do
		if (typeof(Entry) == 'table') and (Entry.Index ~= nil) then
			IndexedUniverse[CategoryName][Entry.Index] = table.clone(Entry);
		end
	end
end

Table.Freeze(IndexedUniverse);



return IndexedUniverse;