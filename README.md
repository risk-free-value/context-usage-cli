# context-usage

CLI tool that reports current context/token usage for Claude Code sessions.

## Installation

```bash
curl -o ~/.local/bin/context-usage https://raw.githubusercontent.com/risk-free-value/context-usage-cli/main/bin/context-usage
chmod +x ~/.local/bin/context-usage
```

Requires: `jq`, `bc` (pre-installed on macOS)

## Usage

```bash
# Human-readable output
context-usage
# Context: 42000 / 200000 tokens (21.0%)

# JSON output (for scripts/skills)
context-usage --json
# {"tokens":42000,"limit":200000,"percent":21.0}

# Debug mode (shows resolution path)
context-usage --debug
# Resolution: env_var
# Session file: /Users/.../.claude/projects/-foo-bar/abc123.jsonl
# Model: claude-opus-4-5-20251101
# Limit: 200000
# Tokens: 42000
# Percent: 21.0
```

## How It Works

1. **Session Resolution**: Uses `CLAUDE_SESSION_ID` env var if set, otherwise finds the most recently modified `.jsonl` file in the project's session directory
2. **Token Calculation**: Sums all token fields from the last assistant message: `input_tokens + cache_creation_input_tokens + cache_read_input_tokens + output_tokens`
3. **Model Detection**: Extracts model from session file and maps to context limit (currently 200k for all Claude 4 models)

## What It Measures

The tool reports **actual content usage** - the tokens consumed by system prompts, tools, memory files, and conversation messages.

This differs from Claude Code's `/context` command, which also includes a reserved **autocompact buffer** (~22.5% of limit). To predict when autocompact triggers, add the buffer to the reported value:

```bash
# In a skill or script:
tokens=$(context-usage --json | jq '.tokens')
limit=$(context-usage --json | jq '.limit')
buffer=$((limit * 225 / 1000))  # 22.5%
effective_usage=$((tokens + buffer))
```

## Session Path Resolution

Claude Code stores sessions at `~/.claude/projects/-{path}/` where `{path}` is your working directory with `/` replaced by `-` and `_` replaced by `-`:

```
/Users/0x/projects/my_app → ~/.claude/projects/-Users-0x-projects-my-app/
```

## Environment Variables

| Variable | Description |
|----------|-------------|
| `CLAUDE_SESSION_ID` | Full path to session file, or session UUID. When set, bypasses heuristic detection. |

## Use in Claude Code Hooks

Add to `.claude/settings.json` to automatically set session ID:

```json
{
  "hooks": {
    "on_session_start": [
      {
        "command": "export CLAUDE_SESSION_ID=\"$SESSION_FILE\"",
        "description": "Set session ID for context-usage tool"
      }
    ]
  }
}
```

## Exit Codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | Error (no session found, missing dependencies, etc.) |

In JSON mode, errors return `{"error":"message"}` on stdout.
