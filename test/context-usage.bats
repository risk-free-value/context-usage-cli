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
