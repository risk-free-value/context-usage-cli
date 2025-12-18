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
