# ChatGuard

A free, open-source Roblox Studio plugin that finds code likely to be affected by Roblox's 2027 chat changes.

From May 2027, Roblox will require [platform-integrated chat](https://create.roblox.com/docs/chat/platform-integrated-chat) in every game. Your scripts will no longer be able to read player messages, and several chat APIs will stop working. ChatGuard lists the lines to look at, explains why, and suggests a fix.

- **Read-only.** It never edits your scripts.
- **Offline.** No network calls and no telemetry.
- **Not affiliated with Roblox**, and not endorsed by Roblox.

ChatGuard finds known code patterns. It cannot tell you that a game meets Roblox's rules. An empty result means "No known patterns found. This is not proof of compliance."

## Install

1. Download `ChatGuard.rbxm` from the [latest release](https://github.com/skipper-hack/chatguard/releases/latest), or build it yourself (below).
2. In Studio, open the **Plugins** tab and click **Plugins Folder**.
3. Put `ChatGuard.rbxm` in that folder and restart Studio.
4. Click **ChatGuard** in the Plugins tab, then **Scan**.

Click a finding to open the script at that line. **Copy report** shows the results as Markdown, already selected, so you can press Ctrl+C (Cmd+C on Mac). Studio does not let plugins write to the clipboard directly.

### Build it yourself

Install [Rokit](https://github.com/rojo-rbx/rokit), then:

```bash
rokit install
rojo build -o ChatGuard.rbxm
```

## Rules

| Rule | Severity | What it finds |
| --- | --- | --- |
| `player-chatted` | BREAKS BY MAY 2027 | `Player.Chatted` |
| `on-incoming-message` | BREAKS BY MAY 2027 | `OnIncomingMessage` callbacks |
| `send-async` | BREAKS BY MAY 2027 | `TextChannel:SendAsync()` |
| `message-content` | BREAKS BY MAY 2027 | `TextChatMessage.Text`, `.Translation` and `.PrefixText`, including inside `MessageReceived` |
| `legacy-chat-service` | LEGACY | The `Chat` service and the old Lua chat system |
| `legacy-system-message` | LEGACY | `SetCore("ChatMakeSystemMessage")` |
| `legacy-chat-version` | LEGACY | `ChatVersion.LegacyChatService`, in code or in the place's settings |
| `textbox-remote` | REVIEW | TextBox text sent through a RemoteEvent or RemoteFunction |
| `player-text` | REVIEW | Other player-written text (signs, pet names) with no visible filtering or one-per-minute limit |

If ChatGuard cannot tell what type an object is, a `BREAKS` rule is reported as `REVIEW` instead. Ordinary `TextLabel.Text` and `TextBox.Text` are not `BREAKS` findings.

**Filtering is not enough for chat.** If players can hold a back-and-forth conversation in under 60 seconds, it must use `TextChatService`, even if every message is filtered. Signs, names and notes need both filtering and at least one minute between submissions per player. See the [chat guidelines](https://create.roblox.com/docs/chat/guidelines).

## Limitations

- It reads one script at a time. It does not follow a value into another script or match a `FireServer` call to its server handler.
- It works out types from names, annotations and common patterns, not from a full type checker. It can miss things and it can be wrong.
- Networking libraries that hide `FireServer` or `OnServerEvent` are not followed.
- Access by string, such as `message["Text"]`, is not detected.
- Input that looks private (names containing "code", "redeem", "search" and similar) is skipped. So are values that look like item IDs, such as `gunName`.
- A filter or time limit counts as visible if the handler, or a function it uses in the same script, contains one. ChatGuard does not check that it works.
- Preset phrases and chat wheels must also move to [Quick Words](https://create.roblox.com/docs/chat/quick-words) by May 2027. ChatGuard only finds them if they use an API listed above.
- Closed-source packages and code loaded by asset ID are not scanned.

## Tested on real games

Checked on 23 December 2026 against three open-source games. Their code was read as text and never run. Every finding was checked against the code.

| Game | Commit | Scripts | BREAKS | LEGACY | REVIEW |
| --- | --- | ---: | ---: | ---: | ---: |
| [Zombie Strike](https://github.com/Kampfkarren/zombie-strike) | `9a3497e` | 500 | 0 | 6 | 1 |
| [Traitor](https://github.com/Skekdog/Traitor) | `af1798d` | 450 | 6 | 0 | 9 |
| [Hotshot](https://github.com/TheSalzu/Hotshot-OpenSource) | `5f95444` | 1137 | 5 | 2 | 2 |

- All `BREAKS` and `LEGACY` findings were real uses of the listed APIs.
- Seven of Traitor's `REVIEW` findings are real `TextChatMessage` uses whose type is set in another script.
- Zombie Strike's one `REVIEW` is a feedback form. It probably needs no change if only the developers read it.
- False positives fixed after this test: promo code boxes (1), and item IDs such as `gunName`, `emoteName` and `titleName` treated as player text (6).
- A text search for the `BREAKS` APIs found no direct use that ChatGuard had missed in these games.

These counts show what the scanner found. They do not judge whether these games follow Roblox's rules.

## Development

```bash
lune run tests/run
```

```bash
lune run tests/scan-folder path/to/game
```

- `src/Scanner` is pure Luau with no Roblox APIs. It turns source text into findings.
- `src/init.server.luau` is the Studio panel.
- `tests/fixtures` has example scripts. A line ending in `-- expect: <rule> <severity>` must be reported, and any other reported line fails the test.

## Licence

[MIT](LICENSE)
