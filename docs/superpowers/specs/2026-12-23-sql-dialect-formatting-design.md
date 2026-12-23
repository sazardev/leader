# SQL dialect for formatting, linting and the chip

## Intent

Writing SQL in a file that has no database connection formats as PostgreSQL no
matter what engine the code is for: T-SQL (`GO`, `[dbo].[Users]`, `TOP 10`) and
MySQL come back mangled, and nothing on screen says which dialect will be used.
The dialect machinery already exists (`sqlrun/dialects/`: postgres, sqlite,
mysql, mariadb, sqlserver, duckdb); what is missing is a correct default, a
visible one, and a way to pin it for a single file.

## Goals

- With no connection and no explicit choice, format/lint with the dialect the
  file is written in, detected from strong syntax markers.
- The effective dialect is visible on the statusline chip.
- `<leader>QD` can pin the dialect for the project or for just the open file.
- Manual format says something when `sql-formatter` is not installed.

## Non-goals

- sqls table completion with no connection: it needs a real database.
- Letting buffer content beat a connection: a connection stays ground truth.
- Running client binaries or opening connections from detection.

## Constraints

- Detection is a pure function in `sqlrun/dialects/init.lua`, tested in
  `scripts/test-langs.lua` like the other registry functions.
- The resolution chain stays in `sqlrun/init.lua` (`dialect_info`); the
  per-project/per-file storage stays in `sqlrun/dialect.lua`.
- `dialect_info` is called by completion on every keystroke: detection must be
  cached per buffer (changedtick) and throttled.

## Current behavior

`dialect_info()` = forced dialect of the project (`<leader>QD`, state dir) →
the project's connection → `settings.sql.dialect` (default `postgres`). The
formatter (`--language`), SQLFluff (`--dialect`), the keyword source and the
sqls driver all read it. The chip shows the connection (`PG app`) or `SQL ?`.

## Approaches

1. **Only make `<leader>QD` more discoverable** (per-file scope, chip). Cheap,
   but the common case still needs the user to act on every project.
2. **Detect from the file, show it, and allow per-file pinning** (chosen). The
   common case is right by itself, the wrong case is one picker away, and the
   chip makes both legible.
3. **Always detect and let content beat the connection.** Rejected: a URL or a
   `.db` file is a fact; markers are a guess.

## Design

### Resolution chain

1. Dialect pinned for this file (`<leader>QD`, scope "file").
2. Dialect pinned for this project (existing behavior).
3. The project's connection.
4. Dialect sniffed from the buffer's first lines.
5. `settings.sql.dialect`, else `postgres`.

`dialect_source()` returns `file`, `forced`, `connection`, `detected` or
`default`; the info panel prints it as it does today.

### Sniffing (`dialects.sniff(lines) -> id?`)

- Input: the buffer's first 200 lines, `--` line comments removed.
- Each engine has a marker table with weights; a marker may match many times
  but its weight counts once (capped).
- Sketch of the markers:
  - SQL Server: a line that is only `GO`; `[identifier]` brackets;
    `nvarchar`, `datetime2`, `uniqueidentifier`, `identity(`, `top N`,
    `declare @`, `set nocount`, `getdate()`, `isnull(`.
  - MySQL: backtick identifiers; `auto_increment`; `engine=`; `unsigned`;
    `limit a, b`; `on duplicate key update`; `insert ignore`.
  - SQLite: `autoincrement`; `pragma `; `sqlite_master`; `without rowid`;
    `integer primary key`.
  - PostgreSQL: `::` casts; `serial`/`bigserial`; `ilike`; `$1` placeholders;
    `jsonb`; `create extension`; `nextval(`; `on conflict`.
- The winner must reach a minimum score and lead the second by a margin;
  otherwise `nil` (the fallback decides). Conservativeness beats coverage: a
  wrong guess is worse than PostgreSQL for Postgres-like syntax.

### Caching

Per buffer: the changedtick plus a short throttle (500 ms). Edits invalidate
the result; completion calls within the throttle reuse it.

### `<leader>QD` picker

Same list (auto + the six engines); `<C-f>` switches the scope between
"project" and "this file" and reopens the list with the scope in the title and
the current choice marked. Choices are stored in the existing state JSON map:
project entries keyed by the project root, file entries by the absolute file
path (a file path never equals a project root).

### Chip

- Connection whose dialect is the effective one: unchanged (`PG app`).
- Connection but another dialect pinned/detected: `MSSQL · PG app`.
- No connection: `<short> ?` (was `SQL ?`), e.g. `MySQL ?`.

### Formatter feedback

The SQL menu's `f` (and `:Sql format`) goes through `sqlrun.format()`: if
`sql-formatter` is not executable, warn with the install hint; otherwise run
the usual conform format (which already notifies a formatter error).

## Verification

- Unit: one sample per engine sniffs to its engine; an ambiguous file and an
  empty one give `nil`; a `--` comment does not vote.
- Manual: a T-SQL / MySQL / SQLite / PostgreSQL file with no connection gets
  the right `--language`, the chip names it, and `<leader>QD` → `<C-f>` →
  SQL Server changes only that file.
- `scripts/test-langs.sh`, `scripts/gen-cheatsheet.sh --check`.

## Calls made while designing

- Per-file pins are persisted (same JSON) rather than session-only.
- DuckDB is not sniffed (its syntax is PostgreSQL-like; the connection or the
  fallback decides).
- `<C-f>` inside the existing picker instead of a new menu key.
