# Claude Harness

A modular, manifest-driven toolkit for Claude Code projects. Install only the
modules you need — each module brings its own skills, scripts, hooks, and
configuration.

## Quick start

1. **Clone into your project** (as `.claude-harness/`):
   ```bash
   git clone git@github.com:rjskene/harness.git .claude-harness
   # or: git submodule add git@github.com:rjskene/harness.git .claude-harness
   ```

2. **Create your manifest** in the project root:
   ```bash
   cp .claude-harness/manifest.example harness.manifest
   # Edit harness.manifest — uncomment the modules you want
   ```

3. **Create your config** in the project root:
   ```bash
   # For each enabled module, copy its variables from:
   #   .claude-harness/modules/<name>/config.example
   # into a single harness.config file.
   touch harness.config
   cat .claude-harness/modules/pipeline/config.example >> harness.config
   ```

4. **Run the installer:**
   ```bash
   bash .claude-harness/install.sh
   ```

5. **Wire up hooks** — check each module's `settings.json.fragment` and merge
   the relevant entries into `.claude/settings.json`. The installer does NOT
   modify settings.json automatically.

## Available modules

| Module | Description |
|--------|-------------|
| `pipeline` | GitHub issue pipeline: plan, evaluate, execute, review |

## Adding a new module

1. Create `modules/<name>/` with:
   - `module.conf` — name, description, config prefix
   - `config.example` — module-specific variables (prefixed with `MODULE_CONFIG_PREFIX`)
   - `skills/`, `scripts/`, `hooks/` — as needed (`.template` files get envsubst)
   - `settings.json.fragment` — optional hook wiring reference
2. Users add the module name to `harness.manifest` and merge config variables.
3. Run `install.sh`.

## How it works

- **Manifest** (`harness.manifest`) — one module name per line
- **Config** (`harness.config`) — all module variables in one file, prefixed by module (e.g., `PIPELINE_*`)
- **Templates** — `.template` files in skills/hooks get `envsubst` at install time; script templates are copied as-is (they source `harness.config` at runtime)
- **Idempotent** — installer skips unchanged files

## Prerequisites

- `envsubst` (part of `gettext`)
  - Linux: `sudo apt-get install gettext-base`
  - macOS: `brew install gettext && brew link --force gettext`
  - Git Bash (Windows): included by default
- `gh` CLI — for GitHub operations
- `jq` — for hook JSON parsing

## Repo structure

```
harness/
├── install.sh              # Manifest-driven installer
├── manifest.example        # Example manifest
├── README.md
└── modules/
    └── pipeline/           # Issue pipeline module
        ├── module.conf     # Module metadata
        ├── config.example  # PIPELINE_* variables
        ├── settings.json.fragment
        ├── skills/         # SKILL.md.template files
        ├── scripts/        # Shell scripts (.template = runtime config)
        └── hooks/          # Python/shell hooks (.template = envsubst)
```
