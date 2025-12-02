#!/bin/bash
# Rancher Desktop Diagnostic Script for WSL2
# Collects comprehensive diagnostic information for troubleshooting

set -e

echo "==================================="
echo "Rancher Desktop Diagnostic Report"
echo "==================================="
echo ""
echo "Generated: $(date)"
echo ""

# Check if running in WSL
if ! grep -qi microsoft /proc/version 2>/dev/null; then
    echo "WARNING: This script is designed for WSL2 environments"
fi

echo "## 1. WSL Distributions Status"
echo "-----------------------------------"
wsl.exe -l -v 2>&1 || echo "ERROR: Cannot access WSL distributions"
echo ""

echo "## 2. Kubernetes Cluster Info"
echo "-----------------------------------"
kubectl version 2>&1 || echo "ERROR: kubectl not accessible"
echo ""
kubectl cluster-info 2>&1 || echo "ERROR: Cannot get cluster info"
echo ""

echo "## 3. Node Status"
echo "-----------------------------------"
kubectl get nodes -o wide 2>&1 || echo "ERROR: Cannot get nodes"
echo ""

echo "## 4. Control Plane Component Health"
echo "-----------------------------------"
kubectl get componentstatuses 2>&1 || echo "ERROR: Cannot get component statuses"
echo ""

echo "## 5. Resource Usage"
echo "-----------------------------------"
echo "Node resources:"
kubectl top nodes 2>&1 || echo "WARNING: Metrics not available"
echo ""
echo "System memory:"
free -h 2>&1
echo ""
echo "Disk space:"
df -h / /mnt/wsl/rancher-desktop/run/data 2>&1 | grep -E '(Filesystem|/|rancher)' || true
echo ""

echo "## 6. System Pods Status"
echo "-----------------------------------"
kubectl get pods -n kube-system 2>&1 || echo "ERROR: Cannot get kube-system pods"
echo ""

echo "## 7. Unhealthy Pods"
echo "-----------------------------------"
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded 2>&1 || echo "No unhealthy pods found"
echo ""

echo "## 8. API Services Availability"
echo "-----------------------------------"
kubectl get apiservices | grep -v Available 2>&1 || echo "All API services available"
echo ""

echo "## 9. Recent Cluster Events"
echo "-----------------------------------"
kubectl get events -A --sort-by='.lastTimestamp' 2>&1 | tail -20 || echo "ERROR: Cannot get events"
echo ""

echo "## 10. Rancher Desktop K3s Service Status"
echo "-----------------------------------"
wsl.exe -d rancher-desktop rc-status 2>&1 | grep -E '(k3s|Runlevel)' || echo "ERROR: Cannot check service status"
echo ""

echo "## 11. Container Runtime Processes"
echo "-----------------------------------"
ps aux | grep -E 'k3s|containerd|rancher' | grep -v grep | head -10 || echo "No relevant processes found"
echo ""

echo "==================================="
echo "Diagnostic Report Complete"
echo "==================================="
