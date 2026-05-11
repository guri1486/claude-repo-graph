# claude-repo-graph

A Claude Code skill that builds and maintains a **knowledge graph of any codebase**, reducing Claude's token usage by ~78% during code exploration. Instead of grepping raw files, Claude queries a pre-built graph of your code's entities, relationships, and communities.

Powered by [graphify](https://pypi.org/project/graphifyy/).

---

## How it works

1. **Build once** — `graphify` scans your source files, extracts entities and relationships using an LLM, and builds a Leiden-clustered knowledge graph into `graphify-out/`.
2. **Stay fresh automatically** — git hooks rebuild the structural graph (no LLM cost) on every commit and branch switch.
3. **Claude uses the graph** — a PreToolUse hook in `.claude/settings.json` nudges Claude to read the graph before running `grep`/`find`. A session-start gate asks which retrieval mode to use each session.

**Benchmark (2026-04-30):** two-stage hybrid (graph → targeted file reads) = full accuracy at ~78% token saving vs reading all sources.

---

## Prerequisites

- Python 3.9+
- `uv` (fast Python package manager): `curl -LsSf https://astral.sh/uv/install.sh | sh`
- `graphify` CLI: `uv tool install graphifyy`
- Claude Code (CLI or IDE extension)

---

## Installation

### Step 1 — Install the skill globally (once, on your machine)

```bash
git clone https://github.com/YOUR_USERNAME/claude-repo-graph.git
cd claude-repo-graph
bash install.sh
```

This copies `SKILL.md` to `~/.claude/skills/claude-repo-graph/` and adds `/claude-repo-graph` to your global `~/.claude/CLAUDE.md`. The skill is now available in every Claude Code session across all your repos.

### Step 2 — Init a specific repo (once per repo)

```bash
cd /path/to/your-project
bash /path/to/claude-repo-graph/install.sh --init
```

Or, after the global install, just open the repo in Claude Code and run:

```
/claude-repo-graph init
```

The init process (with confirmation at each step) will:
- Install git hooks (`post-commit`, `post-checkout`) for automatic structural refresh
- Add a `PreToolUse` hook entry to `.claude/settings.json`
- Create `claude-repo-graph/CLAUDE.md` (the session-start gate) and wire it into `CLAUDE.md`
- Build the initial knowledge graph (`graphify .`)

---

## Usage

### Slash commands (inside Claude Code)

| Command | What it does |
|---|---|
| `/claude-repo-graph` | Show graph status (nodes, cost, hook status) |
| `/claude-repo-graph init` | First-time setup for current repo |
| `/claude-repo-graph build` | Full rebuild of the graph |
| `/claude-repo-graph update` | Semantic refresh — changed files only |
| `/claude-repo-graph query <question>` | Direct graph query |
| `/claude-repo-graph remove` | Clean uninstall from current repo |

### Session-start gate

Once the graph is set up, Claude will ask **once per session**:

> "For this task, which retrieval approach should I use?
> - **Two-stage hybrid** *(recommended)* — graph + targeted file reads
> - **Graph only** — fastest, misses fine detail
> - **Full source** — complete but most expensive"

Default is **two-stage hybrid**.

---

## What gets added to your repo

```
your-repo/
├── CLAUDE.md                       ← @./claude-repo-graph/CLAUDE.md added
├── claude-repo-graph/
│   └── CLAUDE.md                   ← session-start gate (retrieval rules)
├── graphify-out/                   ← graph data (add to .gitignore)
│   ├── graph.json
│   ├── graph.html
│   ├── GRAPH_REPORT.md
│   ├── COMMUNITY_NAMES.md
│   ├── manifest.json
│   └── cost.json
├── .claude/
│   └── settings.json               ← PreToolUse hook added
└── .git/hooks/
    ├── post-commit                 ← AST refresh on commit
    └── post-checkout               ← AST refresh on branch switch
```

Add `graphify-out/` to your `.gitignore` — it's large and regenerable.

---

## Update cadence

| Trigger | LLM cost | Who runs it |
|---|---|---|
| `post-commit` git hook | $0 | Automatic — AST-only refresh |
| `post-checkout` git hook | $0 | Automatic — branch switch |
| `/claude-repo-graph update` | Small (changed files only) | Manual — after big refactors |
| `/claude-repo-graph build` | Full | Manual — initial build or yearly refresh |

---

## Uninstall

**From a specific repo:**
```
/claude-repo-graph remove
```
(Requires typing "yes" to confirm; removes `graphify-out/`, `claude-repo-graph/`, git hooks, and settings entries.)

**Global skill:**
```bash
bash install.sh --uninstall
```

---

## File structure of this package

```
claude-repo-graph/
├── README.md                 — this file
├── SKILL.md                  — Claude Code skill (copy to ~/.claude/skills/claude-repo-graph/)
├── settings.example.json     — PreToolUse hook (merge into .claude/settings.json)
├── install.sh                — interactive installer
└── hooks/
    ├── post-commit           — portable git hook
    └── post-checkout         — portable git hook
```

---

## Manual setup (without install.sh)

If you prefer to set things up manually:

1. Copy `SKILL.md` → `~/.claude/skills/claude-repo-graph/SKILL.md`
2. Add to `~/.claude/CLAUDE.md`:
   ```
   - `/claude-repo-graph` — Build and manage a knowledge graph for the current codebase. Skill: `~/.claude/skills/claude-repo-graph/SKILL.md`
   ```
3. In your repo, merge `settings.example.json` into `.claude/settings.json`
4. Copy `hooks/post-commit` and `hooks/post-checkout` to `.git/hooks/` and `chmod +x` them
5. Run `graphify .` to build the initial graph
6. Create `claude-repo-graph/CLAUDE.md` (see `SKILL.md` → Session Gate Template)
7. Add `@./claude-repo-graph/CLAUDE.md` to your root `CLAUDE.md`
