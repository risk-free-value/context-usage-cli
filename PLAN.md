# Plan 4: Create Context Usage CLI Tool

## Executive Summary

A CLI tool that allows agents to check their current context/token usage percentage. Uses a hybrid identity resolution strategy: SessionStart hooks for main sessions, auto-detecting heuristics for single subagents, and self-referential probing for concurrent subagents.

## Problem Statement

The beads-checkpoint skill tells agents to checkpoint at 70% token usage, but agents have no way to know their current context percentage. The `/context` command is user-only.

---

## Research Findings (Completed)

### Session File Structure

**Location Pattern:**
```
~/.claude/projects/-{path-with-dashes}/{session}.jsonl
```

**Two naming conventions:**
- **Main sessions**: `{uuid}.jsonl` - filename matches `sessionId` field
- **Subagent sessions**: `agent-{short-hex}.jsonl` - filename suffix matches `agentId` field

### Token Data Structure

```json
{
  "sessionId": "5da0496b-330a-41fe-a58a-16927bab86c1",
  "agentId": "a3eee23",
  "type": "assistant",
  "message": {
    "usage": {
      "input_tokens": 10,
      "cache_creation_input_tokens": 9236,
      "cache_read_input_tokens": 17954,
      "output_tokens": 257
    }
  }
}
```

**Key metric:** `cache_read_input_tokens` represents current context being read from cache.

### Session Identity Discovery (Verified)

| Method | Works For | Mechanism |
|--------|-----------|-----------|
| SessionStart hook | Main sessions | Hook receives `session_id` in stdin JSON, writes to `$CLAUDE_ENV_FILE` |
| Most-recent heuristic | Single subagent | Find most recently modified `agent-*.jsonl` |
| Self-referential probe | Concurrent subagents | Output unique marker, grep to find own file |

**Key findings from experimentation:**
- Subagents inherit parent's environment variables (CLAUDECODE=1, etc.)
- No built-in `$CLAUDE_SESSION_ID` exists - must be injected via hook
- Subagents have independent 200k context limits
- Subagents CAN identify their own session file via heuristics or probing

---

## Architecture

### Identity Resolution Strategy (Auto-detect)

```
context-usage [--json] [--debug]

Resolution order:
1. $CLAUDE_SESSION_ID set?
   → Yes: Use directly (main session with hook configured)

2. Detect agent context:
   a. Count agent-*.jsonl files modified in last 5 seconds
   b. If 0-1 recent files: Use most-recent heuristic (fast path)
   c. If 2+ recent files: Use self-referential probe (safe path)

3. Fallback for main session without hook:
   → Use most recent non-agent *.jsonl in project dir
```

### Self-Referential Probe (for concurrent subagents)

```bash
# Generate unique marker
marker="CTXPROBE_$(date +%s%N)_$$"

# Output marker (gets written to session JSONL)
echo "$marker"

# Wait for filesystem write
sleep 0.3

# Find file containing marker
project_dir=$(pwd | sed 's|/|-|g' | sed 's/^-//')
my_file=$(grep -l "$marker" ~/.claude/projects/-${project_dir}/agent-*.jsonl 2>/dev/null)
```

### Output Formats

**Default (human-readable):**
```
Context: 85204 / 200000 tokens (42.6%)
[████████████████████░░░░░░░░░░░░░░░░░░░░]
OK: Context usage healthy
```

**Warning states:**
- 70-84%: `WARNING: Consider checkpointing`
- 85%+: `URGENT: Checkpoint immediately`

**JSON mode (`--json`):**
```json
{
  "tokens": 85204,
  "limit": 200000,
  "percent": 42.6,
  "status": "ok",
  "session_file": "/Users/x/.claude/projects/-proj/abc123.jsonl",
  "resolution_method": "hook"
}
```

**Debug mode (`--debug`):**
Shows identity resolution path taken for troubleshooting.

---

## Hook Configuration

### SessionStart Hook Setup

Add to `~/.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [{
      "command": "jq -r '\"export CLAUDE_SESSION_ID=\\\"\" + .session_id + \"\\\"\\nexport CLAUDE_TRANSCRIPT_PATH=\\\"\" + .transcript_path + \"\\\"\"' >> \"$CLAUDE_ENV_FILE\"",
      "description": "Inject session identity for context-usage tool"
    }]
  }
}
```

**What this does:**
- SessionStart hook receives JSON with `session_id` and `transcript_path`
- Writes them as environment variables to `$CLAUDE_ENV_FILE`
- All subsequent Bash commands in session have access to these vars

---

## End-to-End Test Plan

### Test Matrix

| # | Test Case | Setup | Agents | Verification |
|---|-----------|-------|--------|--------------|
| 1 | Main session + hook | Configure SessionStart hook | 0 | Tool output matches manual JSONL token sum |
| 2 | Main session - no hook | Remove hook | 0 | Falls back to heuristic, still accurate |
| 3 | Single subagent | Spawn 1 Task agent | 1 | Agent identifies own file, token count matches |
| 4 | Sequential subagents | Spawn 3 agents, one at a time | 3 | Each identifies unique file |
| 5 | Concurrent subagents | Spawn 7 agents in parallel | 7 | All use probe, each identifies correct file |
| 6 | Concurrent accuracy | Same as #5 | 7 | Each token count matches own JSONL |
| 7 | Mixed workload | Main + 3 parallel subagents | 3 | Main uses hook, subagents use probe |
| 8 | Stale file rejection | Old agent files exist | 1 | Tool picks current, not old |

### Verification Method

**Ground truth:** Manual JSONL parsing

```bash
# Sum cache_read_input_tokens from last assistant message
tail -100 "$session_file" | \
  grep '"type":"assistant"' | \
  tail -1 | \
  jq '.message.usage.cache_read_input_tokens'
```

**Test assertion:** Tool output token count equals manual sum (within 1% tolerance for timing).

### Test Implementation

```bash
#!/bin/bash
# test-context-usage.sh

set -e

echo "=== Test 1: Main session with hook ==="
# Requires manual verification - run in main session

echo "=== Test 3: Single subagent ==="
# Spawn agent that runs context-usage and reports

echo "=== Test 5: Concurrent subagents (7) ==="
# Spawn 7 agents in parallel, each runs context-usage
# Collect all reported session files
# Verify: 7 unique files, all are agent-*.jsonl

echo "=== Test 8: Stale file rejection ==="
# Touch an old agent file to update mtime
# Spawn new agent
# Verify it finds NEW file, not touched old one
```

### Concurrent Subagent Test Detail

**Test 5 procedure:**

1. Record existing `agent-*.jsonl` files
2. Spawn 7 Task agents in parallel, each runs:
   ```bash
   context-usage --json
   ```
3. Collect all 7 JSON outputs
4. Extract `session_file` from each
5. Assert:
   - 7 unique session files
   - All match pattern `agent-*.jsonl`
   - All are NEW files (not in pre-existing list)
   - Each file's token count matches reported count

---

## Implementation Phases

### Phase 1: Core Tool

**Deliverable:** `~/.local/bin/context-usage`

**Tasks:**
1. [ ] Implement JSONL token parsing
2. [ ] Implement $CLAUDE_SESSION_ID check (hook path)
3. [ ] Implement most-recent heuristic (single agent path)
4. [ ] Implement self-referential probe (concurrent path)
5. [ ] Implement auto-detect logic
6. [ ] Add --json and --debug flags
7. [ ] Add threshold warnings (70%, 85%)

### Phase 2: Hook Setup

**Deliverable:** SessionStart hook configuration

**Tasks:**
1. [ ] Write hook command (jq-based)
2. [ ] Test hook injects vars correctly
3. [ ] Document hook setup in README

### Phase 3: E2E Tests

**Deliverable:** `test-context-usage.sh`

**Tasks:**
1. [ ] Test 1-2: Main session tests
2. [ ] Test 3-4: Single/sequential subagent tests
3. [ ] Test 5-6: Concurrent subagent tests (7 agents)
4. [ ] Test 7: Mixed workload test
5. [ ] Test 8: Stale file rejection

### Phase 4: Integration

**Tasks:**
1. [ ] Update CLAUDE.md with brief reference
2. [ ] Update beads-checkpoint skill with usage docs
3. [ ] Add to auto-approved Bash commands

---

## Open Questions (for brainstorming)

1. **Model context limit detection:** Is 200k always correct? How to detect actual limit?
2. **Probe output noise:** The marker gets printed. Acceptable, or should we suppress?
3. **Error handling:** What if no session file found? Silent fail or error?
4. **Caching:** Should tool cache result briefly to avoid re-parsing on rapid calls?

---

## CLAUDE.md Alignment

| Requirement | This Plan |
|-------------|-----------|
| "Use bun for JS/TS" | Using pure bash - not JS/TS |
| TDD for features | E2E test matrix defined first |
| No file sprawl | Single script in ~/.local/bin |
| YAGNI | Minimal implementation, auto-detect over config |
| Root cause | Solved identity problem, not just heuristics |

---

## Acceptance Criteria

- [ ] `context-usage` accurately reports token percentage for main sessions
- [ ] `context-usage` works for single subagents via heuristic
- [ ] `context-usage` works for 7 concurrent subagents via probe
- [ ] All 8 E2E tests pass
- [ ] Hook setup documented and tested
- [ ] Integrated into beads-checkpoint workflow
