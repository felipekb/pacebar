# PaceBar

A native macOS menu bar app for Codex and Claude Code. Use either account or both. By default, the menu bar shows **what’s left now**, with Codex first when both are connected. Click a provider in the panel for exact amounts, the reset in local time, and the math behind the forecast.

![PaceBar’s Forecast, Dials, and Compact layouts](Designs/layouts.png)

Open [Designs.html](Designs.html) for the interactive design preview. It uses rounded example balances and a fixed date, so changing scenarios never makes a network request.

## Connect an account

Click the PaceBar icon. If a CLI is missing or signed out, its card shows the steps you need. Click a command to copy it, run it in Terminal, then choose **Check again** after signing in. PaceBar never runs install or sign-in commands for you.

| Provider | Install with Homebrew if needed | Sign in |
| --- | --- | --- |
| [Codex](https://developers.openai.com/codex/cli/) | `brew install --cask codex` | `codex login` with ChatGPT |
| [Claude Code](https://code.claude.com/docs/en/quickstart) | `brew install --cask claude-code` | `claude auth login` with your Claude account |

The **Setup guide** links include other installation methods. Only accounts with a reading appear in the menu bar. When neither is set up, click PaceBar’s three-bar icon to see the instructions. A signed-in account whose plan reports no personal limit gets a separate explanation in the panel.

![Menu bar with only Codex, only Claude Code, or neither account set up](Designs/menu-bar.png)

## Desktop widgets

Open PaceBar once, then **right-click the desktop → Edit Widgets → PaceBar**. Drag a widget onto the desktop or into Notification Center.

![PaceBar widgets showing balances, forecasts and usage targets in three sizes](Designs/widgets.png)

- **Small** shows the percentage left for each provider.
- **Medium** adds projected usage at reset and flags an early cutoff.
- **Large** includes credit balances, projected unused amounts, current pace and targets.

Click the widget to open PaceBar. On Medium and Large, click a provider for its details. Keep the menu bar app running for new readings. If a widget says **Open PaceBar**, click it or choose **… → Desktop widgets → Refresh Widgets**. macOS controls when each update appears.

For an additional panel that follows the menu bar immediately, choose **… → Desktop widgets → Pin an Extra Panel**. Drag it to move it. Right-click to resize, refresh or remove it. Its position and size are saved separately from macOS widgets.

## Where the numbers come from

| Provider | CLI source | What PaceBar reads |
| --- | --- | --- |
| Codex | `account/rateLimits/read` | The individual allowance’s `used`, `limit`, and `resetsAt` |
| Claude Code | `get_usage`, the structured `/usage` response | Monthly credits spent and the cap, or the spend in the currency the account reports |

These are account-level allowances. Work on other devices or in other apps can count when it draws on the same plan. Each provider defines its own credits. A credit is not necessarily a dollar. Claude Code’s `/cost` is a session estimate and isn’t used here. PaceBar does no local token counting or model pricing.

## Controls

- Click the menu bar icon to open or close PaceBar. **⌘R** refreshes both providers.
- **… → Layout** switches between Forecast, Dials, and Compact. Compact also switches the menu bar to one ring per available account.
- **… → Menu bar** shows remaining percentages now, remaining percentages at reset (clock icon), or rings.
- **… → Open at login** and **Month-end reminder** are opt-in. The reminder requires macOS notification permission.

## Forecast

PaceBar uses the active monthly allowance for each account. It divides usage so far by the elapsed fraction of that cycle. For example, spending 30% halfway through a month projects 60% used and 40% unused at reset. The target is the remaining balance divided by time left, including partial days. It switches to an hourly rate during the final day and a per-minute rate in the final hour.

The panel flags a projected early cutoff, or more than 10% likely to go unused in the last week. With reminders enabled, a successful check in the final three days can send one reminder per provider per cycle. These are estimates based on the month so far. Model prices vary, so amounts use each provider’s credits or currency. The two balances are separate.

Codex supplies a reset timestamp. If Claude Code only supplies a monthly cap, PaceBar marks the reset as estimated and uses the first of the next month at 00:00 UTC. Rolling five-hour or weekly limits appear without a monthly extrapolation. A new cycle needs an hour of data before the first forecast.

## Running locally

Requires macOS 14+ and Swift 6 from Apple’s Command Line Tools. You can open PaceBar before installing either CLI. PaceBar looks in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, and `/bin`. The Claude CLI must support the `get_usage` control request.

```sh
make test       # Offline fixtures and CLI protocol tests
make previews   # Menu bar and widget renders, interactions, and data handoff tests
make check      # Live, read-only diagnostic; succeeds when both CLIs report usage
make run        # Build, ad-hoc sign, install in ~/Applications, and open
```

Quit an existing copy before installing a new build. The Makefile builds the WidgetKit extension, signs it, and embeds it in the signed app. To remove PaceBar, remove its desktop widgets, turn off Open at login, quit via **… → Quit PaceBar**, and move `~/Applications/PaceBar.app` and `~/Library/Caches/local.pacebar.PaceBar/` to the Trash.

## Data and refreshes

PaceBar asks `codex app-server --stdio` for `account/rateLimits/read` and Claude Code for `get_usage` with `skip_behaviors: true`. No model prompts or token-counting requests are sent. Authentication stays with the CLIs. Preferences and reminder reset dates are stored in user defaults.

After a refresh, PaceBar replaces `~/Library/Caches/local.pacebar.PaceBar/widget-v1.json` with an owner-only snapshot of each primary allowance, observation time, freshness flag and which providers need setup. The sandboxed extension has read-only access to that file. It makes no CLI or network requests. The widget marks readings as last known after a failed check or 30 minutes, hides their forecasts, and drops each balance at reset or after 24 hours, whichever comes first. Signing out clears that provider’s balance on the next check.

The app checks on launch and about every five minutes while the display is awake. Reopening or waking can refresh readings older than two minutes and retry providers awaiting setup after ten seconds. Each CLI runs independently. On a connection failure, a previously successful reading is labeled as stale until the window resets. A rate-limited check backs off for 15 minutes.

The provider marks come from [Lobe Icons](https://github.com/lobehub/lobe-icons) under the [MIT license](Resources/Icons-LICENSE.txt).
