# Findings

Notes on how the fan control works on my Acer laptop. Everything came from the laptop itself and Acer's BIOS
update for it (version 1.11). Offsets are here so you can check them yourself. No firmware is included.

## Short version

The fans are run by an ITE EC with Quanta firmware (`ITE EC-V14.0 QUANTA`). It follows a 10-step table that it
copies from ROM into its RAM at boot. There are three tables in ROM and the BIOS only picks which one. Besides the
normal ACPI commands, the firmware has `0x92` and `0x93`, which read and write any EC RAM address. That's how the
live table gets replaced.

## ACPI

From the DSDT (`reg export HKLM\HARDWARE\ACPI\DSDT`, then `iasl -d`):

- `ERAM` at `0xFE708500` is a memory view of the 256 EC registers. `0xFE708000` lines up with EC XRAM `0x0000`.
- There's a second EC channel: data `0x6A`, command/status `0x6E`.
- Fan mode is `FANT`, the low 4 bits of register `0x54`. `PCMC` sets it and then calls `ECMD(0x83)`, which sends
  `0x83` to port `0x6E`. It forces mode 1 unless `PPPT` (`0xFE708B00 + 0x4A`) is 3. Runs at boot and on AC changes.

## Registers

Names from the DSDT, checked by logging the EC through idle, load and back.

| Reg | Name | What it is |
|---|---|---|
| `0x4F` | | copy of `0x55` |
| `0x51` | RTMP | temp sensor |
| `0x54` low nibble | FANT | fan mode 0 / 1 / 2 |
| `0x55` | | current fan step (read only in practice, the EC overwrites it) |
| `0x58` | CTMP | CPU temp |
| `0x59` | GTMP | GPU temp |
| `0x5A`, `0x5B` | LTMP, PTMP | temp sensors |
| `0x5C–0x5D` | CPUF | fan A rpm, big endian |
| `0x6A–0x6B` | GPUF | fan B rpm, big endian |

## Firmware

`BIOS_Acer_1.11_A_A.zip` → `BIOS_111.exe` (opens with 7-Zip) → `ZGT.fd`, an Insyde iFlash file. The
`$_IFLASH_BIOSIMG` section starts at `0x1813F8` (24-byte header, `0xB00000` long). The first 128 KB of it is the
EC firmware: 8051 code, reset vector `02 01 00`, version string at `0x1000`.

- Banked: common code at `0x0000–0x7FFF`, banks at file `0x8000`, `0x10000`, `0x18000` mapped into `0x8000–0xFFFF`
- EC registers `0x00–0xFF` live at XRAM `0x0500–0x05FF`
- The package says `[UpdateEC] Flag=0`, so the EC image ships inside the BIOS image
- The image is signed (`$_IFLASH_BIOSCER`), so a modified one probably won't go through Acer's flasher

## Commands

Ports `0x62` (data) and `0x66` (command/status). Dispatch tables at ROM `0x0EB0` (commands) and `0x0E7D` (data bytes).

| Cmd | Then send | Does |
|---|---|---|
| `0x80` | addr, read back data | normal ACPI read |
| `0x81` | addr, data | normal ACPI write |
| `0x82` / `0x83` | | burst on / off |
| `0x84` | | query |
| `0x92` | hi, lo, read back data | read XRAM `hi:lo`, any address |
| `0x93` | hi, lo, data | write XRAM `hi:lo`, any address |

Same handshake as normal ACPI: wait for status bit 1 to clear before each byte, wait for bit 0 before reading.

```
0x66 <- 0x92
0x62 <- 0x08
0x62 <- 0x01
read 0x62        -> XRAM 0x0801
```

## Fan table

A loader in bank 1 (`0x80AD`, file `0x100AD`) reads `FANT` and copies 10 rows of 9 bytes from ROM
`0x6795 + mode*90` to XRAM `0x0800`. The step logic reads its targets from that RAM copy.

| Byte | Field |
|---|---|
| 0 | step number |
| 1 | CPU temp to go up a step |
| 2 | CPU temp to drop back a step |
| 3 | GPU temp to go up |
| 4 | GPU temp to drop back |
| 5–6 | rpm A (big endian) |
| 7–8 | rpm B (big endian) |

`127` means never. Lines up with the logs: step 1 kicked in around 48 °C CPU (table says 47), step 2 at 54 °C GPU
(54), and it dropped from 1 to 0 at 42 / 39 °C (below 44 / 39). Fan speeds land a little off the targets because
the EC regulates to them, e.g. 1900 for 1950, 2440 for 2500.

Values written to `0x0800–0x0859` with `0x93` stay until the EC reloads from ROM.

## Stock tables

Steps 0–5 are the same in every mode (CPU up/down, GPU up/down, rpm):

| Step | CPU | GPU | rpm |
|---|---|---|---|
| 0 | 47 / – | 46 / – | 0 |
| 1 | 50 / 44 | 50 / 39 | 1950 |
| 2 | 55 / 48 | 54 / 47 | 2100 |
| 3 | 58 / 52 | 60 / 51 | 2300 |
| 4 | 62 / 56 | 65 / 55 | 2500 |
| 5 | 66 / 59 | 70 / 61 | 2750 / 2700 |

Steps 6–9:

| Step | Mode 0 | Mode 1 (default) | Mode 2 |
|---|---|---|---|
| 6 | 100/63, 100/66, 3000 | 84/63, 75/66, 3000 | 76/63, 76/66, 3000 |
| 7 | never, 3000 | 100/71, 100/71, 3250 | 84/71, 84/71, 3250 |
| 8 | never, 3000 | never, 3250 | 100/79, 100/79, 4000 |
| 9 | never, 3250 | never, 3250 | never, 4000 |

So changing modes only matters above about 70 °C.

## Things I noticed

- The EC reloads the table at boot and when a mode is applied. It also reloaded once after I'd only written
  `FANT`, so the service just checks every 30 seconds instead of guessing when.
- Writing `0x55` does nothing, it gets overwritten right away.
- Writing `FANT` sticks but doesn't change anything until a reload.
- Reading `0xFE708xxx` directly through NBFC's WinRing0 fails, so I used the EC commands instead.
- Windows' ACPI driver uses the same ports and doesn't take the ISA bus mutex that NBFC/HWiNFO use. The service
  keeps transactions short and reads back every write.

## How I found it

1. Dumped the EC with `ec-probe` and decompiled the DSDT for register names
2. Logged the EC through a load test to find temps, rpm and the step register
3. Tried writing the step register and the mode. Neither worked on its own
4. Pulled the EC firmware out of Acer's BIOS update and disassembled it with `d52`
5. Followed references to `0x0555` to the loader and the table at `0x0800`, then the ROM copy at `0x6795`
6. Searched for the command switch table and found `0x92` / `0x93`
7. Read the live table, wrote a quiet one, wrapped it in a service

## Still unknown

- which rpm field is which fan (I always write both the same)
- lowest rpm the fans run reliably at (1700 is fine)
- commands `0xDC` / `0xF0`, and the second channel's command table at file `0x184F6`
- which other Acers use this firmware
- a proper logged gaming run on a custom table
