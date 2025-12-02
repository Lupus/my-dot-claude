# Common Rancher Desktop Issues and Solutions

This reference guide documents frequently encountered issues with Rancher Desktop on WSL2 and their solutions.

## Issue Categories

### 1. ETCD Unhealthy

**Symptoms:**
- `kubectl get componentstatuses` shows `etcd-0` as `Unhealthy`
- Error message: `context deadline exceeded`
- Kubernetes API operations timeout (creating services, deployments, etc.)
- K3s service shows recent restart

**Root Cause:**
K3s uses embedded etcd (not a separate pod). ETCD becomes unhealthy when:
- K3s was recently restarted and etcd hasn't fully recovered
- ETCD database is corrupted or locked
- WSL2 integration issues with Rancher Desktop
- Insufficient disk I/O performance in WSL2

**Diagnosis:**
```bash
kubectl get componentstatuses
# Look for: etcd-0   Unhealthy   context deadline exceeded

# Check K3s uptime in rancher-desktop WSL
wsl.exe -d rancher-desktop rc-status
# Look for k3s service with very recent start time
```

**Solutions (in order of preference):**

1. **Restart Rancher Desktop** (safest, fixes 80% of cases)
   - From Windows: Right-click Rancher Desktop tray icon → Quit
   - Wait 10-15 seconds
   - Start Rancher Desktop again
   - Wait 2-3 minutes for full initialization
   - Verify: `kubectl get componentstatuses`

2. **Reset Kubernetes** (if restart doesn't work)
   - Rancher Desktop UI → Settings → Kubernetes → Reset Kubernetes
   - Preserves configuration but recreates the cluster
   - Takes 3-5 minutes

3. **Check WSL2 resource limits**
   - ETCD may be slow due to memory/CPU constraints
   - Check `.wslconfig` in Windows user directory
   - Increase memory if set below 4GB

4. **Factory Reset** (last resort)
   - Rancher Desktop UI → Troubleshooting → Factory Reset
   - **WARNING:** Deletes all cluster data and images
   - Use only if other solutions fail

### 2. ImagePullBackOff for Local Images

**Symptoms:**
- Pod shows `ImagePullBackOff` status
- Error: `failed to pull and unpack image "docker.io/library/imagename:tag"`
- Error: `pull access denied, repository does not exist or may require authorization`
- The image should be a locally built image, not from a remote registry

**Root Cause:**
Local images weren't built or weren't tagged correctly for Kubernetes to find them.

**Diagnosis:**
```bash
# Check if pod is trying to pull a local image
kubectl describe pod <pod-name> -n <namespace>
# Look for: Failed to pull image "imagename:latest"

# Check if image exists in containerd
kubectl run test --image=imagename:latest --dry-run=client
```

**Solutions:**

1. **Build the image using DevSpace** (if using DevSpace)
   ```bash
   devspace build
   # Or for full deployment:
   devspace dev
   ```

2. **Build with nerdctl** (Rancher Desktop's CLI)
   ```bash
   # In WSL where Rancher Desktop is running
   nerdctl build -t imagename:tag .
   nerdctl images  # Verify image exists
   ```

3. **Import image from Docker**
   ```bash
   docker save imagename:tag | wsl.exe -d rancher-desktop nerdctl load
   ```

4. **Set imagePullPolicy to Never** (for testing)
   ```yaml
   spec:
     containers:
     - name: container
       image: imagename:tag
       imagePullPolicy: Never  # Only use local images
   ```

### 3. Slow Kubernetes API Operations

**Symptoms:**
- `kubectl` commands take 10+ seconds
- Timeouts when creating resources (Services, Deployments, etc.)
- `kubectl get` commands are slow

**Root Cause:**
- ETCD performance issues (see Issue #1)
- WSL2 I/O performance bottlenecks
- Insufficient resources allocated to WSL2
- Network latency between WSL2 and Windows host

**Diagnosis:**
```bash
# Time a simple operation
time kubectl get nodes

# Check component health
kubectl get componentstatuses

# Check resource usage
kubectl top nodes
free -h
df -h
```

**Solutions:**

1. **Restart Rancher Desktop** (see Issue #1)

2. **Increase WSL2 resources**
   - Edit `C:\Users\<username>\.wslconfig`:
   ```ini
   [wsl2]
   memory=8GB
   processors=4
   swap=2GB
   ```
   - Restart WSL: `wsl.exe --shutdown`

3. **Move WSL2 to faster disk**
   - If running on HDD, move to SSD
   - Export/import WSL distribution to new location

4. **Reduce Kubernetes workload**
   - Too many pods can slow etcd
   - Check: `kubectl get pods -A | wc -l`
   - Consider cleaning up unused namespaces

### 4. Rancher Desktop Service Not Starting

**Symptoms:**
- Rancher Desktop UI shows "Starting..." indefinitely
- `wsl.exe -d rancher-desktop` shows distribution not running
- K3s service fails to start

**Root Cause:**
- WSL2 integration broken
- Corrupted Rancher Desktop installation
- Port conflicts (6443, 9443, etc.)
- Windows Hypervisor issues

**Diagnosis:**
```bash
# Check WSL distributions
wsl.exe -l -v
# Look for: rancher-desktop   Stopped

# Check if rancher-desktop can start
wsl.exe -d rancher-desktop /bin/sh -c "echo test"

# Check port conflicts
netstat -ano | findstr ":6443"
```

**Solutions:**

1. **Restart WSL**
   ```powershell
   wsl.exe --shutdown
   # Wait 10 seconds
   # Start Rancher Desktop again
   ```

2. **Check Windows Hypervisor**
   ```powershell
   # Run in elevated PowerShell
   Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V
   # Should show: State: Enabled
   ```

3. **Reinstall Rancher Desktop**
   - Uninstall via Windows Settings
   - Delete `C:\Users\<username>\AppData\Local\rancher-desktop`
   - Delete `C:\Users\<username>\.rd`
   - Reinstall from latest version

4. **Check Docker Desktop conflicts**
   - Stop Docker Desktop if running
   - Both use similar WSL integration
   - May conflict on port 6443

### 5. Pod Networking Issues

**Symptoms:**
- Pods cannot reach other pods
- Services not resolving DNS
- Network policies blocking traffic unexpectedly

**Root Cause:**
- CNI plugin issues (Cilium, Flannel, etc.)
- Network policy misconfiguration
- DNS issues with CoreDNS

**Diagnosis:**
```bash
# Check CNI pods
kubectl get pods -n kube-system -l k8s-app=cilium
kubectl get pods -n kube-system -l k8s-app=kube-dns

# Test DNS from pod
kubectl run test-dns --image=busybox --rm -it -- nslookup kubernetes.default

# Check network policies
kubectl get networkpolicies -A
```

**Solutions:**

1. **Restart CNI pods**
   ```bash
   kubectl delete pod -n kube-system -l k8s-app=cilium
   # Pods will be recreated automatically
   ```

2. **Check CoreDNS**
   ```bash
   kubectl logs -n kube-system -l k8s-app=kube-dns
   kubectl rollout restart deployment coredns -n kube-system
   ```

3. **Review network policies**
   - Network policies are deny-by-default
   - Check for overly restrictive policies
   - Test without network policies first

## Diagnostic Workflow

When troubleshooting Rancher Desktop issues, follow this systematic approach:

1. **Gather diagnostics** - Run `scripts/diagnose-rancher.sh`
2. **Identify the issue** - Match symptoms to categories above
3. **Apply solution** - Follow solutions in order of preference
4. **Verify fix** - Re-run diagnostics to confirm resolution
5. **Document** - If new issue, add to this reference guide

## Useful Commands

### Quick Health Check
```bash
kubectl get componentstatuses
kubectl get nodes
kubectl top nodes
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
```

### Resource Investigation
```bash
kubectl describe node <node-name>
kubectl logs -n kube-system <pod-name>
kubectl get events -A --sort-by='.lastTimestamp' | tail -20
```

### WSL/Rancher Investigation
```bash
wsl.exe -l -v
wsl.exe -d rancher-desktop rc-status
wsl.exe -d rancher-desktop ps aux | grep k3s
```

### Performance Testing
```bash
time kubectl create service clusterip test --tcp=80:80 --dry-run=client -o yaml
time kubectl get nodes
```
