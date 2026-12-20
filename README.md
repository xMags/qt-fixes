# Qt fixes

Fixes for Qt that are not in Qt's own releases, kept as patches against each
Qt release, with a script that builds a Qt kit with them on Windows.

The current set is for **Qt 6.10.3** and fixes, on Windows, how Qt Quick
draws text and what a window shows while it grows. Unpatched, Qt Quick's
native text is heavier than the system's own text and breaks up at display
scales such as 125% (stray dots, a doubled row in each letter), and a window
being resized shows black bars along its right and bottom edges.

## The fixes

| Module | Patch | What it changes |
| --- | --- | --- |
| qtbase | `0001-directwrite-grayscale-glyphs` | Grayscale glyphs (`Format_A8`) are rendered with DirectWrite's grayscale antialiasing, in the rendering mode the font face recommends, and returned as linear coverage. Unpatched, Qt takes the ClearType texture, averages it to gray and applies a fixed `1 - (1 - c)^2.31` boost that thickens every edge whatever the text colour. |
| qtdeclarative | `0001-grayscale-text-contrast-and-gamma` | The 8-bit and styled text shaders apply DirectWrite's grayscale enhanced contrast and gamma correction, which depend on the text colour's brightness, with DirectWrite's default parameters (gamma 1.8, enhanced contrast 1.0). The formula follows `dwrite.hlsl` in Microsoft's Windows Terminal (MIT licence). |
| qtdeclarative | `0002-grayscale-text-by-default-on-windows` | Native text that asks for no particular antialiasing (`Text`, `TextEdit`, text fields) takes the corrected grayscale path instead of the uncorrected ClearType one. |
| qtdeclarative | `0003-styled-text-margins-in-device-pixels` | A bug fix. Styled text (`Text.Raised`, `Sunken`, `Outline`) grew each glyph quad by its margin in logical pixels but its texture coordinates by the same number of texels, so at a device pixel ratio other than 1 every glyph was stretched and one of its rows doubled. |
| qtdeclarative | `0004-text-snapping-off-the-half-pixel` | A bug fix. The text shaders snap each corner of a glyph quad to the device pixel grid on its own, rounding at exactly half a pixel. Layout positions often land there (136.4 at 125% is 170.5 device pixels), and as float cannot hold such a value exactly, the top and bottom of one glyph could round different ways: the glyph lost or doubled a row, so some lines of text looked squashed. The cut-off now sits 1/64 pixel below the half, where layout positions do not land. |
| qtbase | `0002-d3d11-swapchain-background-follows-clear-color` | A Direct3D 11 swapchain takes the colour its frames clear to as its DXGI background colour. Qt's flip-model swapchains use `DXGI_SCALING_NONE`, so a resized window never shows a stretched frame; DXGI then fills the part of a grown window that the last frame does not cover with the swapchain's background colour, black unless set, until a frame of the new size is presented (a refresh or two). Patched, that part shows the window's own colour. SDR swapchains only: an HDR one keeps black, as its background is taken in the HDR colour space. |

The five text patches work together: apply all of them. The swapchain patch
stands alone.

The swapchain patch shows the colour a window clears to, which for a Qt Quick
window is its `color`. Set that to the colour the window's content is drawn
on (the page background, say, and black behind video), or the bars stay
black. It only changes the bars' colour: Windows still shows a grown window
before its new frame arrives, as it does for any application that draws with
a 3D API.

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
