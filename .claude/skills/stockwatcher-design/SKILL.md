---
name: stockwatcher-design
description: StockWatcher app design work - where colors and styles live, how to check chart palettes with the dataviz validator, and how to verify SwiftUI changes when no iOS simulator is available. Use for any screen, chart, color or layout change in this app.
---

# StockWatcher design

## Where the design lives
- Colors: `StockWatcher/Common/Tone.swift`, for the app and the widgets, each with a light and a dark value. Text colors (`up`, `down`, `caution`, `soft`) read at 4.5:1 or better on a card. Mark colors (`upMark`, `downMark`, `cautionMark`, the blues) are only for lines, bars and dots.
- Use `.soft` for secondary text, `ChangeText` for a change with its direction, `Fmt.money` for amounts, and `CautionNote`, `MoreInfo` and `FigureRow` (`App/Theme.swift`) in cards.
- Accent color: `StockWatcher/App/Assets.xcassets/AccentColor.colorset`.
- Backgrounds and plain text use system colors (`.primary`, `Color(.systemGroupedBackground)`, `Color(.secondarySystemGroupedBackground)`).
- No shadows, gradients or glow in lists: they made scrolling stutter.

## Charts: check the palette before using it
Run the `dataviz` skill's validator on any categorical palette before a chart ships. Do not judge colorblind safety by eye.

The PANTONE set below, which the app used before `Tone`, fails as a categorical chart palette (checked 2026-12-09):
classicBlue `#0F4C81`, marigold `#FDAC53`, aquaSky `#7BC4CF`, vivaMagenta `#BE3455`, greenery `#88B04B`.
- Light (white surface): Classic Blue and Marigold are outside the lightness band, Aqua Sky is below the chroma floor (reads gray), and three colors are below 3:1 contrast.
- Dark (`#191919`): Classic Blue is below 3:1, and four colors are outside the lightness band.

For series colors, use the dataviz reference palette (`references/palette.md` in that skill), which passes the validator. Up and down (green and coral) are a diverging pair, not a categorical set, so don't validate them as one.

## Verifying UI changes
- The container has no iOS simulator (it needs macOS). The visual check is CI: `.github/workflows/ios.yml` runs `StockWatcher/UITests/ScreenshotTests.swift` and publishes the screenshots to the `ci-screenshots` branch.
- Ordinary builds take no screenshots, because they add about 16 minutes. Start them by hand, when they're wanted: `gh api -X POST repos/<owner>/<repo>/actions/workflows/ios.yml/dispatches -f ref=<branch> -f 'inputs[screenshots]=true'`.
- Read the new screenshots before saying how a UI change looks. Without them, say it hasn't been seen.
- Build and unit tests run in CI too. Don't claim a UI change works until the run is green.

## Rules
- Keep to the existing system and semantic colors unless the task asks for a brand palette.
- A chart with two or more series needs a legend or direct labels, and a table or visible labels where the validator reports a contrast warning.
- Don't add a dependency for a design task.
