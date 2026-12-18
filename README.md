# AiTexStudio

**AiTexStudio** is a fast, lightweight, **pure native macOS** LaTeX & AI academic editor built with **Swift + AppKit + Apple PDFKit + embedded C SyncTeX** (inspired by [TeXstudio](https://www.texstudio.org), reusing its `.cwl` completion definitions, SyncTeX parser, and templates—with **zero Qt and zero Poppler**).

---

## Download & Install (macOS)

1. Download the latest Universal `.dmg` (Apple Silicon + Intel, macOS 14+) from [GitHub Releases](https://github.com/QingyaoAi/AiTexStudio/releases).
2. Open the `.dmg` and drag **AiTexStudio.app** into **Applications**.
3. **First launch note (unsigned / ad-hoc build):** Because the prebuilt `.dmg` is ad-hoc signed rather than notarized with an Apple Developer ID, macOS Gatekeeper may block the first launch. Clear the quarantine attribute once in Terminal:
   ```bash
   xattr -cr /Applications/AiTexStudio.app
   ```
   (Or right-click **AiTexStudio.app** in `/Applications` → **Open**.)
4. For compiling PDFs, install a TeX distribution such as [MacTeX](https://www.tug.org/mactex/) or BasicTeX (`/Library/TeX/texbin`).

---

## Highlights

- **Pure Native macOS Performance & Tiny Footprint**
  - Built directly on `AppKit`, `PDFKit`, `WebKit`, `CoreImage`, `JavaScriptCore`, `Security`, and system `libz`—zero Qt, Poppler, Electron, or Homebrew runtime dependencies.
  - Compact Universal (`arm64` + `x86_64`) standalone `.app` bundle (including **all 4,606 TeXstudio `.cwl` packages** in a single `2.88 MB` memory-mapped O(1) archive), fast warm launch, and low idle memory footprint.
- **Full TeXstudio-Grade Native Editor (`AppKit NSTextView`)**
  - Incremental single-pass UTF-16 syntax highlighting for LaTeX & BibTeX (light & dark mode aware) + **Dual-View Split Editor** (horizontal or vertical) with a complete **tab right-click context menu** (open-document switcher, Move to other view, Move all others to other view, Split Vertically/Horizontally, Copy file path, Show in Finder, Set/Unset Read-Only, Close / Close All Other Documents).
  - Resizable left sidebar with **customizable Left Panel & Tab Title fonts/sizes** (`Settings` or `View → Left Panel & Tab Title Font`), and a **Project Files** browser that automatically tracks the active document's project directory.
  - Line-number gutter with active-line highlight, **bookmarks** (gutter ribbon pins + next/prev), clickable error/warning markers, and **non-destructive code folding** (`▾`/`▸` chevrons, `Fold All` / `Unfold All`).
  - **Live as-you-type LaTeX linter** (undefined `\ref`/`\cite`, duplicate `\label`, unclosed/mismatched `\begin`/`\end`, unmatched braces), **LaTeX-aware macOS spellcheck** (skips commands/math/citations), **LanguageTool** grammar check, and **Text Analysis & Word Repetitions** window.
  - **Inline Math / TikZ / Image Preview Popover (`⌥⌘P`)** compiling selected equations/TikZ asynchronously via standalone `pdflatex` (or showing `\includegraphics` instantaneously).
  - Matching `{}`/`[]`/`()` & `\begin`/`\end` highlighting, **Rename Environment (`⇧⌘R`)**, **Tab-jumpable `<#placeholder#>` stops**, **`⌘+Click` Jump to Definition**, Go to Line (`⌘L`), cursor Back/Forward history, **Paste as LaTeX**, Hard Line Wrap, Sort Lines, Case Transforms, and **Table Manipulation** (Align `&`, Add Row, Add/Remove Column, CSV/TSV-to-Booktabs).
  - Context-aware autocomplete across **all 4,606 `.cwl` packages** (including automatic `class-beamer`/`class-IEEEtran` loading, CTAN `\usepackage{}`/`\documentclass{}`, local `.sty`/`.cls` custom macros, `\cite{}`, and `\ref{}`).
  - **Project-Wide Find & Replace in Files (`⇧⌘F`)** with Match Case & Regex, plus searchable **Math Symbols Palette**.
- **Wizards, User Macros (`JavaScriptCore`), Git & Terminal**
  - **Wizards**: Quick Start Document, Quick Beamer Presentation, Quick Tabular, Quick Array/Matrix, Insert Graphic (with live preview & relative path), and Insert BibTeX/BibLaTeX Entry.
  - **User Macros & JS Scripting**: persistent snippet & **JavaScriptCore** macros (`editor.text`, `editor.selection`, `editor.replaceSelection`, `editor.insertText`, `editor.setText`, `editor.status`) + **Make Template from Document**.
  - **Built-in Git Panel, Overleaf Sync & Visual Diff**: branch/status, Stage & Commit, Pull/Push, commit log, colorized diff viewer, two-file diff, **`latexdiff`** tracked-changes generator, plus native **Overleaf** sign-in and project sync.
  - **Embedded Terminal** (`zsh` in project directory) alongside Issues & Build Log.
- **Session, Encodings & Exporters**
  - **Open Recent**, automatic **Session Save/Restore**, **Save All (`⌥⌘S`)**, **Revert to Saved**, unsaved-change protection, **external file auto-reload** with conflict prompts, and multi-encoding support (**UTF-8, UTF-16, ISO-8859-1, MacOS Roman, GB18030**).
  - Export to **Abridged Plaintext (`.txt`)**, **HTML5 + MathJax (`.html`)**, or **Word (`.docx` via `pandoc`)**, plus **Settings Profile Export/Import** and `Restore Defaults`.
- **Apple PDFKit Viewer + Embedded C SyncTeX**
  - Hardware-accelerated continuous & two-up scrolling preserving scroll & zoom across recompiles, **collapsible PDF Table of Contents drawer**, **In-PDF Search**, **2.2× Vector Magnifier Loupe (`⌥+Drag`)**, **hue-preserving Dark PDF & Grayscale modes**, **Fullscreen Presentation Mode (`⌃⌘P`)**, **Print PDF (`⌘P`)**, **Detachable PDF Window**, and **PDF Split & Merge** tool.
  - **Forward Sync (`⌘J`)**, **Inverse Sync (`⌘+Click`)**, plus optional **Scrolling Follows Cursor** & **Cursor Follows Scrolling** modes.
- **Multi-File Projects, Build Chains & Help**
  - Automatic `%! TEX root` / `%! TeX program` magic comments, multi-step **Build Chains** (`pdfLaTeX→BibTeX→2×pdfLaTeX`, `XeLaTeX→Biber`, `LuaLaTeX→Biber`), **`-shell-escape`** & custom TeX flags, **Custom User Commands**, standalone `BibTeX`/`Biber`/`MakeIndex`/`MakeGlossaries`/`ChkTeX`, **`texdoc` Package Help**, and **Check LaTeX Installation**.
- **Integrated Streaming AI Assistant (`⇧⌘A`)**
  - Supports **OpenAI**, **Anthropic (Claude)**, **Google Gemini**, **Ollama (local)**, and custom OpenAI-compatible endpoints with macOS Keychain storage, **persistent searchable chat history**, **favorite prompts**, academic quick actions, and one-click **Replace Selection** / **Insert** / **Fix with AI**.

---

## Building, Testing & Packaging on macOS

Requires macOS 14+ with Apple Command Line Tools (`xcode-select --install`) and a TeX distribution such as MacTeX or BasicTeX (`/Library/TeX/texbin`).

```bash
# Run unit & end-to-end tests (includes real pdflatex + CSyncTeX verification)
./scripts/test-macos.sh

# Build Release-optimized standalone app bundle -> build/AiTexStudio.app
./scripts/build-macos.sh

# Build a Universal (arm64 + x86_64) Release app and distributable DMG -> build/AiTexStudio-1.0.0-macOS-Universal.dmg
./scripts/package-dmg.sh

# Launch the app
open build/AiTexStudio.app
```

To install system-wide:
```bash
cp -R build/AiTexStudio.app /Applications/
```

---

## Project Structure

- `Package.swift` — SwiftPM manifest (`CSyncTeX`, `AiTexStudioCore`, `AiTexStudio`, `AiTexStudioTests`)
- `Sources/CSyncTeX/` — Embedded official C SyncTeX parser
- `Sources/AiTexStudioCore/` — Highlighter, multi-file/BibTeX structure parser, lazy `.cwl` completion engine, SyncTeX bridge, LaTeX compiler & log parser, Overleaf & Git managers, streaming AI client, project state
- `Sources/AiTexStudio/` — Pure AppKit macOS UI (`MainWindowController`, `LatexEditorViewController`, `PDFPreviewViewController`, `SidebarViewController`, `AIAssistantViewController`, `DiagnosticsViewController`, `OverleafSignInWindowController`, `SettingsAndAboutWindows`)
- `Tests/AiTexStudioTests/` — Swift Testing unit, performance, and end-to-end compilation/SyncTeX tests
- `scripts/` — `build-macos.sh`, `package-dmg.sh`, & `test-macos.sh`

Repository: https://github.com/QingyaoAi/AiTexStudio
