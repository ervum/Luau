--!strict

---> Constructor.Controller configuring overhead Player Information BillboardGuis with reactive Rank attribute updates.

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Constructor = Library.Module.Constructor;
local Observer = Library.Module.Observer;
local Janitor = Library.Module.Janitor;



local function BindOverheadInterface(TargetPlayer: Player, Character: Model): (() -> ())
	local CharacterJanitor = Janitor.New();
	local InformationBillboard = Character:WaitForChild('Player Information', 10.0);
	local HeadPart = Character:WaitForChild('Head', 10.0);

	if not InformationBillboard or not InformationBillboard:IsA('BillboardGui') or not HeadPart or not HeadPart:IsA('BasePart') then
		CharacterJanitor:Destroy();

		return function(): () end;
	end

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

	return function(): ()
		CharacterJanitor:Destroy();
	end;
end



local OverheadController = Constructor.Controller({
	Name     = 'OverheadController',
	Priority = 25,

	Start = function(self: any): ()
		self._Janitor:Add(Observer.ObserveCharacter(BindOverheadInterface), true);
	end,
});



return OverheadController;
