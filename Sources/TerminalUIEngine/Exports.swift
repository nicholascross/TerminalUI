// This facade preserves existing imports and qualified source names.
// Nominal types are owned by their implementation modules; see Documentation/Architecture.md.
public import TerminalUICore
public import TerminalUIInput
public import TerminalUIRendering
public import TerminalUIRuntime

// TerminalUICore
public typealias Alignment = TerminalUICore.Alignment
public typealias BarChartEntry = TerminalUICore.BarChartEntry
public typealias BarArrangement = TerminalUICore.BarArrangement
public typealias BarPlot = TerminalUICore.BarPlot
public typealias BarSeries = TerminalUICore.BarSeries
public typealias ChartAxis = TerminalUICore.ChartAxis
public typealias ChartContent = TerminalUICore.ChartContent
public typealias ChartContentBuilder = TerminalUICore.ChartContentBuilder
public typealias ChartLegend = TerminalUICore.ChartLegend
public typealias ChartNumber = TerminalUICore.ChartNumber
public typealias ChartPlottable = TerminalUICore.ChartPlottable
public typealias ChartTicks = TerminalUICore.ChartTicks
public typealias ChartValue = TerminalUICore.ChartValue
public typealias LinePlot = TerminalUICore.LinePlot
public typealias LineSeries = TerminalUICore.LineSeries
public typealias Rule = TerminalUICore.Rule
public typealias ChartSeriesBuilder<Series> = TerminalUICore.ChartSeriesBuilder<Series>
public typealias BorderCharacters = TerminalUICore.BorderCharacters
public typealias Canvas = TerminalUICore.Canvas
public typealias Cell = TerminalUICore.Cell
public typealias CellGrid = TerminalUICore.CellGrid
public typealias CellWidth = TerminalUICore.CellWidth
public typealias ColorCapability = TerminalUICore.ColorCapability
public typealias Element = TerminalUICore.Element
public typealias ImagePreviewAspectRatio = TerminalUICore.ImagePreviewAspectRatio
public typealias ImagePreviewMode = TerminalUICore.ImagePreviewMode
public typealias Insets = TerminalUICore.Insets
public typealias KeyEvent = TerminalUICore.KeyEvent
public typealias LayoutSize = TerminalUICore.LayoutSize
public typealias LayoutProposal = TerminalUICore.LayoutProposal
public typealias LayoutPreference = TerminalUICore.LayoutPreference
public typealias LayoutSubview = TerminalUICore.LayoutSubview
public typealias LayoutPlacement = TerminalUICore.LayoutPlacement
public typealias ElementLayout = TerminalUICore.ElementLayout
public typealias ListRow = TerminalUICore.ListRow
public typealias MenuItem = TerminalUICore.MenuItem
public typealias MouseEvent = TerminalUICore.MouseEvent
public typealias PanelResizeEdge = TerminalUICore.PanelResizeEdge
public typealias StyleOverride = TerminalUICore.StyleOverride
public typealias Tab = TerminalUICore.Tab
public typealias TableColumn = TerminalUICore.TableColumn
public typealias TableRow = TerminalUICore.TableRow
public typealias TerminalEvent = TerminalUICore.TerminalEvent
public typealias TerminalSize = TerminalUICore.TerminalSize
public typealias TextRole = TerminalUICore.TextRole
public typealias TextSpan = TerminalUICore.TextSpan
public typealias TextStyle = TerminalUICore.TextStyle
public typealias Theme = TerminalUICore.Theme
public typealias UIAction = TerminalUICore.UIAction
public typealias UIEventResult = TerminalUICore.UIEventResult
public typealias WidgetSize = TerminalUICore.WidgetSize

// Provisional retained surface extension contract.
public typealias RetainedSurface = TerminalUICore.RetainedSurface
public typealias RetainedSurfacePlacement = TerminalUICore.RetainedSurfacePlacement
public typealias ResolvedViewport = TerminalUICore.ResolvedViewport
public typealias SurfaceAllocation = TerminalUICore.SurfaceAllocation
public typealias SurfaceDrawing = TerminalUICore.SurfaceDrawing
public typealias SurfaceInput<Geometry> = TerminalUICore.SurfaceInput<Geometry>
public typealias SurfaceMeasurement = TerminalUICore.SurfaceMeasurement
public typealias SurfaceResources = TerminalUICore.SurfaceResources

public typealias ContainerDecoration = TerminalUICore.ContainerDecoration
public typealias LayoutResizeConstraints = TerminalUICore.LayoutResizeConstraints
public typealias LayoutResizeHandle = TerminalUICore.LayoutResizeHandle
public typealias MouseRect = TerminalUICore.MouseRect
public typealias ResizableElementLayout = TerminalUICore.ResizableElementLayout
public typealias ResizableLayoutPlacement = TerminalUICore.ResizableLayoutPlacement
public typealias SelectableTextSource = TerminalUICore.SelectableTextSource
public typealias SurfaceCaptureContext<Geometry> = TerminalUICore.SurfaceCaptureContext<Geometry>
public typealias SurfaceCaptureEvent = TerminalUICore.SurfaceCaptureEvent
public typealias SurfaceEffects = TerminalUICore.SurfaceEffects
public typealias SurfaceHit = TerminalUICore.SurfaceHit
public typealias SurfacePointerCapture<State, Geometry> = TerminalUICore.SurfacePointerCapture<State, Geometry>
public typealias SurfaceTextLayout = TerminalUICore.SurfaceTextLayout
public typealias SurfaceTargetContext = TerminalUICore.SurfaceTargetContext
public typealias TextSourceMap = TerminalUICore.TextSourceMap
public typealias WrappedText = TerminalUICore.WrappedText
public typealias WrappedStyledText = TerminalUICore.WrappedStyledText

// TerminalUIInput
public typealias InputDecoder = TerminalUIInput.InputDecoder

// TerminalUIRendering
public typealias FrameEncoder = TerminalUIRendering.FrameEncoder
public typealias UIEngine = TerminalUIRendering.UIEngine

// TerminalUIRuntime
public typealias TerminalApplication = TerminalUIRuntime.TerminalApplication
public typealias TerminalConfiguration = TerminalUIRuntime.TerminalConfiguration
public typealias TerminalError = TerminalUIRuntime.TerminalError
public typealias TerminalCommandError = TerminalUIRuntime.TerminalCommandError
public typealias TerminalHost = TerminalUIRuntime.TerminalHost

// Presentation contracts also support optional component sources without importing that product.
public typealias TerminalPresentationSource = TerminalUICore.TerminalPresentationSource
public typealias PresentationServices = TerminalUICore.PresentationServices
public typealias ScopedFocusTarget = TerminalUICore.ScopedFocusTarget
public typealias RawApplicationPresentation = TerminalUIRuntime.RawApplicationPresentation

public typealias RenderingMetrics = TerminalUICore.RenderingMetrics

public typealias StackLayout = TerminalUICore.StackLayout
