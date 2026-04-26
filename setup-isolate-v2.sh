#!/bin/bash
# Judge0 Isolate v2.0 Setup Script for cgroup v2 compatibility
# Run as root inside Judge0 worker/server containers
# This script must be run EVERY TIME containers are restarted.
set -e

echo "===== Judge0 Isolate v2.0 Setup ====="

# Step 1: Build isolate v2.0 from source (skip if already built)
if [ -f /usr/local/bin/isolate.real ]; then
    echo "[1/5] Isolate v2.0 already installed, skipping build."
else
    echo "[1/5] Building isolate v2.0..."
    cd /tmp
    rm -rf isolate-build
    git clone --depth 1 --branch v2.0 https://github.com/ioi/isolate.git isolate-build 2>&1 | tail -1
    cd isolate-build
    make isolate 2>&1 | tail -1

    # Install the real binary
    echo "[2/5] Installing isolate v2.0..."
    cp /usr/local/bin/isolate /usr/local/bin/isolate.v1.bak 2>/dev/null || true
    cp isolate /usr/local/bin/isolate.real
    chmod 4755 /usr/local/bin/isolate.real

    # Update config for cgroup v2
    echo "[3/5] Configuring isolate for cgroup v2..."
    cp default.cf /usr/local/etc/isolate
    sed -i 's|cg_root = auto:/run/isolate/cgroup|cg_root = /sys/fs/cgroup/isolate|' /usr/local/etc/isolate

    rm -rf /tmp/isolate-build
fi

# Step 4: Install wrapper script (strips --cg-timing / --no-cg-timing flags removed in v2.0)
echo "[4/5] Installing isolate wrapper..."
cat > /usr/local/bin/isolate << 'WRAPPER'
#!/bin/bash
ARGS=()
for arg in "$@"; do
    case "$arg" in
        --cg-timing|--no-cg-timing)
            ;;
        *)
            ARGS+=("$arg")
            ;;
    esac
done
exec /usr/local/bin/isolate.real "${ARGS[@]}"
WRAPPER
chmod 755 /usr/local/bin/isolate
mkdir -p /run/isolate/locks

# Step 5: Set up cgroup v2 hierarchy
echo "[5/5] Setting up cgroup v2 hierarchy..."
mkdir -p /sys/fs/cgroup/system.slice 2>/dev/null || true
mkdir -p /sys/fs/cgroup/isolate 2>/dev/null || true

# Move all processes from root cgroup to system.slice
for pid in $(cat /sys/fs/cgroup/cgroup.procs 2>/dev/null); do
    echo $pid > /sys/fs/cgroup/system.slice/cgroup.procs 2>/dev/null || true
done

# Enable controllers
echo "+memory +pids +cpu +cpuset" > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true
echo "+memory +pids +cpu +cpuset" > /sys/fs/cgroup/isolate/cgroup.subtree_control 2>/dev/null || true

# Verify
echo ""
echo "===== Verification ====="
echo "Isolate version: $(isolate.real --version 2>&1 | head -1)"
echo "Cgroup controllers: $(cat /sys/fs/cgroup/isolate/cgroup.controllers 2>/dev/null)"

isolate --cleanup --cg 2>/dev/null || true
BOX=$(isolate --init --cg 2>&1)
if [ -d "$BOX/box" ]; then
    echo "Sandbox test: PASS (box at $BOX)"
else
    echo "Sandbox test: FAIL ($BOX)"
fi
isolate --cleanup --cg 2>/dev/null || true

echo ""
echo "===== Setup Complete ====="
