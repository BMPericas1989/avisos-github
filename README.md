# GitHub Alerts (avisos-github)

**English** | [Español](README.es.md)

A tiny **Windows** tool that pops up a notification the moment someone pushes a commit or opens a pull request in your GitHub repositories, and shows the status of every PR at a glance.

No install needed: it runs on PowerShell, which ships with Windows 10/11. No servers, no telemetry.

## Features

- **Pop-up alert** (with a subtle sound) for every new commit or pull request. It stays on screen until you close it; click it to open the PR or commit in your browser.
- **Activity panel**: click the tray icon to see colour-coded cards for each PR:

  | Colour | Status |
  |---|---|
  | Green | Mergeable (no conflicts, checks passed) |
  | Red | Conflict with the base branch |
  | Purple | Merged |
  | Amber / orange | Checks running / failing |
  | Blue | Needs review |
  | Grey | Closed or draft |

  Filters: All, Pull requests, Conflicts.
- **Live status**: it re-checks open PRs every minute and alerts you when one gets conflicts, becomes ready to merge, fails a check, or is merged.
- **Dynamic tray icon** showing the number of open PRs: red if any has conflicts, amber if something is pending, green if everything is clean.
- Bot PRs and commits (dependabot, etc.) are hidden by default.
- UI in **English and Spanish** (auto-detected from Windows, or set it in the config).

> Alerts can take 1-2 minutes to arrive: that is a limit of GitHub's events API.

## Setup

1. Download the project (**Code → Download ZIP**) and unzip it. Do not run it from inside the zip.
2. Copy `config.example.json` to `config.json`.
3. Create a GitHub token (see below) and edit `config.json`:

   ```json
   {
     "token": "ghp_xxxxxxxxxxxx",
     "repos": ["owner/repo1", "owner/repo2"],
     "segundos": 60,
     "ignorarUsuarios": ["your-username"],
     "incluirBots": false,
     "sonido": true,
     "idioma": "auto"
   }
   ```

   | Field | Purpose |
   |---|---|
   | `token` | Your personal GitHub token |
   | `repos` | Repositories to watch, as `owner/name` |
   | `segundos` | How often to poll GitHub |
   | `ignorarUsuarios` | Users whose commits/PRs should not alert you (e.g. yourself) |
   | `incluirBots` | `true` to also show bot PRs and commits |
   | `sonido` | `false` to mute the sound |
   | `idioma` | `"en"`, `"es"` or `"auto"` |

4. Double-click `iniciar.vbs`. An icon appears next to the clock.

If Windows blocks the file (Smart App Control), remove the download mark:

```powershell
Get-ChildItem .\ | Unblock-File
```

To start it with Windows: press `Win + R`, type `shell:startup` and put a shortcut to `iniciar.vbs` there.

## Creating the token

**Option A: classic token (easiest)**
1. Go to <https://github.com/settings/tokens> → *Generate new token (classic)*.
2. Tick only the `repo` scope and generate it (`ghp_...`).
3. If the repo belongs to an organization with SSO, click *Configure SSO* next to the token and authorize it.

**Option B: fine-grained token (read-only, safer)**
1. Go to <https://github.com/settings/personal-access-tokens> → *Generate new token*.
2. Resource owner: your user or organization. Select the repos to watch.
3. Permissions, all *Read-only*: **Contents**, **Pull requests** and **Checks**.

The token is personal. **Never commit or share it**; `config.json` is in `.gitignore` for that reason.

## Usage

- Left-click the tray icon to open the panel. Right-click for *Open panel* / *Exit*.
- Activity is saved in `actividad.json` and survives restarts.
- If something goes wrong, run it with the console visible to see errors:

  ```powershell
  powershell -ExecutionPolicy Bypass -File .\avisos-github.ps1
  ```

## Privacy

Everything runs on your PC. Your token is only sent to `api.github.com`.

## Contributing

Translations are welcome: add a language to the `$S` table at the top of `avisos-github.ps1` and a `README.xx.md`. Pull requests are open.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
