object BarutAliDiagTool: TBarutAliDiagToolForm
  Left = 0
  Top = 0
  Caption = 'BarutAli Diagnostic Tool'
  ClientHeight = 720
  ClientWidth = 520
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object pnlHeader: TPanel
    Left = 0
    Top = 0
    Width = 520
    Height = 28
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblStatus: TLabel
      AlignWithMargins = True
      Left = 8
      Top = 3
      Width = 509
      Height = 22
      Margins.Left = 8
      Align = alClient
      Caption = '-'
      Layout = tlCenter
    end
    object btnFold: TButton
      AlignWithMargins = True
      Left = 489
      Top = 2
      Width = 28
      Height = 24
      Margins.Top = 2
      Margins.Bottom = 2
      Align = alRight
      ParentShowHint = False
      ShowHint = True
      TabOrder = 0
      TabStop = False
      OnClick = btnFoldClick
    end
  end
  object pnlTools: TPanel
    Left = 0
    Top = 28
    Width = 520
    Height = 34
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 1
    OnResize = pnlToolsResize
    object btnMark: TButton
      Left = 8
      Top = 3
      Width = 158
      Height = 27
      Hint = 'Starts a measurement; the second click writes the difference to the Measurements tab'
      Caption = 'Start measuring'
      ParentShowHint = False
      ShowHint = True
      TabOrder = 0
      OnClick = btnMarkClick
    end
    object btnPause: TButton
      Left = 170
      Top = 3
      Width = 96
      Height = 27
      Caption = 'Pause'
      TabOrder = 1
      OnClick = btnPauseClick
    end
    object btnClear: TButton
      Left = 270
      Top = 3
      Width = 88
      Height = 27
      Hint = 'Clear the lists and graphs'
      Caption = 'Clear'
      ParentShowHint = False
      ShowHint = True
      TabOrder = 2
      OnClick = btnClearClick
    end
    object btnReport: TButton
      Left = 362
      Top = 3
      Width = 92
      Height = 27
      Hint = 'Writes the panel data to an HTML file'
      Caption = 'Report...'
      ParentShowHint = False
      ShowHint = True
      TabOrder = 3
      OnClick = btnReportClick
    end
  end
  object pnlStrip: TPanel
    Left = 0
    Top = 62
    Width = 520
    Height = 46
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 5
    Visible = False
  end
  object pnlGraphs: TPanel
    Left = 0
    Top = 62
    Width = 520
    Height = 360
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 2
    OnResize = pnlGraphsResize
  end
  object splGraphs: TSplitter
    Left = 0
    Top = 402
    Width = 520
    Height = 4
    Cursor = crVSplit
    Align = alTop
    MinSize = 120
  end
  object pnlFilter: TPanel
    Left = 0
    Top = 406
    Width = 520
    Height = 31
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 3
    object edFilter: TEdit
      AlignWithMargins = True
      Left = 8
      Top = 3
      Width = 340
      Height = 24
      Margins.Left = 8
      Margins.Bottom = 4
      Align = alClient
      TabOrder = 0
      TextHint = 'Search the list'
      OnChange = FilterChanged
    end
    object chkIssues: TCheckBox
      AlignWithMargins = True
      Left = 356
      Top = 3
      Width = 156
      Height = 25
      Margins.Left = 8
      Margins.Right = 8
      Align = alRight
      Caption = 'Errors / slow only'
      TabOrder = 1
      OnClick = FilterChanged
    end
    object cbFreeze: TComboBox
      AlignWithMargins = True
      Left = 356
      Top = 3
      Width = 128
      Height = 23
      Hint = 'A freeze is counted when the program does not respond for longer than this'
      Margins.Left = 8
      Margins.Right = 8
      Align = alRight
      Style = csDropDownList
      ItemIndex = 2
      ParentShowHint = False
      ShowHint = True
      TabOrder = 2
      Text = 'Freeze: 1 s'
      OnChange = cbFreezeChange
      Items.Strings = (
        'Freeze: 250 ms'
        'Freeze: 500 ms'
        'Freeze: 1 s')
    end
    object cbSlow: TComboBox
      AlignWithMargins = True
      Left = 228
      Top = 3
      Width = 112
      Height = 23
      Hint = 'Requests or queries that take this long or longer count as slow; the marks in the lists, graphs and report follow it'
      Margins.Left = 8
      Margins.Right = 0
      Align = alRight
      Style = csDropDownList
      ParentShowHint = False
      ShowHint = True
      TabOrder = 3
      Visible = False
      OnChange = cbSlowChange
    end
  end
  object pcTabs: TPageControl
    Left = 0
    Top = 437
    Width = 520
    Height = 283
    ActivePage = tsEvents
    Align = alClient
    TabOrder = 4
    OnChange = pcTabsChange
    object tsEvents: TTabSheet
      Caption = 'Events'
      object lvEvents: TListView
        Left = 0
        Top = 0
        Width = 512
        Height = 282
        Align = alClient
        Columns = <
          item
            Caption = 'Time'
            Width = 80
          end
          item
            Caption = 'Event'
            Width = 130
          end
          item
            Caption = 'Details'
            Width = 380
          end>
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
        OnDblClick = lvEventsDblClick
        OnSelectItem = lvEventsSelectItem
      end
      object splHot: TSplitter
        Left = 0
        Top = 129
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
      end
      object lvHot: TListView
        Left = 0
        Top = 132
        Width = 512
        Height = 150
        Hint = 'Lines running during the freeze; double-click to open the code'
        Align = alBottom
        Columns = <
          item
            Caption = 'ms'
            Width = 55
          end
          item
            Caption = '%'
            Width = 58
          end
          item
            Caption = 'Location'
            Width = 230
          end
          item
            Caption = 'Routine'
            Width = 200
          end
          item
            Caption = 'Inside'
            Width = 170
          end>
        ParentShowHint = False
        ReadOnly = True
        RowSelect = True
        ShowHint = True
        TabOrder = 1
        ViewStyle = vsReport
        OnDblClick = lvHotDblClick
      end
    end
    object tsBackend: TTabSheet
      Caption = 'Backend'
      object lvBackend: TListView
        Left = 0
        Top = 0
        Width = 512
        Height = 129
        Align = alClient
        Columns = <
          item
            Caption = 'Time'
            Width = 90
          end
          item
            Caption = 'Method'
            Width = 55
          end
          item
            Caption = 'URL'
            Width = 250
          end
          item
            Caption = 'Status'
            Width = 55
          end
          item
            Caption = 'Duration (ms)'
            Width = 70
          end>
        MultiSelect = True
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
        OnCustomDrawItem = lvBackendCustomDrawItem
        OnSelectItem = lvBackendSelectItem
      end
      object splDetail: TSplitter
        Left = 0
        Top = 129
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
      end
      object pnlDetail: TPanel
        Left = 0
        Top = 132
        Width = 512
        Height = 150
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 1
        object pnlDetailBar: TPanel
          Left = 0
          Top = 0
          Width = 512
          Height = 27
          Align = alTop
          BevelOuter = bvNone
          TabOrder = 0
          object chkTree: TCheckBox
            AlignWithMargins = True
            Left = 4
            Top = 2
            Width = 118
            Height = 23
            Hint = 'Shows the request and response as collapsible nodes; right-click a row to copy it or its JSON'
            Margins.Left = 4
            Margins.Top = 2
            Margins.Right = 0
            Margins.Bottom = 2
            Align = alLeft
            Caption = 'Tree view'
            ParentShowHint = False
            ShowHint = True
            TabOrder = 0
            OnClick = chkTreeClick
          end
          object edFind: TEdit
            AlignWithMargins = True
            Left = 126
            Top = 2
            Width = 170
            Height = 23
            Hint = 'Searches the request and response; Enter: next, Shift+Enter: previous, Esc: clear'
            Margins.Left = 4
            Margins.Top = 2
            Margins.Right = 0
            Margins.Bottom = 2
            Align = alLeft
            ParentShowHint = False
            ShowHint = True
            TabOrder = 1
            TextHint = 'Find in details'
            OnChange = edFindChange
            OnKeyDown = edFindKeyDown
            OnKeyPress = edFindKeyPress
          end
          object lblFind: TLabel
            AlignWithMargins = True
            Left = 304
            Top = 2
            Width = 4
            Height = 23
            Margins.Left = 8
            Margins.Top = 2
            Margins.Right = 0
            Margins.Bottom = 2
            Align = alLeft
            Layout = tlCenter
          end
          object btnCurl: TButton
            AlignWithMargins = True
            Left = 444
            Top = 2
            Width = 64
            Height = 23
            Hint = 'Copies the selected request as a cURL command (bash). Hidden values stay as ***'
            Margins.Left = 0
            Margins.Top = 2
            Margins.Right = 4
            Margins.Bottom = 2
            Align = alRight
            Caption = 'cURL'
            Enabled = False
            ParentShowHint = False
            ShowHint = True
            TabOrder = 2
            OnClick = btnCurlClick
          end
        end
        object mmDetail: TMemo
          Left = 0
          Top = 27
          Width = 512
          Height = 123
          Align = alClient
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -12
          Font.Name = 'Consolas'
          Font.Style = []
          ParentFont = False
          ReadOnly = True
          ScrollBars = ssBoth
          TabOrder = 1
          WordWrap = False
        end
      end
    end
    object tsTimeline: TTabSheet
      Caption = 'Timeline'
      object sbTimeline: TScrollBar
        Left = 495
        Top = 0
        Width = 17
        Height = 282
        Align = alRight
        Kind = sbVertical
        PageSize = 0
        TabOrder = 0
        TabStop = False
      end
    end
    object tsSql: TTabSheet
      Caption = 'SQL'
      object lvSql: TListView
        Left = 0
        Top = 0
        Width = 512
        Height = 129
        Align = alClient
        Columns = <
          item
            Caption = 'Time'
            Width = 85
          end
          item
            Caption = 'Duration (ms)'
            Width = 65
          end
          item
            Caption = 'Rows'
            Width = 45
          end
          item
            Caption = 'Repeats'
            Width = 50
          end
          item
            Caption = 'Query'
            Width = 330
          end
          item
            Caption = 'Source'
            Width = 130
          end>
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
        OnCustomDrawItem = lvSqlCustomDrawItem
        OnSelectItem = lvSqlSelectItem
      end
      object splSql: TSplitter
        Left = 0
        Top = 129
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
      end
      object mmSql: TMemo
        Left = 0
        Top = 132
        Width = 512
        Height = 150
        Align = alBottom
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 1
        WordWrap = False
      end
    end
    object tsErrors: TTabSheet
      Caption = 'Errors'
      object lvErrors: TListView
        Left = 0
        Top = 0
        Width = 512
        Height = 129
        Align = alClient
        Columns = <
          item
            Caption = 'Last'
            Width = 70
          end
          item
            Caption = 'Count'
            Width = 45
          end
          item
            Caption = 'Error'
            Width = 130
          end
          item
            Caption = 'Location'
            Width = 160
          end
          item
            Caption = 'Message'
            Width = 330
          end>
        ReadOnly = True
        RowSelect = True
        TabOrder = 0
        ViewStyle = vsReport
        OnDblClick = lvErrorsDblClick
        OnSelectItem = lvErrorsSelectItem
      end
      object splErrors: TSplitter
        Left = 0
        Top = 129
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
      end
      object mmErrors: TMemo
        Left = 0
        Top = 132
        Width = 512
        Height = 150
        Align = alBottom
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 1
        WordWrap = False
      end
    end
    object tsHeap: TTabSheet
      Caption = 'Memory'
      OnResize = tsHeapResize
      object pnlHeap: TPanel
        Left = 0
        Top = 0
        Width = 512
        Height = 32
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object btnHeap: TButton
          AlignWithMargins = True
          Left = 4
          Top = 3
          Width = 126
          Height = 26
          Hint = 'Counts the objects in memory by class; the program keeps running'
          Margins.Left = 4
          Align = alLeft
          Caption = 'Count objects'
          ParentShowHint = False
          ShowHint = True
          TabOrder = 0
          OnClick = btnHeapClick
        end
        object btnHeapReset: TButton
          AlignWithMargins = True
          Left = 136
          Top = 3
          Width = 84
          Height = 26
          Hint = 'Deletes the counts and starts over'
          Align = alLeft
          Caption = 'Reset'
          ParentShowHint = False
          ShowHint = True
          TabOrder = 1
          OnClick = btnHeapResetClick
        end
        object btnHolders: TButton
          AlignWithMargins = True
          Left = 226
          Top = 3
          Width = 104
          Height = 26
          Hint = 'Finds which classes hold the objects of the selected class; the program keeps running'
          Align = alLeft
          Caption = 'Who holds it?'
          Enabled = False
          ParentShowHint = False
          ShowHint = True
          TabOrder = 2
          OnClick = btnHoldersClick
        end
        object btnCreators: TButton
          AlignWithMargins = True
          Left = 336
          Top = 3
          Width = 130
          Height = 26
          Hint = 'Watches the objects of the selected class created from now on; the second press shows which lines created the ones still alive. The program must be built with the DiagAgent.Alloc unit'
          Align = alLeft
          Caption = 'Who creates it?'
          Enabled = False
          ParentShowHint = False
          ShowHint = True
          TabOrder = 3
          OnClick = btnCreatorsClick
        end
        object lblHeap: TLabel
          AlignWithMargins = True
          Left = 184
          Top = 3
          Width = 325
          Height = 26
          Margins.Left = 5
          Align = alClient
          AutoSize = False
          EllipsisPosition = epEndEllipsis
          ParentShowHint = False
          ShowHint = True
          Layout = tlCenter
        end
      end
      object lvHeap: TListView
        Left = 0
        Top = 32
        Width = 512
        Height = 221
        Hint = 'Orange: grew in each of the last three counts. Click a header to sort, double-click a class to open the code'
        Align = alClient
        Columns = <
          item
            Caption = 'Class'
            Width = 190
          end
          item
            Alignment = taRightJustify
            Caption = 'Instances'
            Width = 60
          end
          item
            Alignment = taRightJustify
            Caption = 'Last change'
            Width = 62
          end
          item
            Alignment = taRightJustify
            Caption = 'First change'
            Width = 62
          end
          item
            Alignment = taRightJustify
            Caption = 'KB'
            Width = 60
          end
          item
            Alignment = taRightJustify
            Caption = 'KB change'
            Width = 65
          end
          item
            Caption = 'Counts'
            Width = 150
          end
          item
            Caption = 'Unit'
            Width = 170
          end>
        ParentShowHint = False
        ReadOnly = True
        RowSelect = True
        ShowHint = True
        TabOrder = 1
        ViewStyle = vsReport
        OnColumnClick = lvHeapColumnClick
        OnCustomDrawItem = lvHeapCustomDrawItem
        OnDblClick = lvHeapDblClick
        OnSelectItem = lvHeapSelectItem
      end
      object splHolders: TSplitter
        Left = 0
        Top = 100
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
        Visible = False
      end
      object pnlHolders: TPanel
        Left = 0
        Top = 103
        Width = 512
        Height = 150
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 2
        Visible = False
        object lblHolders: TLabel
          AlignWithMargins = True
          Left = 5
          Top = 3
          Width = 504
          Height = 20
          Margins.Left = 5
          Align = alTop
          AutoSize = False
          EllipsisPosition = epEndEllipsis
          ParentShowHint = False
          ShowHint = True
          Layout = tlCenter
        end
        object lvHolders: TListView
          Left = 0
          Top = 26
          Width = 512
          Height = 124
          Hint = 'The search is an estimate: a pointer that was released but not overwritten also looks like a hold. Double-click a class to open its code'
          Align = alClient
          Columns = <
            item
              Caption = 'Held by'
              Width = 240
            end
            item
              Caption = 'How'
              Width = 90
            end
            item
              Alignment = taRightJustify
              Caption = 'Holder objects'
              Width = 90
            end
            item
              Alignment = taRightJustify
              Caption = 'Holds'
              Width = 70
            end
            item
              Caption = 'Unit'
              Width = 170
            end>
          ParentShowHint = False
          ReadOnly = True
          RowSelect = True
          ShowHint = True
          TabOrder = 0
          ViewStyle = vsReport
          OnDblClick = lvHoldersDblClick
        end
      end
      object splCreators: TSplitter
        Left = 0
        Top = 253
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
        Visible = False
      end
      object pnlCreators: TPanel
        Left = 0
        Top = 256
        Width = 512
        Height = 150
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 3
        Visible = False
        object lblCreators: TLabel
          AlignWithMargins = True
          Left = 5
          Top = 3
          Width = 504
          Height = 20
          Margins.Left = 5
          Align = alTop
          AutoSize = False
          EllipsisPosition = epEndEllipsis
          ParentShowHint = False
          ShowHint = True
          Layout = tlCenter
        end
        object lvCreators: TListView
          Left = 0
          Top = 26
          Width = 512
          Height = 124
          Hint = 'Only objects created after the watch started that are still alive. Double-click a row to open the code'
          Align = alClient
          Columns = <
            item
              Caption = 'Created at'
              Width = 300
            end
            item
              Alignment = taRightJustify
              Caption = 'Objects'
              Width = 60
            end
            item
              Caption = 'Callers'
              Width = 600
            end>
          ParentShowHint = False
          ReadOnly = True
          RowSelect = True
          ShowHint = True
          TabOrder = 0
          ViewStyle = vsReport
          OnDblClick = lvCreatorsDblClick
        end
      end
    end
    object tsMeasure: TTabSheet
      Caption = 'Measurements'
      OnResize = tsMeasureResize
      object lvMeasure: TListView
        Left = 0
        Top = 0
        Width = 512
        Height = 253
        Align = alClient
        Columns = <
          item
            Caption = '#'
            Width = 30
          end
          item
            Caption = 'Duration'
            Width = 60
          end
          item
            Caption = 'Memory (MB)'
            Width = 85
          end
          item
            Caption = 'WS (MB)'
            Width = 75
          end
          item
            Caption = 'Handle'
            Width = 60
          end
          item
            Caption = 'GDI'
            Width = 50
          end
          item
            Caption = 'USER'
            Width = 50
          end
          item
            Caption = 'Thread'
            Width = 55
          end
          item
            Caption = 'HTTP'
            Width = 50
          end
          item
            Caption = 'HTTP (ms)'
            Width = 70
          end
          item
            Caption = 'SQL'
            Width = 50
          end
          item
            Caption = 'SQL (ms)'
            Width = 65
          end
          item
            Caption = 'Error'
            Width = 45
          end
          item
            Caption = 'Freeze'
            Width = 55
          end
          item
            Caption = 'Freeze (s)'
            Width = 80
          end
          item
            Caption = 'Avg. CPU (%)'
            Width = 85
          end
          item
            Caption = 'Peak (MB)'
            Width = 75
          end>
        Hint = 'Select two measurements with Ctrl to compare them'
        MultiSelect = True
        ParentShowHint = False
        ReadOnly = True
        RowSelect = True
        ShowHint = True
        TabOrder = 0
        ViewStyle = vsReport
        OnSelectItem = lvMeasureSelectItem
      end
      object splCompare: TSplitter
        Left = 0
        Top = 20
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
      end
      object lvCompare: TListView
        Left = 0
        Top = 23
        Width = 512
        Height = 230
        Align = alBottom
        Columns = <
          item
            Caption = 'Metric'
            Width = 150
          end
          item
            Alignment = taRightJustify
            Caption = 'Before'
            Width = 75
          end
          item
            Alignment = taRightJustify
            Caption = 'After'
            Width = 75
          end
          item
            Alignment = taRightJustify
            Caption = 'Change'
            Width = 75
          end
          item
            Alignment = taRightJustify
            Caption = '%'
            Width = 60
          end>
        ReadOnly = True
        RowSelect = True
        TabOrder = 1
        ViewStyle = vsReport
        OnCustomDrawItem = lvCompareCustomDrawItem
      end
      object splProfile: TSplitter
        Left = 0
        Top = 253
        Width = 512
        Height = 3
        Cursor = crVSplit
        Align = alBottom
        Visible = False
      end
      object pnlProfile: TPanel
        Left = 0
        Top = 256
        Width = 512
        Height = 150
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 2
        Visible = False
        object lblProfile: TLabel
          AlignWithMargins = True
          Left = 5
          Top = 3
          Width = 504
          Height = 20
          Margins.Left = 5
          Align = alTop
          AutoSize = False
          EllipsisPosition = epEndEllipsis
          ParentShowHint = False
          ShowHint = True
          Layout = tlCenter
        end
        object lvProfile: TListView
          Left = 0
          Top = 26
          Width = 512
          Height = 124
          Hint = 'Time spent on the main thread during the measurement, line by line. CPU: the share of that time it was running; low means the line was waiting. Double-click opens the code'
          Align = alClient
          Columns = <
            item
              Alignment = taRightJustify
              Caption = 'ms'
              Width = 60
            end
            item
              Alignment = taRightJustify
              Caption = '%'
              Width = 50
            end
            item
              Alignment = taRightJustify
              Caption = 'CPU %'
              Width = 62
            end
            item
              Caption = 'Location'
              Width = 260
            end
            item
              Caption = 'Routine'
              Width = 220
            end
            item
              Caption = 'Inside'
              Width = 170
            end>
          ParentShowHint = False
          ReadOnly = True
          RowSelect = True
          ShowHint = True
          TabOrder = 0
          ViewStyle = vsReport
          OnDblClick = lvProfileDblClick
        end
      end
    end
  end
  object dlgReport: TSaveDialog
    DefaultExt = 'html'
    Filter = 'HTML file (*.html)|*.html'
    Options = [ofOverwritePrompt, ofHideReadOnly, ofPathMustExist, ofEnableSizing]
    Title = 'Save report'
    Left = 456
    Top = 80
  end
end
