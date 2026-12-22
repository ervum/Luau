--!strict

export type ConnectionLike = {
	Connected:  boolean,
	Disconnect: ((self: ConnectionLike) -> ()),
};

export type Cleanable = (
	Instance
	| RBXScriptConnection
	| thread
	| (( ... any) -> ( ... any))
	| { [string?]: any }
);

export type SignalType<T ... > = {
	Connect:       ((self: SignalType<T ... >, Callback: ((T ... ) -> ())) -> (ConnectionLike)),
	Once:          ((self: SignalType<T ... >, Callback: ((T ... ) -> ())) -> (ConnectionLike)),
	Wait:          ((self: SignalType<T ... >) -> (T ... )),
	Fire:          ((self: SignalType<T ... >, T ... ) -> ()),
	DisconnectAll: ((self: SignalType<T ... >) -> ()),
	Destroy:       ((self: SignalType<T ... >) -> ()),
};

export type PromiseState = 'Started' | 'Resolved' | 'Rejected' | 'Cancelled';

export type SerializedPayload = {
	__Type__:  string,
	__Value__: any,
};

export type WindowDefaults = {
	Position:    UDim2,
	Size:        UDim2,
	AspectRatio: number?,
};

export type WindowConfig = {
	Draggable:          boolean?,
	Resizable:          boolean?,
	DoubleClickRestore: boolean?,
	ParallaxBackground: boolean?,
	ProximityPeek:      boolean?,
	MinSize:            Vector2?,
	MaxSize:            Vector2?,
	PeekOffsetPixels:   number?,
	OpenDragThreshold:  number?,
};

export type ObbyConfig = {
	Seed:               number?,
	StageCount:         number?,
	PlatformsPerStage:  number?,
	OriginCFrame:       CFrame?,
	StepDistanceMin:    number?,
	StepDistanceMax:    number?,
	StepElevationMin:   number?,
	StepElevationMax:   number?,
	DropSkipClearanceY: number?,
	MaxStageRetries:    number?,
	PlatformSize:       Vector3?,
	ParentFolder:       Instance?,
	ResetCooldown:      number?,
};

export type TerrainConfig = {
	Seed:        number?,
	Width:       number?,
	Length:      number?,
	CellSize:    number?,
	Scale:       number?,
	Amplitude:   number?,
	Octaves:     number?,
	Persistence: number?,
	Lacunarity:  number?,
	BaseHeight:  number?,
	BatchSize:   number?,
	Origin:      Vector3?,
	ParentModel: Instance?,
};

export type BenchmarkResult = {
	Name:           string,
	Iterations:     number,
	TotalSeconds:   number,
	AverageSeconds: number,
	MinSeconds:     number,
	MaxSeconds:     number,
};

export type VersionEntry = {
	Version:     string,
	CreatedTime: number,
	Deleted:     boolean,
};



return { } :: { [string?]: any };
