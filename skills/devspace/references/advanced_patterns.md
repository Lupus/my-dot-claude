# DevSpace Advanced Patterns

This document covers advanced DevSpace patterns for complex deployment scenarios.

## Helm Deployments

DevSpace supports Helm charts for more sophisticated deployments.

### Using Local Helm Charts

```yaml
deployments:
  backend:
    helm:
      chart:
        name: ./charts/backend
      values:
        image:
          repository: ${runtime.images.backend.imageName}
          tag: ${runtime.images.backend.tag}
        replicas: 3
        resources:
          limits:
            cpu: "1000m"
            memory: "512Mi"
```

### Using Remote Helm Charts

```yaml
deployments:
  redis:
    helm:
      chart:
        name: redis
        repo: https://charts.bitnami.com/bitnami
        version: "17.3.7"
      values:
        auth:
          enabled: true
          password: ${REDIS_PASSWORD}
        master:
          persistence:
            enabled: true
            size: 8Gi
```

### ComponentChart (Built-in Helm Chart)

DevSpace provides a built-in Helm chart for common Kubernetes resources:

```yaml
deployments:
  app:
    helm:
      componentChart: true
      values:
        containers:
          - image: ${runtime.images.app.image}
            env:
              - name: DATABASE_URL
                value: ${DATABASE_URL}
            resources:
              limits:
                cpu: "500m"
                memory: "256Mi"
        service:
          ports:
            - port: 8080
        ingress:
          enabled: true
          hosts:
            - host: app.example.com
              paths:
                - path: /
                  pathType: Prefix
```

## Kustomize Integration

DevSpace works with Kustomize for manifest customization.

### Basic Kustomize Usage

```yaml
deployments:
  backend:
    kubectl:
      kustomize: true
      manifests:
        - k8s/overlays/production
```

### Structure:
```
k8s/
├── base/
│   ├── deployment.yaml
│   ├── service.yaml
│   └── kustomization.yaml
└── overlays/
    ├── development/
    │   └── kustomization.yaml
    ├── staging/
    │   └── kustomization.yaml
    └── production/
        └── kustomization.yaml
```

### Profile-Based Kustomize

```yaml
deployments:
  backend:
    kubectl:
      kustomize: true
      manifests:
        - k8s/overlays/development

profiles:
  - name: staging
    patches:
      - op: replace
        path: deployments.backend.kubectl.manifests
        value:
          - k8s/overlays/staging

  - name: production
    patches:
      - op: replace
        path: deployments.backend.kubectl.manifests
        value:
          - k8s/overlays/production
```

## Deployment Patches

Patches allow modifying manifests without changing source files.

### JSON Patch Operations

```yaml
deployments:
  backend:
    kubectl:
      manifests:
        - k8s/deployment.yaml
      patches:
        # Replace image
        - op: replace
          path: spec.template.spec.containers[0].image
          value: ${runtime.images.backend.image}:${runtime.images.backend.tag}

        # Add environment variable
        - op: add
          path: spec.template.spec.containers[0].env
          value:
            - name: ENVIRONMENT
              value: production
            - name: LOG_LEVEL
              value: info

        # Increase replicas
        - op: replace
          path: spec.replicas
          value: 5

        # Add resource limits
        - op: add
          path: spec.template.spec.containers[0].resources
          value:
            limits:
              cpu: "1000m"
              memory: "1Gi"
            requests:
              cpu: "500m"
              memory: "512Mi"

        # Add node selector
        - op: add
          path: spec.template.spec.nodeSelector
          value:
            node-type: production
```

### Strategic Merge Patches

```yaml
deployments:
  backend:
    kubectl:
      manifests:
        - k8s/deployment.yaml
      patches:
        - op: replace
          path: spec.template.spec
          value:
            containers:
              - name: backend
                env:
                  - name: DATABASE_URL
                    valueFrom:
                      secretKeyRef:
                        name: db-secret
                        key: url
            affinity:
              podAntiAffinity:
                requiredDuringSchedulingIgnoredDuringExecution:
                  - labelSelector:
                      matchLabels:
                        app: backend
                    topologyKey: kubernetes.io/hostname
```

## Complex Pipeline Examples

### Multi-Stage CI/CD Pipeline

```yaml
pipelines:
  # Build all images
  build: |-
    build_images --all

  # Unit tests
  test: |-
    run_default_pipeline build
    echo "Running unit tests..."
    # Run tests in local containers
    run_default_pipeline run-tests

  # Deploy to staging and run integration tests
  staging: |-
    create_deployments --all
    run_default_pipeline wait-ready
    run_default_pipeline integration-tests

  # Deploy to production with validation
  production: |-
    create_deployments --all
    run_default_pipeline wait-ready
    run_default_pipeline smoke-tests
    run_default_pipeline notify-success

  # Wait for deployments to be ready
  wait-ready: |-
    kubectl wait --for=condition=available deployment/backend \
      -n ${DEVSPACE_NAMESPACE} --timeout=300s
    kubectl wait --for=condition=available deployment/frontend \
      -n ${DEVSPACE_NAMESPACE} --timeout=300s

  # Run integration tests
  integration-tests: |-
    kubectl run integration-tests \
      --image=test-runner:latest \
      --restart=Never \
      --rm -i \
      -- pytest tests/integration/

  # Run smoke tests
  smoke-tests: |-
    kubectl run smoke-tests \
      --image=test-runner:latest \
      --restart=Never \
      --rm -i \
      -- pytest tests/smoke/

  # Cleanup
  cleanup: |-
    run_default_pipeline purge
    kubectl delete namespace ${DEVSPACE_NAMESPACE} --wait=false

commands:
  run-tests:
    command: |-
      docker compose -f docker-compose.test.yml up --abort-on-container-exit

  notify-success:
    command: |-
      echo "Deployment successful to ${DEVSPACE_NAMESPACE}"
      # Send notification (Slack, email, etc.)
```

### Blue-Green Deployment Pipeline

```yaml
vars:
  - name: DEPLOYMENT_COLOR
    source: env
    default: blue

pipelines:
  deploy-blue-green: |-
    # Build new version
    build_images --all

    # Deploy to inactive color
    if [ "${DEPLOYMENT_COLOR}" = "blue" ]; then
      export NEW_COLOR=green
    else
      export NEW_COLOR=blue
    fi

    # Deploy new version
    create_deployments app-${NEW_COLOR}

    # Wait for new deployment
    kubectl wait --for=condition=available \
      deployment/app-${NEW_COLOR} \
      -n ${DEVSPACE_NAMESPACE} --timeout=300s

    # Run smoke tests on new deployment
    run_default_pipeline smoke-test --set COLOR=${NEW_COLOR}

    # Switch traffic
    kubectl patch service app \
      -n ${DEVSPACE_NAMESPACE} \
      -p '{"spec":{"selector":{"version":"'${NEW_COLOR}'"}}}'

    echo "Traffic switched to ${NEW_COLOR}"

    # Optional: cleanup old deployment after validation
    # kubectl delete deployment app-${DEPLOYMENT_COLOR} -n ${DEVSPACE_NAMESPACE}

commands:
  smoke-test:
    command: |-
      # Run smoke tests against the new deployment
      kubectl run smoke-test-${COLOR} \
        --image=test-runner:latest \
        --restart=Never \
        --rm -i \
        -- curl http://app-${COLOR}:8080/health
```

### Canary Deployment Pipeline

```yaml
pipelines:
  canary-deploy: |-
    # Build new version
    build_images --all

    # Deploy canary with 10% traffic
    create_deployments app-canary

    # Wait for canary
    kubectl wait --for=condition=available \
      deployment/app-canary \
      -n ${DEVSPACE_NAMESPACE} --timeout=300s

    # Monitor canary metrics
    echo "Monitoring canary for 5 minutes..."
    sleep 300

    # Check error rate
    ERROR_RATE=$(run_default_pipeline check-error-rate)

    if [ "${ERROR_RATE}" -lt "1" ]; then
      echo "Canary successful, rolling out to production"
      run_default_pipeline rollout-production
    else
      echo "Canary failed, rolling back"
      run_default_pipeline rollback-canary
    fi

commands:
  check-error-rate:
    command: |-
      # Query metrics from monitoring system
      # Return error rate percentage
      echo "0"  # Placeholder

  rollout-production:
    command: |-
      # Scale up canary, scale down old version
      kubectl scale deployment app-canary --replicas=5 -n ${DEVSPACE_NAMESPACE}
      kubectl scale deployment app --replicas=0 -n ${DEVSPACE_NAMESPACE}
      # Rename canary to main
      kubectl delete deployment app -n ${DEVSPACE_NAMESPACE}
      kubectl get deployment app-canary -n ${DEVSPACE_NAMESPACE} -o yaml | \
        sed 's/app-canary/app/g' | kubectl apply -f -
      kubectl delete deployment app-canary -n ${DEVSPACE_NAMESPACE}

  rollback-canary:
    command: |-
      kubectl delete deployment app-canary -n ${DEVSPACE_NAMESPACE}
```

## Multi-Service Deployments

### Microservices Architecture

```yaml
version: v2beta1
name: microservices

vars:
  - name: REGISTRY
    source: env
    default: dev.registry.io
  - name: VERSION
    value: $(git describe --always)

images:
  api:
    image: ${REGISTRY}/api
    tags: ["${VERSION}", "latest"]
    dockerfile: ./services/api/Dockerfile
    context: ./services/api

  worker:
    image: ${REGISTRY}/worker
    tags: ["${VERSION}", "latest"]
    dockerfile: ./services/worker/Dockerfile
    context: ./services/worker

  frontend:
    image: ${REGISTRY}/frontend
    tags: ["${VERSION}", "latest"]
    dockerfile: ./services/frontend/Dockerfile
    context: ./services/frontend

deployments:
  database:
    helm:
      chart:
        name: postgresql
        repo: https://charts.bitnami.com/bitnami
      values:
        auth:
          password: ${DB_PASSWORD}

  redis:
    helm:
      chart:
        name: redis
        repo: https://charts.bitnami.com/bitnami

  api:
    kubectl:
      manifests:
        - k8s/api/
    dependencies:
      - database
      - redis

  worker:
    kubectl:
      manifests:
        - k8s/worker/
    dependencies:
      - database
      - redis

  frontend:
    kubectl:
      manifests:
        - k8s/frontend/
    dependencies:
      - api

pipelines:
  deploy: |-
    build_images --all
    create_deployments --all

  deploy-api-only: |-
    build_images api
    create_deployments api

  deploy-frontend-only: |-
    build_images frontend
    create_deployments frontend
```

## Advanced Hooks

### Pre and Post Deployment Hooks

```yaml
hooks:
  # Before building images
  - command: echo "Starting build process"
    events: ["before:build"]
    name: "pre-build"

  # After building images
  - command: echo "Build completed"
    events: ["after:build"]
    name: "post-build"

  # Before deployment
  - command: |
      # Run database migrations
      kubectl run migration \
        --image=${runtime.images.backend.image} \
        --restart=Never \
        --rm -i \
        -- python manage.py migrate
    events: ["before:deploy"]
    name: "run-migrations"

  # After deployment
  - command: |
      # Warm up cache
      kubectl run cache-warmup \
        --image=${runtime.images.backend.image} \
        --restart=Never \
        --rm -i \
        -- python manage.py warmup_cache
    events: ["after:deploy"]
    name: "warmup-cache"

  # On deployment error
  - command: |
      echo "Deployment failed, sending notification"
      # Send alert
    events: ["error:deploy"]
    name: "alert-on-failure"
```

### Container Lifecycle Hooks

```yaml
hooks:
  # Execute command in running container
  - exec:
      command: ["/app/scripts/post-deploy.sh"]
    container:
      imageSelector: ${runtime.images.backend.image}
    events: ["after:deploy:backend"]
    name: "post-deploy-script"

  # Log streaming
  - logs:
      follow: true
    container:
      labelSelector:
        app: backend
    events: ["after:deploy:backend"]
    name: "stream-logs"
```

## Build Customization

### Multi-Stage Dockerfiles

```yaml
images:
  backend:
    image: ${REGISTRY}/backend
    dockerfile: ./Dockerfile
    target: production  # Build specific stage
    buildArgs:
      NODE_ENV: production
      APP_VERSION: ${VERSION}
```

### Custom Build Commands

```yaml
images:
  backend:
    image: ${REGISTRY}/backend
    custom:
      command: ./scripts/custom-build.sh
      args:
        - ${VERSION}
        - ${REGISTRY}
    tags:
      - ${VERSION}
```

### Build Kit Features

```yaml
images:
  backend:
    image: ${REGISTRY}/backend
    buildKit:
      enabled: true
      args:
        - --cache-from=type=registry,ref=${REGISTRY}/backend:cache
        - --cache-to=type=registry,ref=${REGISTRY}/backend:cache,mode=max
```

## Health Checks and Validation

### Custom Health Checks

```yaml
pipelines:
  deploy-with-validation: |-
    create_deployments --all
    run_default_pipeline validate-health

commands:
  validate-health:
    command: |-
      # Wait for pods to be ready
      kubectl wait --for=condition=ready pod -l app=backend \
        -n ${DEVSPACE_NAMESPACE} --timeout=300s

      # Check health endpoint
      POD=$(kubectl get pod -l app=backend -o jsonpath='{.items[0].metadata.name}')
      kubectl exec $POD -- curl -f http://localhost:8080/health

      echo "Health check passed"
```

### Readiness Gates

Ensure dependent services are ready:

```yaml
pipelines:
  deploy-with-dependencies: |-
    create_deployments database
    run_default_pipeline wait-for-database
    create_deployments backend
    run_default_pipeline wait-for-backend
    create_deployments frontend

commands:
  wait-for-database:
    command: |-
      kubectl wait --for=condition=ready pod -l app=database \
        -n ${DEVSPACE_NAMESPACE} --timeout=300s

      # Test database connection
      kubectl run db-test --image=postgres:latest --restart=Never --rm -i \
        -- psql ${DATABASE_URL} -c "SELECT 1"

  wait-for-backend:
    command: |-
      kubectl wait --for=condition=ready pod -l app=backend \
        -n ${DEVSPACE_NAMESPACE} --timeout=300s

      # Test API endpoint
      kubectl run api-test --image=curlimages/curl --restart=Never --rm -i \
        -- curl -f http://backend:8080/health
```

## Resource Management

### Resource Quotas by Profile

```yaml
profiles:
  - name: development
    patches:
      - op: add
        path: deployments.backend.kubectl.patches
        value:
          - op: add
            path: spec.template.spec.containers[0].resources
            value:
              limits:
                cpu: "500m"
                memory: "512Mi"
              requests:
                cpu: "100m"
                memory: "128Mi"

  - name: production
    patches:
      - op: add
        path: deployments.backend.kubectl.patches
        value:
          - op: add
            path: spec.template.spec.containers[0].resources
            value:
              limits:
                cpu: "2000m"
                memory: "2Gi"
              requests:
                cpu: "1000m"
                memory: "1Gi"
          - op: replace
            path: spec.replicas
            value: 5
```

### Horizontal Pod Autoscaling

```yaml
deployments:
  backend:
    kubectl:
      manifests:
        - k8s/deployment.yaml
        - k8s/hpa.yaml  # HorizontalPodAutoscaler manifest

# k8s/hpa.yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: backend
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: backend
  minReplicas: 2
  maxReplicas: 10
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
```

## Advanced Variable Patterns

### Conditional Variables

```yaml
vars:
  - name: ENVIRONMENT
    source: env
    default: development

  - name: DATABASE_URL
    value: |-
      $(
        if [ "${ENVIRONMENT}" = "production" ]; then
          echo "postgresql://prod-db:5432/app"
        else
          echo "postgresql://dev-db:5432/app"
        fi
      )

  - name: LOG_LEVEL
    value: |-
      $(
        case "${ENVIRONMENT}" in
          production) echo "info" ;;
          staging) echo "debug" ;;
          *) echo "trace" ;;
        esac
      )
```

### Complex Command Variables

```yaml
vars:
  - name: BUILD_INFO
    source: command
    command: |
      cat <<EOF
      {
        "version": "$(git describe --always)",
        "branch": "$(git rev-parse --abbrev-ref HEAD)",
        "commit": "$(git rev-parse HEAD)",
        "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      }
      EOF
```

## Summary

These advanced patterns enable:
- Complex multi-environment deployments
- Sophisticated CI/CD pipelines
- Blue-green and canary deployments
- Multi-service orchestration
- Advanced health checks and validation
- Resource management and autoscaling
- Custom build processes

Refer to these patterns when standard configurations are insufficient for production requirements.
