--!strict

---> Whitelist of client-modifiable player data fields and their allowed types/literal values for DataService validation.

local ClientModifiableData: { [string]: ClientFieldRule } = {
	Size                = 'UDim2',
	Position            = 'UDim2',
	ZIndex              = 'number',
	Opened              = 'boolean',
	Minimized           = 'boolean',
	['Manually Opened'] = 'boolean',
	['Manually Closed'] = 'boolean',
};



export type ClientFieldRule = (string | { any });



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;
local GameSettings = Library.Module.GameSettings;

local AllowedLanguages: { string } = {
	'English',
	'Spanish',
};



for CategoryName: string, SettingsGroup in GameSettings do
	if (typeof(SettingsGroup) ~= 'table') then continue end

	for SettingName: string in SettingsGroup do
		local Rule: ClientFieldRule = (SettingName == 'Language') and AllowedLanguages or 'boolean';

		ClientModifiableData[SettingName] = Rule;
		ClientModifiableData[`Settings.{CategoryName}.{SettingName}`] = Rule;
	end
end

Table.Freeze(ClientModifiableData);



return ClientModifiableData;