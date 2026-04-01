#!/bin/bash
set -euo pipefail

# install.sh -- Manifest-driven installer for claude-harness modules.
#
# Reads harness.manifest from the project root, then for each enabled module:
# - Renders .template files via envsubst (skills, hooks)
# - Copies scripts as-is (they source harness.config at runtime)
# - Copies non-template hooks/skills as-is
#
# Usage: bash .claude-harness/install.sh

HARNESS_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$HARNESS_DIR/.." && pwd)"
CONFIG_FILE="$PROJECT_ROOT/harness.config"
MANIFEST_FILE="$PROJECT_ROOT/harness.manifest"

# --- Preflight checks ---

if [ ! -f "$MANIFEST_FILE" ]; then
  echo "ERROR: harness.manifest not found at $MANIFEST_FILE"
  echo "Copy .claude-harness/manifest.example to harness.manifest and edit it."
  exit 1
fi

if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: harness.config not found at $CONFIG_FILE"
  echo "Create harness.config with the variables required by your enabled modules."
  echo "See each module's config.example for reference."
  exit 1
fi

if ! command -v envsubst &>/dev/null; then
  echo "ERROR: envsubst not found."
  echo "  Linux:  sudo apt-get install gettext-base"
  echo "  macOS:  brew install gettext && brew link --force gettext"
  echo "  Git Bash (Windows): included by default"
  exit 1
fi

# --- Parse manifest ---

MODULES=()
while IFS= read -r line; do
  line="${line%%#*}"       # strip comments
  line="${line// /}"       # strip whitespace
  [ -z "$line" ] && continue
  MODULES+=("$line")
done < "$MANIFEST_FILE"

if [ ${#MODULES[@]} -eq 0 ]; then
  echo "No modules enabled in harness.manifest."
  exit 0
fi

# Validate all modules exist before doing anything
for mod in "${MODULES[@]}"; do
  if [ ! -f "$HARNESS_DIR/modules/$mod/module.conf" ]; then
    echo "ERROR: Module '$mod' not found (expected $HARNESS_DIR/modules/$mod/module.conf)"
    exit 1
  fi
done

# --- Source config and build per-module envsubst var lists ---

source "$CONFIG_FILE"

echo "=== Claude Harness Installer ==="
echo "  Harness:  $HARNESS_DIR"
echo "  Project:  $PROJECT_ROOT"
echo "  Config:   $CONFIG_FILE"
echo "  Manifest: $MANIFEST_FILE"
echo "  Modules:  ${MODULES[*]}"
echo ""

TOTAL_SKILLS=0
TOTAL_SCRIPTS=0
TOTAL_HOOKS=0
TOTAL_SKIPPED=0

# --- Helper: render a template file ---
render_template() {
  local template="$1" output="$2" envvars="$3"
  local rendered
  rendered=$(envsubst "$envvars" < "$template")

  if [ -f "$output" ] && [ "$(echo "$rendered" | diff -q - "$output" 2>/dev/null; echo $?)" = "0" ]; then
    echo "  [skip] $(basename "$output") (unchanged)"
    TOTAL_SKIPPED=$((TOTAL_SKIPPED + 1))
    return
  fi

  mkdir -p "$(dirname "$output")"
  echo "$rendered" > "$output"
}

# --- Helper: copy a file if changed ---
copy_if_changed() {
  local src="$1" dest="$2" counter_name="$3"
  if [ -f "$dest" ] && diff -q "$src" "$dest" >/dev/null 2>&1; then
    echo "  [skip] $(basename "$dest") (unchanged)"
    TOTAL_SKIPPED=$((TOTAL_SKIPPED + 1))
    return
  fi
  mkdir -p "$(dirname "$dest")"
  cp "$src" "$dest"
}

# --- Install each module ---

for mod in "${MODULES[@]}"; do
  MOD_DIR="$HARNESS_DIR/modules/$mod"
  source "$MOD_DIR/module.conf"

  echo "--- Module: $MODULE_NAME ---"
  echo "    $MODULE_DESCRIPTION"

  # Build envsubst variable list from config prefix
  ENVSUBST_VARS=""
  while IFS='=' read -r key _; do
    key="${key// /}"
    case "$key" in
      "${MODULE_CONFIG_PREFIX}"_*)
        export "$key"
        ENVSUBST_VARS+=" \$$key"
        ;;
    esac
  done < <(grep -E "^${MODULE_CONFIG_PREFIX}_" "$CONFIG_FILE" 2>/dev/null || true)

  # Skills
  MOD_SKILLS=0
  for template in "$MOD_DIR"/skills/*/SKILL.md.template; do
    [ -f "$template" ] || continue
    skill_name="$(basename "$(dirname "$template")")"
    output="$PROJECT_ROOT/.claude/skills/$skill_name/SKILL.md"
    render_template "$template" "$output" "$ENVSUBST_VARS"
    if [ $? -eq 0 ]; then
      echo "  [ok]   skills/$skill_name/SKILL.md"
    fi
    MOD_SKILLS=$((MOD_SKILLS + 1))
  done

  # Scripts -- templates are copied as-is (they source config at runtime)
  MOD_SCRIPTS=0
  for file in "$MOD_DIR"/scripts/*; do
    [ -f "$file" ] || continue
    base_name="$(basename "$file")"
    # Strip .template suffix for output name
    output_name="${base_name%.template}"
    output="$PROJECT_ROOT/.claude/scripts/$output_name"
    copy_if_changed "$file" "$output" "SCRIPTS"
    if [ $? -eq 0 ]; then
      echo "  [ok]   scripts/$output_name"
    fi
    chmod +x "$output" 2>/dev/null || true
    MOD_SCRIPTS=$((MOD_SCRIPTS + 1))
  done

  # Hooks -- templates get envsubst, non-templates are copied
  MOD_HOOKS=0
  for file in "$MOD_DIR"/hooks/*; do
    [ -f "$file" ] || continue
    base_name="$(basename "$file")"

    case "$base_name" in
      *.template)
        output_name="${base_name%.template}"
        output="$PROJECT_ROOT/.claude/hooks/$output_name"
        render_template "$file" "$output" "$ENVSUBST_VARS"
        if [ $? -eq 0 ]; then
          echo "  [ok]   hooks/$output_name"
        fi
        ;;
      *)
        output="$PROJECT_ROOT/.claude/hooks/$base_name"
        copy_if_changed "$file" "$output" "HOOKS"
        if [ $? -eq 0 ]; then
          echo "  [ok]   hooks/$base_name"
        fi
        ;;
    esac
    case "$base_name" in *.sh|*.sh.template) chmod +x "$PROJECT_ROOT/.claude/hooks/${base_name%.template}" 2>/dev/null || true ;; esac
    MOD_HOOKS=$((MOD_HOOKS + 1))
  done

  TOTAL_SKILLS=$((TOTAL_SKILLS + MOD_SKILLS))
  TOTAL_SCRIPTS=$((TOTAL_SCRIPTS + MOD_SCRIPTS))
  TOTAL_HOOKS=$((TOTAL_HOOKS + MOD_HOOKS))
  echo ""
done

# --- Settings fragments advisory ---
FRAGMENTS=()
for mod in "${MODULES[@]}"; do
  frag="$HARNESS_DIR/modules/$mod/settings.json.fragment"
  [ -f "$frag" ] && FRAGMENTS+=("$mod")
done

if [ ${#FRAGMENTS[@]} -gt 0 ]; then
  echo "--- Hook Wiring ---"
  echo "  The following modules include settings.json hook configuration:"
  for mod in "${FRAGMENTS[@]}"; do
    echo "    - $mod  (see .claude-harness/modules/$mod/settings.json.fragment)"
  done
  echo "  Merge these into your .claude/settings.json manually."
  echo ""
fi

echo "=== Done ==="
TOTAL=$((TOTAL_SKILLS + TOTAL_SCRIPTS + TOTAL_HOOKS))
echo "  Processed: ${TOTAL_SKILLS} skills, ${TOTAL_SCRIPTS} scripts, ${TOTAL_HOOKS} hooks"
echo "  Skipped:   ${TOTAL_SKIPPED} (unchanged)"
echo "  Total:     $((TOTAL + TOTAL_SKIPPED)) files"
