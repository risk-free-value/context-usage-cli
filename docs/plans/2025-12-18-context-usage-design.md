# Context Usage CLI Tool — Design

A CLI tool that reports current context/token usage for Claude Code sessions (main or subagent). Agents call it to know when they're approaching context limits.

## Interface

```bash
# Human-readable (default)
context-usage
# Output: Context: 144000 / 200000 tokens (72.0%)

# JSON for agents
context-usage --json
# Output: {"tokens":144000,"limit":200000,"percent":72.0}

# Debug mode (shows resolution path)
context-usage --debug
```

## Design Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Token metric | Sum all input + output tokens | Predicts next turn accurately |
| Context limit | Model lookup from JSONL | Subagents can use different models |
| Error handling | Exit code 1 + error message | Explicit failure > silent wrong data |
| Language | Pure bash + jq | Simple, no runtime deps |
| Output verbosity | One-liner (human), minimal JSON (agent) | Low context pollution |
| Caching | None | Fresh data always, overhead trivial |
| Warnings/thresholds | None — data only | Interpretation belongs in skills |
| Background monitoring | None | Simple tool calls sufficient |

## Token Calculation

Sum from last assistant message's usage:

```bash
tokens = input_tokens + cache_creation_input_tokens + cache_read_input_tokens + output_tokens
```

## Model Limit Mapping

```bash
case "$model" in
  claude-opus-4-5*|claude-sonnet-4*|claude-haiku-4*)
    limit=200000 ;;
  *)
    limit=200000 ;;  # Safe default
esac
```

Update mapping when 1M context models arrive.

## Session Identity Resolution

Resolution order:

```
1. $CLAUDE_SESSION_ID set?
   → Use directly (main session with hook configured)

2. No env var — detect session type:
   a. Count agent-*.jsonl files modified in last 5 seconds
   b. If 0-1 recent: Use most-recent heuristic (fast path)
   c. If 2+ recent: Use self-referential probe (safe path)

3. Fallback for main session without hook:
   → Most recent non-agent *.jsonl in project dir
```

### Project Directory Detection

```bash
project_dir=$(pwd | sed 's|/|-|g' | sed 's/^-//')
session_path="$HOME/.claude/projects/-${project_dir}/"
```

### Self-Referential Probe (concurrent subagents only)

```bash
marker="CTXPROBE_$(date +%s%N)_$$_$RANDOM"
echo "$marker"

# Poll up to 500ms with 50ms intervals
for i in {1..10}; do
  result=$(grep -l "$marker" "$session_path"/agent-*.jsonl 2>/dev/null)
  if [ -n "$result" ]; then
    echo "$result"
    break
  fi
  sleep 0.05
done
```

Outputs one line of noise but guarantees correct identification.

## Output Formats

### Human-readable (default)

```
Context: 144000 / 200000 tokens (72.0%)
```

### JSON (`--json`)

```json
{"tokens":144000,"limit":200000,"percent":72.0}
```

### Debug (`--debug`)

```
Resolution: env_var | heuristic | probe
Session file: /Users/x/.claude/projects/-foo/agent-abc123.jsonl
Model: claude-opus-4-5-20251101
Limit: 200000
Tokens: 144000
Percent: 72.0
```

### Errors

Human mode: stderr + exit 1
JSON mode: `{"error":"message"}` + exit 1

## Installation

### Script Location

```bash
~/.local/bin/context-usage
```

### SessionStart Hook (optional)

Add to `~/.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [{
      "command": "jq -r '\"export CLAUDE_SESSION_ID=\\\"\" + .session_id + \"\\\"\"' >> \"$CLAUDE_ENV_FILE\"",
      "description": "Inject session ID for context-usage tool"
    }]
  }
}
```

### Auto-approval

Add to `~/.claude/settings.json`:

```json
{
  "permissions": {
    "allow": [
      "Bash(context-usage:*)"
    ]
  }
}
```

### Dependencies

- `jq` — JSON parsing
- `bc` — percentage calculation
- Standard Unix tools: `grep`, `tail`, `sed`

## Usage Examples

### Agent checking context

```bash
usage=$(context-usage --json)
percent=$(echo "$usage" | jq '.percent')

if (( $(echo "$percent > 70" | bc -l) )); then
  # Trigger checkpoint/compaction
fi
```

### Subagent identity

Each subagent sees its own context (independent 200k limit), not the parent's.

## Test Plan

| # | Test Case | Verification |
|---|-----------|--------------|
| 1 | Main session + hook | Token count matches JSONL |
| 2 | Main session - no hook | Falls back to heuristic |
| 3 | Single subagent | Identifies own file |
| 4 | Sequential subagents | Each identifies unique file |
| 5 | Concurrent subagents (7) | All use probe, each correct |
| 6 | Stale file rejection | Picks current, not old |
| 7 | JSON output format | Valid JSON, correct fields |
| 8 | Error handling | Exit 1 when no session found |
