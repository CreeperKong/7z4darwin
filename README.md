# 7-Zip for Darwin

An independent Objective-C AppKit file manager and archive dialog in a single macOS app. The editable Cocoa XIBs are in 7zFM and 7zG. Build for My Mac using the installed Xcode toolchain.

## Build

Clone with submodules or initialize them in an existing checkout.

```sh
git submodule update --init --recursive
xcodebuild -project 7z4darwin.xcodeproj -scheme 7-Zip -configuration Debug -derivedDataPath .build build
```

Alternatively, open 7z4darwin.xcodeproj in Xcode and run the 7-Zip scheme on My Mac. After initialization, builds use local sources. There is no Homebrew runtime dependency.

## Embedded engine

[Upstream 7-Zip](https://github.com/ip7z/7zip) is a Git submodule at Vendor/7zip, pinned to tag 26.07 (c1cca6e5e2f62b5db537c5ab7c2d918e6718cc9b). Vendor/build-engine.sh applies library adaptations in Derived Sources and uses the upstream makefiles plus Engine/Library.mk to build Contents/Frameworks/lib7zip.dylib. Engine/Bridge.cpp exposes an in-process dispatcher and cancellation API. Shared/ArchiveJob.m serializes calls because the upstream stream objects are global. Archive operations never launch a command-line process.

Contents/Resources/7-Zip includes the engine source, build adaptations, license notices and a macOS self-extraction stub. The stub is input for creating self-extracting archives. Review Vendor/7zip/DOC/License.txt, copying.txt and unRarLicense.txt for upstream terms.

## Use and verification

Open archives from Finder's Open With menu or the file manager. Select files and choose Add to create or update archives. Extract supports selected entries, path modes and conflict handling. Test checks the entire archive. File includes checksums, rename, split and combine. View includes sorting, hidden files and two tiled windows. Tools includes a benchmark and the engine's format list.

## Windows resources and languages

The toolbar loads both sizes of the seven Windows bitmaps from the pinned submodule. View → Toolbars controls the icon size, labels and button groups. Tools → Options controls real file icons, grid lines, single-click opening and hidden files. File-list shortcuts include F2 through F7, F9, Return, Shift-Return and Backspace.

Tools → Language selects the system language or a bundled catalog. The app calls the upstream CLang parser through the embedded library. The English template and 92 translations come from the matching Windows distribution. See [catalog provenance](Vendor/Languages.md). Missing resource IDs fall back to English. A few Darwin-specific strings have supplemental translations in Shared/Language.m.

Run `sh Tests/run.sh` from a graphical macOS session. The suite checks catalog loading, English and Simplified Chinese switching, bitmap transparency, password visibility, pause and resume, the seven archive creation formats, archive edits, encryption, checksums, split volumes and file recombination. It renders the XIBs to PNG files in .build.

## Differences from the Windows applications

* The main menu, dialogs and file pickers use AppKit. The two panels are tiled windows, and the icon modes use table rows. There is no Explorer shell extension, FAR plugin or NTFS permissions and streams integration.
* Add and Extract expose many common options. Custom volume sizes, the full timestamp and memory controls, per-conflict overwrite prompts, editable nested archives and background priority switching remain incomplete. Progress uses an inline meter, with estimates available when the engine reports a total.
* Translation coverage varies by upstream catalog. Some macOS-specific commands, messages and engine diagnostics remain in English. The tests load every catalog but only verify representative UI translations.
* The project currently targets macOS. GNUstep and NeXTSTEP have not been tested.
