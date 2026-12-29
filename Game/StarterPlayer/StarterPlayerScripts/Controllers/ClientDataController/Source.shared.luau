--!strict

---> Constructor.Controller for reactive client player profile state backed by Replicator, Blink SetDataFromClient, and chainable WhenReady() Promiser.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Services = Library.Module.Services;
local Registry = Library.Module.Registry;
local Replicator = Library.Module.Replicator;
local Blink = Library.Module.Blink;
local Promiser = Library.Module.Promiser;
local Blunderer = Library.Module.Blunderer;
local Ensurer = Library.Module.Ensurer;
local Logger = Library.Module.Logger;

local Players = Services.Players;

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait();
local ActiveStore: any = nil;
local SetDataEndpoint: any = nil;
local IsReady: boolean = false;



local ClientDataController: any;

ClientDataController = Constructor.Controller({
	Name        = 'ClientDataController',
	Priority    = 100,
	AutoSignals = { 'StoreReady' },

	ComputedProperties = {
		Ready = function(_self: any): (boolean)
			return IsReady;
		end,
		Store = function(_self: any): (any?)
			return ActiveStore;
		end,
		Keys = function(_self: any): ({ string })
			return ActiveStore and ActiveStore.Keys or { };
		end,
	},

	RawMethods = {
		GetStore = function(): (any?)
			return ActiveStore;
		end,
		Get = function(DotPath: string?): (any)
			if not ActiveStore then
				return nil;
			end

			return ActiveStore.Raw:Get(DotPath);
		end,
	},

	Start = function(self: any): ()
		self._Scope:Spawn(function(): ()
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

		self._Scope:Track(Replicator.WaitForStoreAsynchronously(ChannelName, 20.0))
			:Then(function(LoadedStore: any): ()
				if not LoadedStore then return end

				ActiveStore = LoadedStore;
				IsReady = true;
				ClientDataController.StoreReady:Fire(LoadedStore);
			end)
			:Catch(function(ErrorReason: any): ()
				Logger.Warn(`Timed out waiting for replicated profile channel '{ChannelName}': {tostring(ErrorReason)}`, 'ClientDataController');
			end);
	end,

	Shutdown = function(_self: any): ()
		ActiveStore = nil;
		SetDataEndpoint = nil;
		IsReady = false;
	end,

	IsReady = function(): (boolean)
		return IsReady;
	end,

	WhenReady = function(): (any)
		if IsReady and ActiveStore then
			return Promiser.Raw.Resolve(ActiveStore);
		end

		if ClientDataController.StoreReady then
			return Promiser.FromEvent(ClientDataController.StoreReady);
		end

		return Promiser.Raw.Reject('[ClientDataController] Not initialized yet.');
	end,

	WaitForReady = function(): (any?)
		if IsReady then
			return ActiveStore;
		end

		if ClientDataController.StoreReady then
			ClientDataController.StoreReady:Wait();
		end

		return ActiveStore;
	end,

	GetStore = function(): (any?)
		return ActiveStore;
	end,

	Get = function(DotPath: string?): (any)
		if not ActiveStore then
			return nil;
		end

		return ActiveStore:Get(DotPath);
	end,

	OnChanged = function(DotPath: string, Callback: ((NewValue: any, OldValue: any) -> ())): (() -> ())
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
			ClientDataController.WhenReady():Then(function(Store: any): ()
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
	end,

	SetSetting = function(DotPath: string, NewValue: any): ()
		Ensurer.Rules({
			{ DotPath, 'string' },
		});

		if ActiveStore then
			ActiveStore:Set(DotPath, NewValue);
		end

		if SetDataEndpoint then
			SetDataEndpoint:FireServer({ DotPath }, { NewValue });
		end
	end,
});

Registry.Register('ClientDataController', {
	Query = function(): ({ Ready: boolean, Keys: { string } })
		return {
			Ready = IsReady,
			Keys  = ActiveStore and ActiveStore.Keys or { },
		};
	end,
	Properties = {
		Ready = function(): (boolean)
			return IsReady;
		end,
	},
});



return ClientDataController;
