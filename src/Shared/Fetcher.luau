--!strict

local Services = require((script.Parent :: Instance):FindFirstChild('Services') :: ModuleScript);



local CS: CollectionService = (Services.CS);
local RSS: ReplicatedStorage = (Services.RSS);

export type FetcherObject = {
	Root:          Instance,
	ModuleCache:   { [string?]: any },
	InstanceCache: { [string?]: Instance },
	Module:        ((self: FetcherObject, Keys: { [number?]: string }) -> ( ... any)),
	Descendant:    ((self: FetcherObject, Key: string, ClassFilter: string?) -> (Instance?)),
	Instance:      ((self: FetcherObject, Keys: { [number?]: string }, RootOverride: Instance?) -> ( ... Instance)),
	Tagged:        ((self: FetcherObject, TagName: string, Keys: { [number?]: string }) -> ( ... Instance)),
	GUI:           ((self: FetcherObject, Player: Player, Keys: { [number?]: string }) -> ( ... GuiObject)),
	ClearCache:    ((self: FetcherObject) -> ()),
};

local Fetcher: { [string?]: any } = { };
Fetcher.__index = Fetcher;



local function MatchesKey(CandidateName: string, Key: string): (boolean)
	return (
		(CandidateName == Key)
		or (CandidateName == `{Key} (modified)`)
		or (CandidateName == `{Key}!`)
		or (CandidateName == `{Key}#`)
	);
end

local function FindDescendantByKey(Root: Instance, Key: string, ClassFilter: string?): (Instance?)
	for _: number, Child: Instance in Root:GetDescendants() do
		if (ClassFilter and not Child:IsA(ClassFilter)) then continue end

		if MatchesKey(Child.Name, Key) then
			return Child;
		end
	end

	return nil;
end



function Fetcher.new(RootContainer: Instance?): (FetcherObject)
	local ResolvedRoot: Instance = RootContainer or (script.Parent :: Instance).Parent or RSS;
	local InstanceObject: { [string?]: any } = {
		Root          = ResolvedRoot,
		ModuleCache   = { },
		InstanceCache = { },
	};

	setmetatable(InstanceObject, Fetcher);

	return (InstanceObject :: any) :: FetcherObject;
end

function Fetcher:ClearCache(): ()
	table.clear(self.ModuleCache);
	table.clear(self.InstanceCache);
end

function Fetcher:Descendant(Key: string, ClassFilter: string?): (Instance?)
	local CacheKey: string = `{ClassFilter or 'Any'}:{Key}`;
	local Cached: Instance? = (self.InstanceCache[CacheKey]);

	if (Cached and (Cached.Parent ~= nil)) then
		return Cached;
	end

	local Found: Instance? = FindDescendantByKey(self.Root, Key, ClassFilter);

	if Found then
		self.InstanceCache[CacheKey] = Found;
	end

	return Found;
end

function Fetcher:Module(Keys: { [number?]: string }): ( ... any)
	local Requested: { [number?]: any } = { };

	for _: number, Key: string? in Keys do
		if not Key then continue end

		if (self.ModuleCache[Key] ~= nil) then
			table.insert(Requested, self.ModuleCache[Key]);

			continue;
		end

		local ModuleInstance: Instance? = self:Descendant(Key, 'ModuleScript');

		if not ModuleInstance then
			for _: number, TaggedObject: Instance in CS:GetTagged('LibraryModule') do
				if (TaggedObject:IsA('ModuleScript') and MatchesKey(TaggedObject.Name, Key)) then
					ModuleInstance = TaggedObject;

					break;
				end
			end
		end

		if (ModuleInstance and ModuleInstance:IsA('ModuleScript')) then
			local LoadedModule: any = require(ModuleInstance);
			self.ModuleCache[Key] = LoadedModule;

			table.insert(Requested, LoadedModule);
		else
			warn(`[Luau-Systems Fetcher] Unable to resolve module <{Key}> under {(self.Root):GetFullName()}.`);
		end
	end

	return table.unpack(Requested);
end

function Fetcher:Instance(Keys: { [number?]: string }, RootOverride: Instance?): ( ... Instance)
	local SearchRoot: Instance = RootOverride or (self.Root);
	local Requested: { [number?]: Instance } = { };

	for _: number, Key: string? in Keys do
		if not Key then continue end

		local Found: Instance? = FindDescendantByKey(SearchRoot, Key, nil);

		if Found then
			table.insert(Requested, Found);
		end
	end

	return table.unpack(Requested);
end

function Fetcher:Tagged(TagName: string, Keys: { [number?]: string }): ( ... Instance)
	local Requested: { [number?]: Instance } = { };
	local TaggedList: { [number?]: Instance } = CS:GetTagged(TagName);

	for _: number, Key: string? in Keys do
		if not Key then continue end

		for _: number, Object: Instance in TaggedList do
			if MatchesKey(Object.Name, Key) then
				table.insert(Requested, Object);

				break;
			end
		end
	end

	return table.unpack(Requested);
end

function Fetcher:GUI(Player: Player, Keys: { [number?]: string }): ( ... GuiObject)
	local PlayerGui: Instance? = Player:FindFirstChild('PlayerGui');
	local Requested: { [number?]: GuiObject } = { };

	if not PlayerGui then
		return table.unpack(Requested);
	end

	for _: number, Key: string? in Keys do
		if not Key then continue end

		for _: number, Object: Instance in PlayerGui:GetDescendants() do
			if (Object:IsA('GuiObject') and ((Object.Name) == Key)) then
				table.insert(Requested, Object);

				break;
			end
		end
	end

	return table.unpack(Requested);
end



return Fetcher :: {
	new: ((RootContainer: Instance?) -> (FetcherObject)),
};
