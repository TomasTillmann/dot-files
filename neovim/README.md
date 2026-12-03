# Neovim on macOS

Personal Python setup adapted from [Joel Hooks' Kickstart configuration](https://github.com/joelhooks/dotfiles/tree/c3f55039c22e9b36b93c5ba193a5ff406467e001/nvim), with its original plugin pins retained where applicable. Upstream identifies the dotfiles as MIT-licensed; the configuration derives from [kickstart.nvim](https://github.com/nvim-lua/kickstart.nvim).

Symlink this repository’s `neovim` folder to `~/.config/nvim`. Editor/plugin settings are in `init.lua`; the four search actions are in `lua/search.lua`. `lazy-lock.json` records the installed plugin commits. Sidekick provides agent CLI sessions; AI completion and Next Edit Suggestions are disabled. Ordinary language-server completion remains available. Errors use underlines and gutter markers without inline text; details appear in diagnostic floats and the error list. Only error diagnostics are shown, including in the status line, diagnostic jumps, and error list. Warning/info/hint diagnostics are hidden without changing project rules. Notifications show errors only; LSP progress remains available. `:Fidget history` shows retained error notifications.

## Install on another Mac

The guide assumes the standard config path `~/.config/nvim` and macOS’s zsh shell. Use [Kitty’s guide](../kitty/README.md) for the matching terminal appearance. This Neovim setup has been tested with **Neovim 0.12.5**; the plugin and tool pins below are preserved. Homebrew installs its current application/runtime versions, so it does not freeze the complete OS or runtime environment.

### 1. Install prerequisites

Install Apple’s Command Line Tools if needed (`xcode-select --install`), finish the installer, and install [Homebrew](https://brew.sh) if needed. Follow Homebrew’s printed shell/PATH instructions for your Mac’s architecture before continuing.

```sh
brew install neovim git ripgrep fd tmux node python uv
brew install --cask font-jetbrains-mono-nerd-font
nvim --version
```

Git supplies history/diffs; ripgrep and fd supply search; Command Line Tools supply clang/make for native plugin/parser builds; Node runs fallback Pyright; Python is used for bootstrapping and projects; uv runs the integration checks. macOS supplies zsh, curl, tar, unzip, and clipboard tools. Use JetBrainsMono Nerd Font Mono in your terminal so icons align; Kitty’s config selects it automatically.

### 2. Clone and link the config

Clone once into a permanent location. Skip the clone if you already did it for Kitty. Use your normal GitHub authentication if the repository is private.

```sh
git clone https://github.com/TomasTillmann/dot-files.git "$HOME/.dot-files"
```

Close Neovim, back up any existing config directory or symlink, and link the **neovim subfolder**, not the repository root:

```sh
mkdir -p "$HOME/.config"
if [ -e "$HOME/.config/nvim" ] || [ -L "$HOME/.config/nvim" ]; then
  mv "$HOME/.config/nvim" "$HOME/.config/nvim.backup-$(date +%Y%m%d-%H%M%S)"
fi
ln -s "$HOME/.dot-files/neovim" "$HOME/.config/nvim"
```

### 3. Install the locked plugins and tools

Follow [Dependencies and updates](#dependencies-and-updates) below in order: bootstrap Lazy at its lockfile commit, install locked plugins, install the pinned Mason tools, and compile the listed syntax parsers. Network access is needed for those explicit commands. If plugins/tools already exist on the destination Mac, follow the repair/restore commands there instead of cloning Lazy over them.

### 4. Add zsh integration

If you use the [shared zsh config](../zsh/README.md), these lines are already included; skip this step.

Add the following to `~/.zshrc` once, after other shell key bindings, then open a new terminal. The aliases and EDITOR/VISUAL settings reproduce the editor shell defaults; the hook is required for popup shell editing. It is not installed automatically by symlinking the config.

```zsh
alias vim='nvim'
alias vi='nvim'
export EDITOR='nvim'
export VISUAL='nvim'
bindkey '^R' history-incremental-search-backward
if [[ -n "$NVIM_POPUP_TERMINAL" ]]; then
  source "$HOME/.config/nvim/shell/popup.zsh"
fi
```

To use Caps Lock like Escape, open [System Settings → Keyboard → Keyboard Shortcuts → Modifier Keys](https://support.apple.com/guide/mac-help/change-the-behavior-of-the-modifier-keys-mchlp1011/mac), select your keyboard, and set Caps Lock to Escape. Double Escape also works without this OS remapping.

### 5. Install agent CLIs for Sidekick

To reproduce both agent choices, install the [Codex CLI](https://formulae.brew.sh/cask/codex) and [Claude Code CLI](https://formulae.brew.sh/cask/claude-code), then run each once and finish its normal sign-in:

```sh
brew install --cask codex claude-code
codex
claude
```

These are optional for ordinary editing. Tmux is already installed by step 1 and provides Sidekick session persistence. Credentials are never copied from another Mac. No Copilot account is needed; AI completion/Next Edit Suggestions remain disabled.

### 6. Open your own project and verify

From any project you cloned or created on this Mac, run `nvim .`. No fixed project path is required. For Python, create/install that project’s `.venv` using its own instructions; a project-installed Python Pyright wrapper requires Python **3.11+** because it reads TOML with `tomllib`. Project dependencies and virtual environments are not dot files.

Run `:checkhealth`, `:checkhealth vim.lsp`, and `:ConformInfo`. Try `-` to browse files, Space `sf`/`sg` for searches, Space `t` for the popup shell, and the Git/agent keys below. Space `gm` compares against `origin/main` or `main` when available; projects with another default branch can change that in `lua/git_view.lua`. Space `gb` compares against the branch the current one was created from. Run the [existing verification checks](#verification) after installing all dependencies.

## Daily use

Neovim always shows one view, without tabs: `nvim .` (or `:edit` on a folder) opens the folder tree full-window, opening a file shows just that file, and the Git lists and diffs below open in place of it. `:restart` and `ZR` always start fresh, exactly like opening Neovim again: no windows or files from before are restored (they run `:restart!`, which skips the session).

Start from your project: `cd /path/to/project && nvim .` (or `nvim app.py`). Space is the leader key. Automatic key hints are off by default. Press Space `h` in Normal mode to toggle them for the session; when on, press Space and pause for the key menu. Either way, shortcuts have no time limit: after Space, take as long as you like before the next key (Escape cancels). Space `?` searches every mapping.

| Keys | Action |
| --- | --- |
| Space `h` | Toggle automatic key hints (default: off) |
| `f` / `t` / `g` / `k` / `e` | Start screen: find file / find type / grep / keymaps / folder tree (Enter opens the highlighted item) |
| Space `e` | Toggle the project folder tree ([Neo-tree](https://github.com/nvim-neo-tree/neo-tree.nvim)) full-window in place of the current buffer, revealing the current file; from a Git diff it closes the diff first |
| `Z` / `z` | Folder tree: open every folder under the cursor (skipping `.venv`, `node_modules` and cache folders, which stay closed but can still be opened by hand) / close all folders |
| Space Space | Open files by recent use; Enter switches to the previous file (or shows the current file if it is the only one open) |
| Space `sf` | Fuzzy file search, updated while typing |
| Space `st` | Live repository type/class search, including from the folder tree/the start screen |
| Space `ss` | Fuzzy text search within the current buffer; from Visual mode it starts with the selected text |
| Space `sg` | Live repository text search with ripgrep |
| `gd` or `grd` | Go to definition |
| `grt` | Go to type definition |
| `grr` | Find references |
| `grc` | Find callers: the functions that call the one under the cursor |
| `K` | Type/documentation hover |
| `grn` / `gra` | Rename symbol / code actions |
| `[d` / `]d` | Previous/next error |
| Space `q` | Toggle the current-buffer error list |
| Space `f` | Format; Python also formats on save |
| Space `gg` | Git current changes in [Diffview](https://github.com/dlyongemallo/diffview-plus.nvim): file panel on the left (staged and unstaged apart), side-by-side diff on the right; moving in the panel shows that file's diff, Enter opens the file itself (press again to go back) |
| Space `gm` | The same for branch changes since diverging from `origin/main`, including current edits |
| Space `gb` | The same for changes since diverging from the branch this one was created from; without one, pick a branch |
| Space `gh` | Git commit history full-window as a branch graph of every local and remote branch (`a` toggles to the current branch only); Enter opens that commit in the same view as Space `gg` |
| Space `gf` | Git current-file history |
| Space `gi` | In a Git diff or its file panel: switch between the side-by-side and the inline (unified) diff; it applies to every file in that diff |
| Space `gq` / `q` / `Ctrl-o`, `Ctrl-i` | A Git diff is an entry in the jump list. In a diff, Space `gq`, `q` and `Ctrl-o` close it and jump back to where it was opened from, full-window (a history list on the same file); `Ctrl-i` jumps forward to where `Ctrl-o` came into it from. Jumping to another file from a diff (`gd`, `:edit`, Enter in its file panel, a picked file) closes it and opens that file full-window. A `Ctrl-o`/`Ctrl-i` that lands on the diff reopens it on the same file, layout, pane and cursor. `Ctrl-i` needs a terminal that sends it apart from Tab (Ghostty does; plain tmux does not), as Tab in a diff selects the next file |
| `]h` / `[h` | Next/previous Git change in the current file (changed lines are marked in the sign column) |
| Space `gp` | Preview the Git change under the cursor |
| Space `gs` / Space `gr` | Stage (or unstage) / reset the change under the cursor, or the selected lines in Visual mode |
| Space `gl` | Show Git blame for the current line |
| Space `ut` | Preview/select themes; Rose Pine (ThePrimeagen look) is the startup default |
| Ctrl `h/j/k/l` | Move between splits; in diff panes, Ctrl `j/k` jump to the next/previous change |
| Ctrl `d` / Ctrl `u` | Smooth scroll down/up 10 lines |
| Space `t` | Open the floating shell terminal |
| Caps Lock twice / Escape twice | Hide the floating shell terminal |

Space `q` opens/closes the error list, including when focused inside that list; it keeps errors underlined in the editor. Harpoon and the old Space `t` toggle group have been removed; Space `t` now opens the shell terminal. There is no docked file-tree side panel: Space `e` shows the whole project as a folder tree full-window in place of the current buffer (Enter opens a file or toggles a folder, Space `e` returns to the buffer); while the tree is shown, the file under the cursor is previewed read-only in a pane on the right (60% of the width), yazi-style, updating as you move with `j`/`k` while focus stays in the tree (folders show their contents; binary files and anything past 512 KB are not shown). The preview is a scratch copy, so skimming starts no language servers. In the tree Ctrl `d`/`u` scroll the preview, `l` moves into it (`q` returns, Enter opens the real file at that line), and `P` turns the preview off/on; it closes with the tree. `nvim .` and `:edit` on a folder open the tree too. Inside the tree `a` adds a file (end with `/` for a folder), `r` renames, `m` moves, `c` copies, `d` deletes, `/` filters, `H` shows/hides dotfiles and gitignored files (`.venv`, caches; hidden by default, the tree's last line counts them), `<BS>` goes up a folder, `.` makes the folder under the cursor the root, and `?` lists every key. `.git` is never shown. Space works as the leader inside the tree.

Modified, named, writable file buffers automatically save when Neovim loses focus (for example, switching to another app), including hidden buffers. Normal format-on-save hooks still run. Scratch, terminal, unnamed, and read-only buffers are skipped; write failures are reported as errors. This uses the terminal's focus events.

Search popups use 98% of the editor width, with equal-width results and preview panes in the horizontal layout.

The search menu contains exactly four keys: `sf` files, `st` types, `ss` current-buffer text, and `sg` repository text. Results update before Enter; Enter opens the selected result. Files and grep use the Git repository root even when editing a nested file. Ignored files such as `.venv` stay out of normal project search.

Type search uses Telescope and ty workspace symbols. It works from the start screen and the folder tree too: when necessary, it loads a Python file in the background to start the language server. Start typing a name; the server returns no symbols for an empty query. Results include class-like symbol kinds across the Python project; aliases reported by the server as variables are not included. Text search uses ripgrep patterns; files and current-buffer search support fuzzy matching. Space `ss` on a Visual selection starts with the selected text already typed (Ctrl `w` clears it); without a selection the prompt starts empty. The old extra search mappings and aliases have been removed; `Space ?` remains shortcut help. Results selected from the folder tree open in the tree's window at the matched line.

`rose-pine` is the startup default, styled after ThePrimeagen's videos: transparent background, softer palette measured from his recordings, block cursor in every mode, and no current-line highlight. `rose-pine-moon` and `rose-pine-dawn` keep the stock colors; Catppuccin (Mocha, Macchiato, Frappé, Latte) is also installed. A theme picked interactively lasts for the session; change the `vim.cmd.colorscheme(...)` call in the Rose Pine spec in `init.lua` to change the startup default.

Space `gg` (current changes, including untracked files), Space `gm` (changes against main) and Space `gb` (changes against the parent branch) open [Diffview](https://github.com/dlyongemallo/diffview-plus.nvim) (the maintained diffview-plus fork of sindrets/diffview.nvim) straight away: its file panel on the left (34 columns, changed files as a folder tree; current changes list Staged and Unstaged files apart, like `git status`) and the side-by-side diff of the selected file filling the rest. Moving the cursor in the panel shows the diff of the file under it, with focus staying in the panel; Enter closes the diff and opens the real file in the editing view at its first change (Enter on a folder folds it); Tab/Shift-Tab move between files, Space `b` hides/shows the panel, Space `gi` switches between side-by-side and a single-window inline diff (old lines shown above the changed ones; each new diff starts side by side), and `q` or Space `gq` (or pressing the same Space `g` key again) closes it and returns to where you were. Opening another comparison replaces the open one rather than stacking. Git doesn't record a branch's parent, so Space `gb` reads it from the branch's reflog (`Created from X`, or the `checkout: moving from X` that created it) unless the branch was rebased since; otherwise it picks the branch sharing the most of HEAD's history. Without a reflog (expired, or a branch checked out from a remote), a branch forked off yours can look like its parent. When no parent is found at all, Space `gb` opens a branch picker instead. Space `gh` shows the history full-width in the editing view, as a commit graph like `git log --graph`: hash, date and author in columns, then the branch lines in Git's colors (each branch keeps its color), branch/tag names and the subject. It covers every local and remote branch and starts on the checked-out commit; `a` toggles to the current branch only and back. `j`/`k` step over rows that only draw branch lines. Enter on a commit opens its changes in the same Diffview as Space `gg` (file panel and side-by-side diff); `q` goes back to the history on that commit. Space `gf` lists the current file's history (following renames, without the graph), where Enter opens the file's diff in that commit directly. In the lists `q` goes back to where you came from, `R` refreshes, and lists refresh when you return to them or to Neovim. Diffs open in a hidden tab (the tab bar never shows), focus as Diffview places it, and `q` from a history diff returns to its list on the same file. Picking a file in Telescope (Space `sf`/`sg`/`st`, Space Space, LSP pickers) or pressing Space `e` from a diff closes the diff and opens the file or tree in its place; Space `ss` still jumps within the current diff pane. The two diff panes share the width equally after window resizing. Working-tree and branch comparisons use recursive filesystem notifications on macOS, grouping write bursts into one refresh after 300 ms. Only the visible view refreshes in Normal mode; unsaved buffers are preserved. Git index/ref changes are watched too, so staging and commits refresh an open current-changes diff. Refreshes deferred while typing in a terminal resume when leaving it, including closing the popup. Diffview's built-in index polling is disabled; these refreshes are event-driven. Branch comparisons recheck their merge base on Git ref changes and when returning to the view; if it changes, the diff reopens with the selected file preserved when it still has changes, so changes inherited from main don't linger. The Space `gb` fallback picker lists local and remote branches and only selects: Telescope's branch create/switch/rebase/merge/delete shortcuts are disabled there. The help hint is hidden, but `g?` still opens Diffview's built-in help. In either diff pane (or the inline diff), Ctrl `j` / Ctrl `k` jump to the next/previous changed block, continuing into the next/previous file at the boundary. Files without diff hunks are skipped; navigation wraps around the file list. Escape/Caps Lock in Normal mode does not navigate changes. Mouse-wheel/trackpad scrolling over either diff pane automatically focuses that pane and scrolls both sides together, vertically and horizontally; no click is needed. Long lines do not wrap in editing or diff views. Scroll sideways with the trackpad, or use native `zh`/`zl` (one column) and `zH`/`zL` (half a window) to pan left/right. Touchpad scrolling moves one line (or column) per wheel event, so the text follows the finger instead of jumping 3 lines at a time. Each gesture locks to one direction, preventing diagonal drift: it goes vertical on its first vertical event, and sideways only after 4 sideways events with none vertical (roughly a 45° swipe), because kitty reports sideways travel per character width, half a line's height. Pause briefly before changing axes (150 ms without scroll events); terminal mouse events do not report when fingers lift. Scrolling starts immediately, with no polling or timer. Files are shown in full, without collapsed code folds, both while editing and in Git diffs.

[ToggleTerm](https://github.com/akinsho/toggleterm.nvim) opens your shell in a centered popup covering 90% of the editor. Press Space `t` in editor Normal mode to open the last-used session, ready for typing. Press Caps Lock twice (when mapped to Escape in macOS), or Escape twice, within 300 ms to hide it. A single Escape reaches the shell or running program; a double press hides the popup even while a command/editor is running. The popup stays in terminal input mode, including after ordinary mouse clicks; the native Ctrl Backslash, Ctrl N sequence also hides it. Hiding preserves the shell, running commands, working directory, and output for this Neovim session.

Its title shows nine terminal slots, with the current one in brackets. Click a number to switch shells; clicking the active number keeps it open. From the editor, use `:2ToggleTerm` through `:9ToggleTerm` to open another slot, or `:TermSelect` to select an existing session. Each shell starts on first selection. Spaces, numbers, and `t` remain ordinary terminal input. `exit` ends that shell; selecting its slot again starts a fresh one. Click an HTTP/HTTPS link in its output to open it in your default browser; links must fit on one terminal line. This terminal is separate from Sidekick's agent sessions. Ctrl `r` searches shell history; press it again for older matches. The zsh binding is configured by the installation step above: `bindkey '^R' history-incremental-search-backward`. The popup zsh hook selects Emacs editing (`bindkey -e`) so Escape cannot put the shell line editor into Vi mode. Popup key handling no longer uses shell prompt events.

The installation step above includes this hook in `~/.zshrc`; keep it after other key bindings:

```zsh
if [[ -n "$NVIM_POPUP_TERMINAL" ]]; then
  source "$HOME/.config/nvim/shell/popup.zsh"
fi
```

Restart Neovim to load the new mappings and shell settings.

[nvim-treesitter-context](https://github.com/nvim-treesitter/nvim-treesitter-context) adds VS Code-style sticky scroll: once the first line of the class/function you are in scrolls off the top, it stays pinned there, stacked by nesting (e.g. `class Service:` above `def handle(...)`), up to five scopes (the outermost are dropped first), one line each, on the editor's own background with no separator line; their line numbers are a step dimmer than the others. Click a pinned line to jump to it. `grc` lists the callers of the function under the cursor in Telescope, by name (`handle`, `other`), with the call site in the preview; `grr` lists every reference line instead.

[Neoscroll](https://github.com/karb94/neoscroll.nvim) animates keyboard scrolling: Ctrl `d/u` keep their 10-line distance; Ctrl `b/f`, Ctrl `y/e`, and `zt`/`zz`/`zb` also animate. Mouse-wheel behavior remains native, including synchronized Git diff panes.

## Agents

[Sidekick](https://github.com/folke/sidekick.nvim) opens your installed agent CLIs in a right-hand terminal split. Install and authenticate Codex and Claude Code using the steps above; each CLI keeps its own login and permission settings. Start Neovim from the repository root: new agent sessions use the editor's current working directory.

| Keys | Action |
| --- | --- |
| Space `aa` | Show/hide the agent terminal; select a tool on first use |
| Space `as` | Select an installed agent or attach to a running session |
| Space `ad` | Detach the session from Neovim |
| Space `af` | Add the current file path to the agent's input |
| Space `av` (visual mode) | Add the selected code to the agent's input |
| Space `ap` | Pick a prompt or context to add |

Context and prompts fill the agent's input; press Enter there to submit. Inside the agent terminal, Ctrl `h` returns to the editor on the left, Ctrl `z` returns to the previous editor window, and Ctrl `q` enters terminal normal mode, where `q` hides the split. The normal double-Escape terminal escape also works.

Tmux keeps sessions running when hidden, detached, or after Neovim exits; Space `as` lets you reattach. To end an agent process, use that CLI's exit command. No Copilot account or extra completion plugin is needed. Sidekick's file watching refreshes files changed by agents.

On another machine, install `tmux` and your preferred agent CLI, then authenticate that CLI normally. After opening Sidekick once, `:checkhealth sidekick` checks the integration, but upstream also reports missing Copilot and optional CLIs even when using only installed agent tools; those are not required for this setup.

## Python environments

Two language servers split the work. [ty](https://github.com/astral-sh/ty) supplies hover, completion, references, definitions, type definitions, rename, and symbols; its diagnostics are discarded. [Pyright](https://github.com/microsoft/pyright) supplies only diagnostics, so the editor reports what the project's typecheck task reports; its navigation and completion capabilities are removed so results are not duplicated. Both use the project-root `.venv` without requiring shell activation: Pyright via `python.pythonPath`, ty via `VIRTUAL_ENV` (overriding any environment Neovim was started from). Root detection first looks for the nearest ancestor containing `.venv`, so monorepo packages share their workspace environment even when they have their own `pyproject.toml`. Without `.venv`, standard project markers such as `pyproject.toml`, `pyrightconfig.json`, `ty.toml`, `requirements.txt`, and `.git` determine the root. Each project gets its own pair of servers sharing that root.

The project’s `.venv/bin/pyright-langserver` is preferred, including environment/version settings from `[tool.poe.tasks.typecheck.env]`; likewise the project’s `.venv/bin/ty`. Mason’s pinned copies are the fallback for projects without local tools. Diagnostic rules come from `pyrightconfig.json` or `[tool.pyright]`; there is no editor type-checking-mode or severity override. Pyright supplies type diagnostics. [Ruff](https://docs.astral.sh/ruff/)'s language server adds lint diagnostics only in repositories that configure Ruff (`ruff.toml`, `.ruff.toml`, or `[tool.ruff]`), using that configuration; its findings are shown as errors because CI fails on them, and its fix/organize-imports code actions are available through `gra`. Ruff also formats on save through Conform. Both Ruff uses prefer the project's `.venv/bin/ruff` so rules and versions match CI. Lua files get [lua-language-server](https://luals.github.io/) with [lazydev](https://github.com/folke/lazydev.nvim) supplying Neovim API types. Normal LSP completions use Blink; Ctrl Space requests completion and Ctrl Y accepts it.

Restart Neovim after changing this setup. Use `:checkhealth vim.lsp` to inspect attached servers, and `:lua =vim.lsp.get_clients({bufnr=0, name="pyright"})[1].settings.python.pythonPath` to inspect the interpreter (nil means Pyright’s default). The editor checks open files; run the repository’s typecheck task for the full project.

## Dependencies and updates

Tested with Neovim **0.12.5** on macOS. Treat upgrading Neovim itself as a separate change from plugin updates. External tools: Git, tmux, an agent CLI, ripgrep, fd, a C compiler/make, and Python/Node tooling. `uv` is used by the integration checks.

Normal startup does **not** install managed plugins, Mason tools, or syntax parsers, or check for plugin updates. Missing Tree-sitter highlighting falls back to ordinary syntax and reports a repair command once per filetype. Missing/failing formatters allow saving and report errors; `:ConformInfo` shows details. If the plugin manager is missing, Neovim starts with basic editing and an installation hint.

`lazy-lock.json` records plugin commits. The Mason setup in `init.lua` pins the installed fallback tools: ty **0.0.85**, Pyright **1.1.414**, Ruff **0.15.21**, lua-language-server **3.19.1**, StyLua **v2.5.2**, and Tree-sitter CLI **v0.26.11**. Project-installed ty, Pyright, and Ruff still take priority. The plugin lockfile does not pin Neovim, external runtimes, or project virtual environments.

On a new machine, install the external tools and symlink this repository’s `neovim` folder to `~/.config/nvim`. Bootstrap Lazy at the lockfile revision on a fresh installation (only when its directory is missing; create the parent directory first):

```sh
nvim_data="${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
nvim_config="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
mkdir -p "$nvim_data/lazy"
git clone --filter=blob:none --no-checkout https://github.com/folke/lazy.nvim.git "$nvim_data/lazy/lazy.nvim"
git -C "$nvim_data/lazy/lazy.nvim" checkout "$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["lazy.nvim"]["commit"])' "$nvim_config/lazy-lock.json")"
```

Then explicitly install the locked plugins, pinned tools, and syntax parsers:

```sh
nvim --headless '+lua require("lazy").install({wait=true, lockfile=true})' +qa
nvim --headless '+MasonToolsInstallSync' +qa
nvim --headless '+lua require("nvim-treesitter").install({"python","bash","diff","lua","luadoc","markdown","markdown_inline","query","vim","vimdoc","toml","yaml","json","dockerfile","gitcommit","git_rebase"}):wait(120000)' +qa
```

For repair, use `:Lazy restore` for installed plugins (the explicit install command above for missing ones), `:MasonToolsInstall`, or `:TSInstall python` (substitute the affected language). `:checkhealth vim.deprecated` catches configuration API deprecations; `:checkhealth` checks the broader environment. Health checks for lazy-loaded plugins may require opening their feature first. Missing Go/Rust/PHP runtimes are not needed for this Python setup.

**Updates:** start from a clean, committed configuration. Use `:Lazy update plugin-name` for a small related group, review its release notes and the lockfile diff, then run the checks below. Tree-sitter's `:TSUpdate` build hook aligns its parsers on plugin updates. Change Mason version pins deliberately and apply them with `:MasonToolsInstall`. Restart Neovim, exercise startup/search/Git in a real terminal, and commit only after the checks pass.

**Rollback:** revert the update commit, run `:Lazy restore` and `:MasonToolsInstall`, then `:TSUpdate` to align parsers with the restored plugin revision, and restart. These commands do not downgrade Neovim or external Python/Node runtimes; keep your previous runtime installer/version available when upgrading those separately. Avoid bundling a Neovim upgrade with tool and plugin updates. Agent maintenance guidance is in `AGENTS.md`.

## Verification

Run all checks from the `neovim` folder with the active config (temporary projects only; stop at the first failure):

```sh
(
  for nvim_test in tests/*.lua; do
    env -u VIRTUAL_ENV nvim --headless "+luafile $nvim_test" || exit 1
  done
)
```

The terminal-session check covers all nine slots through title clicks and ToggleTerm commands, single Escape reaching a nested commit editor, double Escape hiding the popup, Space `t` reopening it, terminal input after mouse clicks, literal space/number input, shell state/output persistence, returning to the last session, exit/recreation, resize, and no popup keys leaking into the editor. The startup resilience check verifies disabled automatic installs, fallback highlighting, visible formatter failures, and saving when formatting is unavailable. The recent-file and hint-toggle checks cover the customized navigation. The inline-diff check toggles Space `gi` from the diff and the file panel, verifies old lines above changes, the whole file shown, Ctrl `j`/`k` across files, and Enter opening at the first change. The Git view check drives Space `gg`/`gm`/`gb`/`gh`/`gf` in a disposable repository: Diffview with its file panel and side-by-side diff for the change keys (staged/unstaged entries, moving in the panel switching the diff, Enter opening the real file, the same key or `q` going back), the history branch graph without preview (starting on HEAD, `j` skipping graph-only rows, `a` toggling all branches), commits from the history opening in the same Diffview, no tab bar, `q` back to the list on the same file, and Telescope picks and Space `e` from a diff opening in place.

The Python check exercises two independent `.venv` environments (including a nested monorepo package), real dependency/type navigation, hover, cross-file references, workspace symbols, type diagnostics, Ruff lint shown only where Ruff is configured, and Python syntax parsing. The languages check verifies lua-language-server with Neovim API types, Tree-sitter highlighting for TOML/YAML/JSON/Dockerfile/shell/commit messages, and formatting with the project's own Ruff. The Python editing check drives the real keys in a Ruff-configured project: `gd`, `grt`, `K`, `grr`, completion accepted with Ctrl `y`, `grn` rename, the Ruff quick fix through `gra`, and format-on-save for Python and Lua. The editor basics check covers the start-screen shortcuts, theme and status line, core options, backward/smart-case search and Escape, yank highlight, persistent undo, argument/surround text objects, indent detection, Ctrl `h/j/k/l` splits, `-` revealing the current file, and yanking to/pasting from the macOS clipboard (restoring your clipboard afterwards). The restart check runs a real `:restart` in a terminal UI and verifies it starts fresh without errors: one view with the folder tree, previously open files not restored. The git-parent check verifies Space `gb`'s parent-branch detection: from the reflog, with an explicit start point, after a rebase, with an expired reflog, and on a branch without commits of its own. The gitsigns check verifies change markers, next-change jumps, and staging a single hunk in a disposable repository. The search check exercises all four pickers, unopened-file type results from a fresh session, and isolation between repositories. The diagnostics check verifies errors-only presentation, error-list toggling, and retention of the server's complete diagnostic data. The autosave check verifies FocusLost writes, normal save hooks, excluded buffers, and visible write failures. The commit-refresh check runs a real commit in the popup terminal and verifies that Current Changes clears after closing it without switching tabs. The branch-refresh check merges main into a feature branch and moves refs without changing files, verifying both diff panes, tab placement, and unsaved-buffer preservation. The diff-scroll check sends real mouse-wheel events over unfocused panes and verifies synchronized scrolling, one line per event, direction locking (including diagonal swipes that start sideways), and ordinary-window behavior. The added-file check verifies a new file is shown as added against the empty side, Ctrl `j`/`k` into and out of it, and the modified file next to it keeping its own diff after scrolling. The code-context check scrolls a method's header out of view and verifies the pinned class and method lines, then verifies `grc` lists both callers.

For Sidekick, check CLI startup, file/selection prefill, tmux detach/reattach, and refresh after an external file edit in a disposable project. Prefill does not submit a model request; press Enter only when you intend to send it.

## Upstream implementations

- [Joel's configuration and agent guide](https://github.com/joelhooks/dotfiles)
- [Sidekick agent integration](https://github.com/folke/sidekick.nvim)
- [Telescope](https://github.com/nvim-telescope/telescope.nvim) and [Neo-tree](https://github.com/nvim-neo-tree/neo-tree.nvim)
- [ty configuration](https://docs.astral.sh/ty/configuration/), [Pyright configuration](https://github.com/microsoft/pyright/blob/main/docs/configuration.md), and Neovim LSP configuration for [ty](https://github.com/neovim/nvim-lspconfig/blob/master/lsp/ty.lua) and [Pyright](https://github.com/neovim/nvim-lspconfig/blob/master/lsp/pyright.lua)
- [Tree-sitter setup](https://github.com/nvim-treesitter/nvim-treesitter), [Catppuccin](https://github.com/catppuccin/nvim), [Rose Pine](https://github.com/rose-pine/neovim), [Tree-sitter context](https://github.com/nvim-treesitter/nvim-treesitter-context), and [Conform](https://github.com/stevearc/conform.nvim)
