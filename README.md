<img src="docs/app-icon.png" width="84" alt="">

# AI Usage Rings

Ever been deep in something with Claude or ChatGPT and suddenly hit your limit? This little Mac menu bar app shows how close you are, so it's not a surprise.

It's just rings. The fuller the ring, the more you've used.

<img src="docs/menubar-open.png" width="640" alt="AI Usage Rings in the menu bar with its dropdown open, showing Claude at 42% and ChatGPT at 76%">

<sub>Shown with sample numbers.</sub>

## Pick your look

There are two modes. Switch any time with **Show percentages in menu bar** in the gear menu.

| | Nested rings | Rings with numbers |
|---|:---:|:---:|
| **Dark&nbsp;mode** | <img src="docs/menubar-nested-dark.png" width="75" alt="Coral outer ring, white inner ring"> | <img src="docs/menubar-numbers-dark.png" width="114" alt="Coral ring with 42 inside, white ring with 76 inside"> |
| **Light&nbsp;mode** | <img src="docs/menubar-nested-light.png" width="75" alt="Coral outer ring, black inner ring"> | <img src="docs/menubar-numbers-light.png" width="114" alt="Coral ring with 42 inside, black ring with 76 inside"> |
| **What's&nbsp;what** | One tiny icon. The **outer ring is Claude**, the **inner ring is ChatGPT**. | Two rings with the percentage inside. **Left is Claude**, **right is ChatGPT**. |
| **Best&nbsp;if** | Your menu bar is already packed. | You want the number at a glance. |

The colors follow your menu bar by themselves: ChatGPT is white on dark and black on light, while Claude is always coral. Can't remember which is which? Hover over the icon.

Only use one of them? You'll get a single ring, with its number inside, or a **C** or **G** if numbers are off.

The menu bar shows your current session, which is usually the 5-hour limit.

Once you hit 90%, the ring empties and spins back up to your number after each check, so you know you're getting close.

## Click for the details

| Dark mode | Light mode |
|:---:|:---:|
| <img src="docs/dropdown-dark.png" width="290" alt="Dropdown in dark mode, with 5-hour and weekly rings for Claude and ChatGPT"> | <img src="docs/dropdown-light.png" width="290" alt="The same dropdown in light mode"> |

You get the 5-hour and weekly limits for each service, and when they reset. On macOS 26 or later it's all Liquid Glass, so a bit of your desktop shines through. Older versions get a simpler, flat look.

From here you can also:

- Click the **Claude or ChatGPT icon** to open that app.
- Click the **refresh arrow** to check right now. Hover over it to see how old the numbers are.
- Use the **gear** to launch at login, switch modes, change how often it checks (every 3 minutes by default), or quit
- Use the **⋯** on a panel to hide that service or sign out

## Get it running

You'll need:

- A Mac with Apple silicon (M1 or later)
- macOS 14 or later (I've only tried it on macOS 27)
- For Claude: [Claude Code](https://code.claude.com), or the Claude desktop app with Claude Code in it
- For ChatGPT: [Codex](https://developers.openai.com/codex), or the ChatGPT desktop app with Codex in it

### With Homebrew

```bash
brew install --cask shengyaochen/tap/ai-usage-rings
```

Then open **AI Usage Rings** from your Applications folder. macOS will block it the first time, so see steps 3 and 4 below. To update later, run `brew upgrade --cask ai-usage-rings`.

### Or download it

1. Grab the `.dmg` from the [latest release](https://github.com/ShengyaoChen/ai-usage-rings/releases/latest).
2. Open it and drag **AI Usage Rings** into **Applications**.
3. Open the app. The first time, macOS will block it, because it isn't notarized by Apple.
4. If you're happy to trust it, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once per version.

Not comfortable with that? Totally fair. Build it yourself instead.

### Or build it yourself

You'll need Xcode 26 or later. Then:

```bash
git clone https://github.com/ShengyaoChen/ai-usage-rings.git
cd ai-usage-rings
./build.sh
ditto "AI Usage Rings.app" "/Applications/AI Usage Rings.app"
open "/Applications/AI Usage Rings.app"
```

### Sign in

Already signed in to Claude Code or Codex? Your usage just shows up. If not, click **Sign in…** and log in through your browser as usual.

## Is it safe?

- **It never sees your password or login.** Claude Code and Codex take care of that. The app just asks them how much you've used.
- **No tracking.** There are no analytics, and the app has no server of its own.
- **It doesn't eat into your limits.** Checking usage doesn't send any prompts.

One heads-up: signing out here also signs you out of Claude Code or Codex. If you just want a service out of sight, use **Hide**.

## Small print

- Claude's numbers come from a Claude Code request that doesn't seem to be documented, and ChatGPT's come from the [Codex app server](https://developers.openai.com/codex/app-server). If either one changes, the app might break until it's fixed.
- The percentages come straight from each company. The app doesn't count tokens itself.
- This is an unofficial project, not made or endorsed by Anthropic or OpenAI. Claude and ChatGPT are trademarks of their owners. The app uses the icons from the apps on your Mac rather than shipping its own copies.

## Want to tinker?

```bash
swift test
"AI Usage Rings.app/Contents/MacOS/UsageRings" --demo    # play with sample numbers
"AI Usage Rings.app/Contents/MacOS/UsageRings" --probe   # print your real usage once
```

The app icon is `AppIcon.icon`, which opens in Icon Composer (it comes with Xcode).

Found a bug or have an idea? Open an issue!

## License

[MIT](LICENSE). Do what you like with it.
