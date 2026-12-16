#!/bin/bash
#
# DomJudge Docker Automation Script
# Starts DomJudge with automatic password extraction and configurable judgehosts
#
# Usage:
#   ./domjudge.sh [options]
#   ./domjudge.sh demo NAME    Replay the blog examples (see: demo help)
#
# Options:
#   -n, --num-judgehosts NUM   Number of judgehosts (default: auto-detect CPU cores)
#   -r, --reset                Reset database (WARNING: deletes all data)
#   -y, --force                Skip confirmation prompts (use with --reset)
#   -d, --down                 Stop all containers
#   -s, --status               Show container status and credentials
#   -c, --check                Check cgroup configuration
#   -p, --password-reset       Reset admin and judgehost passwords
#   -h, --help                 Show this help message
#

set -e

# Colors for output
RED=$'\e[0;31m'
GREEN=$'\e[0;32m'
YELLOW=$'\e[1;33m'
BLUE=$'\e[0;34m'
NC=$'\e[0m' # No Color

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCKER_DIR="$SCRIPT_DIR/docker"
COMPOSE_FILE="$DOCKER_DIR/docker-compose.yml"
ENV_FILE="$DOCKER_DIR/.env"
CREDENTIALS_FILE="$DOCKER_DIR/.credentials"

# Defaults
NUM_JUDGEHOSTS=""
RESET_DB=false
FORCE_RESET=false
ACTION="start"

# -----------------------------------------------------------------------------
# Helper Functions
# -----------------------------------------------------------------------------

print_banner() {
    echo -e "${BLUE}"
    echo "╔═══════════════════════════════════════════════════════════════╗"
    echo "║                   DomJudge Docker Automation                  ║"
    echo "╚═══════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[OK]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

show_help() {
    cat << EOF
DomJudge Docker Automation Script

Usage: $(basename "$0") [options]

Startup:
  $(basename "$0")                  Start with auto-detected judgehosts (1 per CPU core)
  $(basename "$0") -n 4             Start with 4 judgehosts

Management:
  $(basename "$0") --status         Show container status and credentials
  $(basename "$0") --down           Stop all containers (data preserved)
  $(basename "$0") --check          Check cgroup setup (diagnose without starting)
  $(basename "$0") --password-reset Reset admin & judgehost passwords

Reset:
  $(basename "$0") --reset          Reset database (WARNING: deletes ALL data)
  $(basename "$0") --reset --force  Reset without confirmation prompt
  $(basename "$0") --reset -n 2     Reset and start with 2 judgehosts

Blog examples:
  $(basename "$0") demo help        Replay the examples from the blog posts

Options:
  -n, --num-judgehosts NUM   Number of judgehosts to start
                             Default: auto-detect CPU cores (currently: $(nproc))
  -r, --reset                Remove ALL containers, volumes, and data
  -y, --force                Skip confirmation prompts (use with --reset)
  -d, --down                 Stop all containers (keeps data in volumes)
  -s, --status               Show container health, judgehost status, and credentials
  -c, --check                Check cgroup configuration and kernel compatibility
  -p, --password-reset       Reset admin and judgehost passwords without losing data
  -h, --help                 Show this help message

Environment Files (in docker/ folder):
  .env               Passwords, timezone, DB config
  .credentials        Human-readable credentials summary
  docker-compose.yml  Generated container configuration

Troubleshooting:
  Judgehosts crashing?  Run: $(basename "$0") --check
  Password mismatch?    Run: $(basename "$0") --password-reset
  Want to start fresh?  Run: $(basename "$0") --reset --force
  Existing containers?  The script handles them — it will adopt or recreate as needed

Cgroup Notes:
  cgroup v2 (default on modern distros) works out of the box — no kernel params needed.
  cgroup v1 (legacy) requires GRUB parameters. Run --check for diagnostics.
  See: https://www.domjudge.org/docs/manual/9.0/install-judgehost.html

EOF
}

detect_cpu_cores() {
    local cores
    cores=$(nproc 2>/dev/null || echo 2)
    echo "$cores"
}

detect_timezone() {
    # Try to detect system timezone
    if [ -f /etc/timezone ]; then
        cat /etc/timezone
    elif [ -L /etc/localtime ]; then
        readlink /etc/localtime | sed 's|.*/zoneinfo/||'
    else
        echo "America/New_York"
    fi
}

detect_cgroup_version() {
    # Returns "v2", "v1", or "none"
    if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
        echo "v2"
    elif [ -d /sys/fs/cgroup/memory ]; then
        echo "v1"
    elif [ -d /sys/fs/cgroup ]; then
        echo "v1"  # cgroup dir exists but no memory controller = likely needs params
    else
        echo "none"
    fi
}

get_current_grub_line() {
    # Read the current GRUB_CMDLINE_LINUX_DEFAULT value
    if [ -f /etc/default/grub ]; then
        grep '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub 2>/dev/null | head -1 | sed 's/^GRUB_CMDLINE_LINUX_DEFAULT=//' | tr -d '"'
    else
        echo ""
    fi
}

check_cgroups() {
    local cgroup_ver
    cgroup_ver=$(detect_cgroup_version)
    local kernel_ver
    kernel_ver=$(uname -r | cut -d. -f1-2)
    local kernel_major
    kernel_major=$(echo "$kernel_ver" | cut -d. -f1)
    local kernel_minor
    kernel_minor=$(echo "$kernel_ver" | cut -d. -f2)
    
    log_info "Kernel: $(uname -r) | Cgroup version: $cgroup_ver"
    
    # --- cgroup v2 (recommended) ---
    if [ "$cgroup_ver" = "v2" ]; then
        local v2_ok=true
        if [ "$kernel_major" -lt 5 ]; then
            v2_ok=false
        elif [ "$kernel_major" -eq 5 ] && [ "$kernel_minor" -lt 19 ]; then
            v2_ok=false
        fi
        
        if [ "$v2_ok" = true ]; then
            log_success "Cgroup v2 with kernel $kernel_ver — no kernel parameters needed"
            log_info "The script will add cgroup: host to judgehost containers automatically"
            return 0
        else
            log_warn "Cgroup v2 detected but kernel $kernel_ver is too old (need 5.19+ or 6.0+)"
            log_warn "Consider upgrading your kernel, or switch to cgroup v1 (see below)"
            echo ""
            show_v1_fix_instructions
            return 1
        fi
    fi
    
    # --- No cgroup filesystem ---
    if [ "$cgroup_ver" = "none" ]; then
        log_error "Cgroup filesystem not found at /sys/fs/cgroup!"
        echo -e "${RED}  Cgroups are required for judgehosts. Your kernel may not support them.${NC}"
        return 1
    fi
    
    # --- cgroup v1 (legacy) ---
    log_info "Cgroup v1 detected (legacy mode)"
    log_warn "cgroup v1 support is deprecated and will be removed in future DomJudge versions"
    log_warn "Consider upgrading to a kernel 5.19+ for cgroup v2 support"
    
    local missing_params=()
    if [ -f /proc/cmdline ]; then
        grep -q "cgroup_enable=memory" /proc/cmdline 2>/dev/null || missing_params+=("cgroup_enable=memory")
        grep -q "swapaccount=1" /proc/cmdline 2>/dev/null || missing_params+=("swapaccount=1")
        grep -q "systemd.unified_cgroup_hierarchy=0" /proc/cmdline 2>/dev/null || missing_params+=("systemd.unified_cgroup_hierarchy=0")
    fi
    
    if [ ${#missing_params[@]} -eq 0 ]; then
        log_success "Cgroup v1 with required kernel parameters — OK"
        return 0
    fi
    
    show_v1_fix_instructions
    return 1
}

show_v1_fix_instructions() {
    local missing_params=()
    if [ -f /proc/cmdline ]; then
        grep -q "cgroup_enable=memory" /proc/cmdline 2>/dev/null || missing_params+=("cgroup_enable=memory")
        grep -q "swapaccount=1" /proc/cmdline 2>/dev/null || missing_params+=("swapaccount=1")
        grep -q "systemd.unified_cgroup_hierarchy=0" /proc/cmdline 2>/dev/null || missing_params+=("systemd.unified_cgroup_hierarchy=0")
    fi
    
    if [ ${#missing_params[@]} -eq 0 ]; then
        return 0
    fi
    
    local current_grub
    current_grub=$(get_current_grub_line)
    local new_grub="$current_grub"
    for param in "${missing_params[@]}"; do
        new_grub="$new_grub $param"
    done
    new_grub=$(echo "$new_grub" | sed 's/  */ /g' | sed 's/^ //')
    
    echo ""
    echo -e "${YELLOW}╔════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${YELLOW}║               KERNEL PARAMETERS REQUIRED (cgroup v1)              ║${NC}"
    echo -e "${YELLOW}╠════════════════════════════════════════════════════════════════════╣${NC}"
    echo -e "${YELLOW}║  Missing: ${RED}${missing_params[*]}${NC}"
    echo -e "${YELLOW}║                                                                    ║${NC}"
    echo -e "${YELLOW}║  Current GRUB line:                                                ║${NC}"
    echo -e "   ${BLUE}GRUB_CMDLINE_LINUX_DEFAULT=\"$current_grub\"${NC}"
    echo ""
    echo -e "${YELLOW}║  Replace with:                                                     ║${NC}"
    echo -e "   ${GREEN}GRUB_CMDLINE_LINUX_DEFAULT=\"$new_grub\"${NC}"
    echo ""
    echo -e "${YELLOW}║  Steps:                                                            ║${NC}"
    echo -e "${YELLOW}║  1. ${NC}sudo nano /etc/default/grub"
    echo -e "${YELLOW}║  2. ${NC}Change GRUB_CMDLINE_LINUX_DEFAULT to the line above"
    echo -e "${YELLOW}║  3. ${NC}sudo update-grub"
    echo -e "${YELLOW}║  4. ${NC}sudo reboot"
    echo -e "${YELLOW}║                                                                    ║${NC}"
    echo -e "${YELLOW}║  Alternatively, upgrade to kernel 5.19+ for cgroup v2 (no params)  ║${NC}"
    echo -e "${YELLOW}╚════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

check_docker() {
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed"
        exit 1
    fi
    
    if ! docker info &> /dev/null; then
        log_error "Docker daemon is not running or you don't have permission"
        echo -e "${YELLOW}Please run with sudo:${NC}"
        echo "  sudo ./domjudge.sh"
        exit 1
    fi
    
    if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
        log_error "Docker Compose is not installed"
        exit 1
    fi
}

docker_compose_cmd() {
    if docker compose version &> /dev/null 2>&1; then
        docker compose "$@"
    else
        docker-compose "$@"
    fi
}

generate_password() {
    # Generate a random alphanumeric password (no special chars to avoid YAML/SQL issues)
    head -c 32 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 20
}

wait_for_container() {
    local container=$1
    local max_wait=${2:-60}
    local waited=0
    
    log_info "Waiting for $container to be ready..."
    
    while [ $waited -lt $max_wait ]; do
        if docker inspect --format='{{.State.Health.Status}}' "$container" 2>/dev/null | grep -q "healthy"; then
            return 0
        fi
        
        if docker inspect --format='{{.State.Running}}' "$container" 2>/dev/null | grep -q "true"; then
            # No healthcheck, just check if running
            sleep 3
            return 0
        fi
        
        sleep 2
        waited=$((waited + 2))
    done
    
    log_warn "Timeout waiting for $container (may still be starting)"
    return 1
}

extract_admin_password() {
    local password
    password=$(docker exec domserver cat /opt/domjudge/domserver/etc/initial_admin_password.secret 2>/dev/null | tr -d '\n\r')
    echo "$password"
}

extract_judgehost_password() {
    local secret
    # Get lines not starting with #, take the last one, print 4th column
    docker exec domserver cat /opt/domjudge/domserver/etc/restapi.secret 2>/dev/null | grep -v '^#' | tail -n 1 | awk '{print $4}' | tr -d '\n\r'
}

# The DOMserver writes new random passwords into its secret files every time the
# container is recreated, but the database keeps the old ones. So after a
# --down, the saved passwords are the right ones. Check them before using them.
# Call this only after wait_for_web, or a server that is still starting looks like
# a wrong password.
saved_credentials_work() {
    [ -f "$CREDENTIALS_FILE" ] || return 1
    local saved code
    saved=$(grep '^JUDGEHOST_PASSWORD=' "$CREDENTIALS_FILE" | cut -d= -f2-)
    [ -n "$saved" ] || return 1
    code=$(docker exec domserver curl -s -o /dev/null -w '%{http_code}' \
        -u "judgehost:$saved" http://localhost/api/v4/user 2>/dev/null) || return 1
    [ "$code" = "200" ]
}

# Poll the API until the DOMserver answers (it does so only after its database setup)
wait_for_web() {
    local max_wait=${1:-90}
    local waited=0
    while [ $waited -lt $max_wait ]; do
        if curl -s -o /dev/null -w '%{http_code}' http://localhost/api 2>/dev/null | grep -q "200\|301\|302"; then
            return 0
        fi
        sleep 3
        waited=$((waited + 3))
        # Show progress every 15 seconds
        if [ $((waited % 15)) -eq 0 ]; then
            log_info "Still waiting... (${waited}s elapsed)"
        fi
    done
    return 1
}

save_credentials() {
    local admin_pass=$1
    local judgehost_pass=$2
    
    cat > "$CREDENTIALS_FILE" << EOF
# DomJudge Credentials
# Generated: $(date)
# ─────────────────────────────────────────────

ADMIN_USERNAME=admin
ADMIN_PASSWORD=$admin_pass

JUDGEHOST_USERNAME=judgehost
JUDGEHOST_PASSWORD=$judgehost_pass

WEB_URL=http://localhost:80

# To view these again: ./domjudge.sh --status
EOF
    chmod 600 "$CREDENTIALS_FILE"
}

check_containers_health() {
    echo ""
    log_info "Checking container health..."
    sleep 2
    
    local all_healthy=true
    local tz=$(grep "TIMEZONE=" "$ENV_FILE" 2>/dev/null | cut -d= -f2)
    
    # Check mariadb
    local db_status=$(docker inspect --format='{{.State.Health.Status}}' mariadb 2>/dev/null || echo "not found")
    if [ "$db_status" = "healthy" ]; then
        log_success "MariaDB: Healthy"
    elif [ "$db_status" = "not found" ]; then
        log_error "MariaDB: Not found"
        all_healthy=false
    else
        log_warn "MariaDB: $db_status"
        all_healthy=false
    fi
    
    # Check domserver
    local dom_status=$(docker inspect --format='{{.State.Health.Status}}' domserver 2>/dev/null || echo "not found")
    if [ "$dom_status" = "healthy" ]; then
        log_success "DOMserver: Healthy (Timezone: ${tz:-Unknown})"
    elif [ "$dom_status" = "not found" ]; then
        log_error "DOMserver: Not found"
        all_healthy=false
    else
        log_error "DOMserver: $dom_status"
        all_healthy=false
    fi
    
    # Check judgehosts
    local jh_containers
    jh_containers=$(docker ps -a --filter "name=judgehost" --format "{{.Names}}" 2>/dev/null | sort -t- -k2 -n)
    
    if [ -z "$jh_containers" ]; then
        log_warn "No judgehost containers found"
        all_healthy=false
    else
        echo ""
        echo -e "${BLUE}Judgehost Status:${NC}"
        printf "%-15s %-10s %-15s %-40s\n" "Name" "ID" "Status" "Message"
        echo "────────────────────────────────────────────────────────────────────────────────"
        
        for i in $jh_containers; do
            local id=${i##*-}
            local status=$(docker inspect --format='{{.State.Status}}' $i 2>/dev/null)
            local exit_code=$(docker inspect --format='{{.State.ExitCode}}' $i 2>/dev/null)
            local cgroupns=$(docker inspect --format='{{.HostConfig.CgroupnsMode}}' $i 2>/dev/null)
            local status_color=$GREEN
            local msg="OK"
            
            if [ "$status" != "running" ]; then
                all_healthy=false
                status_color=$RED
                local error_log
                error_log=$(docker logs --tail 3 $i 2>&1 | grep -i "error\|fail\|cgroup" | head -1 | tr -d '\n' | cut -c 1-40)
                if [[ -z "$error_log" ]]; then error_log="Exited (Code: $exit_code)"; fi
                msg="$error_log"
            elif [ "$cgroupns" != "host" ]; then
                msg="${YELLOW}Warning: cgroupns=$cgroupns (should be host)${NC}"
            fi
            
            printf "%-15s %-10s ${status_color}%-15s${NC} %-40s\n" "$i" "$id" "${status^}" "$msg"
        done
    fi
    
    if [ "$all_healthy" = false ]; then
        echo ""
        log_warn "Some containers are not healthy. Check logs with: docker logs <container_name>"
        
        # Check for cgroup errors in judgehost logs
        if docker logs judgehost-0 2>&1 | grep -qi "cgroup"; then
            echo ""
            echo -e "${RED}Possible cgroup issue detected. Run: sudo ./domjudge.sh --check${NC}"
        fi
        # Check for auth errors
        if docker logs judgehost-0 2>&1 | grep -qi "401\|403\|unauthorized\|forbidden"; then
            echo ""
            echo -e "${RED}Authentication error detected. Run: sudo ./domjudge.sh --password-reset${NC}"
        fi
    fi
}

show_status() {
    print_banner
    
    check_containers_health
    
    echo ""
    if [ -f "$CREDENTIALS_FILE" ]; then
        echo -e "${BLUE}Credentials:${NC}"
        echo "────────────────────────────────────────────────────────────────────────────────"
        cat "$CREDENTIALS_FILE" | grep -v "^#" | grep -v "^$"
    else
        echo -e "${YELLOW}Credentials file not found. Run start first.${NC}"
    fi
    echo ""
}

generate_compose_file() {
    local num_judges=$1
    
    log_info "Generating docker-compose.yml with $num_judges judgehost(s)..."
    
    cat > "$COMPOSE_FILE" << 'COMPOSE_HEADER'
# DomJudge Docker Compose
# Auto-generated by domjudge.sh
# Judgehosts use password from .env file

networks:
  domjudge:
    name: domjudge

services:
  mariadb:
    container_name: mariadb
    image: mariadb:latest
    networks:
      - domjudge
    ports:
      - "127.0.0.1:13306:3306"
    restart: unless-stopped
    volumes:
      - mariadb-data:/var/lib/mysql
    environment:
      MYSQL_ROOT_PASSWORD: ${MYSQL_ROOT_PASSWORD:-rootpw}
      MYSQL_USER: ${MYSQL_USER:-domjudge}
      MYSQL_PASSWORD: ${MYSQL_PASSWORD:-djpw}
      MYSQL_DATABASE: ${MYSQL_DATABASE:-domjudge}
    command: --max-connections=1000 --innodb_snapshot_isolation=OFF --max-allowed-packet=512M
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 10s
      timeout: 5s
      retries: 5

  domserver:
    container_name: domserver
    image: domjudge/domserver:latest
    networks:
      - domjudge
    ports:
      - "80:80"
    restart: unless-stopped
    depends_on:
      mariadb:
        condition: service_healthy
    environment:
      CONTAINER_TIMEZONE: ${TIMEZONE:-Asia/Karachi}
      MYSQL_HOST: mariadb
      MYSQL_USER: ${MYSQL_USER:-domjudge}
      MYSQL_DATABASE: ${MYSQL_DATABASE:-domjudge}
      MYSQL_PASSWORD: ${MYSQL_PASSWORD:-djpw}
      MYSQL_ROOT_PASSWORD: ${MYSQL_ROOT_PASSWORD:-rootpw}
COMPOSE_HEADER

    # Generate judgehost services
    for i in $(seq 0 $((num_judges - 1))); do
        cat >> "$COMPOSE_FILE" << EOF

  judgehost-$i:
    container_name: judgehost-$i
    image: domjudge/judgehost:latest
    privileged: true
    hostname: judgehost
    cgroup: host
    networks:
      - domjudge
    depends_on:
      - domserver
    volumes:
      - /sys/fs/cgroup:/sys/fs/cgroup
    environment:
      DAEMON_ID: $i
      CONTAINER_TIMEZONE: \${TIMEZONE}
      DOMSERVER_BASEURL: http://domserver/
      JUDGEDAEMON_PASSWORD: \${JUDGEHOST_PASSWORD}
    restart: unless-stopped
EOF
    done

    # Add volumes section
    cat >> "$COMPOSE_FILE" << 'COMPOSE_FOOTER'

volumes:
  mariadb-data: {}
COMPOSE_FOOTER

    log_success "Generated docker-compose.yml"
}

create_env_file() {
    local tz
    tz=$(detect_timezone)
    
    if [ ! -f "$ENV_FILE" ]; then
        local db_root_pw
        local db_user_pw
        db_root_pw=$(generate_password)
        db_user_pw=$(generate_password)
        
        log_info "Creating .env file with generated passwords..."
        log_info "Detected timezone: $tz"
        cat > "$ENV_FILE" << EOF
# DomJudge Environment Configuration
# Generated: $(date)

# Database (auto-generated passwords)
MYSQL_ROOT_PASSWORD=$db_root_pw
MYSQL_USER=domjudge
MYSQL_PASSWORD=$db_user_pw
MYSQL_DATABASE=domjudge

# Timezone (auto-detected)
TIMEZONE=$tz

# Judgehost password (will be updated after domserver starts)
JUDGEHOST_PASSWORD=placeholder
EOF
        chmod 600 "$ENV_FILE"
        log_success "Created .env file"
    fi
}

update_judgehost_password() {
    local password=$1
    
    if [ -f "$ENV_FILE" ]; then
        # Update password in .env file
        if grep -q "JUDGEHOST_PASSWORD" "$ENV_FILE"; then
            sed -i "s#JUDGEHOST_PASSWORD=.*#JUDGEHOST_PASSWORD=$password#" "$ENV_FILE"
        else
            echo "JUDGEHOST_PASSWORD=$password" >> "$ENV_FILE"
        fi
        log_success "Updated judgehost password in .env"
    fi
}

stop_containers() {
    log_info "Stopping all DomJudge containers..."
    
    # Try compose first
    if [ -f "$COMPOSE_FILE" ]; then
        cd "$DOCKER_DIR"
        docker_compose_cmd -f "$COMPOSE_FILE" down 2>/dev/null || true
    fi
    
    # Also stop any orphaned containers by name (in case compose didn't create them)
    local orphans=""
    for name in mariadb domserver; do
        if docker inspect "$name" &>/dev/null; then
            docker stop "$name" 2>/dev/null || true
            docker rm "$name" 2>/dev/null || true
            orphans="$orphans $name"
        fi
    done
    local jh_containers
    jh_containers=$(docker ps -a --filter "name=judgehost" --format "{{.Names}}" 2>/dev/null)
    if [ -n "$jh_containers" ]; then
        echo "$jh_containers" | xargs docker stop 2>/dev/null || true
        echo "$jh_containers" | xargs docker rm 2>/dev/null || true
        orphans="$orphans $jh_containers"
    fi
    
    if [ -n "$orphans" ]; then
        log_info "Cleaned up containers:$orphans"
    fi
    
    log_success "Containers stopped"
}

reset_passwords() {
    print_banner
    
    # Check domserver is running
    if ! docker inspect --format='{{.State.Running}}' domserver 2>/dev/null | grep -q "true"; then
        log_error "DOMserver is not running. Start DomJudge first."
        exit 1
    fi
    
    log_info "Resetting passwords..."
    
    # Reset admin password
    local new_admin_pass
    new_admin_pass=$(docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password admin 2>/dev/null | grep -oP '(?<=password: ).*' | tr -d '\n\r')
    if [ -z "$new_admin_pass" ]; then
        # Fallback: try extracting differently
        new_admin_pass=$(docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password admin 2>&1 | tail -1 | awk '{print $NF}' | tr -d '\n\r')
    fi
    
    if [ -n "$new_admin_pass" ]; then
        log_success "Admin password reset"
    else
        log_error "Failed to reset admin password"
        log_info "Try manually: docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password admin"
    fi
    
    # Reset judgehost password
    local new_jh_pass
    new_jh_pass=$(docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password judgehost 2>/dev/null | grep -oP '(?<=password: ).*' | tr -d '\n\r')
    if [ -z "$new_jh_pass" ]; then
        new_jh_pass=$(docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password judgehost 2>&1 | tail -1 | awk '{print $NF}' | tr -d '\n\r')
    fi
    
    if [ -n "$new_jh_pass" ]; then
        log_success "Judgehost password reset"
        update_judgehost_password "$new_jh_pass"
        save_credentials "$new_admin_pass" "$new_jh_pass"
        
        # Restart judgehosts to pick up new password
        log_info "Restarting judgehosts with new password..."
        if [ -f "$COMPOSE_FILE" ]; then
            cd "$DOCKER_DIR"
            docker_compose_cmd -f "$COMPOSE_FILE" up -d --force-recreate --no-deps $(docker ps -a --filter "name=judgehost" --format "{{.Names}}" 2>/dev/null | tr '\n' ' ') 2>/dev/null || true
        fi
    else
        log_error "Failed to reset judgehost password"
        log_info "Try via web panel: http://localhost/jury/users/2 → Edit → Set password → Save"
        log_info "Then update docker/.env JUDGEHOST_PASSWORD and restart judgehosts"
    fi
    
    echo ""
    echo -e "${GREEN}New credentials:${NC}"
    echo -e "  Admin:     ${GREEN}admin${NC} / ${GREEN}${new_admin_pass:-FAILED}${NC}"
    echo -e "  Judgehost: ${GREEN}judgehost${NC} / ${GREEN}${new_jh_pass:-FAILED}${NC}"
    echo ""
    echo -e "  Saved to: ${YELLOW}$CREDENTIALS_FILE${NC}"
    echo ""
    echo -e "  ${BLUE}You can also change passwords via the web panel:${NC}"
    echo -e "  http://localhost/jury/users → select user → Edit → Save"
    echo ""
}

handle_existing_containers() {
    # Check for existing DomJudge containers that might conflict
    local existing=""
    for name in mariadb domserver; do
        if docker inspect "$name" &>/dev/null; then
            existing="$existing $name"
        fi
    done
    local existing_jh
    existing_jh=$(docker ps -a --filter "name=judgehost" --format "{{.Names}}" 2>/dev/null | head -5)
    if [ -n "$existing_jh" ]; then
        existing="$existing $existing_jh"
    fi
    
    if [ -z "$existing" ]; then
        return 0  # No conflicts
    fi
    
    # Check if they're OUR containers (created by compose in our docker dir)
    local our_project=false
    if [ -f "$COMPOSE_FILE" ]; then
        # If compose file exists and containers match, they're ours
        our_project=true
    fi
    
    log_warn "Found existing containers:$existing"
    
    if [ "$our_project" = true ]; then
        log_info "These appear to be from a previous run. Will adopt and update them."
        return 0
    fi
    
    echo ""
    echo -e "${YELLOW}Existing containers detected that may conflict with DomJudge.${NC}"
    echo -e "These were not created by this script."
    echo ""
    echo "Options:"
    echo "  1. Stop & remove them (data in Docker volumes is preserved)"
    echo "  2. Abort (so you can handle them manually)"
    echo ""
    read -p "Remove conflicting containers? [y/N] " answer
    if [[ "$answer" =~ ^[Yy] ]]; then
        log_info "Removing conflicting containers..."
        for name in mariadb domserver; do
            docker rm -f "$name" 2>/dev/null || true
        done
        if [ -n "$existing_jh" ]; then
            echo "$existing_jh" | xargs docker rm -f 2>/dev/null || true
        fi
        docker network rm domjudge 2>/dev/null || true
        log_success "Conflicting containers removed"
    else
        log_info "Aborted. Remove containers manually or use: sudo ./domjudge.sh --reset"
        exit 0
    fi
}

start_domjudge() {
    local num_judges=$1
    
    print_banner
    
    # Check prerequisites
    check_docker
    check_cgroups
    
    # Handle any existing conflicting containers (only if not resetting — reset handles its own cleanup)
    if [ "$RESET_DB" != true ]; then
        handle_existing_containers
    fi
    
    # Create docker directory if needed
    mkdir -p "$DOCKER_DIR"
    cd "$DOCKER_DIR"
    
    # Check if domserver is already running
    local domserver_running=false
    if docker inspect --format='{{.State.Running}}' domserver 2>/dev/null | grep -q "true"; then
        domserver_running=true
    fi
    
    # Handle reset request
    if [ "$RESET_DB" = true ]; then
        if [ "$FORCE_RESET" != true ]; then
            echo ""
            echo -e "${RED}╔═══════════════════════════════════════════════════════════════╗${NC}"
            echo -e "${RED}║                         ⚠️  WARNING ⚠️                          ║${NC}"
            echo -e "${RED}║     This will DELETE ALL DATA including contests, teams,      ║${NC}"
            echo -e "${RED}║    submissions, and judging history. This cannot be undone!   ║${NC}"
            echo -e "${RED}╚═══════════════════════════════════════════════════════════════╝${NC}"
            echo ""
            read -p "Type 'yes' to confirm reset: " confirm
            if [ "$confirm" != "yes" ]; then
                log_info "Reset cancelled."
                exit 0
            fi
        else
            log_warn "Force reset — skipping confirmation"
        fi
        
        log_warn "Resetting all DomJudge data..."
        
        # Stop compose if exists
        docker_compose_cmd -f "$COMPOSE_FILE" down --volumes --remove-orphans 2>/dev/null || true
        
        # Forcefully remove containers by name (regardless of which project created them)
        log_info "Removing containers..."
        docker rm -f mariadb domserver 2>/dev/null || true
        # Remove all judgehost containers in one call
        local jh_containers
        jh_containers=$(docker ps -a --filter "name=judgehost" --format "{{.ID}}" 2>/dev/null)
        if [ -n "$jh_containers" ]; then
            echo "$jh_containers" | xargs docker rm -f 2>/dev/null || true
        fi
        
        # Remove network
        docker network rm domjudge 2>/dev/null || true
        
        # Remove volumes
        log_info "Removing volumes..."
        docker volume rm server-files_mariadb-data docker_mariadb-data mariadb-data 2>/dev/null || true
        
        # Remove generated files
        rm -f "$CREDENTIALS_FILE" "$ENV_FILE" "$COMPOSE_FILE"
        domserver_running=false
        
        log_success "Reset complete"
    fi
    
    # If already running, just ensure judgehosts are up
    if [ "$domserver_running" = true ]; then
        log_info "DomJudge is already running."
        
        # Load existing credentials if available
        if [ -f "$CREDENTIALS_FILE" ]; then
            log_info "Using existing credentials from $CREDENTIALS_FILE"
        fi
        
        # Generate compose file for correct number of judgehosts
        generate_compose_file "$num_judges"
        
        # Start any stopped judgehosts
        log_info "Ensuring $num_judges judgehost(s) are running..."
        if ! docker_compose_cmd -f "$COMPOSE_FILE" up -d --remove-orphans 2>&1; then
            echo ""
            log_error "Failed to start containers. Conflicting containers may exist."
            echo ""
            echo "Solutions:"
            echo "  - Run: sudo ./domjudge.sh --reset"
            echo "    (WARNING: This deletes ALL data)"
            echo ""
            echo "  - Or manually remove conflicting containers:"
            echo "    docker rm -f mariadb domserver"
            echo "    docker network rm domjudge"
            exit 1
        fi
        
        show_status
        return 0
    fi
    
    # Fresh start - generate files
    log_info "Starting fresh DomJudge with $num_judges judgehost(s)..."
    create_env_file
    generate_compose_file "$num_judges"
    
    # Try to start containers
    log_info "Starting MariaDB and DOMserver..."
    if ! docker_compose_cmd -f "$COMPOSE_FILE" up -d mariadb domserver --remove-orphans 2>&1; then
        echo ""
        log_error "Failed to start containers. This usually means:"
        echo "  1. Containers with the same name exist from a previous setup"
        echo "  2. The network 'domjudge' is in use by another project"
        echo ""
        echo "Solutions:"
        echo "  - Run: sudo ./domjudge.sh --reset"
        echo "    (WARNING: This deletes ALL data)"
        echo ""
        echo "  - Or manually remove conflicting containers:"
        echo "    docker rm -f mariadb domserver"
        echo "    docker network rm domjudge"
        exit 1
    fi
    
    # Wait for domserver to be healthy
    wait_for_container "domserver" 120 || true
    
    # The passwords can only be read and checked once the server answers
    log_info "Waiting for the DOMserver to finish its setup..."
    if ! wait_for_web 180; then
        log_error "The DOMserver did not answer within 180s. Nothing was overwritten."
        echo "Check: sudo docker logs domserver"
        echo "Then run this script again."
        exit 1
    fi
    
    # Extract passwords
    log_info "Extracting credentials..."
    local admin_pass
    local judgehost_pass
    
    if saved_credentials_work; then
        log_info "Existing database found, keeping the saved passwords from $CREDENTIALS_FILE"
        admin_pass=$(grep '^ADMIN_PASSWORD=' "$CREDENTIALS_FILE" | cut -d= -f2-)
        judgehost_pass=$(grep '^JUDGEHOST_PASSWORD=' "$CREDENTIALS_FILE" | cut -d= -f2-)
    else
        admin_pass=$(extract_admin_password)
        judgehost_pass=$(extract_judgehost_password)
    fi
    
    if [ -z "$admin_pass" ]; then
        log_warn "Could not extract admin password (container may still be initializing)"
        admin_pass="(check: docker exec domserver cat /opt/domjudge/domserver/etc/initial_admin_password.secret)"
    fi
    
    if [ -z "$judgehost_pass" ]; then
        log_error "Could not extract judgehost password"
        echo "Try: docker exec domserver cat /opt/domjudge/domserver/etc/restapi.secret"
        exit 1
    fi
    
    # Update env file with actual judgehost password
    update_judgehost_password "$judgehost_pass"
    
    # Save credentials
    save_credentials "$admin_pass" "$judgehost_pass"
    
    # Start judgehosts
    log_info "Starting $num_judges judgehost(s)..."
    docker_compose_cmd -f "$COMPOSE_FILE" up -d --remove-orphans
    
    # Wait for DomJudge to actually be ready (poll the web interface)
    echo ""
    log_info "Waiting for DomJudge web interface to become ready..."
    local ready=false
    local max_wait=90
    if wait_for_web "$max_wait"; then
        ready=true
    fi
    
    echo ""
    if [ "$ready" = true ]; then
        echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
        echo -e "${GREEN}                    DomJudge is running!                        ${NC}"
        echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
    else
        echo -e "${YELLOW}════════════════════════════════════════════════════════════════${NC}"
        echo -e "${YELLOW}             DomJudge is starting (not fully ready yet)          ${NC}"
        echo -e "${YELLOW}════════════════════════════════════════════════════════════════${NC}"
        log_warn "The web interface didn't respond within ${max_wait}s."
        log_warn "It may still be initializing. Check: sudo docker logs domserver"
    fi
    echo ""
    echo -e "  ${BLUE}Web Interface:${NC}  http://localhost:80"
    echo -e "  ${BLUE}Timezone:${NC}       $(grep "TIMEZONE=" "$ENV_FILE" 2>/dev/null | cut -d= -f2)"
    echo ""
    echo -e "  ${BLUE}Admin Login:${NC}"
    echo -e "    Username: ${GREEN}admin${NC}"
    echo -e "    Password: ${GREEN}$admin_pass${NC}"
    echo ""
    echo -e "  ${BLUE}Judgehosts:${NC}     $num_judges configured"
    echo ""
    echo -e "  Credentials saved to: ${YELLOW}$CREDENTIALS_FILE${NC}"
    echo ""
    echo -e "  ${BLUE}Useful commands:${NC}"
    echo -e "    sudo ./domjudge.sh --status          Show health and credentials"
    echo -e "    sudo ./domjudge.sh --password-reset  Reset passwords"
    echo -e "    sudo ./domjudge.sh --down            Stop all containers"
    echo ""
    echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
}

# -----------------------------------------------------------------------------
# Demo: replay the examples from the blog series and check every answer
# -----------------------------------------------------------------------------

show_demo_help() {
    cat << EOF
Replay the examples from the blog posts against a running server and check
every answer. Use a practice server, not one with a real contest on it.

Usage: $(basename "$0") demo NAME [MODE]

  demo people              Part 2: organizations, categories, teams, logins
  demo people check        Only log in with every account from the last run
  demo problems            Part 3: five problems, every jury verdict
  demo problems check      Only compare the verdicts again
  demo contest             Part 4: import with curl, then a dry run
  demo contest import      Part 4: the same with import-contest (needs docker)
  demo contest check       Only verify and dry run (needs DJ_PASSWORDS)
  demo contest-day         Part 5: a whole contest day with four teams
  demo backup              Part 5: back up and test the restore (needs docker)

Run each demo once per server: DOMjudge refuses duplicate contests and
problems. "contest" and "contest-day" use the same two problems, so run only
one of them per server.

Variables (all optional):
  DJ_URL              Server address (default: http://localhost)
  DJ_ADMIN_PASSWORD   Admin password (default: read from DJ_CREDENTIALS)
  DJ_CREDENTIALS      File with an ADMIN_PASSWORD= line (default: docker/.credentials)
  OUT                 Output folder (default: ./domjudge-demo/NAME)
  DJ_PASSWORDS        passwords.tsv for the "check" modes
  DJ_TIMEOUT          problems: seconds to wait for all verdicts (default: 900)
  DJ_CONTAINER        contest import: domserver container (default: domserver)
  DJ_DOCKER           contest import: docker command (default: docker)
  DJ_DB_CONTAINER     backup: database container (default: mariadb)
  DJ_WEB_CONTAINER    backup: domserver container (default: domserver)
  EXPECTED_IP_PREFIX  contest-day, backup: expected addresses (default: 172.18.)
  JUDGEHOST           contest-day: judgehost to switch off and on (default: last)
  KEEP_DUMP           backup: 0 deletes the backup afterwards

Passwords for the demo accounts are generated at run time, saved in
passwords.tsv in the output folder (readable only by you) and never printed.
EOF
}

# Shared by all demos: settings, password and helper functions. Every demo runs
# in a subshell, so nothing here affects the rest of the script.
demo_init() {
HERE="$SCRIPT_DIR/docs/blog/examples/$1"
CID="$2"
DJ_URL="${DJ_URL:-http://localhost}"
API="$DJ_URL/api/v4"
OUT="${OUT:-$PWD/domjudge-demo/$3}"
[ -d "$HERE" ] || { log_error "Example files not found: $HERE"; exit 2; }

if [ "$MODE" != ops ]; then # the backup demo only talks to the containers
if [ -z "${DJ_ADMIN_PASSWORD:-}" ]; then
  DJ_CREDENTIALS="${DJ_CREDENTIALS:-$CREDENTIALS_FILE}"
  [ -r "$DJ_CREDENTIALS" ] || {
    log_error "Cannot read $DJ_CREDENTIALS. Run with sudo, or set DJ_ADMIN_PASSWORD."; exit 2; }
  DJ_ADMIN_PASSWORD="$(grep '^ADMIN_PASSWORD=' "$DJ_CREDENTIALS" | cut -d= -f2-)"
fi
[ -n "$DJ_ADMIN_PASSWORD" ] || { log_error "No admin password"; exit 2; }
fi

for t in curl jq openssl base64 zip unzip gzip; do
  command -v "$t" >/dev/null || { log_error "Missing tool: $t"; exit 2; }
done
[ "$MODE" = ops ] || demo_server_check
mkdir -p "$OUT"
FAILS=0
}

# Stop before the first change unless this is a DOMjudge server and the admin
# login works.
demo_server_check() {
  local code
  curl -s -m 15 "$API/info" | jq -e '.domjudge // .provider.version' >/dev/null 2>&1 || {
    log_error "No DOMjudge server answers at $DJ_URL. Start it, or set DJ_URL."; exit 2; }
  code=$(curl -s -m 15 -o /dev/null -w '%{http_code}' -u "admin:$DJ_ADMIN_PASSWORD" "$API/user" || true)
  [ "$code" = 200 ] || {
    log_error "The admin login failed at $DJ_URL (HTTP $code). Check DJ_ADMIN_PASSWORD."; exit 2; }
}

step() { printf '\n===== %s =====\n' "$*"; }
fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }
get()  { curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$@"; }
newpw() { openssl rand -base64 12; }
pw()   { awk -F'\t' -v u="$1" '$1 == u { print $2 }' "$PW"; }

# call NAME EXPECTED_CODE curl-args...  (as admin, saves body to $OUT/NAME.txt)
call() {
  local name="$1" want="$2"; shift 2
  local code
  code=$(curl -s -o "$OUT/$name.txt" -w '%{http_code}' -u "admin:$DJ_ADMIN_PASSWORD" "$@")
  echo "[$code] $name  $(head -c 160 "$OUT/$name.txt" | tr '\n' ' ')"
  [ "$code" = "$want" ] || fail "$name returned $code, expected $want"
}

# expect NAME JQ-FILTER EXPECTED  (checks a value in a saved response)
expect() {
  local got
  got=$(jq -c "$2" "$OUT/$1.txt" 2>/dev/null || echo "?")
  echo "      $1 $2 = $got"
  [ "$got" = "$3" ] || fail "$1: $2 is $got, expected $3"
}

# web_login JAR USER PASS [extra curl args]  -> prints "CODE REDIRECT"
web_login() {
  local jar="$1" user="$2" pass="$3" token; shift 3
  rm -f "$jar"
  token=$(curl -s -c "$jar" "$DJ_URL/login" |
    sed -n 's/.*name="_csrf_token" value="\([^"]*\)".*/\1/p' | head -n1)
  curl -s -o /dev/null -w '%{http_code} %{redirect_url}' -b "$jar" -c "$jar" "$@" \
    --data-urlencode "_username=$user" --data-urlencode "_password=$pass" \
    --data-urlencode "_csrf_token=$token" "$DJ_URL/login"
}

# Part 2: import organizations, groups, teams and accounts (JSON and TSV),
# then test logins, self-registration and password generation.
# It changes auth_methods and the guests self-registration flag for a test and
# puts them back.
demo_people() (
set -euo pipefail
umask 077
MODE="$1"
demo_init part2 part2 "$2"
cleanup() {
  rm -f "$OUT"/accounts.json "$OUT"/accounts.tsv "$OUT"/bad-accounts-name.tsv \
    "$OUT"/put-*.json "$OUT"/reset-*.json "$OUT"/reimport-*.json \
    "$OUT"/generated-accounts.tsv "$OUT"/*.jar
}
trap cleanup EXIT
PW="${DJ_PASSWORDS:-$OUT/passwords.tsv}"
# login NAME EXPECTED_CODE USER PASS  (API basic auth: GET /api/v4/user)
login() {
  local name="$1" want="$2" user="$3" pass="$4" code
  code=$(curl -s -o "$OUT/$name.txt" -w '%{http_code}' -u "$user:$pass" "$API/user")
  echo "[$code] $name  login as $user"
  [ "$code" = "$want" ] || fail "$name: login as $user returned $code, expected $want"
}

check_logins() {
  step "Every account in $(basename "$PW") can log in"
  local u p
  while IFS=$'\t' read -r u p; do
    [ -n "$u" ] && login "login-$u" 200 "$u" "$p"
  done < "$PW"
}

if [ "$MODE" = check ]; then
  [ -r "$PW" ] || { echo "no passwords file $PW" >&2; exit 2; }
  check_logins
  echo; echo "failures: $FAILS"
  [ "$FAILS" -eq 0 ] && echo "PEOPLE CHECK OK"
  exit $(( FAILS > 0 ))
fi

# ---------------------------------------------------------------- api mode
step "Server and admin account"
call version 200 "$API/version"
call whoami 200 "$API/user"

step "Contest $CID (start time set to one minute ago)"
START=$(date -d '1 minute ago' '+%Y-%m-%dT%H:%M:%S%:z')
sed "s/^start-time: .*/start-time: \"$START\"/" "$HERE/contest.yaml" > "$OUT/contest.yaml"
call contest-create 200 -F "yaml=@$OUT/contest.yaml" "$API/contests"

step "JSON import, in order: organizations, groups, teams, accounts"
call import-organizations 200 -F "json=@$HERE/organizations.json" "$API/users/organizations"
call import-groups 200 -F "json=@$HERE/groups.json" "$API/users/groups"
call import-teams 200 -F "json=@$HERE/teams.json" "$API/users/teams"

: > "$PW"; chmod 600 "$PW"
for u in $(jq -r '.[].username' "$HERE/accounts.json"); do
  printf '%s\t%s\n' "$u" "$(newpw)" >> "$PW"
done
jq --rawfile pw "$PW" '
  ($pw | split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add) as $p
  | map(. + {password: $p[.username]})' "$HERE/accounts.json" > "$OUT/accounts.json"
chmod 600 "$OUT/accounts.json"
call import-accounts 200 -F "json=@$OUT/accounts.json" "$API/users/accounts"

step "What the import created"
call org-nuces 200 "$API/contests/$CID/organizations/NUCES"
expect org-nuces '.formal_name' '"FAST National University of Computer and Emerging Sciences"'
expect org-nuces '.country' '"PAK"'
call group-contestants 200 "$API/contests/$CID/groups/contestants"
expect group-contestants '[.name,.hidden,.sortorder,.color]' '["Contestants",false,0,"#e8f5e9"]'
call team-protrainers 200 "$API/contests/$CID/teams/protrainers"
expect team-protrainers '[.name,.label,.organization_id,.group_ids]' '["ProTrainers","R1","NUCES",["contestants"]]'
call team-redcoders 200 "$API/contests/$CID/teams/redcoders"
expect team-redcoders '[.name,.label,.organization_id,.group_ids]' '["Red Coders","R2","NUCES",["contestants"]]'
# ?team= takes the internal team id (the "teamid" field), not the external id.
RC_TEAMID=$(jq -r '.teamid' "$OUT/team-redcoders.txt")
call users-of-redcoders 200 "$API/users?team=$RC_TEAMID"
expect users-of-redcoders '[.[].username]|sort' '["studenta","studentb","studentc"]'
call user-hassaananwar 200 "$API/users/hassaananwar"
expect user-hassaananwar '[.name,.team_id,.roles]' '["Hassaan Anwar (22P-9160)","protrainers",["team"]]'
call user-judgea 200 "$API/users/judgea"
expect user-judgea '[(.roles|sort),(.team_id != null)]' '[["jury","team"],true]'
JTEAM=$(jq -r '.team_id' "$OUT/user-judgea.txt")
call team-of-judgea 200 "$API/teams/$JTEAM"
expect team-of-judgea '[.name,.group_ids,.hidden]' '["Judge A",["jury"],true]'
call user-balloona 200 "$API/users/balloona"
expect user-balloona '[.roles,.team_id]' '[["balloon"],null]'
call user-scorereader 200 "$API/users/scorereader"
expect user-scorereader '.roles' '["api_reader"]'

check_logins

step "Role limits: what each account may read"
code=$(curl -s -o "$OUT/role-team-users.txt" -w '%{http_code}' -u "studenta:$(pw studenta)" "$API/users")
echo "[$code] studenta GET /users"; [ "$code" = 403 ] || fail "studenta GET /users returned $code"
code=$(curl -s -o "$OUT/role-reader-users.txt" -w '%{http_code}' -u "scorereader:$(pw scorereader)" "$API/users")
echo "[$code] scorereader GET /users"; [ "$code" = 200 ] || fail "scorereader GET /users returned $code"
code=$(curl -s -o "$OUT/role-team-contests.txt" -w '%{http_code}' -u "studenta:$(pw studenta)" "$API/contests")
echo "[$code] studenta GET /contests"; [ "$code" = 200 ] || fail "studenta GET /contests returned $code"
expect role-team-contests "[.[].id] | index(\"$CID\") != null" 'true'

step "TSV import: groups.tsv, teams.tsv, accounts.tsv"
call import-groups-tsv 200 -F "tsv=@$HERE/groups.tsv" "$API/users/groups"
call import-teams-tsv 200 -F "tsv=@$HERE/teams.tsv" "$API/users/teams"
for u in team-101 team-102; do printf '%s\t%s\n' "$u" "$(newpw)" >> "$PW"; done
awk -F'\t' -v OFS='\t' 'NR == FNR { p[$1] = $2; next } $4 == "@GENERATED@" { $4 = p[$3] } { print }' \
  "$PW" "$HERE/accounts.tsv.in" > "$OUT/accounts.tsv"
chmod 600 "$OUT/accounts.tsv"
call import-accounts-tsv 200 -F "tsv=@$OUT/accounts.tsv" "$API/users/accounts"
call team-101 200 "$API/contests/$CID/teams/101"
expect team-101 '[.name,.group_ids,.organization_id]' '["ProTrainers Juniors",["juniors"],"NUCES"]'
call user-team-101 200 "$API/users/team-101"
expect user-team-101 '[.team_id,.roles]' '["101",["team"]]'
login login-team-101 200 team-101 "$(pw team-101)"
call orgs-after-tsv 200 "$API/contests/$CID/organizations"
expect orgs-after-tsv '[.[] | select(.name == "NUCES" or .id == "NUCES") | .id]' '["NUCES"]'

step "Import gotchas (each should be refused or behave as noted)"
printf 'accounts\t1\nteam\tRed Team\tredteam\t%s\n' "$(newpw)" > "$OUT/bad-accounts-name.tsv"
call bad-tsv-team-username 400 -F "tsv=@$OUT/bad-accounts-name.tsv" "$API/users/accounts"
printf 'File_Version\t3\njuniors\tJuniors\n' > "$OUT/bad-groups-version.tsv"
call bad-tsv-version 400 -F "tsv=@$OUT/bad-groups-version.tsv" "$API/users/groups"
printf 'accounts\t1\nteam\tToo Short\tteam-101\n' > "$OUT/bad-accounts-short.tsv"
call bad-tsv-short-line 400 -F "tsv=@$OUT/bad-accounts-short.tsv" "$API/users/accounts"
printf 'File_Version\t1\nNUCES\tNUCES\n' > "$OUT/organizations.tsv"
call bad-organizations-tsv 400 -F "tsv=@$OUT/organizations.tsv" "$API/users/organizations"
echo '[{"type": "superuser", "username": "rolecheck"}]' > "$OUT/bad-role.json"
call bad-json-role 400 -F "json=@$OUT/bad-role.json" "$API/users/accounts"
echo '[{"type": "team", "name": "No Username"}]' > "$OUT/bad-no-username.json"
call bad-json-no-username 400 -F "json=@$OUT/bad-no-username.json" "$API/users/accounts"
echo '[{"id": "red coders!", "name": "Bad Id", "group_ids": ["contestants"]}]' > "$OUT/bad-team-id.json"
call bad-json-team-id 400 -F "json=@$OUT/bad-team-id.json" "$API/users/teams"
echo '[{"type": "team", "username": "ghostuser", "team_id": "ghostteam"}]' > "$OUT/ghost.json"
call json-unknown-team 200 -F "json=@$OUT/ghost.json" "$API/users/accounts"
call ghost-team 200 "$API/teams/ghostteam"
expect ghost-team '.name' '"ghostteam - auto-create during import"'
call ghost-user 200 "$API/users/ghostuser"
expect ghost-user '.team_id' '"ghostteam"'
login login-ghostuser 401 ghostuser ""

step "API users: create, update, disable, reset passwords"
printf '%s\t%s\n' reserve1 "$(newpw)" >> "$PW"
call user-post-multipart 201 -F username=reserve1 -F "name=Reserve 1" \
  -F "password=$(pw reserve1)" -F team_id=protrainers -F 'roles[]=team' "$API/users"
login login-reserve1 200 reserve1 "$(pw reserve1)"
call user-put-multipart 400 -X PUT -F id=reserve1 -F username=reserve1 \
  -F 'roles[]=team' "$API/users/reserve1"

# GET, merge, PUT: keep every field, change only what you mean to change.
merged() {  # merged USER JQ-EXPR  -> full UpdateUser payload on stdout
  get "$API/users/$1" | jq "{id, username, name, email, ip, enabled, team_id, roles} | $2"
}
put_user() {  # put_user NAME USER JSON-FILE
  call "$1" 201 -X PUT -H 'Content-Type: application/json' --data "@$3" "$API/users/$2"
}

printf '%s\t%s\n' reserve1-new "$(newpw)" >> "$PW"
merged reserve1 ". + {password: \"$(pw reserve1-new)\"}" > "$OUT/put-reserve1.json"
chmod 600 "$OUT/put-reserve1.json"
put_user user-put-json-password reserve1 "$OUT/put-reserve1.json"
login login-reserve1-old 401 reserve1 "$(pw reserve1)"
login login-reserve1-new 200 reserve1 "$(pw reserve1-new)"

merged reserve1 '.' > "$OUT/put-reserve1-nopass.json"
put_user user-put-no-password reserve1 "$OUT/put-reserve1-nopass.json"
login login-after-put-no-password 401 reserve1 "$(pw reserve1-new)"

merged reserve1 ". + {password: \"$(pw reserve1-new)\", enabled: false}" > "$OUT/put-reserve1-off.json"
chmod 600 "$OUT/put-reserve1-off.json"
put_user user-put-disabled reserve1 "$OUT/put-reserve1-off.json"
expect user-put-disabled '.enabled' 'false'
login login-disabled 401 reserve1 "$(pw reserve1-new)"

merged reserve1 "del(.enabled) + {password: \"$(pw reserve1-new)\"}" > "$OUT/put-reserve1-noenabled.json"
chmod 600 "$OUT/put-reserve1-noenabled.json"
put_user user-put-enabled-omitted reserve1 "$OUT/put-reserve1-noenabled.json"
expect user-put-enabled-omitted '.enabled' 'true'
login login-reenabled 200 reserve1 "$(pw reserve1-new)"

merged reserve1 "del(.email, .ip) + {email: \"reserve1@example.org\", password: \"$(pw reserve1-new)\"}" > "$OUT/put-reserve1-email.json"
chmod 600 "$OUT/put-reserve1-email.json"
put_user user-put-email reserve1 "$OUT/put-reserve1-email.json"
merged reserve1 "del(.email) + {password: \"$(pw reserve1-new)\"}" > "$OUT/put-reserve1-noemail.json"
chmod 600 "$OUT/put-reserve1-noemail.json"
put_user user-put-email-omitted reserve1 "$OUT/put-reserve1-noemail.json"
expect user-put-email-omitted '.email' 'null'

echo '{"username": "reserve1", "roles": ["team"]}' > "$OUT/put-no-id.json"
call user-put-no-id 400 -X PUT -H 'Content-Type: application/json' --data "@$OUT/put-no-id.json" "$API/users/reserve1"

step "Re-importing an account without a password wipes it"
jq '[.[] | select(.username == "studentc") | del(.password)]' "$OUT/accounts.json" > "$OUT/reimport-studentc.json"
call reimport-no-password 200 -F "json=@$OUT/reimport-studentc.json" "$API/users/accounts"
login login-studentc-wiped 401 studentc "$(pw studentc)"
merged studentc ". + {password: \"$(pw studentc)\"}" > "$OUT/put-studentc.json"
chmod 600 "$OUT/put-studentc.json"
put_user studentc-restore studentc "$OUT/put-studentc.json"
login login-studentc-restored 200 studentc "$(pw studentc)"

step "Reset every team password of team redcoders (GET, merge, PUT per user)"
for u in $(get "$API/users?team=$RC_TEAMID" | jq -r '.[].username'); do
  printf '%s\t%s\n' "$u-reset" "$(newpw)" >> "$PW"
  merged "$u" ". + {password: \"$(pw "$u-reset")\"}" > "$OUT/reset-$u.json"
  chmod 600 "$OUT/reset-$u.json"
  put_user "reset-$u" "$u" "$OUT/reset-$u.json"
  login "login-$u-reset" 200 "$u" "$(pw "$u-reset")"
done
# Put the passwords from the import back, so "check" mode keeps working.
for u in studenta studentb studentc; do
  merged "$u" ". + {password: \"$(pw "$u")\"}" > "$OUT/reset-$u.json"
  put_user "reset-back-$u" "$u" "$OUT/reset-$u.json"
  rm -f "$OUT/reset-$u.json"
done
# Keep only the current password of each account in passwords.tsv.
sed -i '/-reset\t/d;/^reserve1\t/d;s/^reserve1-new\t/reserve1\t/' "$PW"
rm -f "$OUT"/put-*.json

step "API users: role mapping and refusals"
echo '{"username": "judgeb", "name": "Judge B", "roles": ["judge"]}' > "$OUT/post-judgeb.json"
call user-post-judge 201 -H 'Content-Type: application/json' --data "@$OUT/post-judgeb.json" "$API/users"
expect user-post-judge '.roles' '["jury"]'
echo '{"username": "feedreader", "name": "Feed Reader", "roles": ["cds"]}' > "$OUT/post-cds.json"
call user-post-cds 201 -H 'Content-Type: application/json' --data "@$OUT/post-cds.json" "$API/users"
expect user-post-cds '.roles|sort' '["api_reader","api_source_reader","api_writer"]'
echo '{"username": "studenta", "name": "Student A", "roles": ["team"]}' > "$OUT/post-dup.json"
call user-post-duplicate 400 -H 'Content-Type: application/json' --data "@$OUT/post-dup.json" "$API/users"
echo '{"username": "lostuser", "name": "Lost User", "team_id": "nosuchteam", "roles": ["team"]}' > "$OUT/post-noteam.json"
call user-post-unknown-team 400 -H 'Content-Type: application/json' --data "@$OUT/post-noteam.json" "$API/users"
echo '{"username": "rootuser", "name": "Root User", "roles": ["superuser"]}' > "$OUT/post-badrole.json"
call user-post-unknown-role 400 -H 'Content-Type: application/json' --data "@$OUT/post-badrole.json" "$API/users"
echo '{"username": "Bad Name", "name": "Bad Name", "roles": ["team"]}' > "$OUT/post-badname.json"
# The web form refuses a username with a space; the API accepts it.
call user-post-bad-username 201 -H 'Content-Type: application/json' --data "@$OUT/post-badname.json" "$API/users"
echo '{"username": "noname", "roles": ["team"]}' > "$OUT/post-noname.json"
call user-post-no-name 400 -H 'Content-Type: application/json' --data "@$OUT/post-noname.json" "$API/users"

step "API teams: create one, then try to change it"
cat > "$OUT/post-team.json" <<'JSON'
{"id": "uuvisitors", "name": "UU Visitors", "display_name": "UU Visitors",
 "group_ids": ["guests"], "organization_id": "UU"}
JSON
call team-post 201 -H 'Content-Type: application/json' --data "@$OUT/post-team.json" "$API/contests/$CID/teams"
expect team-post '[.id,.group_ids,.organization_id]' '["uuvisitors",["guests"],"UU"]'
# There is no PUT for teams, but POST with an existing id updates that team.
jq '. + {display_name: "UU Visitors (guests)"}' "$OUT/post-team.json" > "$OUT/post-team-again.json"
call team-post-again 201 -H 'Content-Type: application/json' --data "@$OUT/post-team-again.json" "$API/contests/$CID/teams"
expect team-post-again '[.id,.display_name]' '["uuvisitors","UU Visitors (guests)"]'
call team-count 200 "$API/contests/$CID/teams"
expect team-count '[.[] | select(.name == "UU Visitors")] | length' '1'
call team-put 405 -X PUT -H 'Content-Type: application/json' --data "@$OUT/post-team.json" "$API/contests/$CID/teams/uuvisitors"

step "API groups: PUT resets every field you leave out"
get "$API/contests/$CID/groups/guests" > "$OUT/guests-before.json"
echo '{"id": "guests", "name": "Guests", "sortorder": 2}' > "$OUT/put-guests-partial.json"
call group-put-partial 201 -X PUT -H 'Content-Type: application/json' \
  --data "@$OUT/put-guests-partial.json" "$API/contests/$CID/groups/guests"
expect group-put-partial '[.sortorder,.color]' '[2,null]'
jq '{id, name, hidden, icpc_id, sortorder, color, allow_self_registration}' "$OUT/guests-before.json" > "$OUT/put-guests-restore.json"
call group-put-restore 201 -X PUT -H 'Content-Type: application/json' \
  --data "@$OUT/put-guests-restore.json" "$API/contests/$CID/groups/guests"
expect group-put-restore '[.sortorder,.color]' '[1,"#fff3e0"]'

step "Self-registration"
code=$(curl -s -o "$OUT/register-off.txt" -w '%{http_code}' "$DJ_URL/register")
echo "[$code] register-off"; [ "$code" = 403 ] || fail "register-off returned $code, expected 403"
jq '. + {allow_self_registration: true}' "$OUT/put-guests-restore.json" > "$OUT/put-guests-selfreg.json"
call group-selfreg-on 201 -X PUT -H 'Content-Type: application/json' \
  --data "@$OUT/put-guests-selfreg.json" "$API/contests/$CID/groups/guests"
expect group-selfreg-on '.allow_self_registration' 'true'

register() {  # register NAME USERNAME TEAMNAME PASSWORD  -> "CODE REDIRECT"
  local jar="$OUT/$1.jar" token
  rm -f "$jar"
  curl -s -c "$jar" -o "$OUT/$1-form.html" "$DJ_URL/register"
  token=$(sed -n 's/.*name="user_registration\[_token\]" value="\([^"]*\)".*/\1/p' "$OUT/$1-form.html" | head -n1)
  curl -s -o "$OUT/$1.txt" -w '%{http_code} %{redirect_url}' -b "$jar" -c "$jar" \
    --data-urlencode "user_registration[username]=$2" \
    --data-urlencode "user_registration[teamName]=$3" \
    --data-urlencode "user_registration[affiliation]=none" \
    --data-urlencode "user_registration[plainPassword][first]=$4" \
    --data-urlencode "user_registration[plainPassword][second]=$4" \
    --data-urlencode "user_registration[_token]=$token" \
    "$DJ_URL/register"
}
SUFFIX=$(openssl rand -hex 3)
REG_USER="walkin$SUFFIX"
printf '%s\t%s\n' "$REG_USER" "$(newpw)" >> "$PW"
r=$(register register-ok "$REG_USER" "Walk-in $SUFFIX" "$(pw "$REG_USER")")
echo "[$r] register-ok"
case "$r" in "302 "*/login) ;; *) fail "register-ok: got $r, expected 302 to /login" ;; esac
grep -o 'name="user_registration\[[a-zA-Z]*\]' "$OUT/register-ok-form.html" | sort -u | sed 's/^/      form field: /'
login "login-$REG_USER" 200 "$REG_USER" "$(pw "$REG_USER")"
# Self-registered users get a random UUID as external id, so search by username.
REG_ID=$(get "$API/users" | jq -r --arg u "$REG_USER" '.[] | select(.username == $u) | .id')
echo "      external id of $REG_USER: $REG_ID"
call user-selfreg 200 "$API/users/$REG_ID"
expect user-selfreg '[.name,.roles]' "[\"$REG_USER\",[\"team\"]]"
REG_TEAM=$(jq -r '.team_id' "$OUT/user-selfreg.txt")
call team-selfreg 200 "$API/contests/$CID/teams/$REG_TEAM"
expect team-selfreg '[.name,.group_ids,.organization_id]' "[\"Walk-in $SUFFIX\",[\"guests\"],null]"
# 8 characters, below the minimum of 10 (min_password_length).
r=$(register register-short "walkshort$SUFFIX" "Short $SUFFIX" "$(openssl rand -hex 4)")
echo "[$r] register-short-password"
case "$r" in "302 "*/register) ;; *) fail "register-short: got $r, expected 302 to /register" ;; esac
n=$(get "$API/users" | jq --arg u "walkshort$SUFFIX" '[.[] | select(.username == $u)] | length')
echo "      users named walkshort$SUFFIX: $n"; [ "$n" = 0 ] || fail "short-password user was created"
r=$(register register-dup-team "walkdup$SUFFIX" "Red Coders" "$(newpw)")
echo "[$r] register-duplicate-team-name"
[ "${r%% *}" = 422 ] || fail "register-dup-team: got $r, expected 422 (form shown again)"
grep -o 'This team name is already in use.' "$OUT/register-dup-team.txt" | head -n1 | sed 's/^/      /'
call group-selfreg-off 201 -X PUT -H 'Content-Type: application/json' \
  --data "@$OUT/put-guests-restore.json" "$API/contests/$CID/groups/guests"
expect group-selfreg-off '.allow_self_registration' 'false'
code=$(curl -s -o /dev/null -w '%{http_code}' "$DJ_URL/register")
echo "[$code] register-off-again"; [ "$code" = 403 ] || fail "register-off-again returned $code"

step "Form login (the login page, with its CSRF token)"
r=$(web_login "$OUT/web-studenta.jar" studenta "$(pw studenta)")
echo "[$r] web-login-studenta"
[ "${r%% *}" = 302 ] || fail "web-login-studenta: got $r"
code=$(curl -s -o "$OUT/web-team-page.txt" -w '%{http_code}' -b "$OUT/web-studenta.jar" "$DJ_URL/team")
echo "[$code] web-team-page"; [ "$code" = 200 ] || fail "web-team-page returned $code"
r=$(web_login "$OUT/web-wrong.jar" studenta "$(newpw)")
echo "[$r] web-login-wrong-password"
case "$r" in "302 "*/login) ;; *) fail "web-login-wrong: got $r, expected 302 to /login" ;; esac
code=$(curl -s -o /dev/null -w '%{http_code}' -b "$OUT/web-wrong.jar" "$DJ_URL/team")
echo "[$code] web-team-page-after-wrong-password"; [ "$code" = 302 ] || fail "team page after wrong password returned $code"

step "auth_methods: xheaders (config GET, merge, PUT, then put it back)"
xlogin() {  # xlogin NAME  -> "CODE REDIRECT" of POST /login with X-DOMjudge headers
  rm -f "$OUT/$1.jar"
  curl -s -o /dev/null -w '%{http_code} %{redirect_url}' -c "$OUT/$1.jar" \
    -H "X-DOMjudge-Login: studentb" \
    -H "X-DOMjudge-Pass: $(printf '%s' "$(pw studentb)" | base64)" \
    --data 'loginmethod=xheaders' "$DJ_URL/login"
}
r=$(xlogin xheaders-off); echo "[$r] xheaders-before-enabling"
code=$(curl -s -o /dev/null -w '%{http_code}' -b "$OUT/xheaders-off.jar" "$DJ_URL/team")
echo "[$code] team-page-after-xheaders-off"; [ "$code" = 302 ] || fail "xheaders worked while disabled ($code)"
get "$API/config" > "$OUT/config-before.txt"
expect config-before '.auth_methods' '[]'
jq '. + {auth_methods: ["xheaders"]}' "$OUT/config-before.txt" > "$OUT/config-xheaders.json"
call config-xheaders-on 200 -X PUT -H 'Content-Type: application/json' --data "@$OUT/config-xheaders.json" "$API/config"
expect config-xheaders-on '.auth_methods' '["xheaders"]'
r=$(xlogin xheaders-on); echo "[$r] xheaders-login"
[ "${r%% *}" = 302 ] || fail "xheaders-login: got $r"
code=$(curl -s -o /dev/null -w '%{http_code}' -b "$OUT/xheaders-on.jar" "$DJ_URL/team")
echo "[$code] team-page-after-xheaders"; [ "$code" = 200 ] || fail "team page after xheaders returned $code"
code=$(curl -s -o /dev/null -w '%{http_code}' -H "X-DOMjudge-Login: studentb" \
  -H "X-DOMjudge-Pass: $(printf '%s' "$(pw studentb)" | base64)" "$DJ_URL/team")
echo "[$code] xheaders-on-a-normal-page (only POST /login reads them)"
[ "$code" = 302 ] || fail "xheaders on GET /team returned $code"
call config-restore 200 -X PUT -H 'Content-Type: application/json' --data "@$OUT/config-before.txt" "$API/config"
expect config-restore '.auth_methods' '[]'

step "Jury > Users > Generate passwords: Teams without password"
login login-ghostuser-before 401 ghostuser ""
r=$(web_login "$OUT/web-admin.jar" admin "$DJ_ADMIN_PASSWORD")
echo "[$r] web-login-admin"
[ "${r%% *}" = 302 ] || fail "web-login-admin: got $r"
# The form has no CSRF token field: sending one is refused with 422.
code=$(curl -s -o "$OUT/generated-accounts.tsv" -D "$OUT/generate-headers.txt" -w '%{http_code}' \
  -b "$OUT/web-admin.jar" -c "$OUT/web-admin.jar" \
  --data-urlencode "generate_passwords[group][]=team_nopass" \
  --data-urlencode "generate_passwords[generate]=" "$DJ_URL/jury/users/generate-passwords")
chmod 600 "$OUT/generated-accounts.tsv"
echo "[$code] generate-passwords-team-nopass  $(grep -i '^content-disposition' "$OUT/generate-headers.txt" | tr -d '\r')"
[ "$code" = 200 ] || fail "generate-passwords returned $code"
echo "      rows (type, name, username): $(tail -n +2 "$OUT/generated-accounts.tsv" | cut -f1-3 | tr '\t\n' ' ;')"
GP=$(awk -F'\t' '$3 == "ghostuser" { print $4 }' "$OUT/generated-accounts.tsv")
[ -n "$GP" ] && printf 'ghostuser\t%s\n' "$GP" >> "$PW"
login login-ghostuser-after 200 ghostuser "$GP"
login login-studenta-untouched 200 studenta "$(pw studenta)"
unset GP

step "Visibility: which contests each team account sees"
for u in studenta team-101 hassaananwar; do
  code=$(curl -s -o "$OUT/contests-$u.txt" -w '%{http_code}' -u "$u:$(pw "$u")" "$API/contests")
  echo "[$code] contests-$u  $(jq -c '[.[].id]' "$OUT/contests-$u.txt")"
  expect "contests-$u" "[.[].id] | index(\"$CID\") != null" 'true'
done

echo
echo "passwords: $PW (mode 600, never printed)"
echo "failures: $FAILS"
[ "$FAILS" -eq 0 ] && echo "PEOPLE RUN OK"
exit $(( FAILS > 0 ))
)

# Part 3: upload the five problems, compare every jury verdict, then try the
# gotcha uploads. If admin has no team it creates (or resets) the jury account
# problemsetter, because jury solutions are only imported for a user with a team.
demo_problems() (
set -euo pipefail
MODE="$1"
demo_init part3 part3 "$2"
GCID=part3-gotchas
PROBLEMS="hello-exact circle-area any-pair guess big-sum"
TIMEOUT="${DJ_TIMEOUT:-900}"

# Account used for uploads; switched to "problemsetter" by setter().
UP_USER=admin
UP_PASS="$DJ_ADMIN_PASSWORD"

# call NAME EXPECTED_CODE curl-args...  (upload account, saves body to $OUT/NAME.txt)
call() {
  local name="$1" want="$2"; shift 2
  local code
  code=$(curl -s -o "$OUT/$name.txt" -w '%{http_code}' -u "$UP_USER:$UP_PASS" "$@")
  echo "[$code] $name"
  [ "$code" = "$want" ] || fail "$name returned $code, expected $want"
}

# Print the info / warning / danger messages of a problem upload.
messages() {
  jq -r '
    if type == "object" and has("messages") then
      (.messages | to_entries[] | .key as $k | .value[] | "  \($k): \(.)")
    elif type == "object" and has("message") then
      (.message | (fromjson? // .) |
        if type == "object" then (to_entries[] | .key as $k | .value[] | "  \($k): \(.)")
        else "  message: \(.)" end)
    else "  \(.)" end' "$OUT/$1.txt" 2>/dev/null || sed 's/^/  /' "$OUT/$1.txt"
}

# Folder name or @EXPECTED_RESULTS@ value -> API verdict code
code_of() {
  case "$1" in
    CORRECT) echo AC ;; WRONG-ANSWER) echo WA ;; TIMELIMIT) echo TLE ;;
    RUN-ERROR) echo RTE ;; COMPILER-ERROR) echo CE ;; NO-OUTPUT) echo NO ;;
    OUTPUT-LIMIT) echo OLE ;; *) echo "?$1" ;;
  esac
}
folder_result() {  # same remap as SubmissionService::PROBLEM_RESULT_REMAP
  local f; f="$(echo "$1" | tr '[:lower:]' '[:upper:]')"
  case "$f" in
    ACCEPTED) echo CORRECT ;; WRONG_ANSWER) echo WRONG-ANSWER ;;
    TIME_LIMIT_EXCEEDED) echo TIMELIMIT ;; RUN_TIME_ERROR) echo RUN-ERROR ;;
    COMPILER_ERROR) echo COMPILER-ERROR ;; NO_OUTPUT) echo NO-OUTPUT ;;
    OUTPUT_LIMIT) echo OUTPUT-LIMIT ;; *) echo "$f" ;;
  esac
}

preflight() {
  step "Preflight: server version and languages"
  curl -s "$API/info" | jq -c '{domjudge: .domjudge.version, api: .domjudge.apiversion}'
  local langs; langs="$(get "$API/languages" | jq -r '.[].id' | tr '\n' ' ')"
  echo "languages: $langs"
  for l in c cpp python3; do
    case " $langs " in *" $l "*) ;; *) fail "language $l is not enabled" ;; esac
  done
  get "$API/config" | jq -c '{timelimit_overshoot, memory_limit, output_limit, lazy_eval_results}'
}

setter() {
  step "Jury solutions need a team: check the admin account"
  local team; team="$(get "$API/user" | jq -r '.team_id // "none"')"
  echo "admin team_id: $team"
  [ "$team" != none ] && return 0
  echo "admin has no team, so uploads as admin would say:"
  echo "  No jury solutions added: must associate team with your user first."
  step "Create the jury account problemsetter (admin role, team DOMjudge)"
  UP_PASS="$(head -c 18 /dev/urandom | base64 | tr -dc 'A-Za-z0-9')"
  jq -n --arg p "$UP_PASS" '{id: "problemsetter", username: "problemsetter",
      name: "Problem Setter", password: $p, team_id: "domjudge", roles: ["admin"]}' \
    | curl -s -o "$OUT/00-setter.txt" -w '%{http_code}\n' -u "admin:$DJ_ADMIN_PASSWORD" \
        -X PUT -H 'Content-Type: application/json' --data-binary @- "$API/users/problemsetter" \
    | sed 's/^/[/; s/$/] 00-setter/'
  UP_USER=problemsetter
  curl -s -u "$UP_USER:$UP_PASS" "$API/user" | jq -c '{username, team_id, roles}'
  [ "$(curl -s -u "$UP_USER:$UP_PASS" "$API/user" | jq -r '.team_id')" = domjudge ] \
    || fail "problemsetter is not linked to team domjudge"
}

prepare_work() {
  WORK="$(mktemp -d)"
  cp -r "$HERE"/contest.yaml "$HERE"/problems.yaml "$WORK"/
  for p in $PROBLEMS; do cp -r "$HERE/$p" "$WORK/"; done

  # Expected verdict per jury solution: problem, file name, folder, expected.
  : > "$OUT/expected.tsv"
  for p in $PROBLEMS; do
    for f in "$WORK/$p"/submissions/*/*; do
      local folder file exp ann
      folder="$(basename "$(dirname "$f")")"; file="$(basename "$f")"
      exp="$(folder_result "$folder")"
      ann="$(grep -o '@EXPECTED_RESULTS@: .*' "$f" | head -1 | cut -d' ' -f2- | tr -d '[:space:]' || true)"
      printf '%s\t%s\t%s\t%s\t%s\n' "$p" "$file" "$folder" "$(code_of "$exp")" "${ann:--}" >> "$OUT/expected.tsv"
    done
  done
  echo "jury solutions in the packages: $(wc -l < "$OUT/expected.tsv")"

  [ "$MODE" = check ] && return 0

  step "Start the contest one minute ago (so jury solutions are judged now)"
  local start; start="$(date -d '-1 minute' '+%Y-%m-%dT%H:%M:%S%:z')"
  sed -i "s/^start-time: .*/start-time: \"$start\"/" "$WORK/contest.yaml"
  grep '^start-time' "$WORK/contest.yaml"

  step "Build the problem zips (files at the zip root, .timelimit included)"
  for p in $PROBLEMS; do
    (cd "$WORK/$p" && zip -q -r "../$p.zip" .)
    printf '%s.zip: %s files, %s bytes\n' "$p" "$(unzip -Z1 "$WORK/$p.zip" | grep -vc '/$')" "$(stat -c %s "$WORK/$p.zip")"
  done
}

way_api() {
  step "Create the contest"
  call 01-contest 200 -F "yaml=@$WORK/contest.yaml" "$API/contests"
  cat "$OUT/01-contest.txt"; echo

  step "Problem A: upload the zip alone (label, colour, time limit from domjudge-problem.ini)"
  call 02-zip-hello-exact 200 -F "zip=@$WORK/hello-exact.zip" "$API/contests/$CID/problems"
  messages 02-zip-hello-exact

  step "Problems B to E: problems.yaml first, then each zip with problem=<id>"
  call 03-problemset 200 -F "data=@$WORK/problems.yaml" "$API/contests/$CID/problems/add-data"
  cat "$OUT/03-problemset.txt"; echo
  local n=4 p
  for p in circle-area any-pair guess big-sum; do
    call "0$n-zip-$p" 200 -F "zip=@$WORK/$p.zip" --form-string "problem=$p" "$API/contests/$CID/problems"
    messages "0$n-zip-$p"
    n=$((n + 1))
  done
}

verify() {
  step "Verify the problems"
  get "$API/contests/$CID/problems" | tee "$OUT/10-problems.json" \
    | jq -c '.[] | {label, id, name, time_limit, rgb, test_data_count}'
  local j="$OUT/10-problems.json"
  [ "$(jq -r '.[] | select(.id == "hello-exact") | .name' "$j")" = "Hello Exact" ] \
    || fail "hello-exact: problem.yaml name should win over the ini name"
  [ "$(jq -r '.[] | select(.id == "hello-exact") | .label' "$j")" = "A" ] \
    || fail "hello-exact: label should be A from the ini short-name"
  [ "$(jq -r '.[] | select(.id == "hello-exact") | .time_limit == 1' "$j")" = true ] \
    || fail "hello-exact: time limit should be 1 from the ini"
  [ "$(jq -r '.[] | select(.id == "guess") | .time_limit == 2' "$j")" = true ] \
    || fail "guess: time limit should be 2 (from .timelimit / problems.yaml)"
  [ "$(jq -r '.[] | select(.id == "big-sum") | .test_data_count' "$j")" = "6" ] \
    || fail "big-sum: expected 6 testcases (1 sample + 5 secret)"
}

wait_verdicts() {
  step "Wait for every jury solution to be judged (timeout ${TIMEOUT}s)"
  local want t=0 done_n
  want="$(wc -l < "$OUT/expected.tsv")"
  while :; do
    get "$API/contests/$CID/submissions" > "$OUT/20-submissions.json"
    get "$API/contests/$CID/judgements" > "$OUT/21-judgements.json"
    done_n="$(jq -n --slurpfile s "$OUT/20-submissions.json" --slurpfile j "$OUT/21-judgements.json" '
      [$j[0][] | select(.valid and .judgement_type_id != null) | .submission_id] as $d
      | [$s[0][] | select(.id as $i | $d | index($i))] | length')"
    echo "judged: $done_n / $want (submissions: $(jq length "$OUT/20-submissions.json"), ${t}s)"
    [ "$done_n" -ge "$want" ] && break
    [ "$t" -ge "$TIMEOUT" ] && { fail "timeout: only $done_n of $want judged"; break; }
    sleep 15; t=$((t + 15))
  done
}

compare() {
  step "Compare every verdict with its folder"
  : > "$OUT/22-actual.tsv"
  local id prob file v
  for id in $(jq -r '.[].id' "$OUT/20-submissions.json"); do
    prob="$(jq -r --arg i "$id" '.[] | select(.id == $i) | .problem_id' "$OUT/20-submissions.json")"
    file="$(get "$API/contests/$CID/submissions/$id/source-code" | jq -r '.[0].filename')"
    v="$(jq -r --arg i "$id" '[.[] | select(.submission_id == $i and .valid)] | .[0].judgement_type_id // "none"' "$OUT/21-judgements.json")"
    printf '%s\t%s\t%s\t%s\n' "$prob" "$file" "$id" "$v" >> "$OUT/22-actual.tsv"
  done
  local p f folder want ann got sid r
  printf '%-12s %-24s %-20s %-4s %-4s %s\n' problem file folder want got result
  while IFS=$'\t' read -r p f folder want ann; do
    got="$(awk -F'\t' -v p="$p" -v f="$f" '$1 == p && $2 == f {print $4}' "$OUT/22-actual.tsv" | head -1)"
    sid="$(awk -F'\t' -v p="$p" -v f="$f" '$1 == p && $2 == f {print $3}' "$OUT/22-actual.tsv" | head -1)"
    if [ "$got" = "$want" ]; then r=ok; else r=MISMATCH; fail "$p/$folder/$f: want $want, got ${got:-missing}" >&2; fi
    printf '%-12s %-24s %-20s %-4s %-4s %s\n' "$p" "$f" "$folder" "$want" "${got:-none}" "$r (s$sid)"
  done < "$OUT/expected.tsv" > "$OUT/23-verdicts.txt"
  cat "$OUT/23-verdicts.txt"
}

runs_detail() {
  step "Per-testcase runs: big-sum int_overflow.cpp (shows the testcase order)"
  local sid jid
  sid="$(awk -F'\t' '$1 == "big-sum" && $2 == "int_overflow.cpp" {print $3}' "$OUT/22-actual.tsv")"
  jid="$(jq -r --arg i "$sid" '[.[] | select(.submission_id == $i and .valid)] | .[0].id' "$OUT/21-judgements.json")"
  get "$API/contests/$CID/runs?judging_id=$jid" | tee "$OUT/24-runs-int-overflow.json" \
    | jq -c '.[] | {ordinal, judgement_type_id, run_time}'
  step "Per-testcase runs: big-sum sum.cpp (all testcases, lazy evaluation stops at the first failure)"
  sid="$(awk -F'\t' '$1 == "big-sum" && $2 == "sum.cpp" {print $3}' "$OUT/22-actual.tsv")"
  jid="$(jq -r --arg i "$sid" '[.[] | select(.submission_id == $i and .valid)] | .[0].id' "$OUT/21-judgements.json")"
  get "$API/contests/$CID/runs?judging_id=$jid" | jq -c '.[] | {ordinal, judgement_type_id, run_time}'
}

gotchas() {
  step "Gotchas: a second contest so part3 stays clean"
  local g; g="$(mktemp -d)"
  printf 'id: %s\nname: Part 3 Gotchas\nstart-time: "2030-01-01T10:00:00+05:00"\nduration: "5:00:00"\n' "$GCID" > "$g/contest.yaml"
  call 30-gotcha-contest 200 -F "yaml=@$g/contest.yaml" "$API/contests"

  step "Gotcha 1: problem.yaml inside a folder in the zip"
  (cd "$HERE" && zip -q -r "$g/circle-area.zip" circle-area/problem.yaml circle-area/data)
  call 31-folder-in-zip 400 -F "zip=@$g/circle-area.zip" "$API/contests/$GCID/problems"
  messages 31-folder-in-zip

  step "Gotcha 2: validation: custom, but no output_validators/ folder"
  mkdir -p "$g/novalidator/data/secret"
  printf 'name: No Validator\nvalidation: custom\n' > "$g/novalidator/problem.yaml"
  printf '1\n' > "$g/novalidator/data/secret/1.in"; printf '1\n' > "$g/novalidator/data/secret/1.ans"
  (cd "$g/novalidator" && zip -q -r "$g/p3-novalidator.zip" .)
  call 32-no-validator 400 -F "zip=@$g/p3-novalidator.zip" "$API/contests/$GCID/problems"
  messages 32-no-validator

  step "Gotcha 3: statement named problem.en.html (2025-09 style name)"
  mkdir -p "$g/enstatement/problem_statement" "$g/enstatement/data/secret"
  printf 'name: English Statement\n' > "$g/enstatement/problem.yaml"
  printf '<p>Print 1.</p>\n' > "$g/enstatement/problem_statement/problem.en.html"
  printf '1\n' > "$g/enstatement/data/secret/1.in"; printf '1\n' > "$g/enstatement/data/secret/1.ans"
  (cd "$g/enstatement" && zip -q -r "$g/p3-enstatement.zip" .)
  call 33-en-statement 200 -F "zip=@$g/p3-enstatement.zip" "$API/contests/$GCID/problems"
  messages 33-en-statement
  grep -q 'problem statement' "$OUT/33-en-statement.txt" \
    && fail "problem.en.html was picked up (expected it to be ignored)" \
    || echo "  -> no 'Added/updated problem statement' message: teams see no statement"

  step "Gotcha 4: problem=<id> that does not exist"
  call 34-unknown-problem 400 -F "zip=@$g/p3-enstatement.zip" --form-string "problem=no-such-problem" "$API/contests/$GCID/problems"
  messages 34-unknown-problem
  rm -rf "$g"
}

preflight
prepare_work
if [ "$MODE" = api ]; then
  setter
  way_api
fi
verify
wait_verdicts
compare
runs_detail
[ "$MODE" = api ] && gotchas
rm -rf "$WORK"

step "Result"
echo "failures: $FAILS"
[ "$FAILS" = 0 ] && echo "PROBLEMS RUN OK" || echo "PROBLEMS RUN FAILED"
[ "$FAILS" = 0 ]
)

# Part 4: import the practice contest (file by file, or with import-contest)
# and do the dry run.
demo_contest() (
set -euo pipefail
umask 077
MODE="$1"
WORK=""
trap '[ -z "$WORK" ] || rm -rf "$WORK"' EXIT
demo_init part4 practice "$2"
DJ_CONTAINER="${DJ_CONTAINER:-domserver}"
read -r -a DOCKER <<< "${DJ_DOCKER:-docker}"

prepare_work() {
  WORK="$(mktemp -d)"
  cp -r "$HERE"/contest.yaml "$HERE"/groups.json "$HERE"/organizations.json \
        "$HERE"/teams.json "$HERE"/accounts.json "$HERE"/problems.yaml \
        "$HERE"/greeting "$HERE"/sum-two "$WORK"/

  if [ "$MODE" = check ]; then
    # Reuse the passwords from the run that imported the accounts.
    pwfile="${DJ_PASSWORDS:-$OUT/passwords.tsv}"
    [ -r "$pwfile" ] || { echo "No passwords file at $pwfile. Run 'demo contest import' first or set DJ_PASSWORDS."; exit 1; }
    [ "$pwfile" -ef "$OUT/passwords.tsv" ] || cp "$pwfile" "$OUT/passwords.tsv"
    chmod 600 "$OUT/passwords.tsv"
  else
  step "Generate a password per account (never printed)"
  # Same commands as in the post: one random password per username, then
  # merge them into the accounts file.
  for u in $(jq -r '.[].username' "$WORK/accounts.json"); do
    printf '%s\t%s\n' "$u" "$(openssl rand -base64 12)"
  done > "$OUT/passwords.tsv"
  chmod 600 "$OUT/passwords.tsv"
  jq --rawfile t "$OUT/passwords.tsv" '
    ($t | split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add) as $pw
    | map(. + {password: $pw[.username]})' "$WORK/accounts.json" > "$WORK/accounts.tmp"
  mv "$WORK/accounts.tmp" "$WORK/accounts.json"
  echo "accounts with a password: $(jq '[.[] | select(.password | length >= 12)] | length' "$WORK/accounts.json")"
  fi

  step "Build the problem zips (files at the zip root)"
  for p in greeting sum-two; do
    (cd "$WORK/$p" && zip -q -r "../$p.zip" .timelimit *)
    echo "$p.zip:"; unzip -Z1 "$WORK/$p.zip" | sed 's/^/  /'
  done
}

preflight() {
  step "Preflight: server version and languages"
  curl -s "$API/info" | jq -c '{domjudge: .domjudge.version, api: .domjudge.apiversion}'
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/languages" | jq -r '.[].id' | tr '\n' ' '; echo
}

way_api() {
  step "Way 3: curl, one file at a time"
  call 01-groups        200 -F "json=@$WORK/groups.json"        "$API/users/groups"
  call 02-organizations 200 -F "json=@$WORK/organizations.json" "$API/users/organizations"
  call 03-teams         200 -F "json=@$WORK/teams.json"         "$API/users/teams"
  call 04-accounts      200 -F "json=@$WORK/accounts.json"      "$API/users/accounts"
  call 05-contest       200 -F "yaml=@$WORK/contest.yaml"       "$API/contests"
  call 06-problemset    200 -F "data=@$WORK/problems.yaml"      "$API/contests/$CID/problems/add-data"
  call 07-zip-greeting  200 -F "zip=@$WORK/greeting.zip" --form-string "problem=greeting" "$API/contests/$CID/problems"
  call 08-zip-sum-two   200 -F "zip=@$WORK/sum-two.zip"  --form-string "problem=sum-two"  "$API/contests/$CID/problems"
}

way_import() {
  step "Way 2: import-contest inside the domserver container"
  "${DOCKER[@]}" exec "$DJ_CONTAINER" rm -rf /tmp/practice
  "${DOCKER[@]}" cp "$WORK" "$DJ_CONTAINER:/tmp/practice"
  set +e
  "${DOCKER[@]}" exec -i -w /tmp/practice "$DJ_CONTAINER" \
    sh -c 'yes y | /opt/domjudge/domserver/bin/import-contest' > "$OUT/10-import-contest.txt" 2>&1
  local rc=$?
  set -e
  # Show the lines that matter (the zip progress lines are noise).
  tr '\r' '\n' < "$OUT/10-import-contest.txt" | sed 's/^ *//' | grep -v '^adding' \
    | grep -E 'Importing|import|Import|cid=|Problem imported|Added/updated|Warning|No jury|rror' | sed -n 1,40p
  echo "import-contest exit code: $rc"
  [ "$rc" = 0 ] || fail "import-contest exit $rc"
  "${DOCKER[@]}" exec "$DJ_CONTAINER" rm -rf /tmp/practice
}

verify() {
  step "Verify what was created"
  local a=(-s -u "admin:$DJ_ADMIN_PASSWORD")
  curl "${a[@]}" "$API/contests/$CID" | tee "$OUT/20-contest.json" \
    | jq -c '{id, name, start_time, duration, scoreboard_freeze_duration, penalty_time}'
  curl "${a[@]}" "$API/contests/$CID/problems" | tee "$OUT/21-problems.json" \
    | jq -c '.[] | {label, id, name, time_limit, rgb, test_data_count}'
  curl "${a[@]}" "$API/contests/$CID/teams" | tee "$OUT/22-teams.json" \
    | jq -c '[.[] | select(.id == "protrainers" or .id == "redcoders")] | .[] | {id, name, display_name, group_ids, organization_id}'
  curl "${a[@]}" "$API/contests/$CID/organizations" \
    | jq -c '[.[] | select(.id == "NUCES" or .id == "UU")] | .[] | {id, name, formal_name, country}'
  curl "${a[@]}" "$API/contests/$CID/groups" \
    | jq -c '[.[] | select(.id == "contestants")] | .[] | {id, name, hidden, sortorder, color}'
  curl "${a[@]}" "$API/users" \
    | jq -c '[.[] | select(.team_id == "protrainers" or .team_id == "redcoders")] | .[] | {username, name, team_id, roles}'

  local n
  n=$(jq '[.[] | select(.test_data_count >= 3)] | length' "$OUT/21-problems.json")
  [ "$n" = 2 ] || fail "expected 2 problems with 3 testcases, got $n"
}

gotchas() {
  step "Gotcha: zip built with the folder inside (zip -r greeting.zip greeting/)"
  local g; g="$(mktemp -d)"
  (cd "$WORK" && zip -q -r "$g/greeting.zip" greeting/)
  unzip -Z1 "$g/greeting.zip" | sed -n 1,3p
  call 30-zip-with-folder 400 -F "zip=@$g/greeting.zip" --form-string "problem=greeting" "$API/contests/$CID/problems"

  step "Gotcha: same zip again without problem=greeting"
  call 31-zip-no-problem 400 -F "zip=@$WORK/greeting.zip" "$API/contests/$CID/problems"

  step "Gotcha: contest.yaml with starttime/shortname keys"
  printf 'name: Wrong Keys\nshortname: wrongkeys\nstarttime: 2027-01-16T10:00:00+05:00\nduration: 5:00:00\n' > "$g/contest.yaml"
  call 32-contest-wrong-keys 400 -F "yaml=@$g/contest.yaml" "$API/contests"
  rm -rf "$g"
}

dry_run() {
  step "Dry run: judgehosts"
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/judgehosts" \
    | jq -r '.[] | "\(.hostname)\tenabled=\(.enabled)\tpolled=\(.polltime != null)"' | sort -V

  step "Dry run: change one setting safely (GET, merge, PUT the full object)"
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/config" > "$OUT/config.json"
  jq '. + {"penalty_time": 20}' "$OUT/config.json" > "$OUT/config-new.json"
  call 39-config-put 200 -X PUT -H 'Content-Type: application/json' \
       --data @"$OUT/config-new.json" "$API/config"
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/config" | jq -c '{penalty_time, show_flags, enable_ranking}'

  step "Dry run: config checker"
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/config/check" | tee "$OUT/40-config-check.json" \
    | jq -r 'to_entries[] | .key as $s | .value | to_entries[] | select(.value.result != "O")
             | "\($s) / \(.key): \(.value.result)"'

  if [ "$(curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/contests/$CID/state" | jq -r '.started // "null"')" = null ]; then
    step "Dry run: move the start to 60 seconds from now"
    local start
    start=$(date -d '+60 seconds' '+%Y-%m-%dT%H:%M:%S%:z')
    call 41-patch-start 204 -X PATCH --data-urlencode "id=$CID" --data-urlencode "start_time=$start" "$API/contests/$CID"
    curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/contests/$CID" | jq -c '{start_time, end_time}'
    echo "waiting for the start..."
    sleep 65
  fi
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/contests/$CID/state" | jq -c '{started}'

  step "Dry run: three submissions as teams"
  local ph pa
  ph=$(awk '$1 == "hassaananwar" {print $2}' "$OUT/passwords.tsv")
  pa=$(awk '$1 == "studenta" {print $2}' "$OUT/passwords.tsv")
  printf '#include <iostream>\nint main(){std::string w;std::cin>>w;std::cout<<"Hello "<<w<<"\\n";}\n' > "$WORK/wrong.cpp"

  submit() { # user pass problem language file -> prints submission id
    curl -s -u "$1:$2" -F "problem=$3" -F "language=$4" -F "code[]=@$5" \
         "$API/contests/$CID/submissions" | tee -a "$OUT/42-submissions.txt" | jq -r '.id' 2>/dev/null || echo null
  }
  : > "$OUT/42-submissions.txt"
  local s1 s2 s3
  s1=$(submit hassaananwar "$ph" greeting cpp "$WORK/greeting/submissions/accepted/greeting.cpp")
  s2=$(submit hassaananwar "$ph" greeting cpp "$WORK/wrong.cpp")
  s3=$(submit studenta "$pa" sum-two python3 "$WORK/sum-two/submissions/accepted/sum.py")
  echo "submission ids: $s1 $s2 $s3"
  case " $s1 $s2 $s3 " in *" null "*|*"  "*)
    echo "FAIL: the server refused a submission:"; tail -c 600 "$OUT/42-submissions.txt"; echo
    echo "Run this demo on a clean server: leftovers from another demo cause this."
    exit 1 ;;
  esac

  step "Dry run: wait for the verdicts"
  local s v tries
  for s in $s1 $s2 $s3; do
    v=null
    for tries in $(seq 1 60); do
      v=$(curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/contests/$CID/judgements?submission_id=$s" \
          | jq -r '[.[] | select(.valid)] | .[0].judgement_type_id // "null"')
      [ "$v" != null ] && break
      sleep 2
    done
    echo "submission $s: $v"
  done | tee "$OUT/43-verdicts.txt"
  grep -q "^submission $s1: AC$" "$OUT/43-verdicts.txt" || fail "greeting.cpp not AC"
  grep -q "^submission $s2: WA$" "$OUT/43-verdicts.txt" || fail "wrong.cpp not WA"
  grep -q "^submission $s3: AC$" "$OUT/43-verdicts.txt" || fail "sum.py not AC"

  step "Dry run: scoreboard"
  curl -s -u "admin:$DJ_ADMIN_PASSWORD" "$API/contests/$CID/scoreboard" | tee "$OUT/44-scoreboard.json" \
    | jq -r '.rows[] | "\(.rank)\t\(.team_id)\tsolved=\(.score.num_solved)\ttime=\(.score.total_time)"'
}

run_mode() {
  preflight
  prepare_work
  case "$1" in api) way_api ;; import) way_import ;; esac
  verify
  gotchas
  dry_run
  rm -rf "$WORK"
}

run_mode "$MODE"

step "Result"
echo "failures: $FAILS"
[ "$FAILS" = 0 ] && echo "CONTEST RUN OK" || echo "CONTEST RUN FAILED"
[ "$FAILS" = 0 ]
)

# Part 5: "contest" plays a whole contest day with four teams. "backup" makes a
# mariadb-dump and tests the restore in a throwaway MariaDB container.
# It changes penalty_time, clar_categories, one judgehost and the language
# settings for a test and puts them back.
demo_contest_day() (
set -euo pipefail
umask 077
MODE="$1"
demo_init part5 part5 "$2"
DBC="${DJ_DB_CONTAINER:-mariadb}"
WEBC="${DJ_WEB_CONTAINER:-domserver}"
EXPECTED_IP_PREFIX="${EXPECTED_IP_PREFIX:-172.18.}"

JAR="$OUT/admin.jar"
cleanup() {
  rm -f "$OUT"/accounts.json "$OUT"/*.jar "$OUT"/config-*.json
}
trap cleanup EXIT
PW="$OUT/passwords.tsv"
# as USER NAME EXPECTED_CODE curl-args...  (same, as another account)
as() {
  local user="$1" name="$2" want="$3"; shift 3
  local code
  code=$(curl -s -o "$OUT/$name.txt" -w '%{http_code}' -u "$user:$(pw "$user")" "$@")
  echo "[$code] $name  (as $user)  $(head -c 160 "$OUT/$name.txt" | tr '\n' ' ')"
  [ "$code" = "$want" ] || fail "$name returned $code, expected $want"
}

# web NAME EXPECTED_CODE curl-args...  (jury web pages with the admin cookie jar)
web() {
  local name="$1" want="$2"; shift 2
  local code
  code=$(curl -s -o "$OUT/$name.txt" -w '%{http_code}' -b "$JAR" -c "$JAR" "$@")
  echo "[$code] $name  $(head -c 160 "$OUT/$name.txt" | tr -s ' \n' '  ')"
  [ "$code" = "$want" ] || fail "$name returned $code, expected $want"
}

# submit NAME USER PROBLEM LANGUAGE FILE  -> sets SID to the submission id
submit() {
  as "$2" "$1" 200 -F "problem=$3" -F "language=$4" -F "code[]=@$5" \
    "$API/contests/$CID/submissions"
  SID=$(jq -r '.id' "$OUT/$1.txt")
}

# verdict SID  -> prints the valid judgement type, or "pending"
verdict() {
  get "$API/contests/$CID/judgements?submission_id=$1" |
    jq -r '[.[] | select(.valid)] | .[0].judgement_type_id // "pending"'
}

# wait_judged NAME SID EXPECTED  (polls up to 180 seconds)
wait_judged() {
  local v i
  for i in $(seq 1 90); do
    v=$(verdict "$2")
    [ "$v" != pending ] && [ "$v" != null ] && break
    sleep 2
  done
  echo "      $1 s$2 verdict = $v"
  [ "$v" = "$3" ] || fail "$1: verdict $v, expected $3 (stuck? see Troubleshooting: judgehost restarted mid-judging)"
}

# score NAME TEAM PROBLEM  (one cell of a saved scoreboard response)
score() {
  jq -c --arg t "$2" --arg p "$3" '.rows[] | select(.team_id == $t)
    | {rank, solved: .score.num_solved, time: .score.total_time,
       cell: (.problems[] | select(.problem_id == $p)
              | {num_judged, num_pending, solved})}' "$OUT/$1.txt"
}

# jury_id PAGE.txt EXTERNAL-ID  -> internal id from a jury list page
jury_id() {
  tr -s ' \n' '  ' < "$1" |
    grep -o "href=\"/jury/[a-z]*/[0-9]*\"> $2 <" | head -n1 | cut -d'"' -f2 | cut -d/ -f4
}

if [ "$MODE" = ops ]; then
# ---------------------------------------------------------------- ops mode
command -v docker >/dev/null || { echo "missing tool: docker" >&2; exit 2; }
sql() { docker exec -i "$DBC" sh -c 'exec mariadb -udomjudge -p"$MYSQL_PASSWORD" --table domjudge'; }

step "Database server settings that bit us in Part 1 and Part 4"
echo "SELECT VERSION() AS version, @@max_allowed_packet AS max_allowed_packet,
  @@innodb_snapshot_isolation AS snapshot_isolation, @@max_connections AS max_connections;" | sql
echo "published ports of $DBC: $(docker inspect "$DBC" --format '{{json .HostConfig.PortBindings}}')"

step "Who logged in from where (user table)"
sql <<'EOF'
SELECT username, last_ip_address,
  FROM_UNIXTIME(FLOOR(last_login))     AS last_web_login,
  FROM_UNIXTIME(FLOOR(last_api_login)) AS last_api_login
FROM user WHERE username LIKE 'p5%' ORDER BY username;
EOF

step "Logins from outside $EXPECTED_IP_PREFIX (user table, any account)"
sql <<EOF
SELECT username, last_ip_address, FROM_UNIXTIME(FLOOR(GREATEST(
  COALESCE(last_login, 0), COALESCE(last_api_login, 0)))) AS last_seen
FROM user
WHERE last_ip_address IS NOT NULL AND last_ip_address NOT LIKE '${EXPECTED_IP_PREFIX}%'
ORDER BY last_seen DESC;
EOF

step "Web logins in the audit log (every login, not only the last one)"
sql <<EOF
SELECT FROM_UNIXTIME(FLOOR(logtime)) AS time, user, action
FROM auditlog WHERE action LIKE 'logged on on %'
  AND user LIKE 'p5%' ORDER BY logid;
SELECT user, COUNT(DISTINCT action) AS distinct_ips
FROM auditlog WHERE action LIKE 'logged on on %'
GROUP BY user HAVING distinct_ips > 1;
EOF

step "Contest actions in the audit log"
sql <<'EOF'
SELECT FROM_UNIXTIME(FLOOR(a.logtime)) AS time, a.user, a.action, a.extrainfo
FROM auditlog a JOIN contest c ON a.datatype = 'contest' AND a.dataid = c.cid
WHERE c.externalid = 'part5' ORDER BY a.logid;
EOF

step "Backup, the documented way: dj_setup_database dump inside $WEBC"
# Without -u/-p, "dump" connects as root with no password (dj_setup_database:390,
# mysql_options). mysqldump fails, but the pipe ends in gzip, so the exit code is 0
# and the file is an empty 20-byte gzip.
DJD=/opt/domjudge/domserver/db-dumps
set +e
docker exec "$WEBC" /opt/domjudge/domserver/bin/dj_setup_database dump part5-plain > "$OUT/dj-dump.log" 2>&1
echo "plain dump exit code: $?"
set -e
grep -o 'Access denied[^"]*' "$OUT/dj-dump.log" | head -n1 | sed 's/^/  /' || true
PLAIN=$(docker exec "$WEBC" sh -c "stat -c %s $DJD/part5-plain.sql.gz; rm -f $DJD/part5-plain.sql.gz")
echo "plain dump size: $PLAIN bytes"
[ "$PLAIN" -lt 100 ] && echo "  empty dump with exit code 0" || echo "  plain dump worked here"
# With the domjudge user from dbpasswords.secret the dump connects, but mysqldump keeps
# its default 16 MiB packet limit, so a larger test case cuts the file off. Exit code is
# still 0. Reported here, not counted as a failure: the backup below is the one to use.
docker exec "$WEBC" sh -c "pw=\$(grep -v '^#' /opt/domjudge/domserver/etc/dbpasswords.secret | cut -d: -f5)
  /opt/domjudge/domserver/bin/dj_setup_database -u domjudge -p \"\$pw\" dump part5-user >/dev/null 2>&1"
WITHU=$(docker exec "$WEBC" sh -c "stat -c %s $DJD/part5-user.sql.gz; zcat $DJD/part5-user.sql.gz | tail -n1; rm -f $DJD/part5-user.sql.gz")
echo "dump with -u domjudge: $(echo "$WITHU" | head -n1) bytes, last line: $(echo "$WITHU" | tail -n1)"
if echo "$WITHU" | grep -q 'Dump completed'; then
  echo "  complete here: no test case above the packet limit"
else
  echo "  cut off, as expected with a test case above 16 MiB: do not use this as a backup"
fi

step "Backup with mariadb-dump inside the $DBC container"
mkdir -p "$OUT/backup"
DUMP="$OUT/backup/domjudge-$(date +%Y%m%d-%H%M%S).sql.gz"
docker exec "$DBC" sh -c 'exec mariadb-dump -udomjudge -p"$MYSQL_PASSWORD" \
  --single-transaction --max-allowed-packet=512M --routines --triggers domjudge' | gzip > "$DUMP"
chmod 600 "$DUMP"
ls -l "$DUMP"
gzip -t "$DUMP" && echo "gzip test ok"
zcat "$DUMP" | tail -n 1

TABLES="contest team user problem testcase testcase_content submission judging judging_run clarification balloon auditlog"
count_sql() {
  local t first=1
  printf 'SELECT '
  for t in $TABLES; do
    [ $first = 1 ] || printf ', '
    printf '(SELECT COUNT(*) FROM `%s`) AS `%s`' "$t" "$t"; first=0
  done
  printf ';\n'
}
count_sql | docker exec -i "$DBC" sh -c 'exec mariadb -udomjudge -p"$MYSQL_PASSWORD" -N domjudge' > "$OUT/counts-live.txt"
echo "CHECKSUM TABLE contest, team, problem, testcase_content, submission, judging;" |
  docker exec -i "$DBC" sh -c 'exec mariadb -udomjudge -p"$MYSQL_PASSWORD" -N domjudge' > "$OUT/checksum-live.txt"

step "Restore test into a throwaway MariaDB container on its own internal network"
RC="dj-restore-test-$$"; RNET="dj-restore-net-$$"
restore_cleanup() {
  docker rm -f "$RC" >/dev/null 2>&1 || true
  docker network rm "$RNET" >/dev/null 2>&1 || true
}
trap 'restore_cleanup; cleanup' EXIT
docker network create --internal "$RNET" >/dev/null
MARIADB_ROOT_PASSWORD="$(openssl rand -hex 16)"; export MARIADB_ROOT_PASSWORD
IMAGE="$(docker inspect "$DBC" --format '{{.Config.Image}}')"
docker run -d --name "$RC" --network "$RNET" -e MARIADB_ROOT_PASSWORD \
  "$IMAGE" --max-allowed-packet=512M --innodb_snapshot_isolation=OFF >/dev/null
unset MARIADB_ROOT_PASSWORD
echo "started $RC ($IMAGE) on network $RNET, no published ports"
rsql() { docker exec -i "$RC" sh -c 'exec mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" "$@"' sh "$@"; }
ready=0
for i in $(seq 1 60); do
  if docker logs "$RC" 2>&1 | grep -q 'init process done' &&
     docker exec "$RC" sh -c 'mariadb-admin -uroot -p"$MARIADB_ROOT_PASSWORD" ping' >/dev/null 2>&1; then
    ready=1; break
  fi
  sleep 2
done
[ $ready = 1 ] || { fail "restore container not ready after 120 seconds"; exit 1; }
echo "restore container ready after about $((i * 2)) seconds"
echo "CREATE DATABASE domjudge DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" | rsql
t0=$(date +%s)
set +e
zcat "$DUMP" | rsql --max-allowed-packet=512M domjudge
rc=$?
set -e
echo "restore exit code: $rc in $(( $(date +%s) - t0 )) seconds"
[ "$rc" = 0 ] || fail "restore failed with exit code $rc"
count_sql | rsql -N domjudge > "$OUT/counts-restored.txt"
echo "CHECKSUM TABLE contest, team, problem, testcase_content, submission, judging;" |
  rsql -N domjudge > "$OUT/checksum-restored.txt"
echo "tables:   $TABLES"
echo "live:     $(cat "$OUT/counts-live.txt")"
echo "restored: $(cat "$OUT/counts-restored.txt")"
if cmp -s "$OUT/counts-live.txt" "$OUT/counts-restored.txt"; then echo "row counts match"
else fail "row counts differ (the live server may have changed since the dump)"; fi
paste "$OUT/checksum-live.txt" "$OUT/checksum-restored.txt" | awk -F'\t' '{print "  " $1 "  live " $2 "  restored " $4}'
if cmp -s "$OUT/checksum-live.txt" "$OUT/checksum-restored.txt"; then echo "checksums match"
else fail "table checksums differ"; fi
restore_cleanup
docker ps -a --format '{{.Names}}' | grep -qx "$RC" && fail "$RC still exists" || echo "removed $RC and $RNET"
if [ "${KEEP_DUMP:-1}" = 0 ]; then rm -f "$DUMP"; echo "deleted the dump (KEEP_DUMP=0)"
else echo "backup kept: $DUMP"; fi

step "Upgrades: what the domserver container does at every start"
docker logs "$WEBC" 2>&1 | grep -n -i -e 'Database installed' -e 'upgrad' | tail -n 5 || true

step "Judgehost cgroups (Part 1)"
docker exec judgehost-0 cat /sys/fs/cgroup/cgroup.controllers 2>&1 || true
stat -fc 'host /sys/fs/cgroup filesystem: %T' /sys/fs/cgroup

echo; echo "failures: $FAILS"
[ "$FAILS" -eq 0 ] && echo "BACKUP RUN OK"
exit $(( FAILS > 0 ))
fi

# ---------------------------------------------------------------- contest mode
step "Server and admin account"
call version 200 "$API/version"
call whoami 200 "$API/user"
echo "web login as admin: $(web_login "$JAR" admin "$DJ_ADMIN_PASSWORD")"

step "Save the settings this run changes"
get "$API/config" > "$OUT/config-before.txt"
get "$API/languages" > "$OUT/languages-before.txt"
get "$API/judgehosts" > "$OUT/judgehosts-before.txt"
JUDGEHOST="${JUDGEHOST:-$(jq -r '[.[] | select(.enabled)] | last | .hostname' "$OUT/judgehosts-before.txt")}"
echo "penalty_time=$(jq '.penalty_time' "$OUT/config-before.txt")  languages=$(jq -c 'map(.id)' "$OUT/languages-before.txt")  test judgehost=$JUDGEHOST"
echo "enabled judgehosts: $(jq '[.[] | select(.enabled)] | length' "$OUT/judgehosts-before.txt")"

step "Gotcha: penalty-time in contest.yaml rewrites the global penalty_time"
jq '. + {penalty_time: 15}' "$OUT/config-before.txt" > "$OUT/config-penalty.json"
call config-penalty-15 200 -X PUT -H 'Content-Type: application/json' --data "@$OUT/config-penalty.json" "$API/config"
expect config-penalty-15 '.penalty_time' '15'

step "Contest $CID (start time set to one minute ago)"
START=$(date -d '1 minute ago' '+%Y-%m-%dT%H:%M:%S%:z')
sed "s/^start-time: .*/start-time: \"$START\"/" "$HERE/contest.yaml" > "$OUT/contest.yaml"
call contest-create 200 -F "yaml=@$OUT/contest.yaml" "$API/contests"
call config-after-import 200 "$API/config"
expect config-after-import '.penalty_time' '20'
call config-restore 200 -X PUT -H 'Content-Type: application/json' --data "@$OUT/config-before.txt" "$API/config"
expect config-restore '.penalty_time' "$(jq '.penalty_time' "$OUT/config-before.txt")"
call contest 200 "$API/contests/$CID"
expect contest '[.scoreboard_freeze_duration, .penalty_time, .duration]' '[null,20,"2:00:00.000"]'

step "Teams and accounts"
call import-teams 200 -F "json=@$HERE/teams.json" "$API/users/teams"
: > "$PW"; chmod 600 "$PW"
for u in $(jq -r '.[].username' "$HERE/accounts.json"); do
  printf '%s\t%s\n' "$u" "$(newpw)" >> "$PW"
done
jq --rawfile pw "$PW" '
  ($pw | split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add) as $p
  | map(. + {password: $p[.username]})' "$HERE/accounts.json" > "$OUT/accounts.json"
call import-accounts 200 -F "json=@$OUT/accounts.json" "$API/users/accounts"

step "Problems greeting and sum-two (the Part 4 packages)"
WORK="$OUT/work"; rm -rf "$WORK"; mkdir -p "$WORK"
for p in greeting sum-two; do
  cp -r "$HERE/../part4/$p" "$WORK/$p"
  (cd "$WORK/$p" && zip -q -r "../$p.zip" .timelimit -- *)
done
call problemset 200 -F "data=@$HERE/problems.yaml" "$API/contests/$CID/problems/add-data"
call zip-greeting 200 -F "zip=@$WORK/greeting.zip" --form-string "problem=greeting" "$API/contests/$CID/problems"
call zip-sum-two 200 -F "zip=@$WORK/sum-two.zip" --form-string "problem=sum-two" "$API/contests/$CID/problems"
call problems 200 "$API/contests/$CID/problems"
jq -c '.[] | {id, label, time_limit, test_data_count}' "$OUT/problems.txt"

web jury-contests 200 "$DJ_URL/jury/contests"
CNUM=$(jury_id "$OUT/jury-contests.txt" "$CID")
web jury-problems 200 "$DJ_URL/jury/problems"
PNUM=$(jury_id "$OUT/jury-problems.txt" sum-two)
echo "internal ids: contest $CID = $CNUM, problem sum-two = $PNUM"
[ -n "$CNUM" ] && [ -n "$PNUM" ] || fail "could not find internal ids"

step "Before the freeze: one accepted, one wrong answer, one compile error"
S=$HERE/submissions
submit sub-alpha-A p5alpha greeting cpp "$HERE/../part4/greeting/submissions/accepted/greeting.cpp"; A_A=$SID
submit sub-alpha-B p5alpha sum-two python3 "$HERE/../part4/sum-two/submissions/accepted/sum.py"; A_B=$SID
submit sub-beta-A1 p5beta greeting python3 "$S/greeting-wrong.py"; B_A1=$SID
submit sub-gamma-B1 p5gamma sum-two c "$S/sum-compile-error.c"; G_B1=$SID
submit sub-delta-A p5delta greeting python3 "$S/greeting.py"; D_A=$SID
wait_judged alpha-A "$A_A" AC
wait_judged alpha-B "$A_B" AC
wait_judged beta-A1 "$B_A1" WA
wait_judged gamma-B1 "$G_B1" CE
wait_judged delta-A "$D_A" AC
submit sub-beta-A2 p5beta greeting python3 "$S/greeting.py"; B_A2=$SID
wait_judged beta-A2 "$B_A2" AC

step "Language switched off: a Java submission is refused"
jq -c '[.[] | select(.id != "java") | {id}]' "$OUT/languages-before.txt" > "$OUT/languages-nojava.json"
call languages-nojava 200 -F "json=@$OUT/languages-nojava.json" "$API/languages"
call languages-after 200 "$API/languages"
jq -c 'map(.id)' "$OUT/languages-after.txt"
as p5gamma sub-gamma-java 400 -F problem=sum-two -F language=java -F "code[]=@$S/Main.java" "$API/contests/$CID/submissions"
jq -c '[.[] | {id, time_factor}]' "$OUT/languages-before.txt" > "$OUT/languages-restore.json"
call languages-restore 200 -F "json=@$OUT/languages-restore.json" "$API/languages"
call languages-restored 200 "$API/languages"
expect languages-restored '[.[] | [.id, .time_factor]]' "$(jq -c '[.[] | [.id, .time_factor]]' "$OUT/languages-before.txt")"

step "Balloons before the freeze"
as p5balloon balloons-1 200 "$API/contests/$CID/balloons?todo=true"
jq -c '.[] | {balloonid, team, problem, done}' "$OUT/balloons-1.txt"
BID=$(jq -r '.[0].balloonid' "$OUT/balloons-1.txt")
as p5balloon balloon-done 204 -X POST "$API/contests/$CID/balloons/$BID/done"
as p5balloon balloons-2 200 "$API/contests/$CID/balloons?todo=true"
echo "      balloons still to do: $(jq length "$OUT/balloons-2.txt")"

step "Freeze the scoreboard now (Jury > Contests > $CID > Freeze now)"
web freeze-now 302 "$DJ_URL/jury/contests/$CNUM/freeze/doNow"
call contest-frozen 200 "$API/contests/$CID"
expect contest-frozen '.scoreboard_freeze_duration != null' 'true'
call state-frozen 200 "$API/contests/$CID/state"
jq -c . "$OUT/state-frozen.txt"

step "After the freeze: wrong answer, a time limit, a late accepted"
submit sub-beta-B1 p5beta sum-two c "$S/sum-wrong.c"; B_B1=$SID
submit sub-delta-B1 p5delta sum-two python3 "$S/sum-slow.py"; D_B1=$SID
submit sub-gamma-B2 p5gamma sum-two python3 "$HERE/../part4/sum-two/submissions/accepted/sum.py"; G_B2=$SID
wait_judged beta-B1 "$B_B1" WA
wait_judged delta-B1 "$D_B1" TLE
wait_judged gamma-B2 "$G_B2" AC

step "Frozen scoreboard: public view versus jury view"
code=$(curl -s -o "$OUT/scoreboard-anon.txt" -w '%{http_code}' "$API/contests/$CID/scoreboard")
echo "[$code] scoreboard-anon (no login)"
as p5alpha scoreboard-team 200 "$API/contests/$CID/scoreboard"
call scoreboard-jury 200 "$API/contests/$CID/scoreboard"
call scoreboard-jury-public 200 "$API/contests/$CID/scoreboard?public=true"
for v in scoreboard-team scoreboard-jury scoreboard-jury-public; do
  echo "  $v gamma/sum-two: $(score "$v" p5gamma sum-two)"
done
expect scoreboard-team '.rows[] | select(.team_id == "p5gamma") | .problems[] | select(.problem_id == "sum-two") | .num_pending' '1'
expect scoreboard-jury '.rows[] | select(.team_id == "p5gamma") | .problems[] | select(.problem_id == "sum-two") | .solved' 'true'
as p5balloon balloons-3 200 "$API/contests/$CID/balloons?todo=true"
echo "      balloon runner sees after the freeze: $(jq -c '[.[] | {team, problem}]' "$OUT/balloons-3.txt")"

step "Clarifications: team question, private reply, broadcast"
as p5beta clar-question 200 -H 'Content-Type: application/json' \
  --data '{"problem_id": "sum-two", "text": "Can a and b be negative?"}' "$API/contests/$CID/clarifications"
Q=$(jq -r '.id' "$OUT/clar-question.txt")
call clar-reply 200 -H 'Content-Type: application/json' \
  --data "{\"reply_to_id\": \"$Q\", \"to_team_id\": \"p5beta\", \"problem_id\": \"sum-two\", \"text\": \"Yes. Read the input section again.\"}" \
  "$API/contests/$CID/clarifications"
call clar-broadcast 200 -H 'Content-Type: application/json' \
  --data '{"text": "Reminder: the contest ends in 30 minutes."}' "$API/contests/$CID/clarifications"
as p5alpha clar-alpha 200 "$API/contests/$CID/clarifications"
as p5beta clar-beta 200 "$API/contests/$CID/clarifications"
echo "      p5alpha sees: $(jq -c 'map(.text)' "$OUT/clar-alpha.txt")"
echo "      p5beta sees:  $(jq -c 'map(.text)' "$OUT/clar-beta.txt")"
call clar-jury 200 "$API/contests/$CID/clarifications"
jq -c '.[] | {id, from_team_id, to_team_id, reply_to_id, problem_id}' "$OUT/clar-jury.txt"

step "Config: add a clarification category (GET, merge, PUT, then put it back)"
get "$API/config" > "$OUT/config-before2.txt"
jq '.clar_categories += {"rules": "Contest rules"}' "$OUT/config-before2.txt" > "$OUT/config-clarcat.json"
call config-clarcat 200 -X PUT -H 'Content-Type: application/json' --data "@$OUT/config-clarcat.json" "$API/config"
expect config-clarcat '.clar_categories | keys' '["general","rules","tech"]'
# The jury pages work on one "current" contest (the selector at the top right).
web change-contest 302 "$DJ_URL/jury/change-contest/$CNUM"
web jury-clar-form 200 "$DJ_URL/jury/clarifications/send"
# The subject list belongs to the jury's current contest: "<contest id>-<category>"
# for each category, "<contest id>-<problem id>" for each problem.
tr -s ' \n' '  ' < "$OUT/jury-clar-form.txt" |
  grep -o '<select id="jury_clarification_subject".*</select>' | sed 's|</select>.*||' |
  grep -o '<option value="[^"]*">[^<]*' | sed 's/<option value=/        /; s/">/"  /' || true
grep -q 'value="[0-9]*-rules"' "$OUT/jury-clar-form.txt" && echo "      the new category is on the form" ||
  fail "category rules not on the jury send form"
call config-clarcat-restore 200 -X PUT -H 'Content-Type: application/json' --data "@$OUT/config-before2.txt" "$API/config"
expect config-clarcat-restore '.clar_categories | keys' '["general","tech"]'

step "Judgehost $JUDGEHOST: disable and enable again"
call judgehost-off 200 -X PUT --data 'enabled=false' "$API/judgehosts/$JUDGEHOST"
expect judgehost-off '.[0].enabled' 'false'
call judgehost-on 200 -X PUT --data 'enabled=true' "$API/judgehosts/$JUDGEHOST"
expect judgehost-on '.[0].enabled' 'true'

step "Rejudge: raise the sum-two time limit to 3 seconds and rejudge the problem"
echo 3 > "$WORK/sum-two/.timelimit"
rm -f "$WORK/sum-two.zip"; (cd "$WORK/sum-two" && zip -q -r ../sum-two.zip .timelimit -- *)
call zip-sum-two-3s 200 -F "zip=@$WORK/sum-two.zip" --form-string "problem=sum-two" "$API/contests/$CID/problems"
call problem-sum-two 200 "$API/contests/$CID/problems/sum-two"
expect problem-sum-two '.time_limit == 3' 'true'
call scoreboard-before-rejudge 200 "$API/contests/$CID/scoreboard"
echo "  before: delta $(score scoreboard-before-rejudge p5delta sum-two)"
web rejudge-create 200 -H 'X-Requested-With: XMLHttpRequest' \
  --data-urlencode "table=problem" --data-urlencode "id=$PNUM" \
  --data-urlencode "reason=sum-two time limit 1s to 3s" "$DJ_URL/jury/rejudgings/create"
RJ=$(grep -o '/jury/rejudgings/[0-9]*' "$OUT/rejudge-create.txt" | tail -n1 | grep -o '[0-9]*$' || true)
echo "      rejudging id: ${RJ:-none}"
[ -n "$RJ" ] || fail "no rejudging created"
web rejudging-page 200 "$DJ_URL/jury/rejudgings/$RJ"
applied=0
for i in $(seq 1 60); do
  curl -s -o "$OUT/rejudge-apply.txt" -b "$JAR" -H 'X-Requested-With: XMLHttpRequest' \
    "$DJ_URL/jury/rejudgings/$RJ/apply"
  if grep -q 'applied' "$OUT/rejudge-apply.txt"; then applied=1; break; fi
  sleep 3
done
echo "      apply output (last message): $(grep -o '"message":"[^"]*"' "$OUT/rejudge-apply.txt" | tail -n1)"
[ $applied = 1 ] || fail "rejudging $RJ was not applied"
for s in "$B_B1" "$G_B1" "$D_B1"; do echo "      s$s now $(verdict "$s")"; done
call scoreboard-after-rejudge 200 "$API/contests/$CID/scoreboard"
echo "  after:  delta $(score scoreboard-after-rejudge p5delta sum-two)"
expect scoreboard-after-rejudge '.rows[] | select(.team_id == "p5delta") | .score.num_solved' '2'

step "A second rejudging, cancelled (one accepted submission)"
web rejudge-create-2 200 -H 'X-Requested-With: XMLHttpRequest' \
  --data-urlencode "table=submission" --data-urlencode "id=$A_A" \
  --data-urlencode "reason=cancel test" "$DJ_URL/jury/rejudgings/create"
RJ2=$(grep -o '/jury/rejudgings/[0-9]*' "$OUT/rejudge-create-2.txt" | tail -n1 | grep -o '[0-9]*$' || true)
echo "      rejudging id: ${RJ2:-none}"
curl -s -o "$OUT/rejudge-cancel.txt" -b "$JAR" -H 'X-Requested-With: XMLHttpRequest' \
  "$DJ_URL/jury/rejudgings/$RJ2/cancel"
echo "      cancel output (last message): $(grep -o '"message":"[^"]*"' "$OUT/rejudge-cancel.txt" | tail -n1)"
grep -q 'canceled' "$OUT/rejudge-cancel.txt" || fail "rejudging $RJ2 was not cancelled"
echo "      s$A_A still $(verdict "$A_A")"

step "End the contest now, then try to finalize"
web end-now 302 "$DJ_URL/jury/contests/$CNUM/end/doNow"
# A submission after the end is still accepted (200): DOMjudge stores and
# judges it, but the scoreboard only counts submissions before the end.
as p5alpha sub-after-end 200 -F problem=greeting -F language=python3 -F "code[]=@$S/greeting.py" "$API/contests/$CID/submissions"
LATE=$(jq -r '.id' "$OUT/sub-after-end.txt")
echo "      late submission s$LATE accepted (it is judged, but marked too late)"
web finalize-blocked 200 "$DJ_URL/jury/contests/$CNUM/finalize"
grep -o -e 'Unanswered clarifications found: [0-9, ]*' -e 'Unjudged submissions found: [s0-9, ]*' \
  -e 'Contest not ended yet[^<]*' "$OUT/finalize-blocked.txt" | sed 's/^/      blocker: /' || echo "      no blockers"
call clar-jury-ids 200 "$API/contests/$CID/clarifications"
web jury-clarifications 200 "$DJ_URL/jury/clarifications"
for c in $(grep -o 'Unanswered clarifications found: [0-9, ]*' "$OUT/finalize-blocked.txt" | grep -o '[0-9][0-9]*'); do
  web "set-answered-$c" 302 --data 'answered=1' "$DJ_URL/jury/clarifications/$c/set-answered"
done

step "Finalize with one additional bronze medal"
# The form only appears once nothing blocks it; wait for the late submission's judging.
for i in $(seq 1 30); do
  web finalize-form 200 "$DJ_URL/jury/contests/$CNUM/finalize" > /dev/null
  grep -q 'name="finalize_contest\[b\]"' "$OUT/finalize-form.txt" && break
  grep -o -e 'Unanswered clarifications found: [0-9, ]*' -e 'Unjudged submissions found: [s0-9, ]*' \
    "$OUT/finalize-form.txt" | sed 's/^/      still blocked: /' || true
  sleep 2
done
grep -q 'name="finalize_contest\[b\]"' "$OUT/finalize-form.txt" || fail "finalize form never appeared"
FTOKEN=$(sed -n 's/.*name="finalize_contest\[_token\]" value="\([^"]*\)".*/\1/p' "$OUT/finalize-form.txt" | head -n1)
web finalize 302 --data-urlencode "finalize_contest[b]=1" \
  --data-urlencode "finalize_contest[finalizecomment]=Finalized by the demo" \
  ${FTOKEN:+--data-urlencode "finalize_contest[_token]=$FTOKEN"} --data-urlencode "finalize_contest[finalize]=" \
  "$DJ_URL/jury/contests/$CNUM/finalize"

step "The late submission, now that it is judged"
# The judgements list hides too-late submissions from everyone, admin included,
# unless you ask for a judgement id (API/JudgementController.php:143-148).
call late-judgements 200 "$API/contests/$CID/judgements?submission_id=$LATE"
expect late-judgements 'length' '0'
# The team's own submission list in the API leaves it out too.
as p5alpha late-team-subs 200 "$API/contests/$CID/submissions"
expect late-team-subs "[.[] | select(.id == \"$LATE\")] | length" '0'
# On the team web interface the verdict stays hidden (show_too_late_result: false).
web_login "$OUT/late.jar" p5alpha "$(pw p5alpha)" > /dev/null
curl -s -o /dev/null -b "$OUT/late.jar" -c "$OUT/late.jar" "$DJ_URL/team/change-contest/$CNUM"
curl -s -o "$OUT/late-team-page.txt" -b "$OUT/late.jar" "$DJ_URL/team/submission/$LATE"
grep -q 'Submission not found for this team or not judged yet' "$OUT/late-team-page.txt" ||
  fail "p5alpha can see the verdict of late submission s$LATE"
echo "      team page for s$LATE: Submission not found for this team or not judged yet."

step "Awards (before the unfreeze)"
call awards 200 "$API/contests/$CID/awards"
jq -c '.[] | {id, citation, team_ids}' "$OUT/awards.txt"
call state-final 200 "$API/contests/$CID/state"
jq -c . "$OUT/state-final.txt"
expect state-final '.finalized != null' 'true'

step "Unfreeze now: the public scoreboard shows the final results"
web unfreeze-now 302 "$DJ_URL/jury/contests/$CNUM/unfreeze/doNow"
as p5alpha scoreboard-final 200 "$API/contests/$CID/scoreboard"
jq -c '.rows[] | {rank, team_id, solved: .score.num_solved, time: .score.total_time}' "$OUT/scoreboard-final.txt"
expect scoreboard-final '[.rows[] | .problems[] | .num_pending] | add' '0'
call state-unfrozen 200 "$API/contests/$CID/state"
jq -c . "$OUT/state-unfrozen.txt"

step "Exports"
web change-contest 302 "$DJ_URL/jury/change-contest/$CNUM"
web import-export 200 "$DJ_URL/jury/import-export"
ETOKEN=$(sed -n 's/.*name="export_results\[_token\]" value="\([^"]*\)".*/\1/p' "$OUT/import-export.txt" | head -n1)
SORT=$(grep -o 'name="export_results\[sortorder\]"[^>]*>' "$OUT/import-export.txt" | head -n1 || true)
grep -o '<option value="[0-9]*"[^>]*data-categories="[^"]*"' "$OUT/import-export.txt" | sed 's/^/      sort order: /' | head -n 5
# DOMjudge 9.0.2 bug: the results export sorts tied rows by team name, but it
# looks teams up by ICPC ID only (ImportExportService.php:563-569, 691-696).
# Two tied teams without an icpc_id give a TypeError and HTTP 500.
call contest-teams 200 "$API/contests/$CID/teams"
NOICPC=$(jq -r '[.[] | select(.icpc_id == null or .icpc_id == "") | .id] | join(" ")' "$OUT/contest-teams.txt")
[ -z "$NOICPC" ] || echo "      WARNING: teams without icpc_id (results export may return 500): $NOICPC"
for f in tsv html_download; do
  web "results-$f" 200 --data-urlencode "export_results[sortorder]=0" \
    --data-urlencode "export_results[individually_ranked]=0" \
    --data-urlencode "export_results[honors]=1" --data-urlencode "export_results[format]=$f" \
    ${ETOKEN:+--data-urlencode "export_results[_token]=$ETOKEN"} --data-urlencode "export_results[export]=" \
    "$DJ_URL/jury/import-export"
done
echo "      results.tsv:"; sed 's/^/        /' "$OUT/results-tsv.txt" | head -n 8
for t in groups teams wf_results full_results; do
  web "export-$t" 200 "$DJ_URL/jury/import-export/export/$t.tsv"
  echo "      $t.tsv: $(wc -l < "$OUT/export-$t.txt") lines, first: $(head -n1 "$OUT/export-$t.txt")"
done
web export-clarifications 200 "$DJ_URL/jury/import-export/export/clarifications.html"
echo "      clarifications.html: $(wc -c < "$OUT/export-clarifications.txt") bytes"
for t in public unfrozen; do
  curl -s -o "$OUT/$t-scoreboard.zip" -w "[%{http_code}] $t-scoreboard.zip  %{size_download} bytes\n" \
    -b "$JAR" "$DJ_URL/jury/contests/$CNUM/$t-scoreboard.zip"
done
call event-feed 200 "$API/contests/$CID/event-feed?stream=false"
echo "      event feed: $(wc -l < "$OUT/event-feed.txt") events, types: $(jq -r '.type' "$OUT/event-feed.txt" | sort | uniq -c | tr -s ' \n' '  ')"
call contest-yaml 200 "$API/contests/$CID/contest-yaml"
sed 's/^/        /' "$OUT/contest-yaml.txt" | head -n 12

step "IP addresses: one team logs in through a proxy that says 203.0.113.9"
echo "p5alpha web login: $(web_login "$OUT/alpha.jar" p5alpha "$(pw p5alpha)")"
echo "p5gamma web login: $(web_login "$OUT/gamma.jar" p5gamma "$(pw p5gamma)" -H 'X-Forwarded-For: 203.0.113.9')"
call users 200 "$API/users"
jq -c '.[] | select(.username | startswith("p5")) | {username, last_ip, last_login_time}' "$OUT/users.txt"
echo "      outside $EXPECTED_IP_PREFIX: $(jq -c --arg p "$EXPECTED_IP_PREFIX" '[.[] | select(.last_ip != null and (.last_ip | startswith($p) | not)) | {username, last_ip}]' "$OUT/users.txt")"
call submissions 200 "$API/contests/$CID/submissions"
echo "      submission fields: $(jq -c '.[0] | keys' "$OUT/submissions.txt")"

step "Checks: settings are back"
call config-final 200 "$API/config"
jq -S . "$OUT/config-before.txt" > "$OUT/a.json"; jq -S . "$OUT/config-final.txt" > "$OUT/b.json"
if cmp -s "$OUT/a.json" "$OUT/b.json"; then echo "      config identical to the start"
else fail "config differs from the start"; diff "$OUT/a.json" "$OUT/b.json" | head; fi
rm -f "$OUT/a.json" "$OUT/b.json"
call judgehosts-final 200 "$API/judgehosts"
expect judgehosts-final '[.[] | select(.enabled)] | length' "$(jq '[.[] | select(.enabled)] | length' "$OUT/judgehosts-before.txt")"

echo; echo "failures: $FAILS"
[ "$FAILS" -eq 0 ] && echo "CONTEST DAY RUN OK"
exit $(( FAILS > 0 ))
)

run_demo() {
    local name="${1:-}" mode="${2:-}"
    case "$name:$mode" in
        people:|problems:)             "demo_$name" api "$name" ;;
        people:check|problems:check)   "demo_$name" check "$name" ;;
        contest:)                      demo_contest api contest ;;
        contest:import|contest:check)  demo_contest "$mode" contest ;;
        contest-day:)                  demo_contest_day contest contest-day ;;
        backup:)                       demo_contest_day ops backup ;;
        :|help:|-h:|--help:)           show_demo_help ;;
        *) log_error "Unknown demo: $name $mode"; show_demo_help; exit 1 ;;
    esac
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------

# "demo" is a command of its own, with its own arguments
if [ "${1:-}" = demo ]; then
    shift
    run_demo "$@"
    exit
fi

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -n|--num-judgehosts)
            NUM_JUDGEHOSTS="$2"
            shift 2
            ;;
        -r|--reset)
            RESET_DB=true
            shift
            ;;
        -y|--force)
            FORCE_RESET=true
            shift
            ;;
        -d|--down)
            ACTION="stop"
            shift
            ;;
        -s|--status)
            ACTION="status"
            shift
            ;;
        -c|--check)
            ACTION="check"
            shift
            ;;
        -p|--password-reset)
            ACTION="password-reset"
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

# Set default judgehosts if not specified
if [ -z "$NUM_JUDGEHOSTS" ]; then
    NUM_JUDGEHOSTS=$(detect_cpu_cores)
fi

# Execute action
case $ACTION in
    start)
        start_domjudge "$NUM_JUDGEHOSTS"
        ;;
    stop)
        print_banner
        stop_containers
        ;;
    status)
        show_status
        ;;
    check)
        print_banner
        log_info "Running cgroup diagnostics..."
        check_cgroups
        ;;
    password-reset)
        print_banner
        reset_passwords
        ;;
esac
