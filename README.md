# pcb_ai

**AI design assistant for Altium Designer.** You describe a circuit in
chat, or attach a picture or block diagram, and pcb_ai builds it in
Altium: real parts checked against their datasheets, an ERC-clean
schematic, then a routed, DRC-clean board and the fab package. It stops
for your approval at each important step.

It is a **Claude Code plugin** (CLI or the VS Code extension), and GitHub
Copilot Chat in VS Code can use the same plugin. It brings its own Python
and engine, and its Python libraries (numpy, scipy, matplotlib, ...) as
the pinned, hash-checked wheel files in `runtime\libraries-*.zip`, which
pip installs once per PC with no download. The PC needs only Altium
Designer and access to this GitHub repository: no PyPI, no proxy or pip
settings. Nothing has to be registered inside Altium.

## Install (once per PC)

You need: Windows 10/11, **Altium Designer** (licensed), **Claude Code**
(the VS Code extension or the CLI), and read access to this repository
(ask for it).

**One line, no download (recommended).** Open **Windows PowerShell** and
run:
```powershell
irm https://raw.githubusercontent.com/Aka8sh3/pcb_ai-plugin/main/Install-pcb_ai.ps1 | iex
```
This fetches the installer from this repository and runs it straight away.
Nothing is saved to disk, so Windows shows no "Unknown Publisher" security
warning. No admin rights needed.

**Or save the installer and run it.** Save `Install-pcb_ai.ps1` from
this repository, then in PowerShell:
```powershell
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\Downloads\Install-pcb_ai.ps1"
```
If Windows shows an "Open File - Security Warning" (because the file was
downloaded), right-click it → **Properties** → tick **Unblock** → OK, or
run `Unblock-File "$env:USERPROFILE\Downloads\Install-pcb_ai.ps1"` first.

It checks Altium, Git and Claude Code, installs the plugin and its Python
libraries from the plugin itself (about a minute, no PyPI), makes GitHub
Copilot Chat in VS Code load it too, removes an older eda-agent set-up
(listed in `%USERPROFILE%\pcb_ai\old-setup-removed.json`), prepares
the Altium scripts and puts a **Start pcb_ai in Altium** shortcut on
the desktop. Git may open a browser once to sign you in to GitHub.
At the end the window waits for **Enter**, so you can read the result.
Options: `-NoCopilot`, `-KeepOld`, `-NoShortcut`, `-Yes`, `-Uninstall`,
`-NoPause` (close without waiting),
`-Wheelhouse <folder>` (install the libraries from another folder of
wheels).
Restart VS Code afterwards.

**By hand, in Claude Code:**
```
/plugin marketplace add https://github.com/Aka8sh3/pcb_ai-plugin.git
/plugin install pcb_ai@pcb_ai
```
Use the full https address: the short `Aka8sh3/pcb_ai-plugin` form
clones over SSH, which needs a GitHub SSH key. Restart Claude Code. The
first start installs the Python libraries in the background (about a minute)
and reports that the server is not ready yet; when it has finished, run
`/mcp` and reconnect *pcb_ai* (or restart Claude Code). It then
prepares `%USERPROFILE%\pcb_ai\` and the Altium scripts.

## Starting the bridge in Altium

Open Altium Designer, then either let pcb_ai start the bridge (it
asks first), or double-click **Start pcb_ai in Altium** on the
desktop. The **pcb_ai - Altium bridge** window appears in Altium.
Without the shortcut: **File → Open…** →
`%USERPROFILE%\pcb_ai\altium-scripts\Altium_API.PrjScr`, then **File
→ Run Script… → Altium_API → Dispatcher.pas → StartMCPServer**.

## Use

One skill does the whole flow and picks the part it needs. Claude Code
lists it as `/pcb_ai:pcb_ai` (type `/pcb_ai` and pick it).
In GitHub Copilot Chat use Agent mode and type `/pcb_ai`. The
examples below write it short:

- Attach a circuit picture and type `/pcb_ai build this`. pcb_ai
  names the topology, asks the key questions with defaults, runs
  worst-case design checks, finds real parts, reads each datasheet into a
  cited card, and shows the BOM before it builds. Stops: **spec → BOM →
  preview**.
- `/pcb_ai NMOS low-side switch, 3.3 V logic driving a 12 V load, project C:\Altium\nmos_switch`
- `/pcb_ai lay out C:\Altium\nmos_switch\nmos_switch.PrjPcb`. Stops:
  **board spec → placement → final board**.
- `/pcb_ai design a 24 V to 5 V 2 A buck board` runs both parts.
- Add **`quick`** for a fast draft or **`demo`** for a hands-free run.

You can also just ask in plain words ("draw this circuit in Altium"); the
skill starts by itself. Examples to try: `examples\block-diagrams\`.

## Your data

Everything pcb_ai learns stays on your PC in
`%USERPROFILE%\pcb_ai\`: `verified\` (parts that passed a full run,
reused first next time), `fab_profiles\` (fab-house capabilities with
their source), `runs\` (reports), and `altium-scripts\` + `workspace\`
(the Altium bridge). Updating or uninstalling the plugin keeps it.

## Part search keys (optional)

Without keys, parts are found by web search on manufacturer sites. For
stock and price, set user environment variables and restart Claude Code:
`MOUSER_API_KEY`, or `DIGIKEY_CLIENT_ID` + `DIGIKEY_CLIENT_SECRET`.

## Update and uninstall

- **Update:** run the installer again, or `/plugin marketplace update
  pcb_ai` in Claude Code; then restart VS Code. The new Altium
  scripts are deployed on the next start: in Altium, close the
  *Altium_API* script project (Projects panel → right-click → Close
  Project) and start the bridge again so Altium recompiles it.
- **New repository address:** when pcb_ai moves to another GitHub
  repository, run the new installer (or this one with `-Source <address>`).
  It notices that this PC installed from the old address and moves it to
  the new one; your data folder and the libraries stay.
- **Uninstall:** run the installer with `-Uninstall`, or
  `/plugin uninstall pcb_ai@pcb_ai`. Your data folder stays.
- **Coming from Boardwright** (pcb_ai's name up to 1.1.0rc9): run the
  installer. It removes the `boardwright` plugin and marketplace first,
  and pcb_ai copies your verified parts, fab profiles and run reports
  from `%USERPROFILE%\Boardwright` once. By hand instead:
  `/plugin uninstall boardwright@boardwright`,
  `/plugin marketplace remove boardwright`, then add the pcb_ai
  marketplace as above.

## Troubleshooting

Ask the AI to run **`pcb_ai_doctor`**: it checks the whole set-up
and names each fix.

| Symptom | Fix |
|---|---|
| "Close the other Altium_API.PrjScr …" | An older copy of the script project is open too. Projects panel → right-click it → **Close Project** |
| `version_match: false` with `stale_units` | Close the *Altium_API* script project in Altium and start the bridge again |
| Doctor warns that `altium` is also registered, or about old skill links | An older eda-agent set-up is still configured (only one server may drive Altium): run the installer again, or `"<python>" -I -m pcb_ai setup --clean-old` |
| Copilot does not show `/pcb_ai` | Check that **Chat › Plugins: Enabled** is on in VS Code settings and that **Chat: Plugin Locations** lists the pcb_ai folder; run the installer again |
| The server fails to start, or the doctor says "Python libraries missing" | They are not installed yet (or the install failed). In PowerShell: `& "<python>" -I -m pcb_ai packages install` (`<python>` = `runtime\python.exe` in the plugin folder); the log of a background install is next to `%LOCALAPPDATA%\pcb_ai\packages\cp312-*` |
| "pcb_ai: could not unpack ..." when the server starts | pcb_ai unpacks its code into `%LOCALAPPDATA%\pcb_ai\code` on the first start after an install or update. Check that the folder can be written (disk space, company folder rules), then reconnect the server (`/mcp`) |
| Updating says a folder is in use | Run the installer again (it frees the folder); if it still fails, close VS Code and run it again |

## Before using it on company designs

pcb_ai sends the design content you work on (schematics, part lists,
your prompts) to the AI service behind Claude Code, or behind GitHub
Copilot when you use it there. Use it on company
designs only where your company's AI and data policy allows that service.
Altium itself and your files stay on your PC.

## Credits and licence

pcb_ai is a prototype by Vishal Vijayan Nair. Copyright (c) 2026
Vishal Vijayan Nair. All rights reserved.

Third-party parts keep their own licences: the engine, which connects to
Altium, is a modified version of
[eda-agent](https://github.com/salitronic/eda-agent) by George Saliba
(Apache-2.0, `LICENSES/eda-agent/`); the bundled Python keeps its licence
in `runtime\`; the libraries pip installs carry theirs in their own folders.
