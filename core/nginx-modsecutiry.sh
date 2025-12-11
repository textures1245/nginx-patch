#!/bin/bash
set -e

# Ensure script is run as root
if [ "$EUID" -ne 0 ]; then
  echo "Please run as root"
  exit 1
fi

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
WORKSPACE_ROOT="$SCRIPT_DIR/.."
MODSEC_REPO_DIR="$WORKSPACE_ROOT/nginx/modsecurity"

echo "Script directory: $SCRIPT_DIR"
echo "Workspace root: $WORKSPACE_ROOT"
echo "ModSecurity repo directory: $MODSEC_REPO_DIR"

# Function to compare versions
vercomp () {
    if [[ $1 == $2 ]]
    then
        return 0
    fi
    local IFS=.
    local i ver1=($1) ver2=($2)
    # fill empty fields in ver1 with zeros
    for ((i=${#ver1[@]}; i<${#ver2[@]}; i++))
    do
        ver1[i]=0
    done
    for ((i=0; i<${#ver1[@]}; i++))
    do
        if [[ -z ${ver2[i]} ]]
        then
            # fill empty fields in ver2 with zeros
            ver2[i]=0
        fi
        if ((10#${ver1[i]} > 10#${ver2[i]}))
        then
            return 1
        fi
        if ((10#${ver1[i]} < 10#${ver2[i]}))
        then
            return 2
        fi
    done
    return 0
}

# 1. Get Nginx Version
if ! command -v nginx &> /dev/null; then
    echo "Nginx could not be found. Please install Nginx first."
    exit 1
fi

# Extract version number (e.g., 1.18.0)
NGINX_VERSION=$(nginx -v 2>&1 | grep -oP 'nginx/\K([0-9.]*)')
echo "Detected Nginx version: $NGINX_VERSION"

# 2. Check Compatibility (>= 1.9.11)
# 1.9.11 is the first version to support dynamic modules
echo "Checking version compatibility..."
vercomp "$NGINX_VERSION" "1.9.11" || VERSION_RESULT=$?
if [ "${VERSION_RESULT:-0}" -eq 2 ]; then
    echo "Nginx version $NGINX_VERSION is older than 1.9.11. Dynamic modules are not supported. Exiting gracefully."
    exit 0
fi
echo "Version check passed: $NGINX_VERSION >= 1.9.11"

# 3. Determine Module Path
# Standard location for modules on Ubuntu/Debian
MODULE_PATH="/etc/nginx/modules"
if [ ! -d "$MODULE_PATH" ]; then
    mkdir -p "$MODULE_PATH"
fi

SO_FILENAME="ngx_http_modsecurity_module.so"
PRECOMPILED_SO="$MODSEC_REPO_DIR/v$NGINX_VERSION/$SO_FILENAME"

echo "Looking for pre-compiled module at: $PRECOMPILED_SO"

# 4. Check for Pre-compiled .so or Compile
if [ -f "$PRECOMPILED_SO" ]; then
    echo "Found pre-compiled module for version $NGINX_VERSION at $PRECOMPILED_SO"
    cp "$PRECOMPILED_SO" "$MODULE_PATH/$SO_FILENAME"
else
    echo "No pre-compiled module found for $NGINX_VERSION. Starting compilation..."
    
    # Install Build Dependencies
    echo "Installing build dependencies..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq libmodsecurity3 libmodsecurity-dev git build-essential libpcre3 libpcre3-dev libssl-dev zlib1g-dev wget

    WORKDIR=$(mktemp -d)
    cd "$WORKDIR"

    # Download Nginx Source
    echo "Downloading Nginx source for version $NGINX_VERSION..."
    wget -q "http://nginx.org/download/nginx-$NGINX_VERSION.tar.gz"
    echo "Extracting Nginx source..."
    tar -zxf "nginx-$NGINX_VERSION.tar.gz"
    
    # Clone ModSecurity-nginx Connector
    echo "Cloning ModSecurity-nginx connector..."
    git clone --depth 1 https://github.com/SpiderLabs/ModSecurity-nginx.git

    cd "nginx-$NGINX_VERSION"

    # Configure and Compile Module
    # We use --with-compat to ensure binary compatibility with the installed Nginx
    echo "Compiling dynamic module..."
    # Note: We only need to configure enough to build the module. 
    # --with-compat is crucial here.
    ./configure --with-compat --add-dynamic-module=../ModSecurity-nginx
    make modules

    # Copy compiled module
    echo "Installing compiled module..."
    cp objs/$SO_FILENAME "$MODULE_PATH/$SO_FILENAME"
    
    echo "Compilation complete."
    
    # Cleanup
    cd "$SCRIPT_DIR"
    rm -rf "$WORKDIR"
fi

# 5. Setup Configs (from README)
echo "Setting up ModSecurity configuration..."

# Install libmodsecurity3 if not already installed (needed for runtime)
export DEBIAN_FRONTEND=noninteractive
if ! dpkg -l | grep -q libmodsecurity3; then
    apt-get install -y -qq libmodsecurity3
fi

# Edit nginx.conf to load module
NGINX_CONF="/etc/nginx/nginx.conf"
if [ -f "$NGINX_CONF" ]; then
    if ! grep -q "$SO_FILENAME" "$NGINX_CONF"; then
        echo "Adding load_module directive to $NGINX_CONF"
        # Insert at the top of the file
        sed -i "1i load_module $MODULE_PATH/$SO_FILENAME;" "$NGINX_CONF"
    else
        echo "Module already loaded in $NGINX_CONF"
    fi
else
    echo "Warning: $NGINX_CONF not found. Skipping load_module injection."
fi

# Create config directory
mkdir -p /etc/nginx/modsec

# Download recommended config
echo "Downloading recommended ModSecurity config..."
wget -q https://raw.githubusercontent.com/SpiderLabs/ModSecurity/v3/master/modsecurity.conf-recommended -O /etc/nginx/modsec/modsecurity.conf
wget -q https://raw.githubusercontent.com/SpiderLabs/ModSecurity/v3/master/unicode.mapping -O /etc/nginx/modsec/unicode.mapping

# Enable Rule Engine
sed -i 's/SecRuleEngine DetectionOnly/SecRuleEngine On/' /etc/nginx/modsec/modsecurity.conf

# Clone OWASP CRS
echo "Setting up OWASP Core Rule Set..."
if [ -d "/etc/nginx/modsec/coreruleset" ]; then
    echo "Removing existing coreruleset directory..."
    rm -rf /etc/nginx/modsec/coreruleset
fi
git clone -q --depth 1 https://github.com/coreruleset/coreruleset /etc/nginx/modsec/coreruleset
cp /etc/nginx/modsec/coreruleset/crs-setup.conf.example /etc/nginx/modsec/coreruleset/crs-setup.conf

# Create main.conf
echo "Creating /etc/nginx/modsec/main.conf..."
cat > /etc/nginx/modsec/main.conf <<EOF
# 1. Include the Base Configuration
Include /etc/nginx/modsec/modsecurity.conf

# 2. Include the OWASP CRS Setup
Include /etc/nginx/modsec/coreruleset/crs-setup.conf

# 3. Include the OWASP Rules
# This includes all rules in the directory
Include /etc/nginx/modsec/coreruleset/rules/*.conf
EOF

# Add UTF-8 support to crs-setup.conf
echo "Adding UTF-8 support configuration..."
tee -a /etc/nginx/modsec/coreruleset/crs-setup.conf > /dev/null <<'EOF'
SecAction \
 "id:900220,\
 phase:1,\
 pass,\
 t:none,\
 nolog,\
 tag:'OWASP_CRS',\
 ver:'OWASP_CRS/4.21.0-dev',\
 setvar:'tx.allowed_request_content_type=|application/x-www-form-urlencoded| |multipart/form-data| |text/xml| |application/xml| |application/soap+xml| |application/json| |application/reports+json| |application/csp-report|',\
 setvar:tx.crs_validate_utf8_encoding=1"
EOF

echo "ModSecurity setup complete."
echo "Please verify configuration with 'nginx -t' and reload with 'nginx -s reload'"
