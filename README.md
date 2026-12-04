# acerfan

Custom fan curves for Acer laptops that use a Quanta-built embedded controller.

Acer never gave this laptop a fan curve setting and NBFC / FanControl can't touch it. So I took apart the
embedded controller, found the fan table it uses, and wrote a small background task that swaps in my own.
Nothing gets flashed. Uninstall it and you're back on Acer's curve.

![stock vs quiet](docs/img/curve.png)

Grey is stock, black is the included quiet profile, blue dots are fan speeds I logged on stock.

**Only tested on my laptop so far.** Read the [warnings](#warnings) first.

## What you get

- fans off while browsing (until 65 °C CPU / 58 °C GPU)
- around 2000–2300 rpm while gaming instead of 3000+
- still goes to 4000 rpm if things get hot
- survives reboots, sleep and plugging/unplugging the charger
- a simple editor page with presets and live temps

![editor](docs/img/editor.png)

## Install

You need [NoteBook FanControl 1.6.x](https://github.com/hirschmann/nbfc/releases) installed. I use its driver to talk to the EC.

1. Download the repo as a zip and unzip it
2. Open Command Prompt as admin and `cd` into the folder
3. Run:
   ```
   powershell -ExecutionPolicy Bypass -File .\service\install.ps1
   ```

It checks your laptop first and stops without changing anything if it doesn't look right.

## Editing the curve

Open `C:\Users\Public\Documents\AcerFan\editor.html` in Edge or Chrome, click **connect folder**, pick that
same folder, change what you want, hit save. It's applied within about 10 seconds.

In other browsers, download the profile and drop it into that folder yourself.

## Status / uninstall

```
powershell -ExecutionPolicy Bypass -File "C:\ProgramData\AcerFan\status.ps1"
powershell -ExecutionPolicy Bypass -File "C:\ProgramData\AcerFan\uninstall.ps1"
```

Both need an admin prompt. Uninstall puts Acer's table back right away.

## How it works

![how it works](docs/img/how-it-works.png)

The EC follows a 10-step table: temps to step up, temps to step down, and a target rpm for each step. Acer's
"fan modes" just pick between three versions of that table, and they're identical below about 70 °C. The firmware
also has two hidden commands that read and write the EC's RAM, which is where the live copy of the table sits.

Full details in [docs/FINDINGS.md](docs/FINDINGS.md).

## Warnings

- This talks to undocumented firmware. Use at your own risk.
- It uses NBFC's WinRing0 driver, which some antivirus and anti-cheat software doesn't like. I want to move to PawnIO.
- Windows also talks to the EC on the same ports. Writes are rare and checked afterward, but a collision isn't impossible.
- The task only writes inside the fan table and won't accept a profile that never reaches 3000 rpm.

## Other laptops

The installer refuses models it doesn't know. If you have another Acer, run
`tools\compat-dump.ps1` (read only) and open an issue with the output. See [CONTRIBUTING.md](CONTRIBUTING.md).

## To do

- [ ] PawnIO instead of WinRing0, so NBFC isn't needed
- [ ] tray app
- [ ] more laptops

---

MIT license. Not affiliated with Acer or Quanta. No Acer firmware is included here.
Made by [Daniel Mendoza](https://mendozavideo.mov).
