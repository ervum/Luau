--!strict

---> Unified logger routing messages to custom GUI log containers, print(), warn(), and optional custom sinks.

local Logger = { };

export type LogLevel = ('Print' | 'Warn');
export type PrintSink = ((Message: string, Level: LogLevel, Icon: string?) -> ());

local LogContainers: { GuiObject } = { };
local CustomPrintSink: PrintSink? = nil;
local ConsoleEnabled: boolean = true;



local function WriteToContainers(FormattedText: string, Level: LogLevel, Icon: string?): ()
	for Index: number = #LogContainers, 1, -1 do
		local LogsContainer = LogContainers[Index];

		if not LogsContainer or not LogsContainer.Parent then
			table.remove(LogContainers, Index);

			continue;
		end

		local Template = LogsContainer:FindFirstChild('Template');

		if Template and Template:IsA('GuiObject') then
			local NewLog = Template:Clone();
			local VisibleIndex: number = math.max(0, (#LogsContainer:GetChildren() - 2));

			NewLog.Visible = true;
			NewLog.Position = UDim2.fromScale(0.5, (0.01 + (0.08 * VisibleIndex)));
			NewLog:SetAttribute('LogLevel', Level);

			if NewLog:IsA('TextLabel') or NewLog:IsA('TextButton') or NewLog:IsA('TextBox') then
				NewLog.Text = FormattedText;
			end

			if Icon then
				local IconObject = NewLog:FindFirstChild('Icon');

				if IconObject and IconObject:IsA('ImageLabel') then
					IconObject.Image = Icon;
				end
			end

			NewLog.Parent = LogsContainer;
		end
	end
end

local function DispatchLog(Text: string, Icon: string?, Level: LogLevel?): ()
	local ResolvedLevel: LogLevel = Level or 'Print';
	local Prefix: string = Icon and `[{Icon}] ` or '';
	local FormattedText: string = `{Prefix}{Text}`;

	if CustomPrintSink then
		CustomPrintSink(Text, ResolvedLevel, Icon);
	end

	WriteToContainers(FormattedText, ResolvedLevel, Icon);

	if ConsoleEnabled then
		if (ResolvedLevel == 'Warn') then
			warn(FormattedText);
		else
			print(FormattedText);
		end
	end
end



function Logger.RegisterContainer(Container: GuiObject): ()
	table.insert(LogContainers, Container);
end

function Logger.SetSink(Sink: PrintSink?): ()
	CustomPrintSink = Sink;
end

function Logger.SetConsoleEnabled(Enabled: boolean): ()
	ConsoleEnabled = Enabled;
end

function Logger.Log(Text: string, Icon: string?, Level: LogLevel?): ()
	DispatchLog(Text, Icon, Level);
end

function Logger.Print(Text: string, Icon: string?): ()
	DispatchLog(Text, Icon, 'Print');
end

function Logger.Warn(Text: string, Icon: string?): ()
	DispatchLog(Text, Icon, 'Warn');
end



setmetatable(Logger, {
	__call = function(_: any, Text: string, Icon: string?, Level: LogLevel?): ()
		DispatchLog(Text, Icon, Level);
	end,
});



return Logger;