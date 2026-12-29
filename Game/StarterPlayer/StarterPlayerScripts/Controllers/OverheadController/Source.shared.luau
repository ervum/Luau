--!strict

---> Constructor.Controller configuring overhead Player Information BillboardGuis with reactive Rank attribute updates.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Registry = Library.Module.Registry;
local Observer = Library.Module.Observer;

local TrackedCharacterCount: number = 0;



local function BindOverheadInterface(ControllerJanitor: any, TargetPlayer: Player, Character: Model): (() -> ())
	local CharacterJanitor = ControllerJanitor:CreateChild();
	local InformationBillboard = Character:WaitForChild('Player Information', 10.0);
	local HeadPart = Character:WaitForChild('Head', 10.0);

	if not InformationBillboard or not InformationBillboard:IsA('BillboardGui') or not HeadPart or not HeadPart:IsA('BasePart') then
		CharacterJanitor:Destroy();

		return function(): () end;
	end

	TrackedCharacterCount += 1;
	InformationBillboard.Adornee = HeadPart;

	local DisplayNameLabel = InformationBillboard:FindFirstChild('DisplayName');
	local DisplayStrengthLabel = InformationBillboard:FindFirstChild('DisplayStrength');

	if DisplayNameLabel and DisplayNameLabel:IsA('TextLabel') then
		DisplayNameLabel.Text = TargetPlayer.DisplayName;
	end

	local function UpdateRankLabel(RankValue: any): ()
		if DisplayStrengthLabel and DisplayStrengthLabel:IsA('TextLabel') then
			local ResolvedRank: any = (RankValue ~= nil) and RankValue or 0;
			DisplayStrengthLabel.Text = `Rank {tostring(ResolvedRank)}`;
		end
	end

	CharacterJanitor:Add(Observer.ObserveAttribute(TargetPlayer, 'Rank', function(NewRank: any): ()
		if (NewRank ~= nil) then
			UpdateRankLabel(NewRank);
		end
	end), true);

	local Released: boolean = false;

	return function(): ()
		if not Released then
			Released = true;
			TrackedCharacterCount = math.max(0, (TrackedCharacterCount - 1));
		end

		CharacterJanitor:Destroy();
	end;
end



local OverheadController = Constructor.Controller({
	Name     = 'OverheadController',
	Priority = 25,

	ComputedProperties = {
		TrackedCount = function(_self: any): (number)
			return TrackedCharacterCount;
		end,
	},

	Start = function(self: any): ()
		local ControllerJanitor = self._Janitor;

		ControllerJanitor:Add(Observer.ObserveCharacter(function(TargetPlayer: Player, Character: Model): (() -> ())
			return BindOverheadInterface(ControllerJanitor, TargetPlayer, Character);
		end), true);
	end,

	Shutdown = function(_self: any): ()
		TrackedCharacterCount = 0;
	end,
});

Registry.Register('OverheadController', {
	Query = function(): ({ TrackedCount: number })
		return {
			TrackedCount = TrackedCharacterCount,
		};
	end,
	Properties = {
		Count = function(): (number)
			return TrackedCharacterCount;
		end,
	},
});



return OverheadController;
