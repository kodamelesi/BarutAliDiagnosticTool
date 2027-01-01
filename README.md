# BarutAli Diagnostic Tool

English | [Türkçe](README.tr.md)

A dockable diagnostics panel for RAD Studio 13, in the spirit of the Visual Studio Diagnostic Tools. It shows the CPU, memory and resource usage of the program you are debugging, freezes and where they happen, exceptions, classes growing in memory together with who holds and who creates their objects, HTTP requests and SQL queries in one panel.

![BarutAli Diagnostic Tool: CPU and memory graphs, a freeze selected on the Events tab and the code lines where it spent its time](docs/screenshots/en/overview.png)

## Features

- **Live CPU and memory graphs**: drawn with Skia, sampled every second, last 10 minutes. Hover to see the value at that moment. The scale adjusts itself and follows the IDE theme.
- **Resource counters**: GDI, USER, handle and thread counts, with the growth since the panel attached to the process. Steady growth is a sign of a leak. GDI and USER turn red above 8000 (the Windows limit is 10000).
- **Measurements**: click "Start measuring", do the action, click "Stop measuring". The difference in duration, memory, handles, GDI, USER, threads, HTTP requests, query count, total query time, errors and freezes is written to the Measurements tab and marked on the graph with a numbered line.
- **Comparing measurements**: a new measurement is compared with the previous one automatically; select any other two with Ctrl. Decreases are green, increases orange; changes below 5% are not colored. Measurements stay in the list when the program restarts and are cleared when Delphi closes. Two measurements are never exactly the same: measure the same action a few times before drawing conclusions.
- **Profile**: while a measurement runs, the call stack of the main thread is read every 10 ms, so you see which lines the time went into even without a freeze. When the measurement ends, the Measurements tab shows the profile of the selected measurement: the program's own lines as a tree with durations and percentages. The "CPU %" column is the share of that time the line was running; low means it was waiting (network, disk, another thread). Time spent waiting for messages (idle) is left out. Lines arrive a few seconds after the measurement ends; lines under 2% of the total are not shown. On a wide panel the profile sits to the right of the list, otherwise below it. Selecting a line shows, under the list, the heaviest call chain of the time spent below it outside your own code (VCL, third-party units, Windows); double-click a link that has Delphi source to open it. When the code is written in a base class, the class of the object it ran for is added to the routine name (`TBaseForm.Load [TCustomerForm]`, 64-bit programs built without optimization). With two measurements selected, the box above the profile offers their difference line by line. The arrow on the **Start measurement** button opens the settings: profile on/off, sampling interval (2, 5, 10 or 20 ms) and whether other threads are sampled too; threads that used the processor are listed in the same box. The HTML report contains the chains, the threads and the profile difference of the two selected measurements too.
- **HTML report**: the "Report..." button writes the panel's data to a single file: summary, computer details, comparison, measurements, CPU, memory and resource counter (GDI, USER, handle, thread) graphs, freezes with their code lines, errors, classes in memory, request timeline (last 40 groups), request and query totals, slow or failed ones one by one, and events. Request and response bodies, URL parameters and query values are not written to the report. Error messages are; check them before sending the file. The report has a light/dark theme button, a menu for jumping between sections and shows the value under the mouse on graphs. The computer section lists the computer name, Windows, processor, memory, graphics card, displays, disk and Delphi version; the Windows user name, IP address and serial numbers are not included.
- **Legend**: the line under the graphs explains the markers; hover over it to see the limits too.
- **Graph markers**: slow or repeated entries appear as orange dots, failed HTTP and SQL entries and exceptions as red dots. Hover over a dot for a summary; entries in the same second are merged into one dot (`+2`). A dot marks the moment the entry reached the panel, i.e. when the request finished.
- **Timeline tab**: a timeline of HTTP requests. Requests with no gap longer than half a second are grouped; such a group is usually one action (opening a form, for example). Bars shifting to the right like stairs ran one after another, bars stacked under each other ran at the same time. If running one after another added 200 ms or more, the group title is orange; a request may depend on the response of the previous one, so not every sequence is a mistake. Hover for details, double-click to open the request in the Backend tab. The search box filters the timeline too.
- **Backend details**: select a request in the list to see its body, headers and response below. JSON is indented; the response size and the item count of the longest list are shown on top. With the "Tree view" box checked the same entry is drawn as collapsible rows: a card with the method, address and status on top, values coloured by type, and the first fields of a closed object on its row. Click a row to open or close it, move with the arrow keys, Ctrl+C copies the selected row; the right-click menu copies the value or the JSON of a node (Ctrl+Shift+C) and opens or closes all nodes. The search box above the details searches the request and response: matching rows are marked, a match inside a closed node is opened, Enter goes to the next one and Shift+Enter to the previous one. The "cURL" button, or the right-click menu of the list, copies the selected request as a cURL command (bash); values hidden by the agent stay as `***` in the command. **Comparison**: select two requests in the list with Ctrl, or choose "Compare with previous response" in the right-click menu (the previous request to the same address is found), and the details show only what differs: changed values in orange with the old and the new one, added ones in green, removed ones in red; the time, status and duration of both requests are on top. The request body and parameters are compared as well. Field order in objects does not matter; lists are matched in order, or by `id` when every element carries a unique `id` field. For bodies that are not JSON the lines found on one side only are shown. The agent cuts bodies longer than 32,000 characters; the part that arrived is still formatted, and the details show the full length (`first 32,000 (truncated, 91,591 characters in all)`).
- **Freeze detection**: when the program does not respond for longer than the selected time (250 ms, 500 ms or 1 s; the box on the Events tab) it is written to Events with its duration and marked on the graph with a red band. It also shows whether the program was busy or waiting (CPU of the main thread) and the longest HTTP request and query running at that time. No code is added to the program. Start-up and stops at breakpoints, stepping and exceptions are not counted; if Delphi itself stalled at that moment and the remaining time is below the limit, no freeze is written.
- **Where it froze**: while the program is not responding, the call stack of the main thread is read about 15 times a second. Select a freeze on the Events tab to see the program's own lines below it as a tree, with their durations and percentages; the "Inside" column shows what the innermost line was waiting for. Double-click to open the code. The lines arrive a few seconds after the freeze ends.
  - Durations come from sampling and are approximate; lines below 5% of the total are not shown.
  - The program must be compiled with debug information; no map file is needed.
  - A 32-bit program has no unwind information, so its stack is read by validating return addresses; rarely an intermediate line may be missing or wrong (this does not happen in a 64-bit program).
  - The 32-bit IDE cannot read the stack of a 64-bit program; the freeze is written without lines. The 64-bit IDE reads both.
- **Errors tab**: the exceptions the debugger stopped on: class, message, the line in the program's own code and the call stack. Exceptions swallowed with `try..except` are shown too. The same error from the same place is counted on one row; double-click to open the code. Exceptions Delphi does not stop on are not listed: types marked "Ignore this exception type", ones ignored from the start such as EAbort, and those raised while "Notify on language exceptions" under **Tools > Options > Debugger** is off.
- **Memory tab**: "Count objects" counts the objects in the program's memory by class: instance count, size and the change between counts. When hunting a leak, do the action once and count (caches fill up the first time), then repeat the action and count again. Classes that grew in each of the last three counts turn orange and move to the top. Double-click to open the class's code (if the unit is in the open project).
  - No code is added to the program and the program is not stopped. If the program is busy at that moment the count may be off by a few objects.
  - The size is only the object's own block; strings and arrays held by objects are summed on separate rows. Growth is not always a leak; caches grow too.
  - **Who holds it?**: select a class and press the button; the panel searches the program's memory for the objects that point to the objects of that class and lists them by class: how they hold it (field, list / array, interface), how many holders and how many references. The note above the list says for how many objects no holder was found; those are leaked, or live only in a local variable. Rows marked "(mutual)" are objects the selected one points to as well, usually its own parts; they are listed last because they do not keep it alive. No code is added to the program for this either.
  - **Who creates it?**: needs the `DiagAgent.Alloc` unit in the program, see [Agents](#agents). Select a class and press the button to start watching, do the action you suspect in the program, then press "Show creators": the objects created since the watch started that are still alive are grouped by the line of your code that created them, with the callers of that line. Double-click to open the code. Objects that were freed in the meantime are not listed, so what remains is what the action left behind. Up to 62 stack frames are kept per object, enough to reach your own code through RTTI and JSON libraries.
  - Delphi's own memory manager and FastMM5 are recognised; a program with another memory manager cannot be counted. The 32-bit IDE cannot count a 64-bit program; the 64-bit IDE counts both.
- **SQL tab**: queries of the application (UniDAC, FireDAC, ADO) and of an API running locally (Prisma, mssql): duration, row count, parameters and error. The selected time or more (100 ms to 5 s, 500 ms by default; the "Slow" box in the filter row) counts as slow. A query run 5 times with less than a second between runs is marked `×5` and written to Events. Needs an agent, see below.
- **Search and filters**: search in the Events, Backend, SQL, Errors and Memory lists; in Backend only failed or slow requests (the limit is chosen in the "Slow" box, 1 s by default), in SQL only failed, slow or repeated queries.
- **Compact view**: the ▲ button at the right end of the status line hides the graphs and counters and puts a one-line strip in their place: CPU, memory, GDI, USER, handles and threads, each with its latest value and a small graph of the last minute. The lists get the room. Click the strip to bring the graphs back; the choice is remembered.
- **Pause / Clear**: while paused, the graph and the lists stand still; entries arriving meanwhile are added when you click "Resume".
- **Event timeline**: process start/end, breakpoint added/deleted.
- The panel can be docked in the IDE; its layout is saved with the desktop.
- **IDE integration**: the add-in's icon appears on the splash screen, in the Tools menu and in the **Help > About** plug-in list (embedded with `DiagToolIcons.rc`; the icons are generated by `icons/make-icons.ps1`).
- **Language**: the UI and the HTML report are in English and Turkish. Turkish is used when the Windows display language is Turkish, English otherwise; see **Language** below.

## Screenshots

| | |
|---|---|
| ![SQL tab: a query that ran 6 times in a row, with its parameters](docs/screenshots/en/sql.png) | ![Backend tab: a POST request with its response shown as a collapsible tree](docs/screenshots/en/backend.png) |
| **SQL**: repeated queries are flagged; the details show the parameters. | **Backend**: HTTP requests with status, duration, request and response. |
| ![Timeline tab: requests grouped per action, running one after another](docs/screenshots/en/timeline.png) | ![Measurements tab: two measurements compared metric by metric](docs/screenshots/en/measurements.png) |
| **Timeline**: requests grouped per action; stairs mean they ran one after another. | **Measurements**: measure an action twice and compare. |
| ![Memory tab: a growing class selected and the classes that hold its objects listed below](docs/screenshots/en/memory.png) | ![Memory tab with the graphs folded into a strip: the lines that created the living objects of the watched class](docs/screenshots/en/creators.png) |
| **Memory, who holds it**: count objects twice to see which classes keep growing, then ask who holds them. | **Memory, who creates it**: the lines of your code that created the objects still alive. The graphs are folded into the compact strip here. |
| ![HTML report: summary, computer details and the comparison](docs/screenshots/en/report.png) | ![Measurements tab: the profile of one measurement as a tree of code lines, with the call chain of the selected line below](docs/screenshots/en/profile.png) |
| **HTML report**: everything in one file to share. | **Profile**: where the time of a measurement went, line by line, even without a freeze. |

The screenshots were taken with a small demo program that talks to a local test API and an in-memory SQLite database.

## Installation

Requires RAD Studio 13 (Delphi 13 Florence) or later. Skia comes from the `Skia.Package.VCL` package shipped with Delphi 13; no other components are needed.

Older Delphi versions are not supported. The code needs Skia, the high-DPI splash/About API of Delphi 11 and inline variables, so a port to Delphi 11 or 12 should be possible; feel free to fork the project or open a pull request.

1. Open `BarutAliDiagnosticTool.dproj` in RAD Studio 13.
2. In the Project Manager right-click the package and choose **Install**. If you use the 64-bit IDE, switch the platform to **Windows 64-bit** first.

From the command line: `msbuild BarutAliDiagnosticTool.dproj /p:Config=Release /p:Platform=Win32` (`/p:Platform=Win64` for the 64-bit IDE). The BPL is written to `C:\Users\Public\Documents\Embarcadero\Studio\37.0\Bpl`; add it in the IDE with **Component > Install Packages > Add**.

## Usage

Open the panel from **Tools > BarutAli Diagnostic Tool**. When you start debugging (F9) the panel attaches to the process automatically; when the process ends the graph is frozen.

A panel left open stays open when F9 switches to the Debug Layout; once closed with X it does not reopen by itself. To have it in place when Delphi starts, dock it and save the layout with **View > Desktops > Save Desktop**.

If two Delphi instances are open, the Backend and SQL entries of each program go to the panel of the Delphi that debugs it; the program has to be built with the current agent for this. Entries of programs built with an older agent and of programs that are not debugged go to the Delphi whose panel was opened first; the status line of the other panel shows "data channel is in another IDE". When Delphi runs as administrator, programs started without elevation by the same user can still send entries.

## Samples

The `samples` folder has three small VCL programs for trying the panel without touching your own project. Open `samples/BarutAliDiagSamples.groupproj`, pick a sample, start it with F9 while the panel is open and press its buttons. They need nothing else: the database is SQLite in memory and the HTTP sample starts its own test API on 127.0.0.1.

| Sample | Buttons | Where to look |
|---|---|---|
| `FreezeDemo` | Busy loop, Sleep, waiting for a thread, objects kept in a list, leaked GDI bitmaps, caught exceptions | Freezes and their code lines, CPU, Memory, the GDI counter, Errors, Measurements |
| `SqlDemo` | Fast query with a parameter, N+1 queries, a slow query, a duplicate-key error, Edit/Post, 500 inserts in a transaction | SQL tab; the slow query is also a freeze |
| `RestDemo` | Log in, GET, a slow GET on the main thread, 404, 500, connection refused, a request in the background | Backend tab; the password, the token and the Authorization header appear as `***` |

`SqlDemo` uses the FireDAC agent the same way as described under [Agents](#agents); `RestDemo` calls `DiagExecute` / `DiagExecuteAsync`. The agent folder is on each sample's search path.

## Agents

The Backend and SQL tabs are filled by agents added to the monitored program. Entries go only to the panel on the same computer. Nothing is sent while the panel is closed. In HTTP entries tokens, passwords, API keys, cookies and 6-digit 2FA codes are shown as `***`. Secret values that cannot be recognised by their field name and SQL parameters are not masked.

**Delphi application using UniDAC**: add the `agent` folder to the project's search path and add the unit to the `uses` list of the `.dpr` file:

```pascal
{$IFDEF DEBUG} DiagAgent.UniDac, {$ENDIF}
```

**Delphi application using FireDAC**: the same, with `DiagAgent.FireDac`:

```pascal
{$IFDEF DEBUG} DiagAgent.FireDac, {$ENDIF}
```

FireDAC tracing needs the `MonitorBy` parameter on each connection. The agent sets it to `Custom` right before the connection opens, so nothing has to be added to the connections by hand. Connections with `MonitorBy=FlatFile` or `Remote` are left as they are and their queries are not captured. A `TFDMoniCustomClientLink` of FireDAC's own in the program keeps working, but if its `Tracing` is turned off the agent gets nothing either. If queries of pooled (`Pooled`) connections do not show up, add `MonitorBy=Custom` to the connection definition. A `TFDConnection` subclass that overrides `DoConnect` itself also needs `MonitorBy=Custom` set by hand.

**Delphi application using ADO (dbGo)**: the same, with `DiagAgent.Ado`:

```pascal
{$IFDEF DEBUG} DiagAgent.Ado, {$ENDIF}
```

When a `TADOConnection` connects, the agent adds a second event sink to the ADO connection; the application's own `OnWillExecute` and `OnExecuteComplete` events are not affected. Only queries running through a `TADOConnection` are captured; datasets and commands with their own `ConnectionString` instead of a `Connection` are not visible. The query text and parameters are taken from the Delphi components; ADO's parameter list is not touched. For `TADOCommand` the SQL appears as sent to ADO, with `?` placeholders.

**HTTP requests**: call `DiagExecute(RESTRequest)` instead of `RESTRequest.Execute` (`DiagAgent.Rest`).

**Who creates the objects**: add `DiagAgent.Alloc` to the `uses` list (after any other memory
manager such as FastMM). In the Memory tab select a class and press **Who creates it?**, do
the operation in the program, then press **Show creators**: the objects created since the
watch started that are still alive are listed by the source line that created them. While
no class is watched the unit has no measurable cost. It works with FastMM5 too, with one
caveat: `FastMM_EnterDebugMode` returns `False` and debug mode stays off when it is called after
this unit is loaded. Enter debug mode in the `initialization` section of a unit that is loaded
before this one.

**Node.js API running locally**: copy `agent/diag-agent.js` into the project:

```js
const diag = require('./diag-agent');
diag.prisma(prisma, 'app');        // needs log: [{emit: 'event', level: 'query'}, ...]
diag.pool(reportPool, 'reports');  // mssql ConnectionPool
```

It turns itself off when `NODE_ENV=production` and outside Windows. Queries of a remote (dev or production) API are not visible; the API must run on the same computer.

The duration is until the server's first response. UniDAC, FireDAC and ADO give no row count for SELECT. With ADO the duration may include fetching the rows for a client-side cursor (the default `clUseClient`). With FireDAC updates made through `Post`/`Delete` arrive with the table name, for example `CUSTOMER (Update)`. Prisma gives no row count; a Prisma error appears on a separate row from its query.

The agents talk to the panel over the named pipe `\\.\pipe\BarutAliDiagTool`.

## MCP server

`mcp/diag-mcp.js` opens what the panel shows to an AI assistant (Claude Code and other MCP clients). After a change the assistant reads the numbers of requests, queries, freezes and measurements from the panel itself; no screenshots or copy and paste.

Register (Claude Code, for all projects):

```
claude mcp add --scope user barutali-diagnostic-tool -- node "C:\...\BarutAliDiagnosticTool\mcp\diag-mcp.js"
```

Or let the script add itself to the agents installed for this user (Claude Code, Cursor, Gemini CLI, Codex); `--unregister` removes it again. Only its own entry is touched.

```
node "C:\...\BarutAliDiagnosticTool\mcp\diag-mcp.js" --register
```

The panel must be open and the program must run under the debugger. No dependencies; Node.js 18 or newer.

| Tool | What it does |
|---|---|
| `diag_status` | Monitored process, latest CPU, memory and counter values, totals and limits |
| `diag_requests`, `diag_request` | Backend requests (summary list); the bodies of one request |
| `diag_queries`, `diag_query` | SQL queries (summary list); the statement and parameters of one query |
| `diag_events`, `diag_event` | Events; what happened during a freeze and its code lines |
| `diag_errors` | Exceptions and their call stacks |
| `diag_memory`, `diag_count_objects` | Object counts by class; starts a new count |
| `diag_find_holders` | Searches who holds the objects of a class; the result is the `holders` part of the `diag_memory` reply |
| `diag_find_creators` | Shows which lines create the living objects of a class: the first call starts the watch, the second reads it; the result is the `creators` part of the `diag_memory` reply |
| `diag_measurements`, `diag_measure` | Measurements and their comparison; starts or stops a measurement (and sets the profile options: on/off, interval, other threads) |
| `diag_profile` | Profile of a measurement: the code lines the main thread spent its time in while the measurement ran, with wall time and processor time; the call chain outside own code, other threads, and the difference to another measurement |
| `diag_clear`, `diag_report` | Clears the panel; saves the HTML report |

The panel answers on a pipe named `\.\pipe\BarutAliDiagToolQuery-<IDE PID>`, which only the same Windows user on this computer can open. Lists return summaries; bodies arrive only when one entry is requested. Secrets the agent recognises arrive as `***`, but business data in requests and responses does reach the assistant: keep that in mind when you work with confidential data. When two Delphi instances have the panel open, the one that monitors a program is chosen; if both do, pass `ide` (the process id of the IDE) to the tool.

## Language

The language is chosen once, when the package loads: Turkish if the Windows display language is Turkish, English otherwise. To choose it yourself, add a `Language` value (`en`, `tr` or `auto`) to the registry and restart Delphi:

```
HKEY_CURRENT_USER\Software\Embarcadero\BDS\37.0\BarutAliDiagTool
  Language = en
```

Translations live in `BarutAliDiag.Lang.pas`: the English texts are the keys, and a text without a translation is shown in English.

## Units

| Unit | Purpose |
|---|---|
| `BarutAliDiag.Errors` | Reads the class, message and call stack when an exception stops the debugger |
| `BarutAliDiag.Freeze` | Thread that checks whether the program responds |
| `BarutAliDiag.Stack` | Reads the main thread's call stack from outside (32 and 64 bit) |
| `BarutAliDiag.Hotspot` | Turns the sampled stacks into code lines and builds a tree by duration |
| `BarutAliDiag.Profile` | Reads the stack of the main thread at a fixed interval while a measurement runs (profile) |
| `BarutAliDiag.Heap` | Counts the objects in the program's memory from outside, compares counts and searches who holds the objects of a class |
| `BarutAliDiag.Alloc` | Reads the creation stacks recorded by `DiagAgent.Alloc` and groups the living objects by the line that created them |
| `BarutAliDiag.Measure` | Measurement values and comparing two measurements |
| `BarutAliDiag.Report` | HTML report writer; look in `report/report.css`, script in `report/report.js`. Both are embedded in the package; regenerate `DiagToolIcons.res` after changing them |
| `BarutAliDiag.PcInfo` | Computer and Delphi version details for the report |
| `BarutAliDiag.Icons` | Button icons; SVGs under `icons/buttons`, after changing them run `brcc32 -foDiagToolIcons.res DiagToolIcons.rc` |
| `BarutAliDiag.Sampler` | Samples the PID with GetProcessTimes / GetProcessMemoryInfo |
| `BarutAliDiag.Graph` | Graphs, counter tiles and the compact strip drawn with Skia |
| `BarutAliDiag.Timeline` | Request timeline of the Timeline tab |
| `BarutAliDiag.Form` | Dockable panel (graphs, event, Backend, SQL and measurement lists) |
| `BarutAliDiag.PipeServer` | Listens for entries from the agents; several clients can connect |
| `BarutAliDiag.Json` | Indents the JSON in the Backend details or parses it for the tree view, also when the agent cut the body short; tidies the request lines |
| `BarutAliDiag.JsonView` | Tree view of the Backend details drawn with Skia: a card with method, address and status on top, collapsible rows below |
| `BarutAliDiag.Notifier` | IOTADebuggerNotifier: process and breakpoint events |
| `BarutAliDiag.Lang` | Language support: English source texts and their Turkish translations |
| `BarutAliDiag.Register` | Menu and icon, splash/about entries, desktop registration, notifier setup |
| `agent/DiagAgent.Http` | Application side: sends entries to the panel |
| `agent/DiagAgent.Rest` | Application side: `TRESTRequest` wrapper |
| `agent/DiagAgent.UniDac` | Application side: UniDAC queries |
| `agent/DiagAgent.FireDac` | Application side: FireDAC queries |
| `agent/DiagAgent.Ado` | Application side: ADO (dbGo) queries |
| `agent/DiagAgent.Alloc` | Application side: records the creation stacks of the watched class |
| `agent/diag-agent.js` | Node.js API side: Prisma and mssql queries |

## Roadmap

- A sampling profiler that also works outside freezes

## Contributing

Bug reports, ideas and pull requests are welcome on [GitHub](https://github.com/kodamelesi/BarutAliDiagnosticTool). New translations go into `BarutAliDiag.Lang.pas`.

The screenshots in `docs/screenshots` are produced by `tools/screenshots/update-screenshots.ps1`: it builds the package, starts Delphi on a temporary profile with a small driver package, runs the `OrderDesk` demo under the debugger and saves a picture of every tab and of the HTML report, in English and Turkish. Your own Delphi settings are not touched. Run it after a change that alters how the panel looks, and check the pictures before committing them.

## License

[MIT](LICENSE)
