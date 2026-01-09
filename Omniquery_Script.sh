#!/bin/bash

###############################################################################
# AnythingLLM CLI Interface
# Features:
# - Authentication with session management
# - Workspace management (list, select, create, switch)
# - Document upload (file or directory, recursive)
# - Interactive chat with multiple output formats
# - Session persistence
# - Commands during chat
###############################################################################

#set -euo pipefail

# Configuration
SESSION_FILE="$HOME/.anythingllm-session"
API_KEY="3334MFB-RQSM24K-HV47ZDQ-GJTHX1P"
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

# Helper function to extract JSON fields (handles control characters properly)
json_extract() {
  local json_data="$1"
  local python_code="$2"
  
  if [[ -z "$json_data" ]]; then
    return 1
  fi
  
  # Check if response starts with HTML or is not JSON
  if [[ "$json_data" =~ ^\< ]] || [[ "$json_data" =~ ^Internal\ Server\ Error ]]; then
    return 1
  fi

  python3 -c "$python_code" "$json_data" 2>/dev/null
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
# Make file upload request
api_upload() {
  local file_path="$1"
  local workspace_slug="${2:-$CURRENT_WORKSPACE}"
  
  local curl_args=(-s -H "Authorization: Bearer $API_KEY")
  curl_args+=(-F "file=@$file_path")
  
  if [[ -n "$workspace_slug" ]]; then
      curl_args+=(-F "addToWorkspaces=$workspace_slug")
  fi
  
  # Use the /v1/document/upload endpoint
  curl "${curl_args[@]}" "$API_BASE/v1/document/upload"
}

###############################################################################
# Authentication Functions
###############################################################################

load_session() {
  # First try API key authentication (for single-user mode)
  local auth_check=$(curl -s -H "Authorization: Bearer $API_KEY" \
    "$API_BASE/v1/auth" 2>/dev/null)
  
  if echo "$auth_check" | grep -q '"authenticated":true'; then
    print_success "API key authentication valid."
    touch "$SESSION_FILE"
    return 0
  fi
  
  # If API key doesn't work, try session-based auth (multi-user mode)
  if [[ -f "$SESSION_FILE" ]]; then
    local response=$(curl -s -b "$SESSION_FILE" -c "$SESSION_FILE" \
      "$API_BASE/system/check-token" 2>/dev/null)
    
    if echo "$response" | grep -q '200\|online'; then
      print_success "Session loaded from $SESSION_FILE"
      return 0
    else
      print_warning "Session expired or invalid."
      rm -f "$SESSION_FILE"
    fi
  fi
  return 1
}

# Check if multi-user mode is enabled
check_multi_user_mode() {
  local response=$(curl -s "$API_BASE/system/multi-user-mode")
  echo "$response" | grep -q '"multiUserMode":true'
}

# Enable multi-user mode (create first admin)
enable_multi_user_mode() {
  print_info "Multi-User Mode is disabled. You must create an Admin account to enable it."
  echo "This creates the initial 'admin' user."
  echo -n "Admin Username: "
  read -r username
  if [[ -z "$username" ]]; then print_error "Username required"; return 1; fi
  
  echo -n "Admin Password: "
  read -rs password
  echo ""
  if [[ -z "$password" ]]; then print_error "Password required"; return 1; fi
  
  local response=$(curl -s -X POST -H "Content-Type: application/json" \
    -d "$(python3 -c "import json; print(json.dumps({'username': '$username', 'password': '$password'}))")" \
    "$API_BASE/system/enable-multi-user")
    
  if echo "$response" | grep -q '"success":true'; then
    print_success "Multi-User Mode Enabled! You are now the Admin."
    authenticate_with_creds "$username" "$password"
    return 0
  else
    print_error "Failed to enable Multi-User Mode."
    echo "$response"
    return 1
  fi
}

# Authenticate with credentials (internal)
authenticate_with_creds() {
  local username="$1"
  local password="$2"
  
  local response=$(curl -s -c "$SESSION_FILE" -X POST \
    -H "Content-Type: application/json" \
    -d "$(python3 -c "import json; print(json.dumps({'username': '$username', 'password': '$password'}))")" \
    "$API_BASE/request-token")
    
  if echo "$response" | grep -q '"valid":true'; then
     print_success "Login successful as $username"
     return 0
  else
     print_error "Login failed. Check credentials."
     return 1
  fi
}

get_current_user_role() {
  # Requires valid session (cookie or API key via header if managed)
  # But here we use api_request which uses session file
  local response=$(api_request "GET" "/system/refresh-user" "" "false")
  
  # If response is empty or invalid, might be default (if single user) or error
  # In Multi-User mode, "user" object contains "role".
  local role=$(json_extract "$response" "import sys, json; print(json.loads(sys.argv[1]).get('user', {}).get('role', 'default'))")
  echo "${role:-default}"
}

interactive_login() {
  echo -n "Username: "
  read -r username
  echo -n "Password: "
  read -rs password
  echo ""
  
  authenticate_with_creds "$username" "$password"
}

create_user_interactive() {
  echo ""
  print_info "Create New User"
  echo -n "Username: "
  read -r username
  echo -n "Password: "
  read -rs password
  echo ""
  
  echo "Select Role:"
  echo "1. default (Regular User)"
  echo "2. manager (Can manage workspaces)"
  echo "3. admin (Full Access)"
  echo -n "Choice [1-3]: "
  read -r role_choice
  
  local role="default"
  case "$role_choice" in
    2) role="manager" ;;
    3) role="admin" ;;
  esac
  
  local payload=$(python3 -c "import json; print(json.dumps({'username': '$username', 'password': '$password', 'role': '$role'}))")
  
  local response=$(api_request "POST" "/admin/users/new" "$payload" "true")
  
  if echo "$response" | grep -q '"user"'; then
    print_success "User '$username' created with role '$role'."
  else
    print_error "Failed to create user."
    echo "$response"
  fi
}

list_users() {
  print_info "Fetching system users..."
  local response=$(api_request "GET" "/admin/users" "" "true")
  
  # Parse and list
  python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    for u in data.get('users', []):
        print(f\"[{u['id']}] {u['username']} ({u['role']})\")
except:
    pass" "$response" 2>/dev/null
}

###############################################################################
# Workspace Functions
###############################################################################

# Helper to update system environment variables (requires admin)
update_system_env() {
  local key="$1"
  local value="$2"
  
  # Construct JSON payload
  local payload=$(python3 -c "import json; print(json.dumps({'$key': '$value'}))")
  
  print_info "Updating System Setting '$key'..."
  # Use POST to /system/update-env
  # Note: API_BASE includes /api, so we access /api/system/update-env
  local response=$(api_request "POST" "/system/update-env" "$payload")
  
  if echo "$response" | grep -q "\"$key\""; then
    print_success "System setting updated."
    return 0
  else
    # If it fails (likely 403 if not admin, or 500), we warn but continue
    print_warning "Failed to update system setting. Response: $response" 
    print_warning "If chat fails, please set '$key' in the Web UI manually."
    return 1
  fi
}

get_ollama_models() {
  local base_url="${1:-http://localhost:11434}"
  local response=$(curl -s "$base_url/api/tags" 2>/dev/null)
  if [[ -z "$response" ]]; then
    return 1
  fi
  
  # Parse models 
  echo "$response" | python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    for model in data.get('models', []):
        print(model['name'])
except:
    pass
" "$response" 2>/dev/null
}

configure_workspace() {
  echo ""
  print_info "Checking Chat Configuration..."
  
  # Check current config
  local ws_info=$(api_request "GET" "/v1/workspace/$CURRENT_WORKSPACE")
  # Extract safely
  local current_provider=$(json_extract "$ws_info" 'import sys, json; print(json.loads(sys.argv[1]).get("workspace", [{}])[0].get("chatProvider") or "unknown")')
  
  print_info "Current Chat Provider: $current_provider"
  
  echo "Would you like to configure/change the LLM Provider? (y/n)"
  read -r prompt_config
  
  if [[ "$prompt_config" != "y" ]]; then
    return 0
  fi
  
  echo ""
  echo "Available Providers:"
  echo "1. Ollama (Recommended)"
  echo "2. OpenAI"
  echo "3. Gemini"
  echo "4. Skip"
  
  echo -n "Select Provider [1-4]: "
  read -r prov_choice
  
  local provider=""
  local model=""
  
  case "$prov_choice" in
    1)
      provider="ollama"
      
      # 1. Ask for Ollama Base URL
      echo -n "Ollama Base URL [http://localhost:11434]: "
      read -r ollama_url
      if [[ -z "$ollama_url" ]]; then
        ollama_url="http://localhost:11434"
      fi
      
      # 2. Update System Config for Ollama Base Path
      # Key: OllamaLLMBasePath (from updateENV.js)
      update_system_env "OllamaLLMBasePath" "$ollama_url"
      update_system_env "LLMProvider" "ollama"
      
      print_info "Fetching Ollama models from $ollama_url..."
      local ollama_models=$(get_ollama_models "$ollama_url")
      
      if [[ -z "$ollama_models" ]]; then
        print_warning "Could not fetch Ollama models. Is Ollama running at $ollama_url?"
        echo -n "Enter Model Name manually: "
        read -r model
      else
        echo ""
        echo "Available Ollama Models:"
        local i=1
        typeset -A model_map
        while read -r m_name; do
           echo "  $i. $m_name"
           model_map[$i]="$m_name"
           ((i++))
        done <<< "$ollama_models"
        
        echo -n "Select Model [1-$((i-1))]: "
        read -r m_choice
        if [[ -n "${model_map[$m_choice]:-}" ]]; then
          model="${model_map[$m_choice]}"
        else
          print_error "Invalid model selection"
          return 1
        fi
      fi
      ;;
    2)
      provider="openai"
      echo -n "Enter OpenAI Model (e.g. gpt-3.5-turbo): "
      read -r model
      
      echo -n "Enter OpenAI API Key (leave empty if already set in System): "
      read -rs openai_key
      echo ""
      
      if [[ -n "$openai_key" ]]; then
         update_system_env "OpenAiKey" "$openai_key"
         update_system_env "LLMProvider" "openai"
      fi
      ;;
    3)
      provider="gemini"
      echo -n "Enter Gemini Model (e.g. gemini-pro): "
      read -r model
      if [[ -z "$model" ]]; then model="gemini-pro"; fi
      
      echo -n "Enter Gemini API Key: "
      read -rs gemini_key
      echo ""
      
      if [[ -n "$gemini_key" ]]; then
         update_system_env "GeminiApiKey" "$gemini_key"
         update_system_env "LLMProvider" "gemini"
      fi
      ;;
    *)
      return 0
      ;;
  esac
  
  if [[ -n "$provider" && -n "$model" ]]; then
     print_info "Updating workspace configuration..."
     print_info "Process: Setting ChatProvider=$provider, Model=$model, SimilarityThreshold=0.25, TopN=4"
     
     # Use python to safely construct JSON with RAG settings
     local update_data=$(python3 -c "
import json
print(json.dumps({
  'chatProvider': '$provider', 
  'chatModel': '$model', 
  'similarityThreshold': 0.25, 
  'topN': 4
}))")
     
     local update_response=$(api_request "POST" "/v1/workspace/$CURRENT_WORKSPACE/update" "$update_data" "true")
     
     if echo "$update_response" | grep -q '"success":true\|"workspace"'; then
       print_success "Workspace updated to use $provider / $model"
     else
       print_error "Failed to update workspace"
       echo "$update_response"
     fi
  fi
}

list_workspaces() {
  print_info "Fetching workspaces..."
  local response=$(api_request "GET" "/v1/workspaces" "" "true")
  
  if echo "$response" | grep -q '"workspaces"'; then
    python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    workspaces = data.get('workspaces', [])
    if workspaces:
        print(f'\n{len(workspaces)} workspace(s) found:\n')
        for i, ws in enumerate(workspaces, 1):
            print(f'{i}. {ws[\"name\"]} (slug: {ws[\"slug\"]})')
    else:
        print('No workspaces found.')
except:
    pass" "$response" 2>/dev/null
  else
    echo "Error fetching workspaces: $response"
  fi
}

delete_workspace() {
  # List first
  local workspaces_response=$(api_request "GET" "/v1/workspaces" "" "true")
  local workspace_list=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    workspaces = data.get('workspaces', [])
    for ws in workspaces:
        print(f\"{ws['slug']}|{ws['name']}\")
except:
    pass
" "$workspaces_response" 2>/dev/null)

  if [[ -z "$workspace_list" ]]; then
    print_warning "No workspaces to delete."
    return 0
  fi
  
  echo ""
  echo "Select workspace to DELETE:"
  local count=1
  typeset -A delete_map
  while IFS='|' read -r slug name; do
     echo "  $count. $name (slug: $slug)"
     delete_map[$count]="$slug"
     ((count++))
  done <<< "$workspace_list"
  echo "  $count. Cancel"
  
  echo -n "Choice [1-$count]: "
  read -r del_choice
  
  if [[ "$del_choice" == "$count" ]]; then
     return 0
  fi
  
  local target_slug="${delete_map[$del_choice]:-}"
  if [[ -z "$target_slug" ]]; then
     print_error "Invalid selection"
     return 1
  fi
  
  echo -n "Are you SURE you want to delete workspace '$target_slug'? (y/N): "
  read -r confirm
  if [[ "${confirm,,}" != "y" ]]; then
     print_info "Deletion cancelled."
     return 0
  fi
  
  print_info "Deleting workspace $target_slug..."
  # DELETE /v1/workspace/:slug
  local response=$(api_request "DELETE" "/v1/workspace/$target_slug" "" "true")
  
  if echo "$response" | grep -q '"success":true'; then
     print_success "Workspace deleted."
     if [[ "$CURRENT_WORKSPACE" == "$target_slug" ]]; then
        CURRENT_WORKSPACE=""
     fi
  else
     print_error "Failed to delete workspace."
     echo "$response"
  fi
}

manage_workspaces_menu() {
  while true; do
    echo ""
    print_info "Workspace Management"
    if [[ -n "$CURRENT_WORKSPACE" ]]; then
        echo "Current: $CURRENT_WORKSPACE"
    fi
    echo "1. Select/Switch Workspace"
    echo "2. Create New Workspace"
    echo "3. Delete Workspace"
    echo "4. Back to Main Menu"
    echo -n "Choice: "
    read -r ws_choice
    
    case "$ws_choice" in
      1) select_workspace ;;
      2) create_workspace ;;
      3) delete_workspace ;;
      4) break ;;
      *) ;;
    esac
  done
}
select_workspace() {
  local workspaces_response=$(api_request "GET" "/v1/workspaces" "" "true")
  
  # Parse workspaces - pass JSON as argument to avoid stdin control character issues
  local workspace_list=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    workspaces = data.get('workspaces', [])
    for ws in workspaces:
        print(f\"{ws['slug']}|{ws['name']}\")
except Exception as e:
    pass
" "$workspaces_response" 2>/dev/null)
  
  if [[ -z "$workspace_list" ]]; then
    print_error "Failed to fetch workspaces"
    return 1
  fi
  
  echo ""
  echo "Available workspaces:"
  local count=1
  typeset -A workspace_map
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
    configure_workspace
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
    CURRENT_WORKSPACE=$(python3 -c "
import sys, json
data = json.loads(sys.argv[1])
print(data['workspace']['slug'])
" "$response" 2>/dev/null || echo "")
    
    if [[ -n "$CURRENT_WORKSPACE" ]]; then
      print_success "Workspace created: $CURRENT_WORKSPACE"
      configure_workspace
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
  
  if [[ "${(L)ext}" == "zip" ]]; then
    print_warning "Skipping ZIP file: $filename"
    return 0
  fi
  
  print_info "Uploading and Embedding: $filename"
  
  # Step 1: Upload the document (auto-embeds via addToWorkspaces)
  local upload_response=$(api_upload "$file_path" "$CURRENT_WORKSPACE")
  
  # Check for success
  if echo "$upload_response" | grep -q '"success":true'; then
     print_success "Uploaded: $filename"
     return 0
  else
     print_error "Failed to upload: $filename"
     echo "$upload_response"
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
  echo -n "Enter file path, directory, or wildcard (e.g. *.pdf): "
  read -r doc_input
  
  if [[ -z "$doc_input" ]]; then
    print_error "Path cannot be empty"
    return 1
  fi
  
  # Eval to expand wildcards and variables
  # Result might be multiple paths separated by spaces
  local expanded_paths=$(eval echo "$doc_input")
  
  # Loop through items
  # Using array creation from string
  local -a paths
  paths=($=expanded_paths)
  
  local item_count=0
  for doc_path in "${paths[@]}"; do
      # Path Fix: Handle missing leading slash or relative path
      if [[ ! -e "$doc_path" ]]; then
         # Try prepending /
         if [[ -e "/$doc_path" ]]; then
             print_warning "Path '$doc_path' not found. Found at '/$doc_path'. Using absolute path."
             doc_path="/$doc_path"
         # Try relative to HOME
         elif [[ -e "$HOME/$doc_path" ]]; then
             print_warning "Path found in home: $HOME/$doc_path"
             doc_path="$HOME/$doc_path"
         fi
      fi
      
      if [[ -f "$doc_path" ]]; then
        upload_file "$doc_path"
        ((item_count++))
      elif [[ -d "$doc_path" ]]; then
        upload_directory "$doc_path"
        ((item_count++))
      else
        print_error "Path not found: $doc_path"
      fi
  done
  
  if [[ $item_count -eq 0 ]]; then
     print_error "No valid files found for input: $doc_input"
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
      python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    text = data.get('textResponse')
    if text is None:
        text = data.get('error', 'No response')
    print(text)
except:
    print(sys.argv[1])" "$response" 2>/dev/null || echo "$response"
      ;;
    json)
      echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
      ;;
    formatted)
      echo ""
      echo -e "${CYAN}Response:${NC}"
      local formatted_text=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    text = data.get('textResponse')
    if text is None:
        text = data.get('error', 'No response')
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
    print(sys.argv[1])" "$response" 2>/dev/null)
      echo "$formatted_text"
      ;;
    both)
      echo ""
      echo -e "${CYAN}--- Plain Text ---${NC}"
      local plain_text=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    text = data.get('textResponse')
    if text is None:
        text = data.get('error', 'No response')
    print(text)
except:
    print(sys.argv[1])" "$response" 2>/dev/null || echo "$response")
      echo "$plain_text"
      echo ""
      echo -e "${CYAN}--- JSON ---${NC}"
      echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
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

configure_output_format() {
  echo ""
  print_info "Current Output Format: $OUTPUT_FORMAT"
  echo "Select new format:"
  echo "1. Plain Text (Just the answer)"
  echo "2. JSON (Raw API response)"
  echo "3. Formatted (Answer + Sources)"
  echo "4. Both (Plain Text + JSON)"
  echo -n "Choice [1-4]: "
  read -r fmt_choice
  
  case "$fmt_choice" in
    1) OUTPUT_FORMAT="plain" ;;
    2) OUTPUT_FORMAT="json" ;;
    3) OUTPUT_FORMAT="formatted" ;;
    4) OUTPUT_FORMAT="both" ;;
    *) print_error "Invalid choice" ; return ;;
  esac
  print_success "Output format set to: $OUTPUT_FORMAT"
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
# Admin Functions
###############################################################################

create_user_interactive() {
  echo ""
  print_info "Create New User"
  echo -n "Username: "
  read -r username
  echo -n "Password: "
  read -rs password
  echo ""
  
  echo "Select Role:"
  echo "1. default (Regular User)"
  echo "2. manager (Can manage workspaces)"
  echo "3. admin (Full Access)"
  echo -n "Choice [1-3]: "
  read -r role_choice
  
  local role="default"
  case "$role_choice" in
    2) role="manager" ;;
    3) role="admin" ;;
  esac
  
  # Construct payload
  local payload=$(python3 -c "import json; print(json.dumps({'username': '$username', 'password': '$password', 'role': '$role'}))")
  
  print_info "Creating user..."
  local response=$(api_request "POST" "/admin/users/new" "$payload" "true")
  
  if echo "$response" | grep -q '"user"'; then
    print_success "User '$username' created successfully with role '$role'."
  else
    print_error "Failed to create user."
    echo "$response"
  fi
}

list_users() {
  print_info "Fetching system users..."
  local response=$(api_request "GET" "/admin/users" "" "true")
  
  # Check if response is valid JSON array of users
  if echo "$response" | grep -q '"users"'; then
    echo ""
    echo "System Users:"
    python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    for u in data.get('users', []):
        print(f\"  [{u['id']}] {u['username']} ({u['role']})\")
except:
    pass" "$response" 2>/dev/null
  else
    print_error "Failed to fetch users. Are you an Admin?"
  fi
}

###############################################################################
# Document Management
###############################################################################

list_workspace_documents() {
  local ws_info=$(api_request "GET" "/v1/workspace/$CURRENT_WORKSPACE" "" "true")
  
  if echo "$ws_info" | grep -q '"workspace"'; then
      echo ""
      print_info "Documents in $CURRENT_WORKSPACE:"
      python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    ws_data = data.get('workspace')
    if isinstance(ws_data, list):
        ws = ws_data[0] if ws_data else {}
    else:
        ws = ws_data or {}
        
    docs = ws.get('documents') or []
    if not docs:
        print('No documents found.')
    else:
        for i, doc in enumerate(docs, 1):
            print(f\"  {i}. {doc.get('docpath', doc.get('name', 'Unknown'))} (Tokens: {doc.get('token_count_estimate', 0)}) \")
except Exception as e:
    print(f'Error parsing documents: {e}')
" "$ws_info" 2>/dev/null
  else
      print_error "Failed to fetch workspace info."
      echo "Debug Response: $ws_info"
  fi
}

remove_workspace_document() {
  local ws_info=$(api_request "GET" "/v1/workspace/$CURRENT_WORKSPACE" "" "true")
  local doc_list=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    ws_data = data.get('workspace')
    if isinstance(ws_data, list):
        ws = ws_data[0] if ws_data else {}
    else:
        ws = ws_data or {}
        
    docs = ws.get('documents') or []
    for doc in docs:
        print(doc.get('docpath'))
except:
    pass
" "$ws_info" 2>/dev/null)

  if [[ -z "$doc_list" ]]; then
    print_warning "No documents to remove."
    return 0
  fi
  
  echo ""
  echo "Select document to remove:"
  local count=1
  typeset -A doc_map
  while read -r dpath; do
     echo "  $count. $dpath"
     doc_map[$count]="$dpath"
     ((count++))
  done <<< "$doc_list"
  echo "  $count. Cancel"
  
  echo -n "Choice [1-$count]: "
  read -r selection
  
  if [[ "$selection" == "$count" ]]; then
     return 0
  fi
  
  local target_doc="${doc_map[$selection]:-}"
  
  if [[ -z "$target_doc" ]]; then
     print_error "Invalid selection."
     return 1
  fi
  
  print_info "Removing $target_doc..."
  # Construct payload to delete document
  local payload=$(python3 -c "import json; print(json.dumps({'adds': [], 'deletes': ['$target_doc']}))")
  local response=$(api_request "POST" "/v1/workspace/$CURRENT_WORKSPACE/update-embeddings" "$payload" "true")
  
  if echo "$response" | grep -q '"success":true\|"workspace"'; then
     print_success "Document removed successfully."
  else
     print_error "Failed to remove document."
     echo "$response"
  fi
}

manage_documents_menu() {
   if [[ -z "$CURRENT_WORKSPACE" ]]; then
      print_error "Please select a workspace first."
      return 1
   fi
   
   while true; do
     echo ""
     print_info "Manage Documents ($CURRENT_WORKSPACE):"
     echo "1. List Documents"
     echo "2. Upload New Document"
     echo "3. Remove Document"
     echo "4. Back to Main Menu"
     echo -n "Choice: "
     read -r doc_choice
     
     case "$doc_choice" in
       1) list_workspace_documents ;;
       2) upload_documents ;;
       3) remove_workspace_document ;;
       4) break ;;
       *) ;;
     esac
   done
}

###############################################################################
# Main Functions
###############################################################################



main() {
  # Print header
  echo -e "${BLUE}"
  echo "╔════════════════════════════════════════════════════════════╗"
  echo "║              Omniquery CLI Interface                       ║"
  echo "╚════════════════════════════════════════════════════════════╝"
  echo -e "${NC}"
  
  # 1. Check Multi-User Mode
  print_info "Checking System Status..."
  if ! check_multi_user_mode; then
    print_warning "Multi-User Mode is NOT enabled."
    print_info "This is typical for a first-time setup or single-user instance."
    echo "Would you like to enable Multi-User Mode (Create Admin)? (y/n/skip)"
    read -r enable_mu
    if [[ "${enable_mu,,}" == "y" ]]; then
       enable_multi_user_mode
    else
       print_info "Proceeding in single-user context (Admin API Key required for some actions)."
    fi
  fi
  
  # 2. Authentication Flow
  local authenticated="false"
  
  # Try loading session first
  if load_session; then
    local current_role=$(get_current_user_role)
    print_info "Auto-authenticated as Role: $current_role"
    echo -n "Continue? (Y/n): "
    read -r continue_choice
    if [[ "${continue_choice,,}" == "n" ]]; then
      authenticated="false"
      rm -f "$SESSION_FILE"
      echo ""
    else
      authenticated="true"
    fi
  fi
  
  while [[ "$authenticated" != "true" ]]; do
    echo ""
    echo "Authentication Method:"
    echo "1. Login (Username/Password)"
    echo "2. Use API Key (Admin/Single Tenant)"
    echo "3. Exit"
    echo -n "Choice: "
    read -r auth_choice
    
    case "$auth_choice" in
      1)
        if interactive_login; then
          authenticated="true"
        fi
        ;;
      2)
        print_info "Using Hardcoded API Key..."
        # Validate Key
        local check=$(curl -s -H "Authorization: Bearer $API_KEY" "$API_BASE/v1/auth" 2>/dev/null)
        if echo "$check" | grep -q '"authenticated":true'; then
           print_success "API Key Valid."
           # Touch session file to allow api_request to work (it usually sends cookie or key)
           touch "$SESSION_FILE"
           authenticated="true"
           AUTH_METHOD="apikey"
        else
           print_error "API Key Invalid or Server Unreachable."
        fi
        ;;
      3)
        exit 0
        ;;
      *)
        print_error "Invalid choice"
        ;;
    esac
  done
  
  # 3. Get User Role
  local role=$(get_current_user_role)
  print_info "Logged in as Role: $role"

  # 4. Select Workspace (if not pre-selected)
  if [[ -n "${PRE_SELECT_WORKSPACE:-}" ]]; then
    CURRENT_WORKSPACE="$PRE_SELECT_WORKSPACE"
    print_success "Using workspace: $CURRENT_WORKSPACE"
  else
    if ! select_workspace; then
      exit 1
    fi
  fi
  
  # 5. Main Interaction Loop
  while true; do
    echo ""
    echo "----------------------------------------"
    if [[ -n "$CURRENT_WORKSPACE" ]]; then
        echo -e "Current Workspace: ${GREEN}$CURRENT_WORKSPACE${NC}"
    fi
    echo "----------------------------------------"
    echo "Main Menu:"
    
    # Context Stats
    if [[ -n "$CURRENT_WORKSPACE" ]]; then
        local token_count=$(python3 -c "
import sys, json
try:
    data = json.loads(sys.argv[1])
    ws_data = data.get('workspace')
    if isinstance(ws_data, list):
        ws = ws_data[0] if ws_data else {}
    else:
        ws = ws_data or {}
        
    docs = ws.get('documents') or []
    total = sum(d.get('token_count_estimate', 0) for d in docs)
    print(total)
except:
    print('0')
" "$(api_request 'GET' "/v1/workspace/$CURRENT_WORKSPACE" "" "true")" 2>/dev/null)
        echo -e "${YELLOW}Context Usage (Docs): ${token_count} tokens${NC}"
    fi

    echo "1. Chat"
    echo "2. Workspace Management (Select/Create/Delete)"
    echo "3. Manage Documents (Upload/List/Remove)"
    echo "4. Configure Output (Current: $OUTPUT_FORMAT)"
    
    if [[ "$role" == "admin" || "$role" == "manager" ]]; then
       echo "5. Admin Tools (Create/List Users)"
       echo "6. Exit"
    else
       echo "5. Exit"
    fi
    
    echo -n "Choice: "
    read -r main_choice
    
    case "$main_choice" in
      1)
        echo ""
        print_info "Enter your question (or type /quit to go back):"
        read -r initial_prompt
        if [[ "$initial_prompt" == "/quit" ]]; then continue; fi
        
        if [[ -n "$initial_prompt" ]]; then
           send_chat "$initial_prompt"
        fi
        
        # Chat Loop
        while true; do
           echo -n -e "${GREEN}You: ${NC}"
           read -r user_input
           
           if [[ -z "$user_input" ]]; then continue; fi
           
           if [[ "$user_input" == "/quit" || "$user_input" == "/exit" ]]; then
              break
           elif [[ "$user_input" =~ ^/ ]]; then
              local cmd="${user_input%% *}"
              local args="${user_input#* }"
              [[ "$args" == "$user_input" ]] && args=""
              process_command "$cmd" "$args"
           else
              send_chat "$user_input"
              echo ""
           fi
        done
        ;;
      2)
        manage_workspaces_menu
        ;;
      3)
        manage_documents_menu
        ;;
      4)
        configure_output_format
        ;;
      5)
        if [[ "$role" == "admin" || "$role" == "manager" ]]; then
            while true; do
               echo ""
               print_info "Admin Tools"
               echo "1. List Users"
               echo "2. Create New User"
               echo "3. Back"
               echo -n "Choice: "
               read -r admin_choice
               case "$admin_choice" in
                 1) list_users ;;
                 2) create_user_interactive ;;
                 3) break ;;
                 *) ;;
               esac
            done
        else
            print_info "Exiting."
            exit 0
        fi
        ;;
      6)
        if [[ "$role" == "admin" || "$role" == "manager" ]]; then
            print_info "Exiting."
            exit 0
        fi
        ;;
    esac
  done
}

# Run main function
main
