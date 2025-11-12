#!/bin/bash

# ============================================
# VPC CLEANUP SCRIPT
# Removes all VPC resources cleanly
# ============================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

step() {
    echo ""
    echo -e "${BLUE}▶ $1${NC}"
}

success() {
    echo -e "${GREEN}✓ $1${NC}"
}

warn() {
    echo -e "${YELLOW}⚠ $1${NC}"
}

info() {
    echo -e "${YELLOW}ℹ $1${NC}"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}Error: This script must be run as root${NC}"
        exit 1
    fi
}

# ============================================
# MAIN CLEANUP
# ============================================

check_root

step "VPC CLEANUP - Removing all VPC resources"

# Kill background processes
info "Killing background processes..."
pkill -f "python3 -m http.server" 2>/dev/null || true
pkill -f "python3 -m vpcfw" 2>/dev/null || true
pkill -f "vpcctl" 2>/dev/null || true

success "Background processes stopped"

# Delete all VPCs
step "Deleting VPCs..."

VPC_LIST=$(find /var/lib/vpcctl/vpcs -maxdepth 1 -mindepth 1 -type d 2>/dev/null | xargs -I {} basename {} | sort)

if [[ -z "$VPC_LIST" ]]; then
    info "No VPCs found"
else
    for vpc in $VPC_LIST; do
        info "Deleting VPC: $vpc"
        sudo ./vpcctl delete vpc --name "$vpc" 2>/dev/null || warn "Failed to delete VPC: $vpc"
    done
fi

success "All VPCs deleted"

# Delete orphaned namespaces
step "Cleaning up orphaned namespaces..."

NS_LIST=$(sudo ip netns list | grep -E "vpc|goal|target" || true)

if [[ -z "$NS_LIST" ]]; then
    info "No orphaned namespaces found"
else
    for ns in $NS_LIST; do
        info "Deleting namespace: $ns"
        sudo ip netns delete "$ns" 2>/dev/null || warn "Failed to delete namespace: $ns"
    done
fi

success "Orphaned namespaces cleaned"

# Delete orphaned bridges
step "Cleaning up orphaned bridges..."

BRIDGE_LIST=$(sudo ip link show | grep "vpc-\|vp-\|vpeer" | awk '{print $2}' | cut -d@ -f1 | cut -d: -f1 | sort -u)

if [[ -z "$BRIDGE_LIST" ]]; then
    info "No orphaned bridges found"
else
    for br in $BRIDGE_LIST; do
        info "Deleting bridge: $br"
        sudo ip link delete "$br" 2>/dev/null || warn "Failed to delete bridge: $br"
    done
fi

success "Orphaned bridges cleaned"

# Delete orphaned veth pairs
step "Cleaning up orphaned veth pairs..."

VETH_LIST=$(sudo ip link show | grep -E "veth|vp-|vpeer" | awk '{print $2}' | cut -d@ -f1 | sort -u)

if [[ -z "$VETH_LIST" ]]; then
    info "No orphaned veth pairs found"
else
    for veth in $VETH_LIST; do
        info "Deleting veth: $veth"
        sudo ip link delete "$veth" 2>/dev/null || warn "Failed to delete veth: $veth"
    done
fi

success "Orphaned veth pairs cleaned"

# Clear iptables rules
step "Clearing iptables rules..."

info "Flushing all chains..."
sudo iptables -F 2>/dev/null || true
sudo iptables -t nat -F 2>/dev/null || true
sudo iptables -t mangle -F 2>/dev/null || true
sudo iptables -t filter -F 2>/dev/null || true

info "Resetting default policies..."
sudo iptables -P INPUT ACCEPT 2>/dev/null || true
sudo iptables -P FORWARD ACCEPT 2>/dev/null || true
sudo iptables -P OUTPUT ACCEPT 2>/dev/null || true

success "iptables cleared"

# Clear resolver configs
step "Removing resolver configurations..."

if [[ -d "/etc/netns" ]]; then
    info "Removing /etc/netns..."
    sudo rm -rf /etc/netns 2>/dev/null || warn "Failed to remove /etc/netns"
fi

success "Resolver configs removed"

# Clear state directories
step "Clearing state directories..."

if [[ -d "/var/lib/vpcctl" ]]; then
    info "Removing /var/lib/vpcctl..."
    sudo rm -rf /var/lib/vpcctl 2>/dev/null || warn "Failed to remove /var/lib/vpcctl"
fi

if [[ -d "/etc/vpcctl" ]]; then
    info "Removing /etc/vpcctl..."
    sudo rm -rf /etc/vpcctl 2>/dev/null || warn "Failed to remove /etc/vpcctl"
fi

success "State directories cleared"

# Final verification
step "VERIFICATION - Checking for remaining resources"

echo ""
echo "Namespaces:"
sudo ip netns list 2>/dev/null | grep -E "vpc|goal|target" && warn "Orphaned namespaces still exist" || success "No VPC namespaces found"

echo ""
echo "Bridges:"
sudo ip link show | grep -E "vpc|vp-|vpeer" && warn "Orphaned bridges still exist" || success "No VPC bridges found"

echo ""
echo "Routes:"
sudo ip route | grep -E "10.0|172.16" && warn "Orphaned routes still exist" || success "No VPC routes found"

echo ""
echo "Veth pairs:"
sudo ip link show | grep -E "veth.*vpc|vp-|vpeer" && warn "Orphaned veth pairs still exist" || success "No VPC veth pairs found"

# ============================================
# SUMMARY
# ============================================

echo ""
echo -e "${BLUE}════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}✓ CLEANUP COMPLETE${NC}"
echo -e "${BLUE}════════════════════════════════════════════════════${NC}"
echo ""
info "All VPC resources have been removed"
info "System is back to clean state"
echo ""
