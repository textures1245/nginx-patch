#!/bin/bash
set -e

# =============================================================================
# RECOMPILE MODSECURITY NGINX MODULE
# =============================================================================
# Use when Nginx was upgraded and the existing .so module is no longer
# compatible with the new Nginx binary. Recompiles ONLY the connector
# module — libmodsecurity is left untouched.
# =============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'
BOLD='\033[1m'

log_header() {
    echo ""
    echo -e "${BLUE}${BOLD}=============================================================================${NC}"
    echo -e "${BLUE}${BOLD}  $1${NC}"
    echo -e "${BLUE}${BOLD}=============================================================================${NC}"
    echo ""
}

log_subheader() { echo -e "\n${CYAN}${BOLD}--- $1 ---${NC}"; }
log_info()      { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn()      { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error()     { echo -e "${RED}[ERROR]${NC} $1"; }
log_step()      { echo -e "${BOLD}  ➜${NC} $1"; }
log_success()   { echo -e "${GREEN}${BOLD}  ✔${NC} $1"; }

# -----------------------------------------------------------------------------
# VARIABLES
# -----------------------------------------------------------------------------
MODULE_PATH="/etc/nginx/modules"
SO_FILENAME="ngx_http_modsecurity_module.so"
BACKUP_SO="${SO_FILENAME}.bak.$(date +%Y%m%d%H%M%S)"
BUILD_DIR="/usr/local/src"

export MODSECURITY_INC="/usr/local/modsecurity/include"
export MODSECURITY_LIB="/usr/local/modsecurity/lib"

# =============================================================================
# 1. VALIDATION
# =============================================================================
log_header "1. VALIDATION"

log_step "Checking root privileges..."
if [ "$EUID" -ne 0 ]; then
    log_error "Run as root."
    exit 1
fi
log_success "Running as root"

log_step "Checking Nginx installation..."
if ! command -v nginx &> /dev/null; then
    log_error "Nginx not found. Install Nginx first."
    exit 1
fi
log_success "Nginx found"

NGINX_VERSION=$(nginx -v 2>&1 | grep -oP 'nginx/\K([0-9.]*)')
log_info "Detected Nginx version: $NGINX_VERSION"

log_step "Checking libmodsecurity installation..."
if [ ! -f "$MODSECURITY_INC/modsecurity/modsecurity.h" ]; then
    log_error "libmodsecurity headers not found at $MODSECURITY_INC"
    log_error "Run full install script first (nginx-modsecutiry.sh)."
    exit 1
fi
if [ ! -f "$MODSECURITY_LIB/libmodsecurity.so" ]; then
    log_error "libmodsecurity.so not found at $MODSECURITY_LIB"
    log_error "Run full install script first (nginx-modsecutiry.sh)."
    exit 1
fi
log_success "libmodsecurity found"

log_step "Checking module output directory..."
if [ ! -d "$MODULE_PATH" ]; then
    mkdir -p "$MODULE_PATH"
    log_success "Created $MODULE_PATH"
else
    log_success "Module directory exists: $MODULE_PATH"
fi

# =============================================================================
# 2. INSTALL BUILD DEPENDENCIES
# =============================================================================
log_header "2. BUILD DEPENDENCIES"

export DEBIAN_FRONTEND=noninteractive
log_step "Updating package lists..."
apt-get update -qq

log_step "Installing required build packages..."
apt-get install -y -qq build-essential libpcre3 libpcre3-dev libssl-dev \
    zlib1g-dev libtool autoconf automake pkg-config wget git
log_success "Build dependencies ready"

# =============================================================================
# 3. DOWNLOAD NGINX SOURCE (MATCHING VERSION)
# =============================================================================
log_header "3. NGINX SOURCE (v$NGINX_VERSION)"

cd "$BUILD_DIR"

log_step "Cleaning previous Nginx source..."
rm -f "nginx-${NGINX_VERSION}.tar.gz"
rm -rf "nginx-${NGINX_VERSION}"

log_step "Downloading nginx-${NGINX_VERSION}.tar.gz ..."
wget -q "http://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz"
log_success "Downloaded"

log_step "Extracting..."
tar -zxf "nginx-${NGINX_VERSION}.tar.gz"
log_success "Extracted nginx-${NGINX_VERSION}/"

# =============================================================================
# 4. CLONE MODSECURITY-NGINX CONNECTOR
# =============================================================================
log_header "4. MODSECURITY-NGINX CONNECTOR"

cd "$BUILD_DIR"

log_step "Removing old connector source..."
rm -rf ModSecurity-nginx

log_step "Cloning ModSecurity-nginx connector..."
git clone --depth 1 https://github.com/owasp-modsecurity/ModSecurity-nginx.git
log_success "Cloned ModSecurity-nginx"

# =============================================================================
# 5. COMPILE MODULE
# =============================================================================
log_header "5. COMPILE DYNAMIC MODULE"

log_info "MODSECURITY_INC : $MODSECURITY_INC"
log_info "MODSECURITY_LIB : $MODSECURITY_LIB"

cd "$BUILD_DIR/nginx-${NGINX_VERSION}"

log_step "Configuring nginx module build (--with-compat)..."
./configure --with-compat --add-dynamic-module=../ModSecurity-nginx

log_step "Compiling module (make modules)..."
make modules
log_success "Compilation successful"

# =============================================================================
# 6. INSTALL MODULE
# =============================================================================
log_header "6. INSTALL MODULE"

# Backup existing module
if [ -f "$MODULE_PATH/$SO_FILENAME" ]; then
    log_step "Backing up existing module → $MODULE_PATH/$BACKUP_SO"
    cp "$MODULE_PATH/$SO_FILENAME" "$MODULE_PATH/$BACKUP_SO"
    log_success "Backup saved: $BACKUP_SO"
fi

log_step "Installing new module to $MODULE_PATH/$SO_FILENAME ..."
cp "objs/$SO_FILENAME" "$MODULE_PATH/$SO_FILENAME"
log_success "Module installed"

# Refresh library cache
log_step "Refreshing library cache..."
ldconfig
log_success "ldconfig done"

cd "$BUILD_DIR"

# =============================================================================
# 7. VERIFY
# =============================================================================
log_header "7. VERIFY"

log_step "Testing Nginx configuration (nginx -t)..."
if nginx -t 2>&1; then
    log_success "Nginx config OK"
else
    log_error "Nginx config test FAILED."
    log_warn "Restoring backup module..."
    if [ -f "$MODULE_PATH/$BACKUP_SO" ]; then
        cp "$MODULE_PATH/$BACKUP_SO" "$MODULE_PATH/$SO_FILENAME"
        ldconfig
        log_warn "Backup restored. Investigate build or config issues."
    fi
    exit 1
fi

# =============================================================================
# DONE
# =============================================================================
log_header "RECOMPILE COMPLETE"

echo -e "${GREEN}${BOLD}"
echo "  ╔══════════════════════════════════════════════════════════════════════╗"
echo "  ║           ModSecurity Module Recompile Complete!                    ║"
echo "  ╠══════════════════════════════════════════════════════════════════════╣"
echo "  ║  Nginx Version  : $NGINX_VERSION"
echo "  ║  Module         : $MODULE_PATH/$SO_FILENAME"
if [ -n "$BACKUP_SO" ]; then
echo "  ║  Backup         : $MODULE_PATH/$BACKUP_SO"
fi
echo "  ╠══════════════════════════════════════════════════════════════════════╣"
echo "  ║  NEXT STEPS:                                                        ║"
echo "  ║  1. Reload Nginx:  nginx -s reload                                  ║"
echo "  ║  2. Or restart:    systemctl restart nginx                          ║"
echo "  ╚══════════════════════════════════════════════════════════════════════╝"
echo -e "${NC}"
