#!/bin/sh
# End-to-end test: runs real tai with sequential TAI_FAKE_RESPONSE directory
# Tests a real file change task: refactor a function

set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd)

# Test: Real refactor task with file changes
run_test() {
    echo "Test: Real refactor task - add logging to function"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    
    share=$tmp/share
    mkdir -p "$share/tai"
    ln -s "$ROOT/jq" "$share/tai/jq"
    ln -s "$ROOT/prompts" "$share/tai/prompts"
    
    proj=$tmp/proj
    mkdir -p "$proj"
    echo '{"provider":"ollama","model":"test","auto_approve":true}' > "$proj/.tai"
    cd "$proj"
    
    # Initialize git repo
    git init -q
    git config user.email "test@test.com"
    git config user.name "Test"
    
    # Create a simple source file to refactor
    cat > "$proj/main.py" <<'PYEOF'
def calculate_total(items):
    total = 0
    for item in items:
        total += item.price * item.quantity
    return total

class Item:
    def __init__(self, price, quantity):
        self.price = price
        self.quantity = quantity
PYEOF
    
    git add main.py
    git commit -m "initial" -q
    
    cache=$(mktemp -d)
    
    # Create response directory with sequential responses
    resp_dir=$tmp/responses
    mkdir -p "$resp_dir"
    
    # Response 1: Orchestrator creates a coder task
    cat > "$resp_dir/resp_001.json" <<'JSON'
{
  "choices": [{
    "message": {
      "role": "assistant",
      "content": "",
      "tool_calls": [{
        "id": "call_1",
        "type": "function",
        "function": {
          "name": "create_task",
          "arguments": "{\"title\":\"Add logging to calculate_total\",\"goal\":\"Add logging at the start and end of calculate_total function\",\"agent\":\"coder\",\"tools\":[\"read\",\"edit\"]}"
        }
      }]
    }
  }]
}
JSON
    
    # Response 2: Coder reads the file
    cat > "$resp_dir/resp_002.json" <<'JSON'
{
  "choices": [{
    "message": {
      "role": "assistant",
      "content": "",
      "tool_calls": [{
        "id": "call_2",
        "type": "function",
        "function": {
          "name": "read",
          "arguments": "{\"file\":\"main.py\"}"
        }
      }]
    }
  }]
}
JSON
    
    # Response 3: Coder edits the file
    cat > "$resp_dir/resp_003.json" <<'JSON'
{
  "choices": [{
    "message": {
      "role": "assistant",
      "content": "",
      "tool_calls": [{
        "id": "call_3",
        "type": "function",
        "function": {
          "name": "edit",
          "arguments": "{\"file\":\"main.py\",\"old_text\":\"def calculate_total(items):\\n    total = 0\\n    for item in items:\\n        total += item.price * item.quantity\\n    return total\",\"new_text\":\"def calculate_total(items):\\n    import logging\\n    logging.info(\\\"Starting calculate_total\\\")\\n    total = 0\\n    for item in items:\\n        total += item.price * item.quantity\\n    logging.info(f\\\"Finished calculate_total: {total}\\\")\\n    return total\"}"
        }
      }]
    }
  }]
}
JSON
    
    # Response 4: Coder finishes
    cat > "$resp_dir/resp_004.json" <<'JSON'
{
  "choices": [{
    "message": {
      "role": "assistant",
      "content": "",
      "tool_calls": [{
        "id": "call_4",
        "type": "function",
        "function": {
          "name": "finish",
          "arguments": "{\"result\":\"Added logging to calculate_total function\"}"
        }
      }]
    }
  }]
}
JSON
    
    # Response 5: Revisor passes
    cat > "$resp_dir/resp_005.json" <<'JSON'
{
  "choices": [{
    "message": {
      "role": "assistant",
      "content": "",
      "tool_calls": [{
        "id": "call_5",
        "type": "function",
        "function": {
          "name": "review",
          "arguments": "{\"status\":\"pass\",\"result\":\"Logging added successfully\"}"
        }
      }]
    }
  }]
}
JSON
    
    # Response 6: Orchestrator answers
    cat > "$resp_dir/resp_006.json" <<'JSON'
{
  "choices": [{
    "message": {
      "role": "assistant",
      "content": "Added logging to calculate_total function",
      "tool_calls": null
    }
  }]
}
JSON
    
    # Fallback response (repeats last)
    cp "$resp_dir/resp_006.json" "$resp_dir/resp_999.json"
    
    # Run tai with the response directory
    cat > "$tmp/test.exp" <<EXPECT_SCRIPT
set timeout 30
spawn -noecho /usr/bin/env XDG_DATA_HOME=$share XDG_CACHE_HOME=$cache TAI_FAKE_RESPONSE=$resp_dir $ROOT/tai
expect {
    ">" { puts "got prompt" }
    timeout { puts "timeout waiting for prompt"; exit 1 }
}
send "add logging to calculate_total function\\r"
expect {
    "logging" { puts "got logging in output" }
    timeout { puts "timeout waiting for logging"; exit 1 }
}
send "\021"
expect eof
EXPECT_SCRIPT
    
    expect "$tmp/test.exp" 2>&1 | grep -q "got logging in output"
    
    # Check git diff - verify the change was made
    cd "$proj"
    git diff HEAD main.py | grep -q "logging.info" || {
        echo "FAIL: Expected logging.info in git diff"
        git diff HEAD main.py
        exit 1
    }
    
    echo "Test PASSED"
}

run_test
echo "All e2e tests passed!"
