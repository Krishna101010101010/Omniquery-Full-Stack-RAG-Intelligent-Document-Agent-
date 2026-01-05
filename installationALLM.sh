#!/usr/bin/env bash

###############################################################################
# Omniquery + Ollama Complete Setup Script
#
# This script performs a complete installation and setup of Omniquery with
# Ollama integration on macOS or Ubuntu/Linux systems, including:
#   - System updates and prerequisites
#   - Node.js installation (if not present)
#   - npm installation and configuration
#   - Ollama installation and setup
#   - Ollama sign-in and cloud model setup
#   - Project cloning/setup
#   - Environment configuration
#   - Dependency installation
#   - Database setup (Prisma)
#   - Service startup
#
# USAGE:
#   chmod +x installationALLM.sh
#   ./installationALLM.sh
#
# REQUIREMENTS:
#   - macOS 10.15+ or Ubuntu 18.04+ (tested on 20.04, 22.04, 24.04)
#   - Internet connection
#   - sudo privileges (for system packages on Linux)
#   - Homebrew (will be installed on macOS if missing)
#   - Ollama account credentials (for cloud models)
###############################################################################

set -euo pipefail

# ---------------------------- Configuration ---------------------------------
PROJECT_DIR="${HOME}/omniquery-master"
REPO_URL="https://github.com/Mintplex-Labs/omniquery.git"
NODE_VERSION="18"  # Node.js major version to install
LOG_FILE="${HOME}/allm-setup.log"
OLLAMA_BASE_PATH="http://localhost:11434"
OLLAMA_MODEL="gpt-oss:120b-cloud"

# Detect OS
OS_TYPE=""
if [[ "$(uname)" == "Darwin" ]]; then
    OS_TYPE="macos"
elif [[ "$(uname)" == "Linux" ]]; then
    OS_TYPE="linux"
else
    OS_TYPE="unknown"
fi

# ---------------------------- Color Output ----------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

info()  { echo -e "${BLUE}[INFO]${NC}  $*" | tee -a "$LOG_FILE"; }
success(){ echo -e "${GREEN}[OK]${NC}    $*" | tee -a "$LOG_FILE"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*" | tee -a "$LOG_FILE"; }
error() { echo -e "${RED}[ERROR]${NC} $*" | tee -a "$LOG_FILE"; }
step()  { echo -e "${CYAN}[STEP]${NC}  $*" | tee -a "$LOG_FILE"; }

# ---------------------------- Logging Setup ---------------------------------
echo "=== Omniquery + Ollama Setup Log - $(date) ===" > "$LOG_FILE"
info "Starting Omniquery + Ollama installation script..."

# ---------------------------- Functions -------------------------------------

check_sudo() {
    if ! sudo -n true 2>/dev/null; then
        info "This script requires sudo privileges for system package installation."
        info "You may be prompted for your password."
    fi
}

detect_os() {
    step "Detecting operating system..."
    
    if [[ "$OS_TYPE" == "macos" ]]; then
        MACOS_VERSION=$(sw_vers -productVersion 2>/dev/null || echo "unknown")
        success "Detected macOS: $MACOS_VERSION"
        return 0
    elif [[ "$OS_TYPE" == "linux" ]]; then
        if [[ -f /etc/os-release ]]; then
            . /etc/os-release
            success "Detected Linux: ${PRETTY_NAME:-${ID:-unknown}}"
        else
            warn "Cannot detect Linux distribution. Assuming Ubuntu-like system."
        fi
        return 0
    else
        error "Unsupported operating system: $(uname)"
        error "This script supports macOS and Ubuntu/Linux only."
        exit 1
    fi
}

check_homebrew() {
    if command -v brew >/dev/null 2>&1; then
        success "Homebrew is installed: $(brew --version | head -1)"
        return 0
    else
        warn "Homebrew is not installed. Will install Homebrew."
        return 1
    fi
}

install_homebrew() {
    step "Installing Homebrew..."
    info "This will install Homebrew package manager for macOS."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || {
        error "Failed to install Homebrew. Please install manually from https://brew.sh"
        exit 1
    }
    
    # Add Homebrew to PATH for Apple Silicon Macs
    if [[ -f /opt/homebrew/bin/brew ]]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -f /usr/local/bin/brew ]]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
    
    success "Homebrew installed successfully"
}

install_system_dependencies() {
    step "Installing system dependencies..."
    
    if [[ "$OS_TYPE" == "macos" ]]; then
        # Ensure Homebrew is installed
        if ! check_homebrew; then
            install_homebrew
        fi
        
        # Install dependencies via Homebrew
        info "Installing dependencies via Homebrew..."
        brew install curl git python3 || {
            warn "Some packages may already be installed. Continuing..."
        }
        success "System dependencies installed (macOS)"
        
    elif [[ "$OS_TYPE" == "linux" ]]; then
        # Install dependencies via apt-get (Ubuntu/Debian)
        sudo apt-get update -qq
        sudo apt-get install -y \
            curl \
            git \
            build-essential \
            python3 \
            ca-certificates \
            gnupg \
            lsb-release \
            lsof \
            > /dev/null 2>&1
        
        success "System dependencies installed (Linux)"
    else
        error "Cannot install system dependencies for unknown OS"
        exit 1
    fi
}

check_nodejs() {
    step "Checking Node.js installation..."
    
    if command -v node >/dev/null 2>&1; then
        INSTALLED_NODE_VERSION=$(node --version | sed 's/^v//' | cut -d'.' -f1)
        INSTALLED_NODE_FULL=$(node --version)
        
        if (( INSTALLED_NODE_VERSION >= 18 )); then
            success "Node.js is installed: $INSTALLED_NODE_FULL (version $INSTALLED_NODE_VERSION)"
            return 0
        else
            warn "Node.js version $INSTALLED_NODE_FULL is too old (need >= 18)"
            warn "Will install Node.js $NODE_VERSION"
            return 1
        fi
    else
        warn "Node.js is not installed. Will install Node.js $NODE_VERSION"
        return 1
    fi
}

install_nodejs() {
    step "Installing Node.js $NODE_VERSION..."

    if [[ "$OS_TYPE" == "macos" ]]; then
        # Use Homebrew to install Node.js on macOS
        if ! check_homebrew; then
            install_homebrew
        fi
        
        info "Installing Node.js via Homebrew..."
        brew install node@${NODE_VERSION} || {
            # Try installing latest node if specific version fails
            brew install node || {
                error "Failed to install Node.js via Homebrew"
                exit 1
            }
        }
        
        # Link node if needed
        brew link node@${NODE_VERSION} 2>/dev/null || brew link node 2>/dev/null || true
        
        success "Node.js installed via Homebrew: $(node --version)"
        
    elif [[ "$OS_TYPE" == "linux" ]]; then
        # Detect architecture (support x86_64 and arm64 explicitly)
        ARCH="$(uname -m)"
        case "$ARCH" in
            x86_64|amd64)
                NODE_DIST_ARCH="x64"
                ;;
            aarch64|arm64)
                NODE_DIST_ARCH="arm64"
                ;;
            *)
                error "Unsupported CPU architecture: $ARCH"
                error "This installer currently supports x86_64 and arm64 only."
                exit 1
                ;;
        esac

        # Download official Node.js 18.x binary from nodejs.org
        BASE_URL="https://nodejs.org/dist/latest-v${NODE_VERSION}.x"
        TMP_DIR="$(mktemp -d)"

        info "Fetching latest Node.js v${NODE_VERSION}.x build information..."
        if ! curl -fsSL "$BASE_URL/SHASUMS256.txt" -o "$TMP_DIR/SHASUMS256.txt"; then
            error "Failed to download Node.js checksum file from $BASE_URL"
            exit 1
        fi

        NODE_TARBALL="$(grep "linux-${NODE_DIST_ARCH}.tar.xz" "$TMP_DIR/SHASUMS256.txt" | awk '{print $2}' || true)"
        if [[ -z "$NODE_TARBALL" ]]; then
            error "Could not determine Node.js tarball name for linux-${NODE_DIST_ARCH}"
            exit 1
        fi

        info "Downloading Node.js from $BASE_URL/$NODE_TARBALL"
        if ! curl -fsSL "$BASE_URL/$NODE_TARBALL" -o "$TMP_DIR/$NODE_TARBALL"; then
            error "Failed to download Node.js tarball: $BASE_URL/$NODE_TARBALL"
            exit 1
        fi

        # Extract to /usr/local/lib/nodejs (standard location)
        sudo mkdir -p /usr/local/lib/nodejs
        sudo tar -xJf "$TMP_DIR/$NODE_TARBALL" -C /usr/local/lib/nodejs

        # Determine extracted directory name (e.g. node-v18.x.x-linux-x64)
        NODE_DIR_NAME="$(tar -tf "$TMP_DIR/$NODE_TARBALL" | head -1 | cut -f1 -d"/")"
        NODE_INSTALL_DIR="/usr/local/lib/nodejs/$NODE_DIR_NAME"

        # Create/update symlinks
        sudo ln -sf "$NODE_INSTALL_DIR/bin/node" /usr/local/bin/node
        sudo ln -sf "$NODE_INSTALL_DIR/bin/npm"  /usr/local/bin/npm
        sudo ln -sf "$NODE_INSTALL_DIR/bin/npx"  /usr/local/bin/npx

        # Clean up
        rm -rf "$TMP_DIR"

        # Verify installation
        if command -v node >/dev/null 2>&1; then
            INSTALLED_VERSION=$(node --version)
            success "Node.js installed from nodejs.org: $INSTALLED_VERSION ($ARCH)"
        else
            error "Node.js installation failed! 'node' is not on PATH."
            exit 1
        fi
    else
        error "Cannot install Node.js for unknown OS"
        exit 1
    fi
}

check_npm() {
    step "Checking npm installation..."
    
    if command -v npm >/dev/null 2>&1; then
        NPM_VERSION=$(npm --version)
        success "npm is installed: v$NPM_VERSION"
        return 0
    else
        warn "npm is not installed. Installing..."
        return 1
    fi
}

install_npm() {
    # npm usually comes with Node.js
    if [[ "$OS_TYPE" == "linux" ]]; then
        sudo apt-get install -y npm > /dev/null 2>&1
    elif [[ "$OS_TYPE" == "macos" ]]; then
        # npm comes with Node.js from Homebrew
        if ! command -v npm >/dev/null 2>&1; then
            error "npm should be installed with Node.js. Please check your Node.js installation."
            exit 1
        fi
    fi
    success "npm installed: v$(npm --version)"
}

check_ollama() {
    step "Checking Ollama installation..."
    
    if command -v ollama >/dev/null 2>&1; then
        OLLAMA_VERSION=$(ollama --version 2>/dev/null || echo "installed")
        success "Ollama is already installed: $OLLAMA_VERSION"
        return 0
    else
        warn "Ollama is not installed. Will install Ollama."
        return 1
    fi
}

install_ollama() {
    step "Installing Ollama..."
    
    info "Downloading and installing Ollama from official installer..."
    if curl -fsSL https://ollama.com/install.sh | sh; then
        success "Ollama installed successfully"
    else
        error "Failed to install Ollama. Please install manually from https://ollama.com"
        exit 1
    fi
    
    # Verify installation
    if command -v ollama >/dev/null 2>&1; then
        success "Ollama verified: $(ollama --version 2>/dev/null || echo 'installed')"
    else
        error "Ollama installation verification failed!"
        exit 1
    fi
}

start_ollama_service() {
    step "Starting Ollama service..."
    
    # Check if Ollama service is already running
    if curl -s http://localhost:11434/api/tags >/dev/null 2>&1; then
        success "Ollama service is already running"
        return 0
    fi
    
    if pgrep -x ollama >/dev/null 2>&1; then
        success "Ollama process is running"
        return 0
    fi
    
    if [[ "$OS_TYPE" == "linux" ]]; then
        # Try to start Ollama service via systemd on Linux
        if systemctl is-enabled ollama >/dev/null 2>&1; then
            info "Starting Ollama via systemd..."
            sudo systemctl start ollama || {
                warn "Failed to start Ollama via systemd, trying direct start..."
                ollama serve > /dev/null 2>&1 &
                sleep 3
            }
        else
            # Start Ollama directly if systemd service doesn't exist
            info "Starting Ollama service directly..."
            ollama serve > /dev/null 2>&1 &
            sleep 3
        fi
    elif [[ "$OS_TYPE" == "macos" ]]; then
        # On macOS, Ollama runs as a background service
        info "Starting Ollama service (macOS)..."
        ollama serve > /dev/null 2>&1 &
        sleep 3
    fi
    
    # Verify Ollama is running
    local max_attempts=10
    local attempt=0
    while [ $attempt -lt $max_attempts ]; do
        if curl -s http://localhost:11434/api/tags >/dev/null 2>&1; then
            success "Ollama service is running on port 11434"
            return 0
        fi
        attempt=$((attempt + 1))
        sleep 1
    done
    
    warn "Ollama service may not be fully started. Continuing anyway..."
    warn "You can start it manually with: ollama serve"
}

setup_ollama_signin() {
    step "Setting up Ollama sign-in for cloud models..."
    
    info "To use cloud models, you need to sign in to your Ollama account."
    info "If you don't have an account, visit: https://ollama.com"
    echo ""
    
    # Check if already signed in by checking for cloud models or auth status
    local is_signed_in=false
    if ollama list 2>/dev/null | grep -q "gpt-oss:120b-cloud"; then
        is_signed_in=true
    elif ollama list 2>/dev/null | grep -q "cloud"; then
        is_signed_in=true
    fi
    
    if [ "$is_signed_in" = true ]; then
        success "Ollama appears to be signed in (cloud models detected)"
        return 0
    fi
    
    # Prompt for sign-in
    echo ""
    read -p "Do you want to sign in to Ollama now? (y/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        info "Please follow the prompts to sign in to Ollama..."
        info "You will need your Ollama account credentials."
        echo ""
        if ollama signin; then
            success "Successfully signed in to Ollama"
        else
            warn "Sign-in process encountered an issue. You can sign in manually later with: ollama signin"
            warn "Continuing with installation..."
        fi
    else
        warn "Skipping Ollama sign-in. You can sign in later with: ollama signin"
        warn "Note: Cloud models require sign-in to work."
        warn "After signing in, run: ollama pull $OLLAMA_MODEL"
    fi
}

setup_ollama_cloud_model() {
    step "Setting up Ollama cloud model: $OLLAMA_MODEL"
    
    # Check if model is already available
    if ollama list 2>/dev/null | grep -q "$OLLAMA_MODEL"; then
        success "Model $OLLAMA_MODEL is already available"
        return 0
    fi
    
    info "Pulling cloud model: $OLLAMA_MODEL"
    info "This may take some time depending on your internet connection..."
    info "Note: Cloud models require Ollama sign-in. If not signed in, this will fail."
    echo ""
    
    # Pull the model (non-interactive)
    if ollama pull "$OLLAMA_MODEL" 2>&1 | tee -a "$LOG_FILE"; then
        # Wait a moment for the model to be registered
        sleep 2
        
        # Verify the model
        if ollama list 2>/dev/null | grep -q "$OLLAMA_MODEL"; then
            success "Cloud model $OLLAMA_MODEL is now available"
        else
            warn "Model pulled but not found in list. It may still be processing."
        fi
    else
        warn "Failed to pull model $OLLAMA_MODEL"
        warn "Possible reasons:"
        warn "  1. Not signed in to Ollama (run: ollama signin)"
        warn "  2. Network connectivity issues"
        warn "  3. Model name may be incorrect"
        warn ""
        warn "You can manually pull the model later with:"
        warn "  ollama pull $OLLAMA_MODEL"
        warn "  ollama run $OLLAMA_MODEL"
        warn ""
        warn "Continuing with installation..."
    fi
}

setup_project() {
    step "Setting up project directory..."
    
    # Ensure git is available (in case earlier install failed)
    if ! command -v git >/dev/null 2>&1; then
        warn "git command not found. Installing git..."
        if [[ "$OS_TYPE" == "linux" ]]; then
            sudo apt-get update -qq
            sudo apt-get install -y git > /dev/null 2>&1 || {
                error "Failed to install git. Please install git manually and re-run the script."
                exit 1
            }
        elif [[ "$OS_TYPE" == "macos" ]]; then
            if ! check_homebrew; then
                install_homebrew
            fi
            brew install git || {
                error "Failed to install git. Please install git manually and re-run the script."
                exit 1
            }
        else
            error "Cannot install git for unknown OS. Please install git manually."
            exit 1
        fi
        success "git installed successfully"
    fi

    if [[ -d "$PROJECT_DIR" ]]; then
        warn "Project directory already exists: $PROJECT_DIR"
        read -p "Use existing directory? (y/n): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            info "Removing existing directory..."
            rm -rf "$PROJECT_DIR"
        else
            success "Using existing project directory"
            return 0
        fi
    fi
    
    # Clone repository
    if [[ ! -d "$PROJECT_DIR" ]]; then
        info "Cloning Omniquery repository..."
        git clone "$REPO_URL" "$PROJECT_DIR" > /dev/null 2>&1
        success "Repository cloned to $PROJECT_DIR"
    fi
}

setup_environment_files() {
    step "Setting up environment files with Ollama configuration..."
    
    if [[ ! -d "$PROJECT_DIR" ]]; then
        error "Project directory does not exist: $PROJECT_DIR"
        error "Please run setup_project first or clone the repository manually."
        exit 1
    fi
    
    cd "$PROJECT_DIR"
    
    # Create .env files from examples
    if [[ ! -f frontend/.env ]]; then
        cp -n frontend/.env.example frontend/.env 2>/dev/null || true
        success "Created frontend/.env"
    else
        warn "frontend/.env already exists"
    fi
    
    if [[ ! -f server/.env.development ]]; then
        cp -n server/.env.example server/.env.development 2>/dev/null || true
        success "Created server/.env.development"
    else
        warn "server/.env.development already exists"
    fi
    
    # Configure Ollama settings in server/.env.development
    if [[ -f server/.env.development ]]; then
        info "Configuring Ollama settings in server/.env.development..."
        
        # Check if OLLAMA_BASE_PATH is already set
        if ! grep -q "^OLLAMA_BASE_PATH=" server/.env.development 2>/dev/null; then
            echo "" >> server/.env.development
            echo "# Ollama Configuration" >> server/.env.development
            echo "OLLAMA_BASE_PATH=$OLLAMA_BASE_PATH" >> server/.env.development
            success "Added OLLAMA_BASE_PATH to server/.env.development"
        else
            # Update existing OLLAMA_BASE_PATH (cross-platform sed)
            if [[ "$OS_TYPE" == "macos" ]]; then
                sed -i '' "s|^OLLAMA_BASE_PATH=.*|OLLAMA_BASE_PATH=$OLLAMA_BASE_PATH|" server/.env.development
            else
                sed -i "s|^OLLAMA_BASE_PATH=.*|OLLAMA_BASE_PATH=$OLLAMA_BASE_PATH|" server/.env.development
            fi
            success "Updated OLLAMA_BASE_PATH in server/.env.development"
        fi
        
        # Set OLLAMA_MODEL_PREF if not set
        if ! grep -q "^OLLAMA_MODEL_PREF=" server/.env.development 2>/dev/null; then
            echo "OLLAMA_MODEL_PREF=$OLLAMA_MODEL" >> server/.env.development
            success "Added OLLAMA_MODEL_PREF to server/.env.development"
        else
            # Update existing OLLAMA_MODEL_PREF (cross-platform sed)
            if [[ "$OS_TYPE" == "macos" ]]; then
                sed -i '' "s|^OLLAMA_MODEL_PREF=.*|OLLAMA_MODEL_PREF=$OLLAMA_MODEL|" server/.env.development
            else
                sed -i "s|^OLLAMA_MODEL_PREF=.*|OLLAMA_MODEL_PREF=$OLLAMA_MODEL|" server/.env.development
            fi
            success "Updated OLLAMA_MODEL_PREF in server/.env.development"
        fi
        
        # Set optional Ollama performance settings
        if ! grep -q "^OLLAMA_PERFORMANCE_MODE=" server/.env.development 2>/dev/null; then
            echo "OLLAMA_PERFORMANCE_MODE=base" >> server/.env.development
        fi
        
        if ! grep -q "^OLLAMA_KEEP_ALIVE_TIMEOUT=" server/.env.development 2>/dev/null; then
            echo "OLLAMA_KEEP_ALIVE_TIMEOUT=300" >> server/.env.development
        fi
        
        info "Ollama configuration added to server/.env.development"
        info "Note: If you have an Ollama auth token, add: OLLAMA_AUTH_TOKEN=your_token"
    fi
    
    if [[ ! -f collector/.env ]]; then
        cp -n collector/.env.example collector/.env 2>/dev/null || true
        success "Created collector/.env"
    else
        warn "collector/.env already exists"
    fi
    
    if [[ ! -f docker/.env ]]; then
        cp -n docker/.env.example docker/.env 2>/dev/null || true
    fi
}

create_storage_directories() {
    step "Creating storage directories..."
    
    if [[ ! -d "$PROJECT_DIR" ]]; then
        error "Project directory does not exist: $PROJECT_DIR"
        exit 1
    fi
    
    cd "$PROJECT_DIR"
    
    mkdir -p server/storage/documents
    mkdir -p server/storage/direct-uploads
    mkdir -p server/storage/vector-cache
    mkdir -p collector/hotdir
    mkdir -p collector/storage/tmp
    mkdir -p logs
    
    success "Storage directories created"
}

install_server_dependencies() {
    step "Installing server dependencies..."
    
    if [[ ! -d "$PROJECT_DIR/server" ]]; then
        error "Server directory does not exist: $PROJECT_DIR/server"
        exit 1
    fi
    
    cd "$PROJECT_DIR/server"
    
    # Only remove if explicitly needed (don't force reinstall)
    if [[ ! -d node_modules ]]; then
        info "Running npm install (this may take several minutes)..."
        if npm install --legacy-peer-deps > /dev/null 2>&1; then
            # Fix zod export issue
            info "Fixing zod package compatibility..."
            npm install zod@latest --legacy-peer-deps > /dev/null 2>&1 || true
            success "Server dependencies installed"
        else
            error "Failed to install server dependencies. Check npm and Node.js installation."
            exit 1
        fi
    else
        warn "Server node_modules exists. Skipping installation."
        warn "To reinstall, remove node_modules and package-lock.json first."
    fi
}

install_frontend_dependencies() {
    step "Installing frontend dependencies..."
    
    if [[ ! -d "$PROJECT_DIR/frontend" ]]; then
        error "Frontend directory does not exist: $PROJECT_DIR/frontend"
        exit 1
    fi
    
    cd "$PROJECT_DIR/frontend"
    
    # Only install if node_modules doesn't exist
    if [[ ! -d node_modules ]]; then
        info "Running npm install (this may take several minutes)..."
        if npm install --legacy-peer-deps > /dev/null 2>&1; then
            success "Frontend dependencies installed"
        else
            error "Failed to install frontend dependencies. Check npm and Node.js installation."
            exit 1
        fi
    else
        warn "Frontend node_modules exists. Skipping installation."
        warn "To reinstall, remove node_modules and package-lock.json first."
    fi
}

install_collector_dependencies() {
    step "Installing collector dependencies..."
    
    if [[ ! -d "$PROJECT_DIR/collector" ]]; then
        error "Collector directory does not exist: $PROJECT_DIR/collector"
        exit 1
    fi
    
    cd "$PROJECT_DIR/collector"
    
    # Only install if node_modules doesn't exist
    if [[ ! -d node_modules ]]; then
        info "Running npm install (this may take several minutes)..."
        if npm install --legacy-peer-deps > /dev/null 2>&1; then
            success "Collector dependencies installed"
        else
            error "Failed to install collector dependencies. Check npm and Node.js installation."
            exit 1
        fi
    else
        warn "Collector node_modules exists. Skipping installation."
        warn "To reinstall, remove node_modules and package-lock.json first."
    fi
}

setup_prisma() {
    step "Setting up Prisma database..."
    
    if [[ ! -d "$PROJECT_DIR/server" ]]; then
        error "Server directory does not exist: $PROJECT_DIR/server"
        exit 1
    fi
    
    cd "$PROJECT_DIR/server"
    
    # Ensure storage directory exists
    mkdir -p storage
    
    # Generate Prisma client
    info "Generating Prisma client..."
    if npx prisma generate > /dev/null 2>&1; then
        success "Prisma client generated"
    else
        error "Failed to generate Prisma client. Check if dependencies are installed."
        exit 1
    fi
    
    # Run migrations
    if [[ ! -f storage/omniquery.db ]]; then
        info "Running database migrations..."
        if npx prisma migrate dev --name init > /dev/null 2>&1; then
            success "Database created and migrated"
        else
            warn "Migration may have failed. Trying alternative approach..."
            # Try migrate deploy as fallback
            npx prisma migrate deploy > /dev/null 2>&1 || {
                error "Database migration failed. Please check the error messages."
                exit 1
            }
            success "Database created and migrated"
        fi
    else
        warn "Database file already exists. Skipping migrations."
        warn "To reset: delete server/storage/omniquery.db and re-run setup"
    fi
}

check_ports() {
    step "Checking if ports are available..."
    
    check_port() {
        local port=$1
        # Use lsof which works on both macOS and Linux
        if lsof -ti:$port >/dev/null 2>&1; then
            return 0  # Port in use
        else
            return 1  # Port free
        fi
    }
    
    PORTS_IN_USE=0
    
    if check_port 3000; then
        warn "Port 3000 (frontend) is in use"
        PORTS_IN_USE=1
    fi
    
    if check_port 3001; then
        warn "Port 3001 (server) is in use"
        PORTS_IN_USE=1
    fi
    
    if check_port 8888; then
        warn "Port 8888 (collector) is in use"
        PORTS_IN_USE=1
    fi
    
    if check_port 11434; then
        warn "Port 11434 (Ollama) is in use"
    else
        success "Port 11434 (Ollama) is available"
    fi
    
    if [[ $PORTS_IN_USE -eq 1 ]]; then
        warn "Some ports are in use. Services may fail to start."
        warn "You can kill existing processes or change ports in .env files"
    else
        success "All required ports (3000, 3001, 8888) are available"
    fi
}

start_services() {
    step "Starting Omniquery services..."
    
    if [[ ! -d "$PROJECT_DIR" ]]; then
        error "Project directory does not exist: $PROJECT_DIR"
        exit 1
    fi
    
    cd "$PROJECT_DIR"
    
    # Ensure logs directory exists
    mkdir -p logs
    
    # Check if nodemon is available (should be in node_modules)
    if ! command -v npx >/dev/null 2>&1; then
        error "npx is not available. Please ensure Node.js and npm are properly installed."
        exit 1
    fi
    
    # Kill any existing processes on these ports (only if needed)
    if lsof -ti:3000 >/dev/null 2>&1; then
        warn "Killing existing process on port 3000..."
        lsof -ti:3000 | xargs kill -9 2>/dev/null || true
    fi
    if lsof -ti:3001 >/dev/null 2>&1; then
        warn "Killing existing process on port 3001..."
        lsof -ti:3001 | xargs kill -9 2>/dev/null || true
    fi
    if lsof -ti:8888 >/dev/null 2>&1; then
        warn "Killing existing process on port 8888..."
        lsof -ti:8888 | xargs kill -9 2>/dev/null || true
    fi
    sleep 2
    
    # Start Server
    info "Starting server on port 3001..."
    cd server
    if [[ -f node_modules/.bin/nodemon ]]; then
        NODE_ENV=development npx nodemon \
            --ignore documents --ignore vector-cache --ignore storage --ignore swagger \
            --trace-warnings index.js > ../logs/server.log 2>&1 &
    else
        # Fallback to node if nodemon not available
        warn "nodemon not found, using node directly..."
        NODE_ENV=development node index.js > ../logs/server.log 2>&1 &
    fi
    SERVER_PID=$!
    cd ..
    success "Server started (PID: $SERVER_PID)"
    
    # Start Collector
    info "Starting collector on port 8888..."
    cd collector
    if [[ -f node_modules/.bin/nodemon ]]; then
        NODE_ENV=development npx nodemon \
            --ignore hotdir --ignore storage --trace-warnings index.js \
            > ../logs/collector.log 2>&1 &
    else
        # Fallback to node if nodemon not available
        warn "nodemon not found, using node directly..."
        NODE_ENV=development node index.js > ../logs/collector.log 2>&1 &
    fi
    COLLECTOR_PID=$!
    cd ..
    success "Collector started (PID: $COLLECTOR_PID)"
    
    # Start Frontend
    info "Starting frontend on port 3000..."
    cd frontend
    if [[ -f node_modules/.bin/vite ]]; then
        NODE_ENV=development npx vite --host=0.0.0.0 \
            > ../logs/frontend.log 2>&1 &
    else
        error "vite not found in frontend/node_modules. Please run npm install in frontend directory."
        exit 1
    fi
    FRONTEND_PID=$!
    cd ..
    success "Frontend started (PID: $FRONTEND_PID)"
    
    # Save PIDs
    echo "$SERVER_PID" > logs/server.pid
    echo "$COLLECTOR_PID" > logs/collector.pid
    echo "$FRONTEND_PID" > logs/frontend.pid
    
    # Wait for services to start
    info "Waiting for services to initialize..."
    sleep 8
    
    # Verify services
    verify_services
}

verify_services() {
    step "Verifying services are running..."
    
    VERIFICATION_FAILED=0
    
    # Check server
    if curl -s http://localhost:3001/api/ping >/dev/null 2>&1; then
        success "Server is responding on port 3001"
    else
        error "Server is not responding. Check logs/server.log"
        VERIFICATION_FAILED=1
    fi
    
    # Check collector
    if curl -s http://localhost:8888/health >/dev/null 2>&1; then
        success "Collector is responding on port 8888"
    else
        warn "Collector health check failed. Check logs/collector.log"
    fi
    
    # Check frontend
    if lsof -ti:3000 >/dev/null 2>&1; then
        success "Frontend is listening on port 3000"
    else
        error "Frontend is not listening. Check logs/frontend.log"
        VERIFICATION_FAILED=1
    fi
    
    # Check Ollama
    if curl -s http://localhost:11434/api/tags >/dev/null 2>&1; then
        success "Ollama is responding on port 11434"
    else
        warn "Ollama is not responding. Make sure Ollama service is running."
        warn "Start it with: ollama serve"
    fi
    
    if [[ $VERIFICATION_FAILED -eq 1 ]]; then
        warn "Some services failed verification. Check logs in $PROJECT_DIR/logs/"
        return 1
    else
        return 0
    fi
}

# ---------------------------- Main Installation Flow -----------------------

main() {
    echo ""
    echo -e "${CYAN}================================================================================${NC}"
    echo -e "${CYAN}           Omniquery + Ollama Complete Setup Script${NC}"
    echo -e "${CYAN}================================================================================${NC}"
    echo ""
    
    # Step 1: System checks
    detect_os
    if [[ "$OS_TYPE" == "linux" ]]; then
        check_sudo
    fi
    
    # Step 2: Install system dependencies
    install_system_dependencies
    
    # Step 3: Install/Check Node.js
    if ! check_nodejs; then
        install_nodejs
    fi
    
    # Step 4: Install/Check npm
    if ! check_npm; then
        install_npm
    fi
    
    # Step 5: Install/Check Ollama
    if ! check_ollama; then
        install_ollama
    fi
    
    # Step 6: Start Ollama service
    start_ollama_service
    
    # Step 7: Setup Ollama sign-in
    setup_ollama_signin
    
    # Step 8: Setup Ollama cloud model
    setup_ollama_cloud_model
    
    # Step 9: Setup project
    setup_project
    
    # Step 10: Environment files
    setup_environment_files
    
    # Step 11: Storage directories
    create_storage_directories
    
    # Step 12: Install dependencies
    install_server_dependencies
    install_frontend_dependencies
    install_collector_dependencies
    
    # Step 13: Setup Prisma
    setup_prisma
    
    # Step 14: Check ports
    check_ports
    
    # Step 15: Start services
    start_services
    
    # Final summary
    echo ""
    echo -e "${CYAN}================================================================================${NC}"
    echo -e "${GREEN}           Installation Complete!${NC}"
    echo -e "${CYAN}================================================================================${NC}"
    echo ""
    echo "Access URLs:"
    echo "  Frontend UI:  http://localhost:3000"
    echo "  Server API:   http://localhost:3001/api"
    echo "  Collector:    http://localhost:8888"
    echo "  Ollama API:   http://localhost:11434"
    echo ""
    echo "Ollama Configuration:"
    echo "  Model:        $OLLAMA_MODEL"
    echo "  Base Path:    $OLLAMA_BASE_PATH"
    echo ""
    echo "Service PIDs saved to:"
    echo "  $PROJECT_DIR/logs/*.pid"
    echo ""
    echo "Logs:"
    echo "  Server:      $PROJECT_DIR/logs/server.log"
    echo "  Collector:   $PROJECT_DIR/logs/collector.log"
    echo "  Frontend:    $PROJECT_DIR/logs/frontend.log"
    echo ""
    echo "To stop services:"
    echo "  kill \$(cat $PROJECT_DIR/logs/server.pid)"
    echo "  kill \$(cat $PROJECT_DIR/logs/collector.pid)"
    echo "  kill \$(cat $PROJECT_DIR/logs/frontend.pid)"
    echo ""
    echo "Ollama Commands:"
    echo "  Check models:  ollama list"
    echo "  Run model:     ollama run $OLLAMA_MODEL"
    echo "  Start service: ollama serve"
    echo ""
    echo "Setup log: $LOG_FILE"
    echo ""
    echo -e "${GREEN}Next Steps:${NC}"
    echo "  1. Access Omniquery at http://localhost:3000"
    echo "  2. Complete the initial setup wizard"
    echo "  3. In LLM settings, select 'Ollama' as your provider"
    echo "  4. The model '$OLLAMA_MODEL' should be available"
    echo ""
    success "Omniquery + Ollama is now running!"
    echo ""
}

# Run main function
main "$@"

