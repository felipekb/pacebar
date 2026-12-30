# PaceBar

A native macOS menu bar app for the allowances reported by Codex and Claude Code. The two percentages show **what’s left now**, with Codex first. Click either provider in the panel for exact amounts, the reset in local time, and the math behind the forecast.

![PaceBar’s Forecast, Dials, and Compact layouts](Designs/layouts.png)

Open [Designs.html](Designs.html) for the interactive design preview. It uses rounded example balances and a fixed date, so changing scenarios never makes a network request.

## Where the numbers come from

| Provider | CLI source | What PaceBar reads |
| --- | --- | --- |
| Codex | `account/rateLimits/read` | The individual allowance’s `used`, `limit`, and `resetsAt` |
| Claude Code | `get_usage`, the structured `/usage` response | Monthly credits spent and the cap, or the spend in the currency the account reports |

These are account-level allowances. Work on other devices or in other apps can count when it draws on the same plan. Each provider defines its own credits. A credit is not necessarily a dollar. Claude Code’s `/cost` is a session estimate and isn’t used here. PaceBar does no local token counting or model pricing.

## Controls

- Click the menu bar icon to open or close PaceBar. **⌘R** refreshes both providers.
- **… → Layout** switches between Forecast, Dials, and Compact. Compact also switches the menu bar to two rings.
- **… → Menu bar** shows remaining percentages now, remaining percentages at reset (clock icon), or rings.
- **… → Open at login** and **Month-end reminder** are opt-in. The reminder requires macOS notification permission.

## Forecast

PaceBar uses the active monthly allowance for each account. It divides usage so far by the elapsed fraction of that cycle. For example, spending 30% halfway through a month projects 60% used and 40% unused at reset. The target is the remaining balance divided by time left, including partial days. It switches to an hourly rate during the final day and a per-minute rate in the final hour.

The panel flags a projected early cutoff, or more than 10% likely to go unused in the last week. With reminders enabled, a successful check in the final three days can send one reminder per provider per cycle. These are estimates based on the month so far. Model prices vary, so amounts use each provider’s credits or currency. The two balances are separate.

Codex supplies a reset timestamp. If Claude Code only supplies a monthly cap, PaceBar marks the reset as estimated and uses the first of the next month at 00:00 UTC. Rolling five-hour or weekly limits appear without a monthly extrapolation. A new cycle needs an hour of data before the first forecast.

## Running locally

Requires macOS 14+, Swift 6 from Apple’s Command Line Tools, and signed-in `codex` and `claude` CLIs. PaceBar looks in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, and `/bin`. The Claude CLI must support the `get_usage` control request.

```sh
make test       # Offline fixtures and CLI protocol tests
make previews   # Native light/dark renders and state checks in .build/previews
make check      # Live, read-only usage check using the local CLI accounts
make run        # Build, ad-hoc sign, install in ~/Applications, and open
```

Quit an existing copy before installing a new build. To remove PaceBar, turn off Open at login, quit via **… → Quit PaceBar**, and move `~/Applications/PaceBar.app` to the Trash.

## Data and refreshes

PaceBar asks `codex app-server --stdio` for `account/rateLimits/read` and Claude Code for `get_usage` with `skip_behaviors: true`. No model prompts or token-counting requests are sent. Authentication stays with the CLIs. PaceBar keeps the current readings in memory and stores only preferences and reminder reset dates in user defaults.

The app checks on launch and about every five minutes while the display is awake. Reopening or waking can refresh readings older than two minutes. Each CLI runs independently. On a connection failure, a previously successful reading is labeled as stale until the window resets. A rate-limited check backs off for 15 minutes.

The provider marks come from [Lobe Icons](https://github.com/lobehub/lobe-icons) under the [MIT license](Resources/Icons-LICENSE.txt).
