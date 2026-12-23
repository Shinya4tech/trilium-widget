<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128.png" width="112" alt="Trilium Widget icon">
</p>

<h1 align="center">Trilium Widget</h1>

<p align="center">Your Trilium journal, right on your Mac desktop.</p>

<p align="center"><img src=".github/assets/demo.png" alt="Demo Screenshot" width="600" /></p>

<p align="center"><a href="README.ja.md">日本語</a></p>

If you keep a daily to-do list in [Trilium Notes](https://github.com/TriliumNext/Trilium), you probably open your journal several times a day just to check what's left to do. I wanted to make that a little easier.

Trilium Widget brings today's checklist and a monthly view of your journal to the macOS desktop. Check off a task in the widget and the change is saved back to Trilium.

## What it does

- **Today's tasks:** view your checklist, see your progress, and check or uncheck items without opening Trilium.
- **Monthly journal:** see which dates have journal notes, with colored bars for notes that have color labels.
- **Three widget sizes:** small for tasks, medium for tasks and a calendar side by side, and large for both stacked vertically.
- **Quick editing:** click the edit button to open a small native window where you can edit text and add tasks.
- **Your own journal layout:** use a heading called `Todo` or choose a different one in settings.
- **English and Japanese:** follow the system language or pick one in the app.

It's built with SwiftUI, WidgetKit and App Intents. It uses WidgetKit's normal refresh schedule and caches monthly data rather than running a continuous background polling process.

## Installation

This is currently a **build-from-source** project. There is no notarized installer available.

### Requirements

- macOS 14 Sonoma or later
- Xcode 16 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- An Apple development team configured in Xcode (for local development signing)
- A reachable Trilium server over HTTPS and an ETAPI token

Trilium v0.104.0 is the version used during development. Other versions may work, but haven't been verified.

### Build

Clone this repository or download its source ZIP from GitHub.

If you use Homebrew, install XcodeGen with:

```sh
brew install xcodegen
```

In the project directory, run:

```sh
./setup.sh YOUR_TEAM_ID
```

Replace `YOUR_TEAM_ID` with your 10-character Apple Team ID. Use your own development team, not someone else's ID. The script creates a local signing configuration, generates the Xcode project and opens it.

In Xcode, select the **TriliumTodo** scheme and **My Mac**. Make sure both the app and widget extension use the same development team and App Group. Run the app with **⌘R**.

Alternatively, once signing is configured, you can build from the terminal:

```sh
./build.sh
```

The development-signed app will be placed in `dist/Trilium Widget.app` for local use. If automatic signing needs attention, open the project in Xcode and resolve it for both targets before trying again.

## Connect to Trilium

1. In Trilium, create an ETAPI token from its settings.
2. In your daily journal template, create a heading (for example, `Todo`) and put a checklist under it using Trilium's checklist tool.
3. Open Trilium Widget, enter your server URL (for example, `https://trilium.example.com`, without `/etapi`) and token, and save.
4. Right-click the Mac desktop, choose **Edit Widgets**, search for **Trilium Widget** and add the size you want.

Your journal can look something like this:

```markdown
## Todo

- [ ] Review notes
- [x] Check email
- [ ] Plan tomorrow

## Journal

The rest of your daily note goes here.
```

The configured heading must be an actual heading in the note, not just a bold paragraph.

## Good to know

- Checkbox changes happen in the widget. Text editing and adding items happen in the companion app.
- Automatic refresh is scheduled through WidgetKit, so changes made on another device might take a while to appear. Use the refresh button if needed.
- Calendar bars represent existing daily notes and their immediate child notes. Supported color labels include `#color` and the legacy `#calendar:color`. macOS may render widgets in monochrome.
- Deleting and reordering tasks aren't supported yet. Richly formatted items can be checked, but text editing is restricted to preserve formatting.
- The app connects directly to your Trilium server. The ETAPI token is stored locally in the shared app-group container with restricted file permissions, not in Keychain.
- Back up your notes and test with a sample checklist first. The app checks for stale edits, but simultaneous changes from another client can still conflict.

## Development

The Xcode project is generated from `project.yml`. Edit that file to change build settings and regenerate with XcodeGen. The app icon is already included in the asset catalog.

Run the parser and calendar tests on a Mac:

```sh
./test.sh
```

Bug reports and pull requests are welcome. For sync issues, include your macOS and Trilium versions, widget size and the steps to reproduce. Please remove private note content, server addresses and tokens from logs or screenshots.

## License

[MIT](LICENSE) © 2026 Shinya4tech

Trilium Widget is an independent project and is not affiliated with Trilium Notes or Apple.
