--!strict

export type PrintSink = ((Message: string, Icon: string?) -> ());

local UtilityFolder: Instance = (script.Parent :: Instance).Parent :: Instance;
local FunctionsFolder: Instance = UtilityFolder:FindFirstChild('Functions') :: Instance;
local Blunder = require(FunctionsFolder:FindFirstChild('Blunderer') :: ModuleScript);



local LogContainers: { [number?]: GuiObject } = { };
local CustomPrintSink: PrintSink? = nil;

local PrinterModule: { [string?]: any } = { };



local function WriteLog(Text: string, Icon: string?): ()
	if CustomPrintSink then
		CustomPrintSink(Text, Icon);
	end

	for i: number = #LogContainers, 1, -1 do
		local LogsContainer: GuiObject? = (LogContainers[i]);

		if (not LogsContainer or not (LogsContainer.Parent)) then
			table.remove(LogContainers, i);

			continue;
		end

		local Template: Instance? = LogsContainer:FindFirstChild('Template');

		if (Template and Template:IsA('GuiObject')) then
			local NewLog: GuiObject = Template:Clone();
			local VisibleIndex: number = math.max(0, (#LogsContainer:GetChildren() - 2));

			NewLog.Visible = true;
			NewLog.Position = UDim2.fromScale(0.5, (0.01 + (0.08 * VisibleIndex)));
			(NewLog :: any).Text = Text;

			if (Icon and ((NewLog :: any).Icon ~= nil)) then
				(NewLog :: any).Icon = Icon;
			end

			NewLog.Parent = LogsContainer;
		end
	end

	if ((#LogContainers == 0) and not CustomPrintSink) then
		print(`[Luau-Systems Printer]{Icon and ` [{Icon}]` or ''} {Text}`);
	end
end



function PrinterModule.RegisterContainer(Container: GuiObject): ()
	table.insert(LogContainers, Container);
end

function PrinterModule.SetSink(Sink: PrintSink?): ()
	CustomPrintSink = Sink;
end

function PrinterModule.Log(Text: string, Icon: string?): ()
	Blunder(WriteLog, { Text, Icon });
end



setmetatable(PrinterModule, {
	__call = function(_: any, Text: string, Icon: string?): ()
		Blunder(WriteLog, { Text, Icon });
	end,
});



return PrinterModule :: typeof(PrinterModule);
