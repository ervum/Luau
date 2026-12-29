--!strict

---> Captures default PopUp window geometry and initial state flags for PlayerDefaults.

local Interface: { [string]: InterfaceWindowEntry } = { };



export type WindowStateEntry = {
	Opened:            boolean,
	Minimized:         boolean,
	['Manually Opened']: boolean,
	['Manually Closed']: boolean,
};

export type InterfaceWindowEntry = {
	Position: UDim2,
	Size:     UDim2,
	ZIndex:   number,
	State:    WindowStateEntry,
};



local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage.Library);

local Table = Library.Module.Table;

local AssetFolder = ReplicatedStorage:FindFirstChild('Folder');
local GUIFolder = ReplicatedStorage.Library:FindFirstChild('GUI')
	or (AssetFolder and AssetFolder:FindFirstChild('GUI'))
	or ReplicatedStorage:FindFirstChild('GUI');
local PopUpsFolder = GUIFolder
	and GUIFolder:FindFirstChild('PopUps') or nil;



if PopUpsFolder then
	for _: number, PopUp in PopUpsFolder:GetChildren() do
		if not PopUp:IsA('GuiObject') then continue end

		Interface[PopUp.Name] = {
			Position = PopUp.Position,
			Size     = PopUp.Size,
			ZIndex   = PopUp.ZIndex,
			State    = {
				Opened              = false,
				Minimized           = false,
				['Manually Opened'] = false,
				['Manually Closed'] = false,
			},
		};
	end
end

Table.Freeze(Interface);



return Interface;