#!/bin/bash

###############################################################################
# Omniquery CLI Interface
# Features:
# - Authentication with session management
# - Workspace management (list, select, create, switch)
# - Document upload (file or directory, recursive)
# - Interactive chat with multiple output formats
# - Session persistence
# - Commands during chat
###############################################################################

set -euo pipefail

# Configuration
SESSION_FILE="$HOME/.omniquery-session"
API_KEY="GQ028PR-V3QMFQC-K871JPN-H66G6EQ"
API_BASE="${API_BASE:-http://localhost:3001/api}"
OUTPUT_FORMAT="${OUTPUT_FORMAT:-formatted}"
CURRENT_WORKSPACE=""
SESSION_TOKEN=""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Parse command line arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --username)
      PRE_FILL_USERNAME="$2"
      shift 2
      ;;
    --workspace)
      PRE_SELECT_WORKSPACE="$2"
      shift 2
      ;;
    --api-base)
      API_BASE="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

###############################################################################
# Helper Functions
###############################################################################

print_error() {
  echo -e "${RED}Error: $1${NC}" >&2
}

print_success() {
  echo -e "${GREEN}$1${NC}"
}

print_info() {
  echo -e "${CYAN}$1${NC}"
}

print_warning() {
  echo -e "${YELLOW}Warning: $1${NC}"
}

# Make API request with session token
api_request() {
  local method="$1"
  local endpoint="$2"
  local data="${3:-}"
  local use_api_key="${4:-false}"
  
  local curl_args=(-s -b "$SESSION_FILE" -c "$SESSION_FILE")
  
  if [[ "$use_api_key" == "true" ]]; then
    curl_args+=(-H "Authorization: Bearer $API_KEY")
  fi
  
  curl_args+=(-H "Content-Type: application/json")
  
  if [[ "$method" == "GET" ]]; then
    curl "${curl_args[@]}" "$API_BASE$endpoint"
  else
    curl "${curl_args[@]}" -X "$method" -d "$data" "$API_BASE$endpoint"
  fi
}

# Make file upload request
api_upload() {
  local file_path="$1"
  local workspace_slug="${2:-$CURRENT_WORKSPACE}"
  
  if [[ -n "$workspace_slug" ]]; then
    # Use session-based endpoint
    curl -s -b "$SESSION_FILE" -c "$SESSION_FILE" \
      -F "file=@$file_path" \
      "$API_BASE/workspace/$workspace_slug/upload-and-embed"
  else
    # Use API key endpoint
    curl -s -b "$SESSION_FILE" -c "$SESSION_FILE" \
      -H "Authorization: Bearer $API_KEY" \
      -F "file=@$file_path" \
      -F "addToWorkspaces=$CURRENT_WORKSPACE" \
      "$API_BASE/v1/document/upload"
  fi
}

###############################################################################
# Authentication Functions
###############################################################################

load_session() {
  if [[ -f "$SESSION_FILE" ]]; then
    # Validate session by checking token
    local response=$(curl -s -b "$SESSION_FILE" -c "$SESSION_FILE" \
      "$API_BASE/system/check-token")
    
    if [[ "$response" == "" ]] || echo "$response" | grep -q "200\|online"; then
      print_success "Session loaded from $SESSION_FILE"
      return 0
    else
      print_warning "Session expired, re-authentication required"
      rm -f "$SESSION_FILE"
    fi
  fi
  return 1
}

authenticate() {
  local username="${PRE_FILL_USERNAME:-}"
  local password=""
  
  if [[ -z "$username" ]]; then
    echo -n "Username: "
    read -r username
  else
    echo "Username: $username"
  fi
  
  echo -n "Password: "
  read -rs password
  echo ""
  
  print_info "Authenticating..."
  
  local response=$(curl -s -c "$SESSION_FILE" -X POST \
    -H "Content-Type: application/json" \
    -d "{\"username\":\"$username\",\"password\":\"$password\"}" \
    "$API_BASE/request-token")
  
  if echo "$response" | grep -q '"valid":true'; then
    print_success "Authentication successful!"
    return 0
  else
    local error=$(echo "$response" | grep -oP '"message":"\K[^"]+' || echo "Unknown error")
    print_error "Authentication failed: $error"
    rm -f "$SESSION_FILE"
    return 1
  fi
}

###############################################################################
# Workspace Functions
###############################################################################

list_workspaces() {
  print_info "Fetching workspaces..."
  local response=$(api_request "GET" "/v1/workspaces" "" "true")
  
  if echo "$response" | grep -q '"workspaces"'; then
    echo "$response" | python3 -c "
import sys, json
data = json.load(sys.stdin)
workspaces = data.get('workspaces', [])
if workspaces:
    print(f'\n{len(workspaces)} workspace(s) found:\n')
    for i, ws in enumerate(workspaces, 1):
        print(f'{i}. {ws[\"name\"]} (slug: {ws[\"slug\"]})')
    return workspaces
else:
    print('No workspaces found.')
    return []
" 2>/dev/null || {
    echo "$response" | grep -oP '"name":"\K[^"]+' | nl
  }
  echo "$response"
}
select_workspace() {
  local workspaces_response=$(api_request "GET" "/v1/workspaces" "" "true")
  
  # Parse workspaces
  local workspace_list=$(echo "$workspaces_response" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    workspaces = data.get('workspaces', [])
    for ws in workspaces:
        print(f\"{ws['slug']}|{ws['name']}\")
except:
    pass
" 2>/dev/null)
  
  if [[ -z "$workspace_list" ]]; then
    print_error "Failed to fetch workspaces"
    return 1
  fi
  
  echo ""
  echo "Available workspaces:"
  local count=1
  declare -A workspace_map
  while IFS='|' read -r slug name; do
    echo "  $count. $name (slug: $slug)"
    workspace_map[$count]="$slug"
    ((count++))
  done <<< "$workspace_list"
  echo "  $count. Create new workspace"
  
  echo ""
  echo -n "Select workspace [1-$count]: "
  read -r selection
  
  if [[ "$selection" == "$count" ]]; then
    create_workspace
  elif [[ -n "${workspace_map[$selection]:-}" ]]; then
    CURRENT_WORKSPACE="${workspace_map[$selection]}"
    print_success "Selected workspace: $CURRENT_WORKSPACE"
    return 0
  else
    print_error "Invalid selection"
    return 1
  fi
}

create_workspace() {
  echo -n "Workspace name: "
  read -r workspace_name
  
  if [[ -z "$workspace_name" ]]; then
    print_error "Workspace name cannot be empty"
    return 1
  fi
  
  print_info "Creating workspace..."
  local response=$(api_request "POST" "/v1/workspace/new" \
    "{\"name\":\"$workspace_name\"}" "true")
  
  if echo "$response" | grep -q '"workspace"'; then
    CURRENT_WORKSPACE=$(echo "$response" | python3 -c "
import sys, json
data = json.load(sys.stdin)
print(data['workspace']['slug'])
" 2>/dev/null || echo "")
    
    if [[ -n "$CURRENT_WORKSPACE" ]]; then
      print_success "Workspace created: $CURRENT_WORKSPACE"
      return 0
    fi
  fi
  
  print_error "Failed to create workspace"
  echo "$response"
  return 1
}

###############################################################################
# Document Upload Functions
###############################################################################

upload_file() {
  local file_path="$1"
  
  if [[ ! -f "$file_path" ]]; then
    print_error "File not found: $file_path"
    return 1
  fi
  
  local filename=$(basename "$file_path")
  local ext="${filename##*.}"
  
  if [[ "${ext,,}" == "zip" ]]; then
    print_warning "Skipping ZIP file: $filename"
    return 0
  fi
  
  print_info "Uploading: $filename"
  
  local response=$(api_upload "$file_path" "$CURRENT_WORKSPACE")
  
  if echo "$response" | grep -q '"success":true\|"documents"'; then
    print_success "Uploaded: $filename"
    return 0
  else
    print_error "Failed to upload: $filename"
    echo "$response"
    return 1
  fi
}

upload_directory() {
  local dir_path="$1"
  
  if [[ ! -d "$dir_path" ]]; then
    print_error "Directory not found: $dir_path"
    return 1
  fi
  
  print_info "Processing directory: $dir_path"
  local count=0
  local success=0
  
  while IFS= read -r -d '' file; do
    if upload_file "$file"; then
      ((success++))
    fi
    ((count++))
  done < <(find "$dir_path" -type f ! -name "*.zip" -print0)
  
  print_success "Uploaded $success/$count file(s)"
}

upload_documents() {
  echo -n "Enter file or directory path: "
  read -r path
  
  if [[ -z "$path" ]]; then
    print_error "Path cannot be empty"
    return 1
  fi
  
  path=$(eval echo "$path") # Expand ~ and variables
  
  if [[ -f "$path" ]]; then
    upload_file "$path"
  elif [[ -d "$path" ]]; then
    upload_directory "$path"
  else
    print_error "Path not found: $path"
    return 1
  fi
}

###############################################################################
# Chat Functions
###############################################################################

format_response() {
  local response="$1"
  local format="$OUTPUT_FORMAT"
  
  case "$format" in
    plain)
      echo "$response" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    print(data.get('textResponse', data.get('error', 'No response')))
except:
    print(sys.stdin.read())
" 2>/dev/null || echo "$response"
      ;;
    json)
      echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
      ;;
    formatted)
      echo ""
      echo -e "${CYAN}Response:${NC}"
      local formatted_text=$(echo "$response" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    text = data.get('textResponse', data.get('error', 'No response'))
    print(text)
    sources = data.get('sources', [])
    if sources:
        print('')
        print('Sources:')
        for i, src in enumerate(sources, 1):
            title = src.get('title', 'Unknown')
            chunk = src.get('chunk', '')[:100]
            print(f'  {i}. {title}')
            if chunk:
                print(f'     {chunk}...')
except Exception as e:
    print(sys.stdin.read())
" 2>/dev/null)
      echo "$formatted_text"
      ;;
  esac
}

send_chat() {
  local message="$1"
  local mode="${2:-chat}"
  
  if [[ -z "$CURRENT_WORKSPACE" ]]; then
    print_error "No workspace selected"
    return 1
  fi
  
  local response=$(api_request "POST" "/v1/workspace/$CURRENT_WORKSPACE/chat" \
    "{\"message\":\"$message\",\"mode\":\"$mode\"}" "true")
  
  format_response "$response"
}

###############################################################################
# Command Processing
###############################################################################

process_command() {
  local cmd="$1"
  local args="${2:-}"
  
  case "$cmd" in
    /format)
      if [[ -z "$args" ]]; then
        print_info "Current format: $OUTPUT_FORMAT"
        print_info "Available formats: plain, json, formatted"
      else
        case "$args" in
          plain|json|formatted)
            OUTPUT_FORMAT="$args"
            print_success "Output format set to: $OUTPUT_FORMAT"
            ;;
          *)
            print_error "Invalid format. Use: plain, json, or formatted"
            ;;
        esac
      fi
      ;;
    /workspace)
      select_workspace
      ;;
    /upload)
      upload_documents
      ;;
    /quit|/exit)
      print_info "Exiting chat. Session saved."
      exit 0
      ;;
    /help)
      echo ""
      echo "Available commands:"
      echo "  /format [plain|json|formatted] - Change output format"
      echo "  /workspace                     - Switch workspace"
      echo "  /upload                        - Upload documents"
      echo "  /quit or /exit                 - Exit chat"
      echo "  /help                          - Show this help"
      echo ""
      ;;
    *)
      print_error "Unknown command: $cmd. Type /help for available commands."
      ;;
  esac
}

###############################################################################
# Main Functions
###############################################################################

main() {
  # Print header
  echo -e "${BLUE}"
  echo "╔════════════════════════════════════════════════════════════╗"
  echo "║           Omniquery CLI Interface                       ║"
  echo "╚════════════════════════════════════════════════════════════╝"
  echo -e "${NC}"
  
  # Load or authenticate
  if ! load_session; then
    if ! authenticate; then
      exit 1
    fi
  fi
  
  # Select workspace
  if [[ -n "${PRE_SELECT_WORKSPACE:-}" ]]; then
    CURRENT_WORKSPACE="$PRE_SELECT_WORKSPACE"
    print_success "Using workspace: $CURRENT_WORKSPACE"
  else
    if ! select_workspace; then
      exit 1
    fi
  fi
  
  # Upload documents
  echo ""
  print_info "Would you like to upload documents? (y/n)"
  read -r upload_choice
  if [[ "${upload_choice,,}" == "y" ]]; then
    upload_documents
  fi
  
  # Initial chat prompt
  echo ""
  print_info "Enter your initial question (summarization prompt):"
  read -r initial_prompt
  
  if [[ -n "$initial_prompt" ]]; then
    send_chat "$initial_prompt"
  fi
  
  # Interactive chat loop
  echo ""
  print_info "Entering interactive chat mode. Type /help for commands."
  echo ""
  
  while true; do
    echo -n -e "${GREEN}You: ${NC}"
    read -r user_input
    
    if [[ -z "$user_input" ]]; then
      continue
    fi
    
    # Check if it's a command
    if [[ "$user_input" =~ ^/ ]]; then
      local cmd="${user_input%% *}"
      local args="${user_input#* }"
      [[ "$args" == "$user_input" ]] && args=""
      process_command "$cmd" "$args"
    else
      # Send chat message
      send_chat "$user_input"
      echo ""
    fi
  done
}

# Run main function
main

