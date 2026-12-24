--!strict

---> Client-side reactive player profile store backed by Replicator and Blink SetDataFromClient.

local ClientDataController = {
	Name       = 'ClientDataController',
	Priority   = 100,
	StoreReady = nil :: any,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Services = Library.Module.Services;
local Replicator = Library.Module.Replicator;
local Blink = Library.Module.Blink;
local Signal = Library.Module.Signal;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local Players = Services.Players;

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ActiveStore: any = nil;
local SetDataEndpoint: any = nil;
local IsReady: boolean = false;



function ClientDataController.Initialize(): ()
	ClientDataController.StoreReady = Signal.New();
end

function ClientDataController.Start(): ()
	task.spawn(function(): ()
		local EndpointSuccess: boolean, Endpoint: any = Blunderer.Try(function(): (any)
			return Blink.Define({
				Name   = 'SetDataFromClient',
				Schema = { 'Table', 'Table' },
			});
		end);

		if EndpointSuccess then
			SetDataEndpoint = Endpoint;
		end
	end);

	local ChannelName: string = `PlayerProfile_{LocalPlayer.UserId}`;
	local LoadedStore = Replicator.WaitForStore(ChannelName, 20.0);

	if not LoadedStore then
		Logger.Warn(`Timed out waiting for replicated profile channel '{ChannelName}'.`, 'ClientDataController');

		return;
	end

	ActiveStore = LoadedStore;
	IsReady = true;
	ClientDataController.StoreReady:Fire(LoadedStore);
end

function ClientDataController.IsReady(): (boolean)
	return IsReady;
end

function ClientDataController.WaitForReady(): (any?)
	if IsReady then
		return ActiveStore;
	end

	if ClientDataController.StoreReady then
		ClientDataController.StoreReady:Wait();
	end

	return ActiveStore;
end

function ClientDataController.GetStore(): (any?)
	return ActiveStore;
end

function ClientDataController.Get(DotPath: string?): (any)
	if not ActiveStore then
		return nil;
	end

	return ActiveStore:Get(DotPath);
end

function ClientDataController.OnChanged(DotPath: string, Callback: ((NewValue: any, OldValue: any) -> ())): (() -> ())
	Ensurer.Rules({
		{ DotPath, 'string' },
		{ Callback, 'function' },
	});

	local Disconnected: boolean = false;
	local StoreConnection: any = nil;

	local function BindToStore(Store: any): ()
		if Disconnected then return end

		StoreConnection = Store:OnChanged(DotPath, Callback);
		Blunderer.Try(Callback, Store:Get(DotPath), nil);
	end

	if ActiveStore then
		BindToStore(ActiveStore);
	else
		task.spawn(function(): ()
			local Store = ClientDataController.WaitForReady();

			if Store then
				BindToStore(Store);
			end
		end);
	end

	return function(): ()
		Disconnected = true;

		if StoreConnection and StoreConnection.Connected then
			StoreConnection:Disconnect();
		end
	end;
end

function ClientDataController.SetSetting(DotPath: string, NewValue: any): ()
	Ensurer.Rules({
		{ DotPath, 'string' },
	});

	if ActiveStore then
		ActiveStore:Set(DotPath, NewValue);
	end

	if SetDataEndpoint then
		SetDataEndpoint:FireServer({ DotPath }, { NewValue });
	end
end



return ClientDataController;