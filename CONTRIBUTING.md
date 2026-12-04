# Contributing

Most useful right now: dumps from other laptops, and logs from people running custom curves.

## Compatibility dump

It only reads. Needs NBFC installed (stop its service first with `sc stop NbfcService`).

```
powershell -ExecutionPolicy Bypass -File .\tools\compat-dump.ps1 > compat.txt
```

Run it from an admin prompt in the repo folder, then open a compatibility report issue with `compat.txt` attached.

Don't add `-Extended` unless your laptop is already supported or I ask. And please don't run `install.ps1 -Force`
on an untested laptop.

## Code

- Keep the profile rules in `ecfan-core.ps1` and `editor.html` the same
- No EC writes outside the fan table without talking about it in an issue first
- Keep `editor.html` one file with no outside requests
- Has to run on Windows PowerShell 5.1
- No firmware files in PRs, offsets and notes only
