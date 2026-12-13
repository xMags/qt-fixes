# Qt fixes

Fixes for Qt that are not in Qt's own releases, kept as patches against each
Qt release, with a script that builds a Qt kit with them on Windows.

The current set is for **Qt 6.10.3** and fixes how Qt Quick draws text on
Windows. Unpatched, Qt Quick's native text is heavier than the system's own
text and breaks up at display scales such as 125% (stray dots, a doubled row
in each letter).

## The fixes

| Module | Patch | What it changes |
| --- | --- | --- |
| qtbase | `0001-directwrite-grayscale-glyphs` | Grayscale glyphs (`Format_A8`) are rendered with DirectWrite's grayscale antialiasing, in the rendering mode the font face recommends, and returned as linear coverage. Unpatched, Qt takes the ClearType texture, averages it to gray and applies a fixed `1 - (1 - c)^2.31` boost that thickens every edge whatever the text colour. |
| qtdeclarative | `0001-grayscale-text-contrast-and-gamma` | The 8-bit and styled text shaders apply DirectWrite's grayscale enhanced contrast and gamma correction, which depend on the text colour's brightness, with DirectWrite's default parameters (gamma 1.8, enhanced contrast 1.0). The formula follows `dwrite.hlsl` in Microsoft's Windows Terminal (MIT licence). |
| qtdeclarative | `0002-grayscale-text-by-default-on-windows` | Native text that asks for no particular antialiasing (`Text`, `TextEdit`, text fields) takes the corrected grayscale path instead of the uncorrected ClearType one. |
| qtdeclarative | `0003-styled-text-margins-in-device-pixels` | A bug fix. Styled text (`Text.Raised`, `Sunken`, `Outline`) grew each glyph quad by its margin in logical pixels but its texture coordinates by the same number of texels, so at a device pixel ratio other than 1 every glyph was stretched and one of its rows doubled. |

The qtbase and qtdeclarative patches work together: apply all four.

## Building a kit

You need Visual Studio with the C++ tools, CMake, Ninja and Git.

```powershell
scripts\build-qt.ps1
```

This clones Qt 6.10.3 from `code.qt.io`, applies the patches and installs a
static kit, debug and release, into `C:\Qt\6.10.3-fixes`. It takes under an
hour on a fast machine. Sources and build trees go in
`%LOCALAPPDATA%\QtFixes` (tens of GB).

| Option | Default | |
| --- | --- | --- |
| `-Prefix` | `C:\Qt\<version>-fixes` | Where the kit is installed |
| `-WorkDir` | `%LOCALAPPDATA%\QtFixes` | Sources, build trees and logs |
| `-Modules` | qtbase, qtshadertools, qtdeclarative, qtsvg, qtimageformats, qttools | Modules to build, in order; qttools builds only `lupdate` and `lrelease` |
| `-Shared` | off | Shared libraries instead of a static kit |
| `-Version` | `6.10.3` | Picks `patches\<version>` |

Running it again rebuilds only modules whose patches changed. The kit holds
`qt-fixes.txt`: a fingerprint of the patches it was built from, so a project's
build can check that it has the current kit.

To use the patches without the script, apply them to a checkout of the
matching Qt tag:

```powershell
git -C qtbase apply patches\6.10.3\qtbase\0001-directwrite-grayscale-glyphs.patch
```

## New Qt versions

Each Qt version gets its own `patches\<version>` folder. To move to a new
version, copy the folder, check that every patch still applies (the script
stops on one that does not), refresh the ones that moved, and drop any fix
Qt has since shipped.

## Upstream

These fixes are not submitted to Qt, and that is entirely my laziness.
Sending Qt a patch means creating a Qt Account, signing a contributor
agreement, setting up their code review tool and learning its rituals, all to
change a few lines of a shader. I looked at that list, closed the tab, and made
this repo instead. Maybe one day I will do it. Probably not today.

## Licence

The patches change files Qt licenses under the GNU LGPL v3, GPL v2 or GPL v3,
and are offered under the same choice; the full texts are in
[`LICENSES`](LICENSES). The build script is under the
[LGPL v3](LICENSE). A kit built with the patches is Qt, under Qt's licences.
