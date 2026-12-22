#!/bin/bash
# Ralph Wiggum - Long-running AI agent loop
# Usage: ./ralph.sh [--tool amp|claude] [max_iterations]

set -e

# Parse arguments
TOOL="claude"
MAX_ITERATIONS=10

while [[ $# -gt 0 ]]; do
  case $1 in
    --tool)
      TOOL="$2"
      shift 2
      ;;
    --tool=*)
      TOOL="${1#*=}"
      shift
      ;;
    *)
      # Assume it's max_iterations if it's a number
      if [[ "$1" =~ ^[0-9]+$ ]]; then
        MAX_ITERATIONS="$1"
      fi
      shift
      ;;
  esac
done

# Validate tool choice
if [[ "$TOOL" != "amp" && "$TOOL" != "claude" ]]; then
  echo "Error: Invalid tool '$TOOL'. Must be 'amp' or 'claude'."
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRD_FILE="$SCRIPT_DIR/prd.json"
PROGRESS_FILE="$SCRIPT_DIR/progress.txt"
ARCHIVE_DIR="$SCRIPT_DIR/archive"
LAST_BRANCH_FILE="$SCRIPT_DIR/.last-branch"

# Archive previous run if branch changed
if [ -f "$PRD_FILE" ] && [ -f "$LAST_BRANCH_FILE" ]; then
  CURRENT_BRANCH=$(jq -r '.branchName // empty' "$PRD_FILE" 2>/dev/null || echo "")
  LAST_BRANCH=$(cat "$LAST_BRANCH_FILE" 2>/dev/null || echo "")

  if [ -n "$CURRENT_BRANCH" ] && [ -n "$LAST_BRANCH" ] && [ "$CURRENT_BRANCH" != "$LAST_BRANCH" ]; then
    # Archive the previous run
    DATE=$(date +%Y-%m-%d)
    # Strip "ralph/" prefix from branch name for folder
    FOLDER_NAME=$(echo "$LAST_BRANCH" | sed 's|^ralph/||')
    ARCHIVE_FOLDER="$ARCHIVE_DIR/$DATE-$FOLDER_NAME"

    echo "Archiving previous run: $LAST_BRANCH"
    mkdir -p "$ARCHIVE_FOLDER"
    [ -f "$PRD_FILE" ] && cp "$PRD_FILE" "$ARCHIVE_FOLDER/"
    [ -f "$PROGRESS_FILE" ] && cp "$PROGRESS_FILE" "$ARCHIVE_FOLDER/"
    echo "   Archived to: $ARCHIVE_FOLDER"

    # Reset progress file for new run
    echo "# Ralph Progress Log" > "$PROGRESS_FILE"
    echo "Started: $(date)" >> "$PROGRESS_FILE"
    echo "---" >> "$PROGRESS_FILE"
  fi
fi

# Track current branch
if [ -f "$PRD_FILE" ]; then
  CURRENT_BRANCH=$(jq -r '.branchName // empty' "$PRD_FILE" 2>/dev/null || echo "")
  if [ -n "$CURRENT_BRANCH" ]; then
    echo "$CURRENT_BRANCH" > "$LAST_BRANCH_FILE"
  fi
fi

# Initialize progress file if it doesn't exist
if [ ! -f "$PROGRESS_FILE" ]; then
  echo "# Ralph Progress Log" > "$PROGRESS_FILE"
  echo "Started: $(date)" >> "$PROGRESS_FILE"
  echo "---" >> "$PROGRESS_FILE"
fi

echo "Starting Ralph - Tool: $TOOL - Max iterations: $MAX_ITERATIONS"

for i in $(seq 1 $MAX_ITERATIONS); do
  echo ""
  echo "==============================================================="
  echo "  Ralph Iteration $i of $MAX_ITERATIONS ($TOOL)"
  echo "==============================================================="

  # Extract next story with passes: false
  NEXT_STORY=$(jq -r '
    .userStories[] | select(.passes == false) |
    @json' "$PRD_FILE" | head -1)

  if [ -z "$NEXT_STORY" ] || [ "$NEXT_STORY" == "null" ]; then
    echo "All stories complete!"
    exit 0
  fi

  STORY_ID=$(echo "$NEXT_STORY" | jq -r '.id')
  STORY_TITLE=$(echo "$NEXT_STORY" | jq -r '.title')
  STORY_DESC=$(echo "$NEXT_STORY" | jq -r '.description')
  STORY_FILES=$(echo "$NEXT_STORY" | jq -r '.files | join(", ")')
  BRANCH=$(jq -r '.branchName' "$PRD_FILE")

  echo "Next story: $STORY_ID - $STORY_TITLE"

  # Extract codebase patterns (reusable learnings) from progress.txt
  PATTERNS=$(sed -n '/^## Codebase Patterns/,/^---$/p' "$PROGRESS_FILE" 2>/dev/null || echo "")

  # Build focused prompt
  PROMPT="$(cat "$SCRIPT_DIR/CLAUDE.md")

---
## YOUR ASSIGNMENT THIS ITERATION

Branch: $BRANCH
Story: $STORY_ID - $STORY_TITLE
Description: $STORY_DESC
Files: $STORY_FILES

$PATTERNS
---
PRD file location: $PRD_FILE (update passes to true for $STORY_ID when done)
Progress file: $PROGRESS_FILE (append your progress)
"

  # Record PRD hash before iteration
  PRD_HASH_BEFORE=$(md5sum "$PRD_FILE" | cut -d' ' -f1)

  # Run the selected tool with the focused prompt
  if [[ "$TOOL" == "amp" ]]; then
    OUTPUT=$(echo "$PROMPT" | amp --dangerously-allow-all 2>&1) || true
    echo "$OUTPUT"
  else
    OUTPUT=$(echo "$PROMPT" | claude --dangerously-skip-permissions --print --no-session-persistence 2>&1) || true
    echo "$OUTPUT"
  fi

  # Post-iteration validation: check if prd.json was updated
  PRD_HASH_AFTER=$(md5sum "$PRD_FILE" | cut -d' ' -f1)

  if [ "$PRD_HASH_BEFORE" == "$PRD_HASH_AFTER" ]; then
    echo ""
    echo "WARNING: prd.json was NOT updated! Agent may have failed to mark story $STORY_ID as complete."
  fi

  # Show remaining stories count
  REMAINING=$(jq '[.userStories[] | select(.passes == false)] | length' "$PRD_FILE")
  TOTAL=$(jq '.userStories | length' "$PRD_FILE")
  echo ""
  echo "Progress: $((TOTAL - REMAINING))/$TOTAL stories complete ($REMAINING remaining)"

  # Early exit if all done
  if [ "$REMAINING" -eq 0 ]; then
    echo ""
    echo "All stories complete!"
    exit 0
  fi

  echo "Iteration $i complete. Continuing..."
  sleep 2
done

echo ""
echo "Ralph reached max iterations ($MAX_ITERATIONS) without completing all tasks."
echo "Check $PROGRESS_FILE for status."
exit 1
