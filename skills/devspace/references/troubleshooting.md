# DevSpace Troubleshooting Guide

Comprehensive troubleshooting guide for common DevSpace issues with diagnosis steps and solutions.

## Image-Related Issues

### Issue 1: Image Not Found

**Error Messages:**
```
ErrImagePull: image "myregistry/app:xyz123" not found
ImagePullBackOff
Failed to pull image "myregistry/app:abc123": rpc error: code = NotFound
```

**Diagnosis Steps:**

1. Check if image was built:
```bash
# List built images
docker images | grep myregistry

# Check DevSpace cache
cat .devspace/generated.yaml | grep -A5 images
```

2. Check if image was pushed:
```bash
# Verify in registry (example with Docker Hub)
docker manifest inspect myregistry/app:xyz123
```

3. Check registry authentication:
```bash
# Test registry login
docker login myregistry

# Check Kubernetes secret for registry
kubectl get secret regcred -o yaml
```

**Solutions:**

1. **Image not built:**
```bash
# Build images
devspace build
```

2. **Image not pushed:**
```bash
# Ensure images are pushed
devspace build --skip-push=false

# Or during deploy
devspace deploy --skip-push=false
```

3. **For local Kubernetes (kind, k3s, minikube):**
```bash
# Skip pushing to registry for local clusters
devspace deploy --skip-push-local-kube=true
```

4. **Fix registry credentials:**
```bash
# Create image pull secret
kubectl create secret docker-registry regcred \
  --docker-server=myregistry.io \
  --docker-username=myuser \
  --docker-password=mypass \
  --docker-email=myemail@example.com

# Update deployment to use secret
# Add to pod spec:
# imagePullSecrets:
#   - name: regcred
```

### Issue 2: Wrong Image Tag

**Error:** Deployment references wrong image tag (e.g., `:latest` instead of DevSpace-generated tag)

**Diagnosis:**
```bash
# Check what image tag is in deployment
kubectl get deployment backend -o yaml | grep image:

# Check what DevSpace generated
cat .devspace/generated.yaml | grep -A10 images
```

**Cause:** Manually applying manifests with `kubectl apply` instead of using `devspace deploy`

**Solution:**
```bash
# NEVER do this:
kubectl apply -f k8s/deployment.yaml

# ALWAYS use DevSpace:
devspace deploy --skip-build

# Or force redeploy
devspace deploy --force-deploy
```

### Issue 3: Stale/Cached Images

**Problem:** Code changes not reflected in deployment

**Diagnosis:**
```bash
# Check when image was last built
docker images --format "table {{.Repository}}\t{{.Tag}}\t{{.CreatedAt}}"

# Check DevSpace build cache
ls -la .devspace/
```

**Solutions:**

1. **Force rebuild:**
```bash
devspace deploy --force-build
```

2. **Clear DevSpace cache:**
```bash
rm -rf .devspace/
devspace deploy
```

3. **Change rebuild strategy:**
```yaml
images:
  backend:
    image: myregistry/backend
    rebuildStrategy: always  # Options: default, always, ignoreContextChanges
```

### Issue 4: Docker Build Failures

**Error Messages:**
```
Error response from daemon: failed to build
unable to prepare context: unable to evaluate symlinks
```

**Diagnosis:**
```bash
# Test Docker build directly
docker build -f Dockerfile -t test .

# Check Dockerfile syntax
docker build --check -f Dockerfile .
```

**Common Solutions:**

1. **Context issues:**
```yaml
images:
  backend:
    image: myregistry/backend
    dockerfile: ./Dockerfile
    context: ./  # Ensure context is correct
```

2. **Build args:**
```yaml
images:
  backend:
    image: myregistry/backend
    buildArgs:
      NODE_ENV: production
      API_URL: ${API_URL}
```

3. **Target stage:**
```yaml
images:
  backend:
    image: myregistry/backend
    target: production  # Specify build target
```

## Deployment Issues

### Issue 5: Manifest Not Found

**Error:**
```
Error: unable to read manifest: stat k8s/deployment.yaml: no such file or directory
```

**Diagnosis:**
```bash
# Check if files exist
ls -la k8s/

# Check devspace.yaml references
cat devspace.yaml | grep -A5 manifests
```

**Solutions:**

1. **Fix file paths:**
```yaml
deployments:
  backend:
    kubectl:
      manifests:
        - k8s/deployment.yaml  # Ensure path is relative to project root
        - k8s/service.yaml
```

2. **Use directory:**
```yaml
deployments:
  backend:
    kubectl:
      manifests:
        - k8s/  # Deploy all files in directory
```

### Issue 6: Manifest Not Applied

**Problem:** Created/modified manifest but changes not deployed

**Diagnosis:**
```bash
# Check if file is referenced in devspace.yaml
cat devspace.yaml | grep -B5 -A5 manifests

# Check what would be deployed
devspace print
```

**Solutions:**

1. **Add manifest to devspace.yaml:**
```yaml
deployments:
  backend:
    kubectl:
      manifests:
        - k8s/  # Ensures all k8s/ files are included
```

2. **Force redeploy:**
```bash
devspace deploy --force-deploy
```

### Issue 7: Deployment Stuck/Not Ready

**Error:**
```
Waiting for deployment "backend" rollout to finish: 0 of 1 updated replicas are available...
```

**Diagnosis:**
```bash
# Check pod status
kubectl get pods -n ${NAMESPACE}

# Describe pod for events
kubectl describe pod <pod-name> -n ${NAMESPACE}

# Check pod logs
kubectl logs <pod-name> -n ${NAMESPACE}

# Check events
kubectl get events -n ${NAMESPACE} --sort-by='.lastTimestamp'
```

**Common Causes and Solutions:**

1. **Image pull error (see Issue 1)**

2. **Application crash:**
```bash
# Check logs
kubectl logs <pod-name> -n ${NAMESPACE} --previous

# Check liveness/readiness probes
kubectl describe pod <pod-name> | grep -A10 Liveness
```

3. **Resource limits:**
```bash
# Check if pod is OOMKilled
kubectl describe pod <pod-name> | grep -i oom

# Increase limits
# In devspace.yaml:
deployments:
  backend:
    kubectl:
      patches:
        - op: add
          path: spec.template.spec.containers[0].resources
          value:
            limits:
              memory: "1Gi"
              cpu: "1000m"
```

4. **Port conflicts:**
```bash
# Check service and port configuration
kubectl get svc -n ${NAMESPACE}
kubectl describe svc backend -n ${NAMESPACE}
```

### Issue 8: CrashLoopBackOff

**Error:** Pod repeatedly crashes

**Diagnosis:**
```bash
# Get pod logs from crashed container
kubectl logs <pod-name> -n ${NAMESPACE} --previous

# Check exit code
kubectl describe pod <pod-name> -n ${NAMESPACE} | grep "Exit Code"

# Check events
kubectl get events -n ${NAMESPACE} | grep <pod-name>
```

**Common Solutions:**

1. **Missing environment variables:**
```yaml
deployments:
  backend:
    kubectl:
      patches:
        - op: add
          path: spec.template.spec.containers[0].env
          value:
            - name: DATABASE_URL
              value: ${DATABASE_URL}
```

2. **Missing dependencies:**
```yaml
deployments:
  backend:
    dependencies:
      - database  # Wait for database before starting backend
```

3. **Startup time too short:**
```yaml
# Add startup probe
# In k8s manifest:
startupProbe:
  httpGet:
    path: /health
    port: 8080
  failureThreshold: 30  # Allow 5 minutes (30 * 10s)
  periodSeconds: 10
```

## Configuration Issues

### Issue 9: Variable Not Resolved

**Error:** Variable appears literally in deployed manifest (e.g., `${VAR_NAME}`)

**Diagnosis:**
```bash
# Check variable definitions
cat devspace.yaml | grep -A5 "^vars:"

# Check rendered config
devspace print

# Check variable value
devspace print | grep ${VAR_NAME}
```

**Solutions:**

1. **Define variable:**
```yaml
vars:
  - name: VAR_NAME
    source: env
    default: "default-value"
```

2. **Provide via CLI:**
```bash
devspace deploy --var VAR_NAME=value
```

3. **Set environment variable:**
```bash
export VAR_NAME=value
devspace deploy
```

4. **Check variable source:**
```yaml
vars:
  # From environment
  - name: API_KEY
    source: env

  # From command
  - name: GIT_COMMIT
    value: $(git rev-parse HEAD)

  # Static
  - name: REGISTRY
    value: myregistry.io
```

### Issue 10: Interactive Prompts in CI/CD

**Problem:** Pipeline hangs waiting for user input

**Diagnosis:**
```bash
# Check for interactive variables
cat devspace.yaml | grep -A3 "question:"
```

**Cause:** Variables with `question` field or `source: input`

**Solutions:**

1. **Remove interactive variables:**
```yaml
# DON'T USE:
vars:
  - name: REGISTRY
    question: "Which registry?"

# USE:
vars:
  - name: REGISTRY
    source: env
    default: "myregistry.io"
```

2. **Provide all variables via CLI:**
```bash
devspace deploy --var VAR1=value1 --var VAR2=value2
```

3. **Disable profile activation prompts:**
```bash
devspace deploy --disable-profile-activation
```

### Issue 11: Profile Not Applied

**Problem:** Profile changes not taking effect

**Diagnosis:**
```bash
# Check active profile
devspace list profiles

# Print config with profile
devspace print -p production

# Compare with base config
diff <(devspace print) <(devspace print -p production)
```

**Solutions:**

1. **Explicitly specify profile:**
```bash
devspace deploy -p production
```

2. **Check profile activation conditions:**
```yaml
profiles:
  - name: production
    activation:
      - vars:
          ENV: production  # Requires ENV=production
```

3. **Test profile patches:**
```bash
# Validate profile syntax
devspace print -p production
```

### Issue 12: YAML Syntax Error

**Error:**
```
Error: yaml: line 15: mapping values are not allowed in this context
```

**Diagnosis:**
```bash
# Validate YAML syntax
yamllint devspace.yaml

# Or use Python
python3 -c "import yaml; yaml.safe_load(open('devspace.yaml'))"

# DevSpace built-in validation
devspace print
```

**Common Issues:**

1. **Indentation:**
```yaml
# WRONG (tabs)
images:
→   backend:

# RIGHT (spaces)
images:
    backend:
```

2. **String values with special characters:**
```yaml
# WRONG
value: $(echo "test")

# RIGHT
value: "$(echo \"test\")"
```

3. **Multi-line strings:**
```yaml
# Use pipe for literal multi-line
command: |-
  echo "line 1"
  echo "line 2"

# Use > for folded multi-line
description: >
  This is a long
  description that
  spans multiple lines
```

## Namespace and Context Issues

### Issue 13: Wrong Namespace/Context

**Problem:** Deployed to wrong cluster or namespace

**Diagnosis:**
```bash
# Check current context
kubectl config current-context

# Check current namespace
kubectl config view --minify | grep namespace

# Check where DevSpace deployed
kubectl get deployments --all-namespaces | grep backend
```

**Solutions:**

1. **Set context explicitly:**
```bash
devspace use context production-cluster
devspace use namespace production
```

2. **Specify in command:**
```bash
devspace deploy --kube-context=production-cluster -n production
```

3. **Configure in devspace.yaml:**
```yaml
deployments:
  backend:
    namespace: production  # Explicit namespace
```

4. **Profile-based namespace:**
```yaml
profiles:
  - name: production
    patches:
      - op: replace
        path: deployments.backend.namespace
        value: production
```

### Issue 14: Namespace Does Not Exist

**Error:**
```
Error: namespace "my-namespace" not found
```

**Solutions:**

1. **Create namespace:**
```bash
kubectl create namespace my-namespace
```

2. **Auto-create with hook:**
```yaml
hooks:
  - command: |
      kubectl create namespace ${DEVSPACE_NAMESPACE} --dry-run=client -o yaml | kubectl apply -f -
    events: ["before:deploy"]
    name: "ensure-namespace"
```

## Secret and ConfigMap Issues

### Issue 15: Secret Not Found

**Error:**
```
Error: Secret "app-secrets" not found
```

**Diagnosis:**
```bash
# List secrets
kubectl get secrets -n ${NAMESPACE}

# Describe secret
kubectl describe secret app-secrets -n ${NAMESPACE}
```

**Solutions:**

1. **Ensure secret is created before deployment:**
```yaml
hooks:
  - command: |
      kubectl create secret generic app-secrets \
        --from-literal=key="${VALUE}" \
        --dry-run=client -o yaml | kubectl apply -f -
    events: ["before:deploy"]  # MUST be before:deploy
    name: "create-secrets"
```

2. **Check secret is in correct namespace:**
```bash
kubectl get secrets --all-namespaces | grep app-secrets
```

### Issue 16: Environment Variable Empty

**Problem:** Environment variable in pod is empty

**Diagnosis:**
```bash
# Check pod environment
kubectl exec <pod-name> -n ${NAMESPACE} -- env

# Check secret content
kubectl get secret app-secrets -o yaml -n ${NAMESPACE}

# Decode secret value
kubectl get secret app-secrets -o jsonpath='{.data.key}' | base64 -d
```

**Solutions:**

1. **Verify secret creation:**
```bash
# Check if variable is set
echo $API_KEY

# Test secret creation
kubectl create secret generic test \
  --from-literal=key="${API_KEY}" \
  --dry-run=client -o yaml
```

2. **Use proper quotes:**
```bash
# CORRECT - use quotes
--from-literal=key="${API_KEY}"

# WRONG - no quotes, shell might interpret
--from-literal=key=$API_KEY
```

## Upload and Hook Issues

### Issue 17: File Upload Failed

**Error:**
```
Error: upload hook failed: no such file or directory
```

**Diagnosis:**
```bash
# Check if local file exists
ls -la ${CONFIG_PATH}

# Check variable resolution
devspace print | grep CONFIG_PATH

# Check container is running
kubectl get pods -n ${NAMESPACE}
```

**Solutions:**

1. **Verify file path:**
```yaml
vars:
  - name: CONFIG_PATH
    source: command
    command: |
      if [ -f ~/.config/app.json ]; then
        echo ~/.config/app.json
      else
        echo "/dev/null"  # Or fail with exit 1
      fi
```

2. **Check container selector:**
```yaml
hooks:
  - upload:
      localPath: ${CONFIG_PATH}
      containerPath: /app/config.json
    container:
      labelSelector:
        app: backend  # Ensure selector matches pods
    events: ["after:deploy:backend"]
    name: "upload-config"
```

3. **Ensure pod is ready:**
```yaml
hooks:
  - command: |
      kubectl wait --for=condition=ready pod -l app=backend \
        -n ${DEVSPACE_NAMESPACE} --timeout=300s
    events: ["after:deploy:backend"]
    name: "wait-for-pods"

  - upload:
      localPath: ${CONFIG_PATH}
      containerPath: /app/config.json
    container:
      labelSelector:
        app: backend
    events: ["after:deploy:backend"]
    name: "upload-config"
```

### Issue 18: Hook Command Failed

**Error:**
```
Error: hook "my-hook" failed with exit code 1
```

**Diagnosis:**
```bash
# Run hook command manually
kubectl create secret generic test --from-literal=key=value --dry-run=client

# Check hook definition
cat devspace.yaml | grep -A10 "name: \"my-hook\""
```

**Solutions:**

1. **Add error handling:**
```yaml
hooks:
  - command: |
      set -e  # Exit on error
      echo "Running hook..."

      # Command that might fail
      kubectl apply -f manifest.yaml || {
        echo "Failed to apply manifest"
        exit 1
      }
    events: ["before:deploy"]
    name: "my-hook"
```

2. **Make idempotent:**
```yaml
hooks:
  - command: |
      # Won't fail if secret exists
      kubectl create secret generic app-secrets \
        --from-literal=key="${VALUE}" \
        --dry-run=client -o yaml | kubectl apply -f -
    events: ["before:deploy"]
    name: "create-secrets"
```

## Performance Issues

### Issue 19: Slow Builds

**Problem:** Image builds take too long

**Solutions:**

1. **Use BuildKit caching:**
```yaml
images:
  backend:
    image: myregistry/backend
    buildKit:
      enabled: true
      args:
        - --cache-from=type=registry,ref=myregistry/backend:cache
        - --cache-to=type=registry,ref=myregistry/backend:cache,mode=max
```

2. **Optimize Dockerfile:**
```dockerfile
# Use specific base image versions
FROM node:18-alpine

# Copy package files first (better layer caching)
COPY package*.json ./
RUN npm ci

# Then copy source
COPY . .
```

3. **Skip unnecessary rebuilds:**
```yaml
images:
  backend:
    image: myregistry/backend
    rebuildStrategy: ignoreContextChanges  # Only rebuild on Dockerfile changes
```

### Issue 20: Slow Deployments

**Problem:** Deployments take too long

**Solutions:**

1. **Skip build if images exist:**
```bash
devspace deploy --skip-build
```

2. **Parallel deployments:**
```yaml
# DevSpace deploys in parallel by default
# Ensure no unnecessary dependencies
deployments:
  api:
    kubectl:
      manifests: [k8s/api/]
    # Remove if not needed:
    # dependencies: []

  worker:
    kubectl:
      manifests: [k8s/worker/]
```

3. **Reduce wait timeout:**
```bash
devspace deploy --wait --timeout=60  # Shorter timeout
```

## Debugging Tips

### Enable Debug Logging

```bash
# Verbose output
devspace deploy --debug

# Very verbose
devspace deploy --debug --debug
```

### Check DevSpace Cache

```bash
# View generated config
cat .devspace/generated.yaml

# Clear cache
rm -rf .devspace/
```

### Validate Configuration

```bash
# Show rendered config
devspace print

# Show with profile
devspace print -p production

# List all deployments
devspace list deployments

# List all profiles
devspace list profiles

# Analyze namespace
devspace analyze
```

### Check Kubernetes Resources

```bash
# Get all resources in namespace
kubectl get all -n ${NAMESPACE}

# Check events
kubectl get events -n ${NAMESPACE} --sort-by='.lastTimestamp'

# Describe resource
kubectl describe deployment backend -n ${NAMESPACE}

# Check logs
kubectl logs -l app=backend -n ${NAMESPACE} --tail=100
```

## Summary Checklist

When troubleshooting DevSpace issues:

1. [ ] Run `devspace print` to validate configuration
2. [ ] Check `kubectl get pods` to see pod status
3. [ ] Use `kubectl describe pod` to see events
4. [ ] Check `kubectl logs` for application errors
5. [ ] Verify images exist with `docker images`
6. [ ] Check namespace/context with `kubectl config current-context`
7. [ ] Validate variables are resolved in `devspace print`
8. [ ] Ensure secrets are created before deployment
9. [ ] Use `devspace --debug` for verbose output
10. [ ] Check `.devspace/generated.yaml` for cache state

Most DevSpace issues stem from:
- Image tag mismatches (manually applying manifests)
- Missing/incorrect variables
- Wrong namespace/context
- Missing secrets or configuration
- Build cache issues

Always use DevSpace commands (`devspace deploy`) instead of manual `kubectl` commands to avoid these issues.
