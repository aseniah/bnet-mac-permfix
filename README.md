<img src="assets/icon.png" width="64" align="left" alt="" />

# Battle.net Permission Fix

Stops Battle.net on a Mac from "updating" World of Warcraft when there is nothing to update.

Open this app instead of Battle.net. It fixes the permissions of your game files, opens Battle.net and
closes itself. Real game updates still install as usual.

**Download:** [Mac][mac]

macOS will warn you the first time you open it. [Here is what to do](#allow-it-on-a-mac).

## Is this your problem?

<img src="assets/updating.png" width="305" alt="Battle.net showing Updating, and Initializing... please wait" />

It probably is if Battle.net says it's updating WoW almost every time you open it, finishes in under a
minute, and the game's version number stays the same.

## Why it happens

When Battle.net starts, it checks the permissions of your game files. It wants nearly all of them to be
open to everyone on the Mac (`777`). If one isn't, it marks the game as not playable and runs an
"update", which only sets the permissions again.

Files without those permissions keep appearing, because WoW and other apps don't add them:

- WoW, when it saves your settings and addon data as you play
- addon managers, when they install or update an addon
- apps that write addon data, such as TradeSkillMaster

This comes from testing one Mac, not from Blizzard, and Battle.net may change at any time.

Mac players have [reported needless updates since at least 2020][thread]. This app is a stopgap: once
Blizzard fixes it in Battle.net, you won't need it.

## Install

1. [Download the app][mac]: under **Assets**, click the file that starts with `bnet-mac-permfix`.
2. Unzip it and move **Bnet Permission Fix** to your Applications folder.
3. Open it. macOS blocks it the first time: [here is how to allow it](#allow-it-on-a-mac).
4. Drag it to your Dock, and use it in place of Battle.net.

It needs macOS 13 or newer, and works on Apple silicon and Intel.

If Battle.net is already open, the app only brings it to the front. The check runs when Battle.net
starts, so quit it first.

### Recommended: close Battle.net when you play

In Battle.net, open **Settings > App** and set **On Game Launch** to **Exit Battle.net completely**.

WoW leaves new files without the right permissions as you play. If Battle.net stays open, this app can't
fix them. If it closes, open this app again when you want to switch games or play again, and the files are
fixed before Battle.net checks them. That is usually quicker than waiting for a needless update.

You can skip this if you rarely switch games.

## Why does my Mac warn me?

The app isn't signed with a paid Apple certificate, so your Mac can't tell who made it. The warning
doesn't mean that something is wrong with it. All of the source code is here, and
[GitHub](.github/workflows/release.yml) builds the downloads from it. You can also
[build it yourself](#build). Only download the app from this page.

You only allow it once, unless you download a new version yourself.

### Allow it on a Mac

1. Open the app. When macOS says it can't check it, click **Done**.
2. Open **System Settings > Privacy & Security** and scroll down to Security.
3. Next to the message about Bnet Permission Fix, click **Open Anyway**.
4. macOS asks once more. Click **Open Anyway** again. Careful: the highlighted button is a different one,
   Move to Trash.
5. Enter your password or use Touch ID.

If there is no Open Anyway button, open the app again and look again: the button goes away after about
an hour. A Mac managed by your work or school may not let you open it.

Apple's own steps are [here](https://support.apple.com/guide/mac-help/mh40616/mac).

## What it changes

- It adds permissions to files in your WoW folder, and never removes any. This lets every user of your
  Mac read and change those files, which is what Battle.net sets them to itself.
- It doesn't change what is in any file, and it doesn't touch Battle.net or the game while they run.
- It doesn't follow links, leave the game's folder, or change files that belong to another user.
- It finds your games in Battle.net's own list, wherever they are installed.
- It asks GitHub once a day if there is a new version of itself, and sends nothing about you or your games.

To see what it would change without changing anything, run this in Terminal:

    "/Applications/Bnet Permission Fix.app/Contents/MacOS/bnet-mac-permfix" --dry-run

## Updates

If there is a new version, the app asks if you want it after it has opened Battle.net. If you choose Update,
it downloads the new version from this page and uses it the next time you open it. You don't have to allow
it in System Settings again. **Not Now** asks again after a day, and **Skip This Version** waits for a newer one.

To check again the next time you open the app, without waiting a day, run this in Terminal:

    defaults delete io.github.aseniah.bnet-mac-permfix lastUpdateCheck

To be asked again about a version you skipped, run this too:

    defaults delete io.github.aseniah.bnet-mac-permfix skippedVersion

To turn the check off, run this in Terminal:

    defaults write io.github.aseniah.bnet-mac-permfix checkForUpdates -bool false

## Rules

What gets fixed is listed in a file you can edit. The app creates it the first time it runs:

    ~/Library/Application Support/bnet-mac-permfix/rules.json

```json
{
  "games": [
    {
      "name": "World of Warcraft",
      "products": ["wow*"],
      "folders": ["_*_"],
      "files": [".build.info"],
      "ignore": ["*.txt", "*.log", "*.bin", ".DS_Store", "*.app"],
      "mode": "777"
    }
  ]
}
```

| | |
|---|---|
| `products` | Battle.net's ids for the game. `wow*` covers every version of WoW. |
| `folders` | Folders inside the game's install folder. Everything in them is fixed, except `ignore`. |
| `files` | Single files inside the install folder. |
| `ignore` | Names to leave alone. Battle.net doesn't check the ones listed here, except `*.app`, which the app skips on purpose. |
| `mode` | The permissions to add. |
| `enabled` | Optional. `false` turns a rule off. |

New versions of the app update this file, unless you have edited it. To go back to the defaults,
delete it.

### Other games

Battle.net checks its other games the same way, but only WoW has a rule, because only WoW was seen
leaving files that fail the check. Hearthstone and Warcraft III were also tested: after opening each to
its menu, Battle.net didn't update them.

The log lists your other games with their ids, and says if one of them failed the permissions check. If
that happens, please [report it to this project][issues] and include those lines, so a rule can be added.

## If it still updates

Look at the end of `~/Library/Logs/bnet-mac-permfix.log`:

- **updated, not because of permissions:** probably a real update.
- **FAILED the permissions check:** the lines below it list what Battle.net changed, which shows what the
  rules are missing. Please [report it to this project][issues] and include those lines. Reports are public
  and the paths can include your account and character names, so read them first.

## Uninstall

Delete the app, `~/Library/Application Support/bnet-mac-permfix`,
`~/Library/Logs/bnet-mac-permfix.log` and `~/Library/Preferences/io.github.aseniah.bnet-mac-permfix.plist`.

## Build

It needs Xcode.

    swift test              # run the tests
    tools/build.sh 1.0.0    # build the app into dist/

---

Not affiliated with or endorsed by Blizzard Entertainment. Battle.net and World of Warcraft are
trademarks of Blizzard Entertainment, Inc.

[mac]: https://github.com/aseniah/bnet-mac-permfix/releases/latest
[issues]: https://github.com/aseniah/bnet-mac-permfix/issues
[thread]: https://us.forums.blizzard.com/en/wow/t/battlenet-constantly-updating/596989
