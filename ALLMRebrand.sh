#!/usr/bin/env bash

# ==============================================================================
# ALLMRebrand.sh
# 
# Interactive Rebranding & Whitelabeling Script for Omniquery.
# Removes "Omniquery" and "Mintplex Labs" references from user-facing assets.
#
# Features:
# - Interactive prompts for Brand details and Social Media links.
# - Updates Title, Meta tags, Manifest, Package names.
# - Updates Translations (locales).
# - Updates constants and path URLs.
# - Replaces Logo files (if provided).
# - Neutralizes Footer icons if requested.
#
# Usage:
#   chmod +x ALLMRebrand.sh
#   ./ALLMRebrand.sh
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# HELPER FUNCTIONS
# ------------------------------------------------------------------------------

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
success(){ echo -e "${GREEN}[OK]${NC}    $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; }
input() { echo -e "${CYAN}[INPUT]${NC} $*"; }

# Cross-platform sed wrapper
# Mac sed requires -i '', GNU sed requires -i
sed_i() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        sed -i '' "$@"
    else
        sed -i "$@"
    fi
}

# ------------------------------------------------------------------------------
# INITIALIZATION & CHECKS
# ------------------------------------------------------------------------------

echo -e "${BLUE}================================================================================${NC}"
echo -e "${CYAN}                Omniquery Rebranding & Whitelabeling Tool                     ${NC}"
echo -e "${BLUE}================================================================================${NC}"
echo ""

PROJECT_ROOT="$(pwd)"

# Check if we are in the right directory
if [[ ! -f "frontend/package.json" ]] || [[ ! -f "server/package.json" ]]; then
    error "Process failed: Could not find package.json files."
    error "Please run this script from the root of the Omniquery project."
    exit 1
fi

if ! command -v sed &> /dev/null; then
    error "sed is required but not installed."
    exit 1
fi

# ------------------------------------------------------------------------------
# INTERACTIVE DATA COLLECTION
# ------------------------------------------------------------------------------

info "Please answer the following questions to configure your new brand."
echo ""

# Brand Name
input "Enter your Brand Name (e.g. 'MyAI'):"
read -r BRAND_NAME
if [[ -z "$BRAND_NAME" ]]; then BRAND_NAME="MyAI"; fi

# Company Name
input "Enter your Company Name (e.g. 'My Company Inc.'):"
read -r COMPANY_NAME
if [[ -z "$COMPANY_NAME" ]]; then COMPANY_NAME="My Company"; fi

# Tagline
input "Enter your Tagline (e.g. 'Your personal AI assistant'):"
read -r TAGLINE
if [[ -z "$TAGLINE" ]]; then TAGLINE="Your personal AI assistant"; fi

# Website
input "Enter your Website URL (e.g. 'https://mybrand.com'):"
read -r WEBSITE_URL
if [[ -z "$WEBSITE_URL" ]]; then WEBSITE_URL="https://example.com"; warning "Using placeholder website."; fi

# Support Email
input "Enter Support Email (e.g. 'support@mybrand.com'):"
read -r SUPPORT_EMAIL
if [[ -z "$SUPPORT_EMAIL" ]]; then SUPPORT_EMAIL="support@example.com"; fi

# Social Media
echo ""
info "Social Media Links (Leave empty to skip/use Website URL)"
input "LinkedIn URL:"
read -r LINKEDIN_URL
input "YouTube URL:"
read -r YOUTUBE_URL
input "Twitter/X URL:"
read -r TWITTER_URL

# Derived values
BRAND_NAME_LOWER=$(echo "$BRAND_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/ /-/g')
WEBSITE_DOMAIN=$(echo "$WEBSITE_URL" | sed 's|https://||' | sed 's|http://||' | cut -d'/' -f1)

echo ""
info "------------------------------------------------"
info "Configuration Summary:"
echo "  Brand:      $BRAND_NAME"
echo "  Company:    $COMPANY_NAME"
echo "  Tagline:    $TAGLINE"
echo "  Website:    $WEBSITE_URL"
echo "  Email:      $SUPPORT_EMAIL"
echo "  LinkedIn:   ${LINKEDIN_URL:-N/A}"
echo "  YouTube:    ${YOUTUBE_URL:-N/A}"
echo "  Twitter:    ${TWITTER_URL:-N/A}"
info "------------------------------------------------"
input "Is this correct? (y/n)"
read -r CONFIRM
if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
    echo "Aborting."
    exit 0
fi

# ------------------------------------------------------------------------------
# LOGO HANDLING
# ------------------------------------------------------------------------------

echo ""
info "Logo Configuration"
echo "Please place your logo files in a 'rebrand-logos' folder in this directory:"
echo "  - logo-light.png  (Light theme logo)"
echo "  - logo-dark.png   (Dark theme logo)"
echo "  - logo-icon.png   (Favicon/Icon)"
echo ""
input "Have you placed the logos? (y/n - skip logo updates)"
read -r DO_LOGOS

if [[ "$DO_LOGOS" == "y" || "$DO_LOGOS" == "Y" ]]; then
    LOGO_DIR="./rebrand-logos"
    if [[ ! -d "$LOGO_DIR" ]]; then
        mkdir -p "$LOGO_DIR"
        warn "Created $LOGO_DIR. Please place existing files there and run again or we will proceed with missing logo checks."
        input "Press Enter to continue..."
        read -r DUMMY
    fi
fi

# ------------------------------------------------------------------------------
# EXECUTION
# ------------------------------------------------------------------------------

echo ""
info "Starting rebranding process..."
BACKUP_DIR=".rebrand-backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"
success "Backup directory created: $BACKUP_DIR"

# Function to backup a file
backup() {
    local file="$1"
    if [[ -f "$file" ]]; then
        local dir=$(dirname "$file")
        mkdir -p "$BACKUP_DIR/$dir"
        cp "$file" "$BACKUP_DIR/$file"
    fi
}

# --- Step 1: Frontend HTML & Manifest ---
step_html() {
    info "Updating Frontend HTML & Manifest..."
    
    local index_html="frontend/index.html"
    backup "$index_html"
    
    # Title
    sed_i "s|<title>.*</title>|<title>$BRAND_NAME | $TAGLINE</title>|g" "$index_html"
    # Meta tags
    sed_i "s|content=\"Omniquery.*\"|content=\"$BRAND_NAME | $TAGLINE\"|g" "$index_html"
    # Open Graph & Twitter URLs
    sed_i "s|https://omniquery.com|$WEBSITE_URL|g" "$index_html"
    
    local manifest="frontend/public/manifest.json"
    backup "$manifest"
    sed_i "s|\"name\": \"Omniquery\"|\"name\": \"$BRAND_NAME\"|g" "$manifest"
    sed_i "s|\"short_name\": \"Omniquery\"|\"short_name\": \"$BRAND_NAME\"|g" "$manifest"
    
    success "Updated HTML & Manifest"
}

# --- Step 2: Package JSONs ---
step_package_json() {
    info "Updating package.json files..."
    
    for pkg in frontend/package.json server/package.json collector/package.json; do
        if [[ -f "$pkg" ]]; then
            backup "$pkg"
            sed_i "s|\"name\": \"anything-llm|\"name\": \"$BRAND_NAME_LOWER|g" "$pkg"
            sed_i "s|\"name\": \"anything-llm-.*\"|\"name\": \"$BRAND_NAME_LOWER-component\"|g" "$pkg"
            sed_i "s|\"author\": \".*\"|\"author\": \"$COMPANY_NAME\"|g" "$pkg"
        fi
    done
    success "Updated package.json files"
}

# --- Step 3: Constants & URLs ---
step_constants() {
    info "Updating Constants & Paths..."
    
    local constants="frontend/src/utils/constants.js"
    backup "$constants"
    # Update onboarding URL if it matches default
    sed_i "s|https://onboarding.omniquery.com|$WEBSITE_URL/onboarding|g" "$constants"
    
    local paths="frontend/src/utils/paths.js"
    backup "$paths"
    
    # Simple replacement of base Docs URL
    sed_i "s|https://docs.omniquery.com|$WEBSITE_URL/docs|g" "$paths"
    
    # Replace Github URL
    if [[ -n "$TWITTER_URL" ]]; then
        # Replace GitHub with Twitter if provided, or Website
         sed_i "s|https://github.com/Mintplex-Labs/anything-llm|$TWITTER_URL|g" "$paths"
    elif [[ -n "$LINKEDIN_URL" ]]; then
         sed_i "s|https://github.com/Mintplex-Labs/anything-llm|$LINKEDIN_URL|g" "$paths"
    else
         sed_i "s|https://github.com/Mintplex-Labs/anything-llm|$WEBSITE_URL|g" "$paths"
    fi
    
    # Replace Discord with YouTube or Website
    if [[ -n "$YOUTUBE_URL" ]]; then
        sed_i "s|https://discord.com/invite/6UyHPeGZAC|$YOUTUBE_URL|g" "$paths"
    else
        sed_i "s|https://discord.com/invite/6UyHPeGZAC|$WEBSITE_URL/community|g" "$paths"
    fi
    
    # Email
    sed_i "s|mailto:team@mintplexlabs.com|mailto:$SUPPORT_EMAIL|g" "$paths"
    
    # Hosting
    sed_i "s|https://my.mintplexlabs.com/aio-checkout?product=omniquery|$WEBSITE_URL/pricing|g" "$paths"
    
    success "Updated Constants & Paths"
}

# --- Step 4: Translations (Locales) ---
step_translations() {
    info "Updating Translations (removing 'Omniquery')..."
    
    find frontend/src/locales -name "common.js" -type f | while read -r file; do
        backup "$file"
        sed_i "s|Omniquery|$BRAND_NAME|g" "$file"
        sed_i "s|Mintplex Labs|$COMPANY_NAME|g" "$file"
        # Be careful with lowercase 'omniquery' as it might be a variable key, but usually safe in values
        # We'll skip replacing 'omniquery' keys to avoid breaking code logic, usually translation keys are camelCase or snake_case
    done
    success "Updated Translations"
}

# --- Step 5: Footer Icons ---
step_footer() {
    info "Checking Footer icons..."
    local footer="frontend/src/components/Footer/index.jsx"
    backup "$footer"
    
    # If the user provided custom social links, the default GitHub/Discord icons might look wrong.
    # We will neutralize them to generic icons if they aren't standard.
    
    # Replace GithubLogo with Globe if we replaced the URL with something else (heuristically)
    # This is a bit rough with sed.
    
    # If Twitter URL is present but we mapped it to GitHub slot.
    if [[ -n "$TWITTER_URL" ]]; then
       # Attempt to use LinkSimple or Globe instead of GithubLogo in the default block
       sed_i "s|GithubLogo|Globe|g" "$footer"
    elif [[ -z "$LINKEDIN_URL" && -z "$TWITTER_URL" ]]; then
       # If mapped to website
       sed_i "s|GithubLogo|Globe|g" "$footer"
    fi
    
    # If YouTube URL provided for Discord slot
    if [[ -n "$YOUTUBE_URL" ]]; then
        sed_i "s|DiscordLogo|LinkSimple|g" "$footer"
    fi
    
    success "Adjusted Footer icons (Note: Icons set to Globe/LinkSimple for custom links)"
}

# --- Step 6: Logos ---
step_logos() {
    if [[ "$DO_LOGOS" != "y" && "$DO_LOGOS" != "Y" ]]; then return; fi
    
    info "Replacing Logos..."
    
    # Paths based on provided script
    local LOGO_SRC="rebrand-logos"
    
    # Light Logo
    if [[ -f "$LOGO_SRC/logo-light.png" ]]; then
        cp "$LOGO_SRC/logo-light.png" "frontend/src/media/logo/anything-llm.png"
        cp "$LOGO_SRC/logo-light.png" "frontend/public/anything-llm-light.png"
        # Also server assets
        mkdir -p server/storage/assets
        cp "$LOGO_SRC/logo-light.png" "server/storage/assets/anything-llm.png"
        success "Replaced Light Logo"
    fi
    
    # Dark Logo
    if [[ -f "$LOGO_SRC/logo-dark.png" ]]; then
        cp "$LOGO_SRC/logo-dark.png" "frontend/src/media/logo/anything-llm-dark.png"
        cp "$LOGO_SRC/logo-dark.png" "frontend/public/anything-llm-dark.png"
        success "Replaced Dark Logo"
    fi
    
    # Icon
    if [[ -f "$LOGO_SRC/logo-icon.png" ]]; then
        cp "$LOGO_SRC/logo-icon.png" "frontend/src/media/logo/anything-llm-icon.png"
        cp "$LOGO_SRC/logo-icon.png" "frontend/public/favicon.png"
        success "Replaced Favicon"
    fi
}

# --- Run Steps ---
step_html
step_package_json
step_constants
step_translations
step_footer
step_logos

# --- Final Message ---
echo ""
echo -e "${BLUE}================================================================================${NC}"
echo -e "${GREEN}           Rebranding Complete!${NC}"
echo -e "${BLUE}================================================================================${NC}"
echo ""
echo "Summary of changes:"
echo "  - Brand Name set to: $BRAND_NAME"
echo "  - URLs updated to: $WEBSITE_URL"
echo "  - Social links updated in paths.js"
echo ""
echo "Next Steps:"
echo "  1. Rebuild the frontend: cd frontend && npm run build"
echo "  2. Restart the server."
echo "  3. Clear browser cache to see new logos."
echo ""
echo "Backup location: $BACKUP_DIR"
echo ""
