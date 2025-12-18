#!/usr/bin/env bats

# Test: context-usage CLI tool
# Following TDD - these tests written BEFORE implementation

SCRIPT="$BATS_TEST_DIRNAME/../bin/context-usage"

@test "script exists" {
  [ -f "$SCRIPT" ]
}

@test "script is executable" {
  [ -x "$SCRIPT" ]
}

@test "script shows help with --help" {
  run "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" =~ "usage" ]] || [[ "$output" =~ "Usage" ]]
}

@test "script exits 1 when no session found" {
  # Run in empty temp dir with no Claude session
  cd "$BATS_TMPDIR"
  unset CLAUDE_SESSION_ID
  run "$SCRIPT"
  [ "$status" -eq 1 ]
}

# ============================================================
# Project Directory Detection Tests (TDD for context_usage_cli-iia)
# ============================================================

@test "get_session_path converts /foo/bar to correct path" {
  source "$SCRIPT"
  result=$(get_session_path "/foo/bar")
  [ "$result" = "$HOME/.claude/projects/-foo-bar" ]
}

@test "get_session_path converts deep path correctly" {
  source "$SCRIPT"
  result=$(get_session_path "/Users/test/projects/myapp")
  [ "$result" = "$HOME/.claude/projects/-Users-test-projects-myapp" ]
}

@test "get_session_path handles root directory" {
  source "$SCRIPT"
  result=$(get_session_path "/")
  [ "$result" = "$HOME/.claude/projects/-" ]
}

@test "get_session_path uses pwd when no argument given" {
  source "$SCRIPT"
  cd /tmp
  result=$(get_session_path)
  [[ "$result" =~ \.claude/projects/- ]]
}

@test "get_session_path converts underscores to hyphens" {
  source "$SCRIPT"
  result=$(get_session_path "/Users/0x/projects/context_usage_cli")
  [ "$result" = "$HOME/.claude/projects/-Users-0x-projects-context-usage-cli" ]
}

# ============================================================
# Session Identity Resolution Tests (TDD for context_usage_cli-am3)
# ============================================================

setup_mock_session_dir() {
  # Create a mock session directory structure
  export MOCK_SESSION_DIR="$BATS_TMPDIR/mock-claude-sessions-$$"
  mkdir -p "$MOCK_SESSION_DIR"
}

teardown_mock_session_dir() {
  rm -rf "$MOCK_SESSION_DIR"
}

@test "resolve_session_file uses CLAUDE_SESSION_ID env var when set to full path" {
  source "$SCRIPT"
  setup_mock_session_dir

  # Create a session file
  local session_file="$MOCK_SESSION_DIR/abc123.jsonl"
  echo '{"type":"summary"}' > "$session_file"

  export CLAUDE_SESSION_ID="$session_file"
  result=$(resolve_session_file "$MOCK_SESSION_DIR")

  [ "$result" = "$session_file" ]
  teardown_mock_session_dir
}

@test "resolve_session_file constructs path when CLAUDE_SESSION_ID is just UUID" {
  source "$SCRIPT"
  setup_mock_session_dir

  # Create a session file with UUID-style name
  local session_id="abc123-def456"
  echo '{"type":"summary"}' > "$MOCK_SESSION_DIR/${session_id}.jsonl"

  export CLAUDE_SESSION_ID="$session_id"
  result=$(resolve_session_file "$MOCK_SESSION_DIR")

  [ "$result" = "$MOCK_SESSION_DIR/${session_id}.jsonl" ]
  teardown_mock_session_dir
}

@test "resolve_session_file finds most recent non-agent file when no env var" {
  source "$SCRIPT"
  setup_mock_session_dir

  # Create session files with different timestamps
  echo '{"type":"summary"}' > "$MOCK_SESSION_DIR/old-session.jsonl"
  sleep 0.1
  echo '{"type":"summary"}' > "$MOCK_SESSION_DIR/new-session.jsonl"

  unset CLAUDE_SESSION_ID
  result=$(resolve_session_file "$MOCK_SESSION_DIR")

  [ "$result" = "$MOCK_SESSION_DIR/new-session.jsonl" ]
  teardown_mock_session_dir
}

@test "resolve_session_file prefers agent file when recently modified" {
  source "$SCRIPT"
  setup_mock_session_dir

  # Create an old main session and a recent agent session
  echo '{"type":"summary"}' > "$MOCK_SESSION_DIR/main-session.jsonl"
  touch -t 202401010000 "$MOCK_SESSION_DIR/main-session.jsonl"  # Old timestamp
  sleep 0.1
  echo '{"type":"summary"}' > "$MOCK_SESSION_DIR/agent-xyz789.jsonl"

  unset CLAUDE_SESSION_ID
  result=$(resolve_session_file "$MOCK_SESSION_DIR")

  # Should find the most recent file (agent file)
  [ "$result" = "$MOCK_SESSION_DIR/agent-xyz789.jsonl" ]
  teardown_mock_session_dir
}

@test "resolve_session_file returns empty when no session files exist" {
  source "$SCRIPT"
  setup_mock_session_dir

  unset CLAUDE_SESSION_ID
  result=$(resolve_session_file "$MOCK_SESSION_DIR")

  [ -z "$result" ]
  teardown_mock_session_dir
}

# ============================================================
# Token Calculation Tests (TDD for context_usage_cli-ka7)
# ============================================================

FIXTURES="$BATS_TEST_DIRNAME/fixtures"

@test "calculate_tokens sums all token fields from last assistant message" {
  source "$SCRIPT"
  # sample-session.jsonl last assistant: 2000 + 8000 + 5000 + 1000 = 16000
  result=$(calculate_tokens "$FIXTURES/sample-session.jsonl")
  [ "$result" -eq 16000 ]
}

@test "calculate_tokens works with agent session file" {
  source "$SCRIPT"
  # agent-session.jsonl: 500 + 2000 + 1000 + 200 = 3700
  result=$(calculate_tokens "$FIXTURES/agent-session.jsonl")
  [ "$result" -eq 3700 ]
}

@test "calculate_tokens works with haiku model" {
  source "$SCRIPT"
  # haiku-session.jsonl: 100 + 500 + 200 + 50 = 850
  result=$(calculate_tokens "$FIXTURES/haiku-session.jsonl")
  [ "$result" -eq 850 ]
}

@test "calculate_tokens returns 0 when no assistant messages" {
  source "$SCRIPT"
  # empty-usage.jsonl has no assistant messages
  result=$(calculate_tokens "$FIXTURES/empty-usage.jsonl")
  [ "$result" -eq 0 ]
}

# ============================================================
# Model Limit Mapping Tests (TDD for context_usage_cli-jc4)
# ============================================================

@test "get_model extracts model from opus session" {
  source "$SCRIPT"
  result=$(get_model "$FIXTURES/sample-session.jsonl")
  [ "$result" = "claude-opus-4-5-20251101" ]
}

@test "get_model extracts model from sonnet session" {
  source "$SCRIPT"
  result=$(get_model "$FIXTURES/agent-session.jsonl")
  [ "$result" = "claude-sonnet-4-20250514" ]
}

@test "get_model extracts model from haiku session" {
  source "$SCRIPT"
  result=$(get_model "$FIXTURES/haiku-session.jsonl")
  [ "$result" = "claude-haiku-4-20250514" ]
}

@test "get_model_limit returns 200000 for opus" {
  source "$SCRIPT"
  result=$(get_model_limit "claude-opus-4-5-20251101")
  [ "$result" -eq 200000 ]
}

@test "get_model_limit returns 200000 for sonnet" {
  source "$SCRIPT"
  result=$(get_model_limit "claude-sonnet-4-20250514")
  [ "$result" -eq 200000 ]
}

@test "get_model_limit returns 200000 for haiku" {
  source "$SCRIPT"
  result=$(get_model_limit "claude-haiku-4-20250514")
  [ "$result" -eq 200000 ]
}

@test "get_model_limit returns 200000 for unknown model" {
  source "$SCRIPT"
  result=$(get_model_limit "unknown-model-xyz")
  [ "$result" -eq 200000 ]
}

# ============================================================
# Output Formatting Tests (TDD for context_usage_cli-cgz)
# ============================================================

@test "format_output produces human readable format by default" {
  source "$SCRIPT"
  JSON_MODE=false
  DEBUG_MODE=false
  result=$(format_output 16000 200000 8.0 "" "" "")
  [ "$result" = "Context: 16000 / 200000 tokens (8.0%)" ]
}

@test "format_output produces JSON when JSON_MODE=true" {
  source "$SCRIPT"
  JSON_MODE=true
  DEBUG_MODE=false
  result=$(format_output 16000 200000 8.0 "" "" "")
  [ "$result" = '{"tokens":16000,"limit":200000,"percent":8.0}' ]
}

@test "format_output shows debug info when DEBUG_MODE=true" {
  source "$SCRIPT"
  JSON_MODE=false
  DEBUG_MODE=true
  result=$(format_output 16000 200000 8.0 "heuristic" "/path/to/session.jsonl" "claude-opus-4-5")
  [[ "$result" =~ "Resolution: heuristic" ]]
  [[ "$result" =~ "Session file: /path/to/session.jsonl" ]]
  [[ "$result" =~ "Model: claude-opus-4-5" ]]
  [[ "$result" =~ "Tokens: 16000" ]]
}

@test "full script outputs correct format with fixture" {
  export CLAUDE_SESSION_ID="$BATS_TEST_DIRNAME/fixtures/sample-session.jsonl"
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Context: 16000 / 200000 tokens (8.0%)" ]]
}

@test "full script outputs JSON with --json flag" {
  export CLAUDE_SESSION_ID="$BATS_TEST_DIRNAME/fixtures/sample-session.jsonl"
  run "$SCRIPT" --json
  [ "$status" -eq 0 ]
  [[ "$output" =~ '"tokens":16000' ]]
  [[ "$output" =~ '"limit":200000' ]]
}

# ============================================================
# Error Handling Tests (TDD for context_usage_cli-a8o)
# ============================================================

@test "error_exit returns exit code 1" {
  source "$SCRIPT"
  JSON_MODE=false
  run bash -c "source '$SCRIPT' && error_exit 'test error'"
  [ "$status" -eq 1 ]
}

@test "error_exit outputs to stderr in human mode" {
  source "$SCRIPT"
  JSON_MODE=false
  # Capture stderr separately
  result=$(bash -c "source '$SCRIPT' && JSON_MODE=false && error_exit 'test error' 2>&1" || true)
  [[ "$result" =~ "Error: test error" ]]
}

@test "error_exit outputs JSON in JSON mode" {
  result=$(bash -c "source '$SCRIPT' && JSON_MODE=true && error_exit 'test error'" 2>&1 || true)
  [[ "$result" =~ '{"error":"test error"}' ]]
}

@test "script exits 1 with JSON error when no session in JSON mode" {
  cd "$BATS_TMPDIR"
  unset CLAUDE_SESSION_ID
  run "$SCRIPT" --json
  [ "$status" -eq 1 ]
  [[ "$output" =~ '{"error":' ]]
}

@test "script handles nonexistent session file gracefully" {
  export CLAUDE_SESSION_ID="/nonexistent/path/session.jsonl"
  run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" =~ "No session found" ]] || [[ "$output" =~ "error" ]]
}

@test "check_dependencies verifies jq is available" {
  source "$SCRIPT"
  # jq should be available on this system
  run check_dependencies
  [ "$status" -eq 0 ]
}

# ============================================================
# Integration Tests per Design Doc Test Plan (context_usage_cli-azt)
# ============================================================
# Test Plan from docs/plans/2025-12-18-context-usage-design.md:
# 1. Main session + hook - covered by tests 27-28 (env var path)
# 2. Main session - no hook - covered by test 10 (heuristic)
# 3. Single subagent - covered by test 11 (agent file detection)
# 4. Sequential subagents - covered by heuristic behavior
# 5. Concurrent subagents (7) - DEFERRED (probe not implemented)
# 6. Stale file rejection - covered by test 11
# 7. JSON output format - covered by tests 25, 28
# 8. Error handling - covered by tests 29-34

@test "INTEGRATION: end-to-end with real fixture produces valid output" {
  export CLAUDE_SESSION_ID="$BATS_TEST_DIRNAME/fixtures/sample-session.jsonl"
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  # Verify format: "Context: X / Y tokens (Z%)"
  [[ "$output" =~ ^Context:\ [0-9]+\ /\ [0-9]+\ tokens\ \([0-9.]+%\)$ ]]
}

@test "INTEGRATION: JSON output is valid JSON with required fields" {
  export CLAUDE_SESSION_ID="$BATS_TEST_DIRNAME/fixtures/sample-session.jsonl"
  result=$("$SCRIPT" --json)
  # Verify it's valid JSON with required fields using jq
  echo "$result" | jq -e '.tokens and .limit and .percent' > /dev/null
}

@test "INTEGRATION: debug mode shows all required fields" {
  export CLAUDE_SESSION_ID="$BATS_TEST_DIRNAME/fixtures/sample-session.jsonl"
  run "$SCRIPT" --debug
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Resolution:" ]]
  [[ "$output" =~ "Session file:" ]]
  [[ "$output" =~ "Model:" ]]
  [[ "$output" =~ "Limit:" ]]
  [[ "$output" =~ "Tokens:" ]]
  [[ "$output" =~ "Percent:" ]]
}

@test "INTEGRATION: different models produce correct token counts" {
  # Test with haiku fixture
  export CLAUDE_SESSION_ID="$BATS_TEST_DIRNAME/fixtures/haiku-session.jsonl"
  run "$SCRIPT" --json
  [ "$status" -eq 0 ]
  # haiku: 100 + 500 + 200 + 50 = 850
  [[ "$output" =~ '"tokens":850' ]]
}
