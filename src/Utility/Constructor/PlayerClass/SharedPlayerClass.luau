--!strict

export type SharedPlayerOptions = {
	Languages: { [string?]: { [string?]: string } }?,
};



return function(Options: SharedPlayerOptions?): ({ [number?]: { [string?]: (( ... any) -> ( ... any)) } })
	local Languages: { [string?]: { [string?]: string } } = Options and (Options.Languages) or { };

	return {
		{ },
		{
			Teleport = function(self: any, Coordinates: Vector3): ()
				self:SetPlayer();

				local HRP: Instance? = (self.Character) and (self.Character):FindFirstChild('HumanoidRootPart') or nil;

				if (HRP and HRP:IsA('BasePart')) then
					HRP.CFrame = CFrame.new(Coordinates);
				end
			end,

			Kill = function(self: any): ()
				self:SetPlayer();

				local HumanoidInstance: Instance? = (self.Character) and (self.Character):FindFirstChildOfClass('Humanoid') or nil;

				if HumanoidInstance then
					HumanoidInstance.Health = 0.0;
				end
			end,

			GetMessage = function(self: any, MessageName: string): (string?)
				local LanguageName: string = self:GetData({ 'Settings.Audiovisual.Language' }, { true }) or 'English';
				local LanguageTable: { [string?]: string }? = (Languages[LanguageName]);

				return LanguageTable and (LanguageTable[MessageName]) or nil;
			end,
		},
		{ },
	};
end
