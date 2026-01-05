# Omniquery CLI Interface

A powerful command-line interface for interacting with your Omniquery instance.

## Features

### Authentication
- ✅ API key authentication (single-user mode)
- ✅ Username/password login (multi-user mode)
- ✅ Session management with automatic persistence
- ✅ Auto-validates session on startup
- ✅ Re-authenticates if session expires

### Workspace Management
- ✅ Lists all existing workspaces
- ✅ Select workspace from list
- ✅ Create new workspaces
- ✅ Switch workspaces mid-session (via `/workspace` command)

### Document Upload
- ✅ Upload single files or entire directories
- ✅ Recursive directory processing
- ✅ Automatically excludes ZIP files
- ✅ Supports PDF, DOCX, TXT, and other formats
- ✅ Auto-embeds documents into selected workspace

### Interactive Chat
- ✅ Initial summarization prompt
- ✅ Interactive chat loop (ask multiple questions)
- ✅ Three output formats:
  - `plain` - Simple text output
  - `json` - JSON format with metadata
  - `formatted` - Color-coded with sources (default)

### Session Management
- ✅ Session persists until script is stopped
- ✅ Switch workspaces without re-authenticating
- ✅ Upload more documents mid-session

## Usage

### Basic Usage

```bash
./work.sh
```

### With Options

```bash
# Pre-fill username
./work.sh --username admin

# Pre-select workspace
./work.sh --workspace soc-analyst

# Custom API base URL
./work.sh --api-base http://localhost:3001/api
```

## Available Commands (During Chat)

| Command | Description |
|---------|-------------|
| `/format <plain\|json\|formatted>` | Change output format |
| `/workspace` | Switch to different workspace |
| `/upload` | Upload more documents |
| `/quit` or `/exit` | Exit chat (keeps session) |
| `/help` | Show available commands |

## Configuration

The script automatically configures:
- **API Key**: `GQ028PR-V3QMFQC-K871JPN-H66G6EQ`
- **API Base**: `http://localhost:3001/api`
- **Session File**: `~/.omniquery-session`
- **Default Output Format**: `formatted`

## Workflow

1. **Authentication** - Automatically uses API key or prompts for login
2. **Select Workspace** - Choose from existing or create new
3. **Upload Documents** (optional) - Upload files/directories to workspace
4. **Chat** - Interactive Q&A with your documents

## Examples

### Example 1: Quick Start

```bash
./work.sh
# Select workspace #1 (SOC Analyst)
# Skip document upload (n)
# Ask: "Summarize the security alerts"
```

### Example 2: Upload and Chat

```bash
./work.sh --workspace soc
# Upload documents (y)
# Enter path: ~/Documents/reports
# Ask: "What are the critical findings?"
```

### Example 3: Switch Format Mid-Session

```
You: What are the main threats?
# ... response ...
You: /format json
You: What are the main threats?
# ... JSON response ...
```

## Troubleshooting

### Error: "Failed to fetch workspaces"

**Solution**: Make sure Omniquery is running on `http://localhost:3001`

```bash
# Check if server is running
curl -s http://localhost:3001/api/v1/auth
```

### Error: "declare: -A: invalid option"

**Solution**: This script requires Zsh (default on macOS). If you see this error:

```bash
# Run with zsh explicitly
zsh ./work.sh

# Or make sure the script is executable
chmod +x ./work.sh
```

### Error: "Authentication failed"

**Solution**: 
1. Verify API key is correct
2. Check if instance is in single-user or multi-user mode
3. For multi-user mode, ensure you have valid credentials

## API Endpoints Used

The script uses the following Omniquery API v1 endpoints:

- `GET /v1/auth` - Authentication check
- `GET /v1/workspaces` - List workspaces
- `POST /v1/workspace/new` - Create workspace
- `POST /v1/document/upload` - Upload documents
- `POST /v1/workspace/{slug}/update-embeddings` - Embed documents
- `POST /v1/workspace/{slug}/chat` - Send chat messages

## Requirements

- macOS or Linux with Zsh
- Python 3 (for JSON parsing)
- curl (for API requests)
- Running Omniquery instance

## License

Same as Omniquery project
