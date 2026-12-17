# WiFiReturn

WiFiReturn automatically switches your Mac from a backup Wi-Fi network to your preferred one when its signal returns.

After a power cut, your backup router might restart first. Your Mac joins it and can stay there for hours, even after the faster router is back. WiFiReturn watches for that one situation and switches your Mac back automatically.

For example, if you set **Studio** as your preferred network and **Home** as your backup, WiFiReturn switches from Home to Studio. At a café or the office, it leaves your connection alone.

**[Download WiFiReturn for Apple silicon](https://github.com/rshumilov/WiFiReturn/releases/download/v2.1.1/WiFiReturn-2.1.1-arm64.zip)** · [Release notes and checksum](https://github.com/rshumilov/WiFiReturn/releases/latest) · [Build from source](#build-from-source)

## Set up

You’ll need macOS 14 or later on an Apple silicon Mac and two Wi-Fi networks with different names. The preferred network must be visible and use WPA2 or WPA3 Personal.

1. Join each network once in macOS so your Mac remembers it. Leave Auto-Join enabled for the backup network. Start setup while connected to your preferred network.
2. Unzip the download, move **WiFiReturn.app** to **Applications** and open it. The download uses an ad hoc signature and hasn’t been notarized by Apple. If macOS blocks it, you can [build it locally](#build-from-source) or review [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445).
3. Enter the exact names of the preferred and backup networks, then click **Save**.
4. Turn on **Auto-return**. Allow location access so macOS can show WiFiReturn the network names. Click **Allow Password Access** and approve the Keychain prompt.
5. Turn on **Launch at login** to start WiFiReturn whenever you sign in. If macOS asks, allow the background service in System Settings.

Close the window to keep WiFiReturn running quietly. It has no Dock or menu bar icon. **Open WiFiReturn from Applications again** to see the last check, change networks, pause switching or quit.

## Check that it works

While both networks are available, join the backup network and wait for the next check, or click **Check Now**. Once your Mac reconnects, **Last return** shows when WiFiReturn confirmed the switch. A network change can briefly interrupt a call or download.

## How it works

- macOS handles the initial connection to the backup network. WiFiReturn checks the current network about every 45 seconds, on Wi-Fi connection changes and after wake.
- While on the backup network, it scans for the exact preferred name and selects the strongest matching access point with a signal of at least −75 dBm.
- Before switching, it checks that your Mac is still on the backup network. Afterward, it verifies the connected network name. An unsuccessful connection triggers a five-minute cooldown.
- The trigger is Wi-Fi availability. A router can start broadcasting before its internet connection recovers.

## Privacy

Network names and the last successful return are stored in local preferences. WiFiReturn reads the saved password for the preferred network during setup and keeps a separate copy in the local macOS Keychain. Background checks use this copy without prompting. After a password change, choose **Edit Networks → Update Saved Password**.

WiFiReturn uses CoreWLAN for Wi-Fi access. It never requests location coordinates or sends network names or passwords to a server. It runs without an account, analytics or a cloud service.

## Build from source

Install Apple’s Xcode Command Line Tools, then run the following in Terminal.

```sh
git clone https://github.com/rshumilov/WiFiReturn.git
cd WiFiReturn
make test
make build
open .build
```

Move `WiFiReturn.app` from the opened folder to Applications. The tests exercise the network selection rules without changing your connection. Use `make release` to create a ZIP and SHA-256 checksum in `dist/`.

You may download, build and run WiFiReturn on your own Mac.
