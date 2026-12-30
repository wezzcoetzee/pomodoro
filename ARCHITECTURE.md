# Architecture

Pomodoro is a macOS 14+ menu bar focus timer for one person on one Mac. It is a single process with no backend: AppKit owns the status item and windows, SwiftUI draws their contents, and one `AppModel` connects them to a timer engine, a local history store and preferences.

Features, build commands and folder layout are in the [README](README.md). Product intent is in [PRODUCT.md](PRODUCT.md) and the design system in [DESIGN.md](DESIGN.md). [PLAN.html](PLAN.html) is the original build plan (2026-07-17) and predates later changes.

## Topology

```mermaid
flowchart TD
    delegate["AppDelegate"]
    subgraph ui["Shell and surfaces"]
        status["Status item"]
        surface["Timer surface"]
        orb["Floating orb"]
        windows["Settings and onboarding windows"]
    end
    model["AppModel"]
    engine["TimerEngine"]
    store["SessionStore"]
    prefs["Preferences"]
    alerts["AlertCenter"]
    db[("SwiftData")]
    defaults[("UserDefaults")]
    macos["macOS notifications and sounds"]
    login["macOS login items"]
    browser["Default browser"]

    delegate -->|"ticks every second"| engine
    delegate -->|"creates and wires"| ui
    status -->|"toggles"| surface
    status -->|"observes"| engine
    ui -->|"reads and sends actions"| model
    orb -->|"opens"| surface
    windows -->|"edit settings"| prefs
    model -->|"commands"| engine
    model -->|"records"| store
    model -->|"alert and sound events"| alerts
    model -->|"opens ticket links"| browser
    store --> db
    prefs --> defaults
    prefs -->|"registers"| login
    alerts --> macos
```

| Part | Job | Where |
| --- | --- | --- |
| `AppDelegate` | Composition root: builds everything, wires callbacks, drives the one-second tick | [App](Sources/Pomodoro/App) |
| Status item | Menu bar icon, countdown and right-click menu | [StatusItemController](Sources/Pomodoro/Shell/StatusItemController.swift) |
| Timer surface | Shows the timer as a popover, pinned panel or mini card | [SurfaceController](Sources/Pomodoro/Shell/SurfaceController.swift), [SurfaceRootView](Sources/Pomodoro/Surfaces/SurfaceRootView.swift) |
| Floating orb | Corner timer that escalates the longer no block is started | [OrbController](Sources/Pomodoro/Shell/OrbController.swift), [OrbPresence](Sources/Pomodoro/Core/OrbPresence.swift) |
| `AppModel` | What views observe; owns the active session and turns phase outcomes into history, alerts and celebration | [AppModel](Sources/Pomodoro/Surfaces/AppModel.swift) |
| `TimerEngine` | Phase and run-state machine | [TimerEngine](Sources/Pomodoro/Core/TimerEngine.swift) |
| `SessionStore` | History, daily counts and streaks | [SessionStore](Sources/Pomodoro/Core/SessionStore.swift) |
| `Preferences` | Settings, including the login item | [Preferences](Sources/Pomodoro/Core/Preferences.swift) |
| `AlertCenter` | Banners, system sounds and the optional peon sounds | [AlertCenter](Sources/Pomodoro/Shell/AlertCenter.swift), [PeonSoundPack](Sources/Pomodoro/Shell/PeonSoundPack.swift) |

## Main flow

A focus block from start to finish:

```mermaid
sequenceDiagram
    actor User
    participant UI as Surface or orb
    participant Model as AppModel
    participant Engine as TimerEngine
    participant Store as SessionStore
    participant Alerts as AlertCenter

    User->>UI: Start focus
    UI->>Model: startSession or quickStart
    Model->>Store: beginSession
    Model->>Engine: start
    loop Every second, from AppDelegate
        Engine->>Engine: tick compares the clock with the deadline
    end
    Engine->>Model: onPhaseFinished
    Model->>Store: recordBlock
    Model->>Alerts: focus ended or cycle complete
    Model-->>UI: celebration with streak and today's count
```

The session stays open across breaks and later focus blocks until the user ends it or quits.

## Lifecycle

`TimerEngine` tracks a phase (idle, focus, short break, long break) and, separately, this run state:

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> running: "start"
    running --> paused: "pause"
    paused --> running: "resume"
    running --> ready: "phase ends or skip, auto-advance off"
    running --> running: "phase ends or skip, auto-advance on"
    paused --> ready: "skip, auto-advance off"
    paused --> running: "skip, auto-advance on"
    ready --> running: "start, or skip with auto-advance on"
    ready --> ready: "skip, auto-advance off"
    running --> idle: "end session"
    paused --> idle: "end session"
    ready --> idle: "end session"
```

## Boundaries and constraints

**Timer and history**

- Remaining time comes from a wall-clock deadline, not from counting ticks, so sleep and late timers do not stretch a block. Core types take an injected clock for tests.
- History records focus blocks only. A block that is skipped or cut short is logged as not completed; counts and streaks use completed blocks, dated by when each started. The history list instead groups whole sessions by session start, so its per-day totals can differ from the chart's for a session that crosses midnight.
- A skipped focus block does not advance the cycle, alert or celebrate.
- A block starts when its phase starts running, not when the previous break ended. Resuming from pause keeps the original start.
- `SessionStore` caches its fetches and clears them only on its own writes. A second writer to the store would leave counts stale.
- If the history store fails to open, the app runs with an in-memory one and that run's sessions are lost.

**Windows**

- Only one timer surface shows at a time. The floating orb is separate and can show alongside it.
- Changing or closing a surface never touches the timer, which lives outside all of them.
- The app is menu bar only (`LSUIElement`) and opens its own windows through AppKit. SwiftUI's `Settings` scene cannot be shown from such an app on macOS 14+.

**Preferences and system**

- The alert master switch silences banners, not sounds.
- `CyclePreset` and `AlertPolicy` are stored as JSON. If one fails to decode, for example after adding a required field, the user's saved value is silently replaced by the default or the older per-alert keys.
- Launch at login is read from macOS each time, never saved, because System Settings can change it.
- Tickets are parsed from the typed text and only ever opened as links; there is no Jira or GitHub API or sign-in.

**Build and capture**

- [project.yml](project.yml) is the source of truth; the Xcode project is generated from it and not committed.
- Builds must stay at least ad-hoc signed. macOS will not register an unsigned bundle for notifications, so the permission prompt never appears.
- Screenshot mode (debug builds only, [ScreenshotMode](Sources/Pomodoro/App/ScreenshotMode.swift)) writes to its own preferences suite and an in-memory history. The engine's cycle preset still comes from the app's standard defaults, so capture with [capture.sh](screenshots/capture.sh): its separate bundle id keeps the installed app's settings out.

## Key decisions

| Chosen | Instead of | Why |
| --- | --- | --- |
| A separate `NSPanel` for the pinned surface | Detaching the popover | Detaching an `NSPopover` is fiddly |
| Skip logs the block as not completed | Counting it | Skipped blocks were being counted as done |
| `AppModel` clears the celebration on a timer | The overlay dismissing itself | The mini card and a closed popover have no overlay, so the moment would go stale |
| Peon sounds come from a user folder, `~/Library/Application Support/Pomodoro/PeonSounds` | Shipping audio | The Warcraft lines are copyrighted |
