#!/bin/zsh

# Quick test script for Omniquery CLI  
# This tests basic API connectivity and authentication

API_KEY="GQ028PR-V3QMFQC-K871JPN-H66G6EQ"
API_BASE="http://localhost:3001/api"

echo "Testing Omniquery CLI API Connectivity..."
echo "==========================================="
echo ""

# Test 1: Authentication
echo "Test 1: Authentication"
auth_response=$(curl -s -H "Authorization: Bearer $API_KEY" "$API_BASE/v1/auth")
if echo "$auth_response" | grep -q '"authenticated":true'; then
  echo "✅ Authentication successful"
else
  echo "❌ Authentication failed"
  echo "Response: $auth_response"
  exit 1
fi
echo ""

# Test 2: List Workspaces
echo "Test 2: List Workspaces"
workspaces_response=$(curl -s -H "Authorization: Bearer $API_KEY" "$API_BASE/v1/workspaces")
workspace_count=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    print(len(data.get('workspaces', [])))
except:
    print(0)
" "$workspaces_response" 2>/dev/null)

if [[ "$workspace_count" -gt 0 ]]; then
  echo "✅ Found $workspace_count workspace(s)"
  python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    for ws in data.get('workspaces', []):
        print(f\"   - {ws['name']} (slug: {ws['slug']})\")
except:
    pass
" "$workspaces_response" 2>/dev/null
else
  echo "⚠️  No workspaces found (you may need to create one)"
fi
echo ""

# Test 3: Check if server is reachable
echo "Test 3: Server Health"
server_check=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $API_KEY" "$API_BASE/v1/auth")
if [[ "$server_check" == "200" ]]; then
  echo "✅ Server is healthy (HTTP $server_check)"
else
  echo "❌ Server returned HTTP $server_check"
fi
echo ""

echo "==========================================="
echo "All tests completed!"
echo ""
echo "You can now run: ./work.sh"
