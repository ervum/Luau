--!strict

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local SharedFolder: Instance = (UtilityFolder.Parent :: Instance):FindFirstChild('Shared') :: Instance;
local Services = require(SharedFolder:FindFirstChild('Services') :: ModuleScript);
local Fetcher = require(SharedFolder:FindFirstChild('Fetcher') :: ModuleScript);
local Blunder = require((script.Parent :: Instance):FindFirstChild('Blunderer') :: ModuleScript);



local RS: RunService = (Services.RS);

local DefaultFetcher = Fetcher.new(nil);



local function ResolveCommunicationObject(EventOrName: (string | Instance), SearchFetcher: any?): (Instance?)
	if (typeof(EventOrName) == 'Instance') then
		return EventOrName;
	end

	local Resolver: any = SearchFetcher or DefaultFetcher;
	local Direct: Instance? = Resolver:Descendant(EventOrName, nil);

	if Direct then
		return Direct;
	end

	return Resolver:Tagged('Boundary Communication', { EventOrName });
end

local function Call(ServerSide: boolean, EventOrName: (string | Instance), Arguments: { [number?]: any }?, TargetPlayer: Player?, SearchFetcher: any?): ( ... any)
	local BoundaryObject: Instance? = ResolveCommunicationObject(EventOrName, SearchFetcher);

	if not BoundaryObject then
		error(`[Luau-Systems Caller] Unable to locate communication object <{tostring(EventOrName)}>.`);
	end

	local UnpackedArgs: { [number?]: any } = Arguments or { };

	if BoundaryObject:IsA('RemoteEvent') then
		if ServerSide then
			if TargetPlayer then
				BoundaryObject:FireClient(TargetPlayer, table.unpack(UnpackedArgs, 1, #UnpackedArgs));
			else
				BoundaryObject:FireAllClients(table.unpack(UnpackedArgs, 1, #UnpackedArgs));
			end
		else
			BoundaryObject:FireServer(table.unpack(UnpackedArgs, 1, #UnpackedArgs));
		end

		return nil;
	elseif BoundaryObject:IsA('RemoteFunction') then
		if ServerSide then
			return BoundaryObject:InvokeClient(TargetPlayer :: Player, table.unpack(UnpackedArgs, 1, #UnpackedArgs));
		else
			return BoundaryObject:InvokeServer(table.unpack(UnpackedArgs, 1, #UnpackedArgs));
		end
	elseif BoundaryObject:IsA('BindableEvent') then
		BoundaryObject:Fire(table.unpack(UnpackedArgs, 1, #UnpackedArgs));

		return nil;
	elseif BoundaryObject:IsA('BindableFunction') then
		return BoundaryObject:Invoke(table.unpack(UnpackedArgs, 1, #UnpackedArgs));
	end

	error(`[Luau-Systems Caller] Unsupported communication instance class <{BoundaryObject.ClassName}>.`);
end



return function(EventOrName: (string | Instance), Arguments: { [number?]: any }?, TargetPlayer: Player?, SearchFetcher: any?): ( ... any)
	local ServerSide: boolean = RS:IsServer();

	return Blunder(Call, { ServerSide, EventOrName, Arguments, TargetPlayer, SearchFetcher });
end
