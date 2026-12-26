# iPad Control Center

A touch controller for coding on a Mac, designed for an older iPad in landscape orientation.

**Status** — Planning. There is no runnable app yet.

## First milestone

Open the control surface in Safari, pair it with the Mac, and tap **Waiting** to focus a coding agent in Herdr without answering its prompt. Show which space, tab and pane received focus.

- Keep pane, tab and space navigation within reach on every page.
- Use large touch targets and visible previous and next buttons.
- Show when the Mac disconnects and disable actions until the connection returns.

## Project boundaries

This is a standalone project with its own source, dependencies and releases. It does not require Herdr Deck, Ulanzi Studio or a physical deck.

The planned Mac service will communicate directly with Herdr Desktop and Herdr Core. It will keep credentials on the Mac and accept only predefined actions from paired devices. The iPad will handle display and touch input.

## Later features

- Reusable prompts for idle Claude Code and Codex sessions
- Project shortcuts for tests, development servers and Git
- Usage monitoring for Claude, Codex and local oMLX models
- macOS app switching and window controls
