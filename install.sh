#!/usr/bin/env bash
# claude-repo-graph installer
# Usage:
#   Global skill install (run once, any directory):
#     curl -sSL https://raw.githubusercontent.com/YOUR_USERNAME/claude-repo-graph/main/install.sh | bash
#     OR:  bash install.sh
#
#   Per-repo init (run from inside a git repo after global install):
#     bash install.sh --init
#
#   Uninstall skill globally:
#     bash install.sh --uninstall

set -e

PACKAGE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
GLOBAL_SKILLS_DIR="$HOME/.claude/skills/claude-repo-graph"
GLOBAL_CLAUDE_MD="$HOME/.claude/CLAUDE.md"

# ─── colours ─────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}  →${RESET} $*"; }
success() { echo -e "${GREEN}  ✓${RESET} $*"; }
warn()    { echo -e "${YELLOW}  !${RESET} $*"; }
error()   { echo -e "${RED}  ✗${RESET} $*" >&2; }
header()  { echo -e "\n${BOLD}$*${RESET}"; }

confirm() {
    local prompt="$1" default="${2:-n}"
    local yn_hint; [ "$default" = "y" ] && yn_hint="[Y/n]" || yn_hint="[y/N]"
    echo -en "${YELLOW}  ?${RESET} $prompt $yn_hint: "
    read -r reply
    reply="${reply:-$default}"
    [[ "$reply" =~ ^[Yy] ]]
}

# ─── helpers ─────────────────────────────────────────────────────────────────

check_prereqs() {
    local ok=true
    command -v python3 >/dev/null 2>&1 || { error "python3 not found"; ok=false; }
    if ! command -v graphify >/dev/null 2>&1; then
        error "graphify CLI not found."
        info  "Install it with:  uv tool install graphifyy"
        info  "  (requires uv:   curl -LsSf https://astral.sh/uv/install.sh | sh)"
        ok=false
    fi
    $ok || exit 1
}

install_skill_globally() {
    header "Installing claude-repo-graph skill globally"

    mkdir -p "$GLOBAL_SKILLS_DIR"

    # Determine source of SKILL.md
    local skill_src
    if [ -f "$PACKAGE_DIR/SKILL.md" ]; then
        skill_src="$PACKAGE_DIR/SKILL.md"
    else
        # Installed via curl pipe — download it
        error "SKILL.md not found next to install.sh."
        error "Run the installer from the cloned repo directory, or use:"
        error "  git clone https://github.com/YOUR_USERNAME/claude-repo-graph"
        error "  cd claude-repo-graph && bash install.sh"
        exit 1
    fi

    cp "$skill_src" "$GLOBAL_SKILLS_DIR/SKILL.md"
    success "SKILL.md → $GLOBAL_SKILLS_DIR/SKILL.md"

    # Add /claude-repo-graph reference to global CLAUDE.md
    local skill_line='- `/claude-repo-graph` — Build and manage a knowledge graph for the current codebase. Reduces Claude'"'"'s token usage ~78% during code exploration. Skill: `~/.claude/skills/claude-repo-graph/SKILL.md`'

    if [ ! -f "$GLOBAL_CLAUDE_MD" ]; then
        mkdir -p "$(dirname "$GLOBAL_CLAUDE_MD")"
        cat > "$GLOBAL_CLAUDE_MD" <<EOF
# Global Claude Instructions

## Skills

$skill_line
EOF
        success "Created $GLOBAL_CLAUDE_MD with skill reference"
    elif grep -q "claude-repo-graph" "$GLOBAL_CLAUDE_MD" 2>/dev/null; then
        info "Skill reference already in $GLOBAL_CLAUDE_MD — skipped"
    else
        echo "" >> "$GLOBAL_CLAUDE_MD"
        echo "$skill_line" >> "$GLOBAL_CLAUDE_MD"
        success "Added /claude-repo-graph to $GLOBAL_CLAUDE_MD"
    fi

    echo ""
    success "Global install complete."
    info  "You can now use /claude-repo-graph in any Claude Code session."
    info  "To set up a specific repo, cd into it and run:  bash install.sh --init"
}

init_repo() {
    header "claude-repo-graph repo init"

    # Must be inside a git repo
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        error "Not inside a git repository. cd into your project first."
        exit 1
    fi
    REPO_ROOT=$(git rev-parse --show-toplevel)
    cd "$REPO_ROOT"

    check_prereqs

    # Count source files
    local file_count
    file_count=$(find . -type f \( \
        -name "*.js" -o -name "*.ts" -o -name "*.tsx" -o -name "*.jsx" \
        -o -name "*.py" -o -name "*.go" -o -name "*.java" -o -name "*.rs" \
        -o -name "*.rb" -o -name "*.cs" -o -name "*.cpp" -o -name "*.c" \
        -o -name "*.vue" -o -name "*.svelte" \
    \) -not -path "*/node_modules/*" -not -path "*/.git/*" \
       -not -path "*/dist/*" -not -path "*/build/*" \
       -not -path "*/__pycache__/*" -not -path "*/vendor/*" \
    2>/dev/null | wc -l | tr -d ' ')

    local est_cost
    est_cost=$(awk "BEGIN { printf \"%.2f\", $file_count * 0.001 }")

    echo ""
    echo -e "  ${BOLD}Repo:${RESET}   $(basename "$REPO_ROOT")"
    echo -e "  ${BOLD}Files:${RESET}  $file_count source files"
    echo -e "  ${BOLD}Est.:${RESET}   \$$est_cost one-time API cost for initial graph build"
    echo ""
    echo "  This will:"
    echo "    1. Install git hooks  → .git/hooks/post-commit, post-checkout"
    echo "    2. Add Claude hook    → .claude/settings.json (PreToolUse nudge)"
    echo "    3. Create session gate→ claude-repo-graph/CLAUDE.md + CLAUDE.md reference"
    echo "    4. Build the graph    → graphify-out/  (~\$$est_cost API cost)"
    echo ""

    confirm "Proceed with init?" "y" || { info "Aborted."; exit 0; }

    # 1. Git hooks
    _install_git_hooks

    # 2. Claude PreToolUse hook
    _install_claude_hook

    # 3. Session gate CLAUDE.md
    _install_session_gate "$file_count"

    # 4. Build graph
    _build_graph

    echo ""
    success "claude-repo-graph initialized for $(basename "$REPO_ROOT")."
    info  "In future Claude Code sessions you'll be asked once: graph, hybrid, or full-source."
}

_install_git_hooks() {
    local hooks_src="$PACKAGE_DIR/hooks"

    # If installed via curl, fall back to graphify's built-in installer
    if [ ! -d "$hooks_src" ]; then
        info "Installing git hooks via graphify hook install..."
        graphify hook install
        return
    fi

    for hook in post-commit post-checkout; do
        local dest=".git/hooks/$hook"
        if [ -f "$dest" ] && ! grep -q "claude-repo-graph\|graphify-hook" "$dest" 2>/dev/null; then
            warn "Existing $dest is not a claude-repo-graph hook."
            confirm "Overwrite it?" "n" || { info "Skipped $hook hook."; continue; }
        fi
        cp "$hooks_src/$hook" "$dest"
        chmod +x "$dest"
        success "Installed .git/hooks/$hook"
    done
}

_install_claude_hook() {
    local settings=".claude/settings.json"
    mkdir -p ".claude"

    local hook_entry
    hook_entry=$(cat <<'HOOK'
{
  "matcher": "Bash",
  "hooks": [
    {
      "type": "command",
      "command": "CMD=$(python3 -c \"import json,sys; d=json.load(sys.stdin); print(d.get('tool_input',d).get('command',''))\" 2>/dev/null || true); case \"$CMD\" in *grep*|*rg\\ *|*ripgrep*|*find\\ *|*fd\\ *|*ack\\ *|*ag\\ *) [ -f graphify-out/graph.json ] && echo '{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"additionalContext\":\"claude-repo-graph: Knowledge graph exists. Read graphify-out/GRAPH_REPORT.md before searching raw files.\"}}' || true ;; esac"
    }
  ]
}
HOOK
    )

    if [ ! -f "$settings" ]; then
        cat > "$settings" <<EOF
{
  "hooks": {
    "PreToolUse": [
      $hook_entry
    ]
  }
}
EOF
        success "Created .claude/settings.json with PreToolUse hook"
    elif grep -q "claude-repo-graph" "$settings" 2>/dev/null; then
        info "PreToolUse hook already in $settings — skipped"
    else
        warn "Existing .claude/settings.json found."
        warn "Please manually merge the PreToolUse entry from settings.example.json"
        warn "  or let /claude-repo-graph init do it inside Claude Code."
        info "Reference: $(dirname "$0")/settings.example.json"
    fi
}

_install_session_gate() {
    local file_count="${1:-??}"
    local ratio; ratio=$(awk "BEGIN { printf \"%d\", $file_count / 3 }")
    [ "$ratio" -lt 5 ] && ratio=5

    mkdir -p claude-repo-graph

    cat > claude-repo-graph/CLAUDE.md <<EOF
# claude-repo-graph — Session Gate

This repo has a knowledge graph at \`graphify-out/\`. Before any codebase exploration
(Glob, Grep, reading source files), ask the user **once per session**:

> "For this task, which retrieval approach should I use?
> - **Two-stage hybrid** *(recommended)*: graph first to identify 2–5 relevant files,
>   then read only those. ~78% cheaper than full-source with full accuracy.
> - **Graph only**: answer from the knowledge graph alone. Fast and cheap but may
>   miss implementation detail (exact thresholds, field names, fine logic).
> - **Full source**: read all $file_count source files. Complete but ~${ratio}× more tokens."

- Wait for answer before proceeding.
- Default to **two-stage hybrid** if the user says "either", "you decide", or skips.
- Don't re-ask in the same session unless the user explicitly switches modes.
- Skip the gate for trivial tasks: config tweaks, doc edits, single-file changes
  the user has already pointed at.

## Two-stage hybrid — how to execute

1. Read \`graphify-out/GRAPH_REPORT.md\` + \`graphify-out/COMMUNITY_NAMES.md\` to identify
   relevant communities and nodes.
2. Map nodes to file paths (\`source_file\` fields in \`graphify-out/graph.json\` or the
   community table in \`COMMUNITY_NAMES.md\`).
3. Read only those 2–5 files directly.
4. Answer from that focused context.

## Graphify CLI commands (for cross-module questions)

- \`graphify query "<question>"\` — semantic search across all nodes
- \`graphify path "<A>" "<B>"\` — shortest path between two concepts
- \`graphify explain "<concept>"\` — expand a node with its relationships

## Update cadence

| Trigger | Cost | Who |
|---|---|---|
| post-commit git hook | \$0 | Automatic — AST refresh |
| post-checkout git hook | \$0 | Automatic — AST refresh on branch switch |
| \`graphify update .\` | LLM (changed files only) | Manual — after major refactors |
| \`/claude-repo-graph build\` | LLM (full rebuild) | Manual — yearly or after restructure |
EOF
    success "Created claude-repo-graph/CLAUDE.md"

    # Add @-reference to root CLAUDE.md
    local ref_line="@./claude-repo-graph/CLAUDE.md"
    if [ ! -f "CLAUDE.md" ]; then
        echo "$ref_line" > CLAUDE.md
        success "Created CLAUDE.md with claude-repo-graph reference"
    elif grep -qF "$ref_line" CLAUDE.md 2>/dev/null; then
        info "CLAUDE.md already has claude-repo-graph reference — skipped"
    else
        echo "" >> CLAUDE.md
        echo "$ref_line" >> CLAUDE.md
        success "Added $ref_line to CLAUDE.md"
    fi
}

_build_graph() {
    echo ""
    confirm "Build the knowledge graph now? (costs ~\$$(awk "BEGIN { printf \"%.2f\", $(find . -type f \( -name "*.js" -o -name "*.ts" -o -name "*.py" \) -not -path "*/node_modules/*" 2>/dev/null | wc -l | tr -d ' ') * 0.001 }") API tokens)" "y" || {
        info "Skipped graph build. Run it later with:  graphify ."
        info "Or inside Claude Code:  /claude-repo-graph build"
        return
    }
    echo ""
    info "Running graphify . (this may take a few minutes)..."
    graphify .
    echo ""
    if [ -f "graphify-out/cost.json" ]; then
        local cost; cost=$(python3 -c "import json; d=json.load(open('graphify-out/cost.json')); print(f'\${d.get(\"total_cost\",0):.4f}')" 2>/dev/null || echo "unknown")
        success "Graph built. Actual cost: $cost"
    else
        success "Graph built."
    fi
}

uninstall_global() {
    header "Uninstalling claude-repo-graph skill globally"
    echo ""
    echo "  Will remove:"
    echo "    - $GLOBAL_SKILLS_DIR/"
    echo "    - /claude-repo-graph line from $GLOBAL_CLAUDE_MD"
    echo ""
    confirm "Proceed?" "n" || { info "Aborted."; exit 0; }

    rm -rf "$GLOBAL_SKILLS_DIR"
    success "Removed $GLOBAL_SKILLS_DIR"

    if [ -f "$GLOBAL_CLAUDE_MD" ]; then
        # Remove the skill reference line
        local tmp; tmp=$(mktemp)
        grep -v "claude-repo-graph" "$GLOBAL_CLAUDE_MD" > "$tmp" && mv "$tmp" "$GLOBAL_CLAUDE_MD"
        success "Removed skill reference from $GLOBAL_CLAUDE_MD"
    fi
    echo ""
    success "Global uninstall complete."
}

# ─── main ────────────────────────────────────────────────────────────────────

case "${1:-}" in
    --init)       init_repo ;;
    --uninstall)  uninstall_global ;;
    "")           install_skill_globally ;;
    *)
        echo "Usage: bash install.sh [--init | --uninstall]"
        echo ""
        echo "  (no args)    Install SKILL.md globally to ~/.claude/skills/"
        echo "  --init       Set up claude-repo-graph for the current git repo"
        echo "  --uninstall  Remove global skill installation"
        exit 1
        ;;
esac
