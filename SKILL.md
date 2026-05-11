# claude-repo-graph Skill

Build, maintain, and query a knowledge graph of any codebase. Reduces Claude's token usage by ~78% during code exploration by letting Claude query the graph instead of grepping raw files.

**Powered by**: [graphify](https://pypi.org/project/graphifyy/) — a Python CLI that uses LLMs to extract entities/relationships from source files and builds a Leiden-clustered knowledge graph.

---

## Prerequisites

- `graphify` CLI: `uv tool install graphifyy`
- Python 3.9+
- Git repository

---

## Commands

| Command | What it does |
|---|---|
| `/claude-repo-graph` | Show graph status for current repo |
| `/claude-repo-graph init` | First-time setup (hooks + settings + build) |
| `/claude-repo-graph build` | (Re)build the knowledge graph |
| `/claude-repo-graph update` | Semantic refresh — changed files only |
| `/claude-repo-graph query <question>` | Query the graph directly |
| `/claude-repo-graph remove` | Clean uninstall from current repo |

---

## Command Flows

### `/claude-repo-graph` — status

1. Check if `graphify-out/graph.json` exists.
2. If yes: read `graphify-out/manifest.json` (last build date, node count) and `graphify-out/cost.json` (lifetime spend).
3. Check if git hooks are installed: `ls .git/hooks/post-commit .git/hooks/post-checkout 2>/dev/null`
4. Check if `.claude/settings.json` has the PreToolUse hook: `grep -q claude-repo-graph .claude/settings.json 2>/dev/null`
5. Report a status table:
   ```
   claude-repo-graph status
   ─────────────────────────────────
   Graph built:     <date or NOT BUILT>
   Nodes:           <N>
   Lifetime cost:   $<X>
   Git hooks:       <installed / NOT INSTALLED>
   Claude hook:     <active / NOT ACTIVE>
   ```
6. Suggest next step if anything is missing.

---

### `/claude-repo-graph init` — first-time setup

**Always ask for confirmation before making any changes.**

Steps:

1. **Check prerequisites**
   ```bash
   command -v graphify >/dev/null 2>&1 || echo "MISSING"
   python3 --version 2>/dev/null || echo "MISSING"
   git rev-parse --is-inside-work-tree 2>/dev/null || echo "NOT A GIT REPO"
   ```
   If graphify is missing, tell user: `uv tool install graphifyy` then stop.

2. **Count source files**
   ```bash
   find . -type f \( -name "*.js" -o -name "*.ts" -o -name "*.tsx" -o -name "*.jsx" \
     -o -name "*.py" -o -name "*.go" -o -name "*.java" -o -name "*.rs" -o -name "*.rb" \
     -o -name "*.cs" -o -name "*.cpp" -o -name "*.c" -o -name "*.vue" -o -name "*.svelte" \
   \) -not -path "*/node_modules/*" -not -path "*/.git/*" \
     -not -path "*/dist/*" -not -path "*/build/*" -not -path "*/__pycache__/*" \
     -not -path "*/vendor/*" 2>/dev/null | wc -l
   ```

3. **Show confirmation prompt** — wait for explicit yes/no before proceeding:
   ```
   claude-repo-graph init will make the following changes to this repo:

     1. Install git hooks   → .git/hooks/post-commit, .git/hooks/post-checkout
                              (auto-rebuild graph on commit/branch-switch, no LLM cost)
     2. Add Claude hook     → .claude/settings.json (PreToolUse nudge when graphing exists)
     3. Create session gate → claude-repo-graph/CLAUDE.md + @-reference in CLAUDE.md
     4. Build initial graph → graphify .
                              (~<N> source files, est. $<cost> one-time API cost)

   Proceed? [Y/n]
   ```
   Cost estimate: ~$0.001 per source file (rough; depends on file size and configured LLM).

4. **If confirmed** — execute in order:

   a. **Install git hooks** — check if hooks exist first:
      ```bash
      if [ -f .git/hooks/post-commit ]; then
        echo "WARNING: .git/hooks/post-commit already exists."
        echo "Back it up first? The existing hook will be overwritten."
      fi
      ```
      Then run: `graphify hook install`

   b. **Merge Claude PreToolUse hook** into `.claude/settings.json`.
      - If file does not exist: create it with the hook JSON (see settings.example.json in this package).
      - If file exists: read it, add the `PreToolUse` array entry for `Bash` matcher if not already present. Do NOT overwrite existing hooks — append to the array.

   c. **Create `claude-repo-graph/CLAUDE.md`** from the Session Gate Template (see bottom of this file), filling in:
      - `<N>` = actual source file count from step 2
      - `<REPO>` = basename of current directory

   d. **Add `@./claude-repo-graph/CLAUDE.md`** to the project root `CLAUDE.md`:
      - If `CLAUDE.md` doesn't exist: create it with just that line.
      - If it exists: append the line at the end (do not duplicate if already present).

   e. **Build the graph**:
      ```bash
      graphify .
      ```
      Stream output to user. After completion, read `graphify-out/cost.json` and report actual cost.

5. **Report completion**:
   ```
   claude-repo-graph initialized.
   Graph: <N> nodes across <C> communities
   Cost:  $<actual>
   
   Next: In Claude Code sessions, you'll be asked once per session which
   retrieval mode to use. Default is two-stage hybrid (~78% cheaper).
   ```

---

### `/claude-repo-graph build` — rebuild graph

1. Check graphify is installed (same as init step 1).
2. Count source files (same as init step 2).
3. **Confirmation prompt**:
   ```
   This will rebuild the knowledge graph from scratch.
   ~<N> source files → est. $<cost> API cost.
   
   Proceed? [Y/n]
   ```
4. If confirmed: `graphify .`
5. Report node count and actual cost from `graphify-out/cost.json`.

---

### `/claude-repo-graph update` — semantic refresh

Use after significant code changes (new modules, major refactors) to refresh LLM-generated descriptions. Git hooks handle structural refresh automatically — this command also refreshes semantic descriptions.

1. Check `graphify-out/graph.json` exists; if not, suggest `init` instead.
2. Show what changed since last build:
   ```bash
   git diff --name-only HEAD $(git log --oneline graphify-out/manifest.json 2>/dev/null | head -1 | awk '{print $1}') 2>/dev/null | head -20
   ```
3. **Confirmation prompt**:
   ```
   Semantic refresh will re-analyze changed files with LLM.
   Est. cost: $<X> (only changed files).
   
   Proceed? [Y/n]
   ```
4. If confirmed: `graphify update .`
5. Report updated node count and cost.

---

### `/claude-repo-graph query <question>` — query the graph

Directly query the knowledge graph without entering session mode.

1. Confirm `graphify-out/graph.json` exists.
2. Run: `graphify query "<question>"`
3. Present results. If the answer needs implementation detail, offer to follow up with a targeted file read.

---

### `/claude-repo-graph remove` — clean uninstall

**Destructive — always require explicit confirmation.**

1. List what will be removed:
   ```
   claude-repo-graph remove will:
     - Delete  graphify-out/           (graph data)
     - Delete  claude-repo-graph/         (session gate)
     - Remove  git hooks               (.git/hooks/post-commit, post-checkout)
     - Remove  Claude hook             (.claude/settings.json PreToolUse entry)
     - Remove  @./claude-repo-graph/CLAUDE.md from CLAUDE.md
   
   This cannot be undone. Proceed? [yes/no]  (type the word, not just Y)
   ```

2. If confirmed (must type "yes" exactly):
   ```bash
   graphify hook uninstall
   rm -rf graphify-out/ claude-repo-graph/
   ```
   Then edit `.claude/settings.json` to remove the claude-repo-graph PreToolUse hook entry.
   Then edit `CLAUDE.md` to remove the `@./claude-repo-graph/CLAUDE.md` line.

3. Report: "claude-repo-graph removed. Graph data deleted."

---

## Guardrails

- **Never run `graphify .` or `graphify update .` without explicit user confirmation** — these consume LLM API tokens.
- **Never overwrite existing `.git/hooks/` files** without warning user and getting confirmation.
- **Never delete `graphify-out/` or `claude-repo-graph/`** without typing "yes" confirmation.
- **Never modify `CLAUDE.md`** without showing the user what line will be added/removed.
- If graphify CLI is not installed, stop and provide install command; do not attempt to install it automatically.
- If `graphify .` fails, show the full error and suggest checking `uv tool install graphifyy` and Python version.

---

## Session Gate Template

When `/claude-repo-graph init` creates `claude-repo-graph/CLAUDE.md`, use this template:

```markdown
# claude-repo-graph — Session Gate

This repo has a knowledge graph at `graphify-out/`. Before any codebase exploration
(Glob, Grep, reading source files), ask the user **once per session**:

> "For this task, which retrieval approach should I use?
> - **Two-stage hybrid** *(recommended)*: graph first to identify 2–5 relevant files,
>   then read only those. ~78% cheaper than full-source with full accuracy.
> - **Graph only**: answer from the knowledge graph alone. Fast and cheap but may
>   miss implementation detail (exact thresholds, field names, fine logic).
> - **Full source**: read all <N> source files. Complete but ~<RATIO>× more tokens."

- Wait for answer before proceeding.
- Default to **two-stage hybrid** if the user says "either", "you decide", or skips.
- Don't re-ask in the same session unless the user explicitly switches modes.
- Skip the gate for trivial tasks: config tweaks, doc edits, single-file changes
  the user has already pointed at.

## Two-stage hybrid — how to execute

1. Read `graphify-out/GRAPH_REPORT.md` + `graphify-out/COMMUNITY_NAMES.md` to identify
   relevant communities and nodes.
2. Map nodes to file paths (`source_file` fields in `graphify-out/graph.json` or the
   community table in `COMMUNITY_NAMES.md`).
3. Read only those 2–5 files directly.
4. Answer from that focused context.

## Graphify CLI commands (for cross-module questions)

- `graphify query "<question>"` — semantic search across all nodes
- `graphify path "<A>" "<B>"` — shortest path between two concepts
- `graphify explain "<concept>"` — expand a node with its relationships

## Update cadence

| Trigger | Cost | Who |
|---|---|---|
| post-commit git hook | $0 | Automatic — AST refresh |
| post-checkout git hook | $0 | Automatic — AST refresh on branch switch |
| `graphify update .` | LLM (changed files only) | Manual — after major refactors |
| `/claude-repo-graph build` | LLM (full rebuild) | Manual — yearly or after restructure |
```

---

## PreToolUse hook JSON

When creating or merging into `.claude/settings.json`, use this exact hook entry
under `hooks.PreToolUse`:

```json
{
  "matcher": "Bash",
  "hooks": [
    {
      "type": "command",
      "command": "CMD=$(python3 -c \"import json,sys; d=json.load(sys.stdin); print(d.get('tool_input',d).get('command',''))\" 2>/dev/null || true); case \"$CMD\" in *grep*|*rg\\ *|*ripgrep*|*find\\ *|*fd\\ *|*ack\\ *|*ag\\ *) [ -f graphify-out/graph.json ] && echo '{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"additionalContext\":\"claude-repo-graph: Knowledge graph exists. Read graphify-out/GRAPH_REPORT.md before searching raw files.\"}}' || true ;; esac"
    }
  ]
}
```
