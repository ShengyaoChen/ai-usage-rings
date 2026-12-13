<img src="docs/icon.png" width="96" alt="">

# AI Usage Rings

A small Mac menu bar app that shows how much of your Claude and ChatGPT limits you've used.

<img src="docs/menubar.png" width="225" alt="Menu bar icon: two nested rings, or two rings with numbers, on dark and light menu bars">

The outer ring is Claude and the inner ring is ChatGPT. Click the icon for the 5-hour and weekly limits, and when each one resets.

<img src="docs/dropdown.png" width="280" alt="Dropdown showing 5-hour and weekly usage for Claude and ChatGPT">

*Sample numbers shown.*

## What you need

- macOS 14 or later. It has only been tested on macOS 27 with Apple silicon.
- Xcode 26 or later, to build it.
- For Claude: [Claude Code](https://code.claude.com), or the Claude desktop app with Claude Code in it.
- For ChatGPT: [Codex](https://developers.openai.com/codex), or the ChatGPT desktop app with Codex in it.

You can use just one of the two services.

## Install

```bash
./build.sh
ditto "AI Usage Rings.app" "/Applications/AI Usage Rings.app"
open "/Applications/AI Usage Rings.app"
```

If you're already signed in to Claude Code or Codex, your usage appears by itself. Otherwise click **Sign in…**, which opens the normal login page in your browser.

## Settings

- **Gear menu:** launch at login, show or hide the numbers, and how often to check (1 to 60 minutes, 3 by default).
- **⋯ on each row:** hide the service, or sign out. Signing out also signs you out of Claude Code or Codex.

## Privacy

- The app never sees or stores your password or login. Claude Code and Codex handle both; the app asks them for your usage.
- It has no analytics and no server of its own.
- Checking usage sends no prompts, so it doesn't use up your limits.

## Good to know

- Claude's numbers come from a Claude Code request that doesn't appear to be documented. ChatGPT's come from the [Codex app server](https://developers.openai.com/codex/app-server). An update to either tool could break the display.
- The percentages are the ones each company reports for your plan. The app doesn't count tokens itself.
- The build is signed only for local use, not notarized by Apple.

## Development

```bash
swift test
"AI Usage Rings.app/Contents/MacOS/UsageRings" --demo    # sample numbers
"AI Usage Rings.app/Contents/MacOS/UsageRings" --probe   # print your real usage once
```

`AppIcon.icon` opens in Icon Composer, which comes with Xcode.

## Not affiliated

This is an unofficial project, not made or endorsed by Anthropic or OpenAI. Claude and ChatGPT are trademarks of their owners. The app shows their icons from the apps installed on your Mac and doesn't include copies in its code; the screenshot above shows them for illustration.

## License

[MIT](LICENSE)
