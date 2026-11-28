# Python

Filetype: `python`. Pack `python` (installer checklist, or `<leader>Sp` → Languages).

## Tools

| What | With |
|---|---|
| Types, navigation, hover | `basedpyright` (type checking "standard"; a `pyproject.toml`/`pyrightconfig.json` setting wins). `K` shows the **docstring** from the project's interpreter (`inspect.getdoc`, so numpy/pandas docs appear even though their stubs only carry types), or the LSP docstring when the symbol belongs to a local variable (`obj3.isna`). Code examples and signatures are left out and the window opens clean (no line numbers). It has `f` full screen, `y` copy all and `q` close; `gK` keeps the LSP type hover |
| Lint, quick fixes, imports | `ruff` (its server; in light mode it runs as a linter instead) |
| Format on save | `ruff` (organize imports, then format) |
| Debug | `debugpy` (Mason; `Pk` repairs it) |
| Notebooks / REPL | JupyterLab, IPython (project dependencies, or the system ones) |
| Run output | `<leader>pr`: `array(…)`, boxed tables, dtypes/nulls, stats, sparklines, histogram, heatmap, formulas |
| Floating IPython | `<leader>pF` toggles a persistent float; `<leader>ps` sends the line or visual selection, keeps definitions, and returns focus to the editor |
| Inlay hints | `basedpyright` (inferred variable types, call-argument names and return types; on by default, `<leader>ph` toggles) |
| Auto-import | basedpyright code action (`<leader>ca`) and completion; local modules, the stdlib, and modules already imported |
| Clean imports | remove unused ones, dedupe/sort into stdlib / third-party / local sections, add missing ones, and optionally remove unused variables (ruff F841); on save by default |
| Package/data imports | typed aliases (`np`, `pd`, `plt`, `sns`, `sp`, `sk`, `torch`, `tf`, `cv2`, `px`…) and symbols (`train_test_split`) offer canonical imports, added at the top of the file (0 tokens); with `python.imports.auto_on_type` they are also inserted as soon as you type the alias or expand a snippet that uses it |
| Data file paths | inside `pd.read_csv("…")`, `read_excel`, `read_parquet`, `open(…)`: real project files, filtered by reader |
| DataFrame columns | `df["…` and `df.…` after `df = pd.read_csv(…)`: the columns of that file, with a rough type from a sample |
| Treesitter | `python`, `toml`, `requirements` |

**Installed for you**: Python 3 is a system tool (the setup wizard offers it); `./install.sh` installs **uv** when the
Python pack is active (the pack now detects `python3`/`python`, so a machine with Python gets it); and **ruff**,
**basedpyright** and **debugpy** come from Mason. `Pk` (or `:PythonDoctor`) checks all of them and installs what is
missing. pandas, NumPy and JupyterLab are **not** global: they belong to each project's `.venv`.

**The project is the unit**: a uv project (one with `uv.lock`) runs through `uv run`; otherwise the `.venv` python;
otherwise `python3`. basedpyright uses the same `.venv` as its interpreter, so the imports you installed resolve.
`e` in the menu shows which interpreter is in use, `u` syncs it, and `t` prints the dependency tree.

## `<leader>p` menu (only in `*.py`)

The keys are in [`CHEATSHEET.md`](../../CHEATSHEET.md). What they do:

- **Run**: the current file (a PEP 723 script with a `# /// script` header runs through `uv run`, so its inline
  dependencies work); the project's entry point; or the file as a module (`python -m …`, which keeps relative
  imports working). The file key saves the buffer first: the terminal runs what is on disk. The project entry point is
  detected, best first: `[project.scripts]` (run with `uv run`), a package with `__main__.py` (`src/<pkg>/` or
  `<pkg>/`), Django's `manage.py runserver`, and `main.py` / `app.py` / `run.py` when it is a FastAPI app
  (`uvicorn … --reload`), a Flask app (`flask … run --debug`), a Streamlit app, or a plain script. One candidate runs
  directly; several open a picker.

**Pretty output** (`<leader>pr`): the file key runs the script through `utils/pypretty/runner.py`, a small runner
with plain `python file.py` semantics (same `argv`, `sys.path`, `__main__`, imports and exit code). Only how values
look changes, Jupyter-style: numpy arrays print as `array([[1, 2, 3, 4], …])`; the long ones are cut with `...`
(first/last values or rows) to fit the pane, while `shape`, `dtype` and the stats still describe every value in one
dim line.
DataFrames and Series become a boxed table (one cell per value, bold header, index, shape below) sized to the pane,
with extra columns collapsed to `…` and extra rows to `...`; in narrow panes the summary lines are shortened too so
nothing spills over. If the project has `sympy`, expressions are printed with its unicode pretty printer (`√`,
`∑`, matrices); no dependency is installed for it. Long lists and dicts are cut with `... +N more` instead of one
item per line.

**Reading the data**: every numeric array, Series or column gets a dim `mean ± std · min…max · n=…` line, and values
more than two standard deviations out are bold; the header's dtype row is colored by kind (int, float, text, bool,
date) and counts nulls as `·N`; `None`/`NaN` print as `∅` and infinities as `∞`. A numeric Series gains a `spark`
column (`▁▂▃▄▅▆▇█`) and a small histogram with ranges (empty ranges show `·`, with a legend
`spark ▁ min … █ max · histogram bars = counts per range`); an unnamed Series labels its values column `value`.
Numeric table cells get an Excel-like background by sign and magnitude (red/blue, with light or dark shades taken
from `vim.o.background`), and correlation matrices add a `-1 red · 0 dim · +1 blue` legend. A run ends with a dim `✓ 0.42s · exit 0`. Each `pr` clears the pane (and its scrollback) first, so only the last
result is on screen; `<leader>Sp` → Python → *Clear terminal on run* turns that off. Negative numbers are red, the
rest cyan.
A crash shows the traceback without the runner's own frames; with `rich` installed (`uv add --dev rich`) it is
rich's panel, and `<leader>Sp` → Python → *Traceback with locals* adds the variables of each frame. Piped or
redirected stdout is byte-identical to the plain command (nothing is patched when stdout is not a terminal),
`NO_COLOR=1` keeps the layout and drops the colors, and `settings.python.pretty = false` (or `<leader>Sp` → Python →
*Pretty run output*) restores the plain `python file.py`. A PEP 723 script keeps `uv run <file>` unchanged: uv owns
the command that installs its inline dependencies.

**Plots**: when a script calls `plt.show()`, the runner saves the figure as a transparent PNG under
`$XDG_CACHE_HOME/leader/plots` (or `~/.cache/leader/plots`), draws it in the pane with truecolor quadrant blocks
(`▀▄▌▐▚▞▖▗▘▙▛▜▝▟`, two pixels per axis per cell) scaled to the split, and also writes a small HTML page showing the
image at full width. Its path is printed as a **clickable OSC 8 link**; follow it with the mouse, with `gx` on the
terminal line, or with `<leader>pg` (opens the newest figure in the browser). The background follows the theme
(`--light`). `<leader>Sp` → Python → *Plots in terminal* disables it (a normal `show()` window returns).
No extra dependency: matplotlib already brings Pillow.

**Package vs file**: `uv init --app` writes `src/<pkg>/__init__.py` with a `main()` and a `[project.scripts]` entry.
`uv run <script>` (the project key) calls `main`; `python src/<pkg>/__init__.py` (the file key) only executes the file,
so it prints nothing unless it ends with `if __name__ == "__main__": main()`. `python -m <pkg>` (the module key) needs
a `<pkg>/__main__.py`; create it with:

```python
from . import main

main()
```

The script name is exactly the key in `[project.scripts]`: for `plot-xy = "plot_xy:main"` the command is
`uv run plot-xy`, not `uv run plot_xy`.
- **REPL**: plain `python -i <file>`, IPython with the file loaded, or JupyterLab in the project. IPython and JupyterLab
  have to be installed in the project (`uv add --dev ipython jupyterlab`) or on the machine.
- **Floating IPython**: `<leader>pF` opens a persistent float (no banner, no exit confirmation, history suggestions and
  tab completion). `Esc` hides it and the process survives; `<leader>pF` brings it back. `<leader>ps` sends the current
  line or the visual selection: one line goes directly, a block is executed with `%run -i` so indentation and
  definitions persist. The cursor stays in the editor, which makes this the fast loop for exploring data.
- **REPL workspace** (`<leader>pC`, the *REPL / IPython* group): a more structured version of that loop. Each named
  session has its own terminal, its own `.py` notebook of `# %%` cells under `stdpath("state")/python-repl` and its own
  saved, prompt-segmented output. Start or switch sessions from the picker; the first use creates a "default" one and
  opens its cell file. `Send cell` executes the cell under the cursor (or the selection) through `%run -i`, so
  definitions and indentation survive. `Split code into cells` inserts `# %%` before top-level `def`/`class`/decorators
  and after the import block (idempotent, never rewrites existing markers). `Segment output` parses `In [n]:` / `Out[n]:`
  (and plain `>>>`) into readable blocks and keeps a `.out.txt` next to the cells.
  The **local model** lives in the same group: `Explain output` sends the last lines of that session's terminal to the
  configured light backend (the one from `<leader>am`, so Ollama/LM Studio work with no token), `Generate code` asks for
  Python and runs the answer straight into the REPL, `Chat` opens the agent chat with the current cell and the session
  output already in the composer, and `Toggle local completion` switches the FIM ghost text used while typing cells.
  The folder is configurable with `settings.python.repl.folder`; `output_lines` caps what the model reads from the terminal.
- **Tests in the editor** (the same keys in every language with tests): the test under the cursor (a `test_…`
  function, a method of a `Test…` class, a whole `Test…` class), the file, the project, the last run again. pytest runs
  with a JUnit report: each test line gets a mark (✓ passed, ✗ failed, ○ skipped, … running), a failure is a
  diagnostic on the line of the test file where the traceback stops, the failures go to the quickfix list. Parametrized
  cases count as their function. From a module (not a test), the key runs its test file (`tests/test_<name>.py`). The
  file toggle jumps between a module and its test (creating `tests/test_<name>.py` when there is none). The output key
  shows what pytest printed.
- **Coverage**: `python -m pytest --cov` (needs `pytest-cov`).
- **Standard imports and snippets** (0 tokens, no model): the catalog in `utils/pyimports.lua` holds the aliases the
  industry actually uses — `np`, `pd`, `plt`, `sns`, `sp`, `sk`, `torch`, `tf`, `cv2`, `xgb`, `lgb`, `px`, `sm`/`smf`,
  `pl`, `pq` — plus the common sklearn/scipy symbols and stdlib helpers. Typing the alias offers the canonical statement
  as a completion; accepting it keeps the alias where you typed it and inserts the import after the docstring/`__future__`
  and the existing imports. With `python.imports.auto_on_type = true` (the default) the import is added **as soon as the
  alias appears as a whole word in the line**, so expanding a snippet that uses `pd`/`np`/`plt` leaves the file clean too.
  Aliases inside strings and comments are ignored, and ambiguous short names (`go`, `os`, `sys`, `re`, `json`) are only
  offered as completions, never inserted on typing. The dataset snippets (`readcsv`, `pddf`, `pltfig`, `sksplit`,
  `skpipe`, `skreport`, `spmin`, `pxfig`…) use those standard aliases; `<leader>pn` opens the picker of every import and
  of the ready-made bundles (data analysis, ML, deep learning, plots).
- **Clean imports** (`<leader>pK`, or the flat `k` for "clean all" and `Q` for unused variables; every action also has a
  `:PyClean`, `:PyUnusedImports`, `:PySortImports`, `:PyAddImports`, `:PyUnusedVars`, `:PyCleanToggle` command): the
  unused-import check is pure Lua and deliberately conservative — a bound name found anywhere outside its own import
  (even in a comment, a string or `__all__`) keeps the import, so re-exports and dynamic use are never broken. Sorting
  groups statements into `__future__`, stdlib, third-party and relative sections, deduping exact repeats. Missing imports
  come from the same catalog as the auto-import (0 tokens). Removing unused **variables** is the one step that needs a
  real Python parser: it goes through ruff's `F841` fix with `--unsafe-fixes` and is an explicit command only, never part
  of the save hook. `python.clean.on_save` (default true, toggle with `<leader>pKt`) runs the three safe steps in
  `BufWritePre`; `settings.python.clean` is where it lives.
- **ruff**: check the project, fix what it can, organize imports in the file, format the buffer (also on save).
- **basedpyright**: check the whole project from the command line (the LSP already reports diagnostics in the open
  files; this is the full check).
- **uv**: add packages, add dev packages, remove, sync, upgrade the lock, print the dependency tree, print what is
  outdated, and build the sdist/wheel into `dist/`.
- **Project** (the `P` submenu): create a new uv project (application, library, PEP 723 script or **data analysis**;
  applications and libraries are synced immediately, data analysis installs the full stack), create or recreate
  `.venv`, install and pin a Python version (`uv python install` + `uv python pin`), run any command inside the project
  environment (`uv run …`), run an ephemeral tool with `uvx`, open the project's files (`pyproject.toml`, `uv.lock`,
  `.python-version`, ruff/pytest config, Dockerfile, `.env`…), and **check/install the editor tools** (`Pk`).
- **Setup** (`<leader>pS`): ruff config (standard or strict), `pytest.ini`, `.python-version`, a uv Dockerfile and
  its `.dockerignore`, GitHub Actions (uv: lockfile install, ruff, pytest), pre-commit hooks, `.editorconfig`, a
  Makefile preset, `.gitignore`. Filled from `pyproject.toml` (name, `requires-python`); never overwrites.
- **Debug** (`<leader>pD`): the file, or the test under the cursor through pytest, with the project's interpreter;
  breakpoints, continue, steps and the panel, as for Dart.

## Workflows

**A new project, from nothing**

1. `<leader>pPi` (or `:PythonInit` from any buffer) → `Application`, and type the folder (e.g. `~/code/my-api`).
   `uv init` writes
   `pyproject.toml`, `src/<name>/`, `.python-version` and a console script; `uv sync` creates `.venv` and `uv.lock`.
2. `<leader>pa` / `<leader>pd` to add runtime or dev dependencies (uv updates the lock and the venv).
3. `<leader>pp` runs the console script; `<leader>pr` runs a single file; `<leader>pl` runs it as a module.
4. `<leader>pm` tests the test under the cursor; `<leader>pDd` debugs the file.

**A data-analysis project (the pandas book)**

1. `<leader>pPi` (or `:PythonInit`) → `Data analysis` and type the folder. `uv init --bare` + `uv add` installs
   pandas 2.x (the 2022 book's era), NumPy, matplotlib, SciPy, statsmodels, scikit-learn, pyarrow, JupyterLab,
   IPython, the Excel/HTML/SQL/HDF5 readers and `pytest`/`pytest-cov`/`ruff`; `.venv` and `uv.lock` are created.
2. `<leader>pj` opens JupyterLab in the project and `<leader>pI` IPython with the current file. `<leader>pp` falls back
   to the current file (a bare project has no console script); use a notebook or `<leader>pPr` for a command.
3. `<leader>pa` adds more packages (e.g. `seaborn polars duckdb`); `<leader>pd` adds dev tools.
4. `<leader>pu` re-syncs after pulling; `<leader>pPk` repairs the editor tools if anything is missing.

**An existing project**

1. `<leader>pPk` (check/install the editor tools), `<leader>pu` (`uv sync`) and `<leader>pe` (which interpreter is in
   use).
2. `<leader>pv` / `<leader>px` (ruff), `<leader>py` (basedpyright), `<leader>pf` (format).
3. `<leader>pt` (dependency tree), `<leader>pPo` (outdated), `<leader>pb` (build).
4. `<leader>pPr` runs an arbitrary command in the project environment (e.g. `pytest -k api -x`); `<leader>pPx` runs a
   one-off tool without adding it to the project (`uvx ruff check .`).

**Data analysis**

`<leader>pj` starts JupyterLab from the project; `<leader>pI` opens IPython with the current file loaded. Add them to
the project with `<leader>pd` (`ipython jupyterlab`) so they see the project's pandas/NumPy.

## Imports, paths and columns (no AI, no process for text files)

Four small local helpers make the data-analysis loop much shorter. They cost 0 tokens and stay out of the way when
you are not doing data work.

**Imports.** Type `pd`, `np`, `plt`, `sns`, `Path`, `train_test_split`, `StandardScaler`… and the completion menu offers
the canonical statement. Accepting it leaves the alias you typed at the cursor and inserts `import pandas as pd` (or the
matching `from … import …`) at the top of the file, after the module docstring and the other imports — never in the
middle of a function. Already-present statements are skipped. A package that is not installed in the project still
offers the import with a `uv add <pkg>` hint, so nothing is hidden while you are learning. For several at once,
`<leader>pn` opens a checklist with ready-made bundles (data-analysis starter, plots, machine learning, statistics)
and every individual import; `:PyImport pandas numpy` does the same from a command. `uv add` in the same session is
picked up the next time the package list is read.

**Attributes and builtins.** Typing `pd.`, `plt.` or `np.` immediately offers the names that module actually exports,
read from its installed stubs/source (`.pyi` first, then `.py`) and cached by `mtime + size`. A variable assigned from
`pd.read_csv(…)`/`pd.DataFrame(…)` gets the methods of `DataFrame` (`df.groupby`, `df.head`…); `pd.Series(…)` gets
`Series`. `print`, `len`, `for`,
`if`, `None`… are offered locally too, even in an empty file. basedpyright takes about a second to answer a completion
at a **new** position — it caches per position and every keystroke invalidates the old one — so these local items keep
the menu useful while it works; the typed, documented LSP items arrive alongside them. The module aliases are also
warmed once when the server attaches, so completions on code that is already in the file are instant. Blink shows the
menu after 150 ms instead of waiting up to 2 s for every provider, then merges the LSP items when they arrive.
Turn the local attribute items off with `attributes.enabled = false` if you only want LSP completions.

**Paths.** Inside a reader call — `pd.read_csv("…")`, `read_excel`, `read_json`, `read_parquet`, `read_html`, `open(…)`,
`Path(…)` — completion lists the files that actually exist. It opens again right after typing `/` (so `data/` alone is
enough, no letter needed). It looks under `data/`, `datasets/` and the project root first (then the buffer's folder),
filters by what the reader can open, and appends `/` to folders so you can keep walking down the tree. The label and
the inserted text are the **whole path you typed**: accepting `data/sa` gives `data/sales.csv`, never a bare filename
that loses the folder. The detail column shows the size and extension, and the documentation window shows the first
lines of the file. Paths typed from `~`, `/` or `./` work too. `readcsv`, `readexcel`, `readparquet` and `readjson`
snippets start you at the right place inside the string.

**Columns.** Once a variable is assigned from a reader (`df = pd.read_csv("data/sales.csv")`), `df["…`, `df.loc[:, "…`
and `df.…` complete with that file's column names. The type guess next to each column (`int`, `float`, `date`, `bool`,
`str`) comes from the first rows, not from a model. CSV/TSV, JSON and Markdown tables are parsed in Lua from the header
and cached by `mtime + size` (one read per file, a few KB); Excel and parquet ask the project's Python **once** in the
background and cache the answer. With `read_sql("SELECT …", con)` the columns come straight from the SELECT list.
No server, no AI, no work until you type where a column belongs.

Knobs live in `core.settings.python`: `imports.enabled`, `imports.suggest_missing`, `attributes.enabled`,
`data.enabled`, `data.sample_bytes`, `data.max_columns`, `data.roots` and `data.python_timeout_ms`. Text parsing stays under
`sample_bytes`; a corrupted or binary file simply offers no columns instead of slowing typing down.

## Snippets

`testfunction`, `parametrize`, `fixture`, `dataclass` (frozen, slots), `ifmain`, `exception` (with its data),
`readcsv`, `readexcel`, `readparquet`, `readjson` (they open the path completion above), `dfhead`, `dfinfo`.

## Pitfalls

- basedpyright needs the dependencies installed in the `.venv` to resolve imports: `uv sync` first.
- `uv add` / `uv sync` need a `pyproject.toml`; the menu says so instead of creating one by accident. Use the `P`
  submenu to create a project.
- `Pv` recreating `.venv` deletes the packages installed in it; the modal warns first.
- `Pp` may download a Python version; `uv python pin` only writes `.python-version`.
- `r` runs the file (with the pretty output), not the project: a package `__init__.py` that only defines `main()`
  prints nothing; use the project key (`uv run <script>`) or add the `if __name__ == "__main__": main()` guard. `l`
  needs `<pkg>/__main__.py`.
- `Pr` (`uv run …`) is for commands, not for shell syntax: what you type goes after `uv run` as-is.
- Tests from a class that does not start with `Test` are not collected by pytest, so they get no mark either.
- No global data stack: pandas/NumPy/JupyterLab live in each project's `.venv`, so `Pi` → `Data analysis` (or
  `uv add`) is what makes them available; the system Python stays clean.
- Tests and coverage need `pytest` and `pytest-cov` in the project: `<leader>pd` adds them
  (`uv add --dev pytest pytest-cov`); the data starter includes them.
- The data starter pins `pandas<3` to match the 2022 book. `uv add 'pandas>=3'` upgrades to pandas 3 (then check the
  migration notes: Copy-on-Write and the `str` dtype change some idioms; chained assignment stops working).
- `Pk` installs `uv` and the Mason tools when they are missing; `:MasonInstall debugpy` is the manual fallback.
