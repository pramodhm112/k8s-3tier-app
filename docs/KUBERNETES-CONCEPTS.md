# Kubernetes Concepts Reference

This document maps every Kubernetes concept used in the project to the specific manifest file and explains why it's used. Useful for CKA/CKAD exam preparation and learning.

---

## Concepts Used

### 1. Namespaces
**File:** `manifests/00-namespace/namespace.yaml`

Namespaces provide logical isolation of resources within a cluster. All our application resources live in the `taskmanager` namespace, keeping them separate from the `default` namespace and other workloads.

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: taskmanager
```

**CKA/CKAD Relevance:** Namespace creation, switching contexts between namespaces, resource quotas per namespace.

---

### 2. Secrets
**File:** `manifests/01-database/postgres-secret.yaml`

Secrets store sensitive data (passwords, tokens, keys) in base64-encoded format. Our database credentials are stored as a Secret rather than hardcoded in the Deployment.

```yaml
kind: Secret
type: Opaque
data:
  POSTGRES_USER: dGFza3VzZXI=         # taskuser
  POSTGRES_PASSWORD: dGFza3Bhc3MxMjM=  # taskpass123
```

**How it's consumed:** The backend Deployment uses `envFrom.secretRef` to inject all keys as environment variables.

---

### 3. ConfigMaps
**Files:** `manifests/01-database/postgres-configmap.yaml`, `manifests/02-backend/backend-configmap.yaml`, `manifests/03-frontend/nginx-configmap.yaml`, `manifests/03-frontend/frontend-html-configmap.yaml`

ConfigMaps store non-sensitive configuration data. We use them for:
- SQL initialization script (mounted as a file)
- Flask application code (mounted as files)
- Nginx configuration (mounted as a file)
- Frontend HTML (mounted as a file)

**Mount patterns used:**
```yaml
# Mount entire ConfigMap as a directory
volumeMounts:
  - name: postgres-init
    mountPath: /docker-entrypoint-initdb.d

# Mount a single key as a specific file
volumeMounts:
  - name: nginx-config
    mountPath: /etc/nginx/conf.d/default.conf
    subPath: default.conf
```

---

### 4. PersistentVolumeClaims (PVC)
**File:** `manifests/01-database/postgres-pvc.yaml`

PVCs request storage from the cluster. Our PostgreSQL database uses a 1Gi PVC with `ReadWriteOnce` access mode to persist data across pod restarts.

```yaml
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
```

**Key Concepts:** Access modes (RWO, RWX, ROX), StorageClass, dynamic provisioning, PV lifecycle.

---

### 5. Deployments
**Files:** All `*-deployment.yaml` files

Deployments manage the desired state of pods — replicas, update strategy, and rollback capability.

**Strategies used:**
- `Recreate` — for PostgreSQL (only one pod should access the PVC at a time)
- `RollingUpdate` (default) — for frontend and backend (zero-downtime updates)

---

### 6. Services
**Files:** All `*-deployment.yaml` files (Service resources are bundled with Deployments)

Services provide stable network endpoints for pods.

| Service | Type | Port | Purpose |
|---|---|---|---|
| `postgres-service` | ClusterIP | 5432 | Internal access to database |
| `backend-service` | ClusterIP | 5000 | Internal access to API |
| `frontend-service` | NodePort | 30080 → 80 | External access to UI |

**Key Concepts:** ClusterIP (internal), NodePort (external), Service discovery via DNS (`backend-service.taskmanager.svc.cluster.local`).

---

### 7. Init Containers
**File:** `manifests/02-backend/backend-deployment.yaml`

Init containers run before the main container starts. Our backend uses an init container to install Python dependencies into a shared volume.

```yaml
initContainers:
  - name: install-deps
    image: python:3.11-slim
    command: ['sh', '-c']
    args:
      - pip install --target=/app/deps -r /app/src/requirements.txt
```

**Key Concepts:** Init containers run to completion before main containers start, can share volumes with main containers via `emptyDir`.

---

### 8. Liveness and Readiness Probes
**Files:** All `*-deployment.yaml` files

Probes tell Kubernetes how to check if a container is healthy.

| Tier | Probe Type | Method | Endpoint/Command |
|---|---|---|---|
| Database | Liveness + Readiness | `exec` | `pg_isready -U taskuser -d taskdb` |
| Backend | Liveness + Readiness | `httpGet` | `GET /api/health:5000` |
| Frontend | Liveness + Readiness | `httpGet` | `GET /healthz:80` |

**Key Concepts:**
- **Liveness:** If it fails, Kubernetes **restarts** the container
- **Readiness:** If it fails, Kubernetes **stops sending traffic** to the pod
- `initialDelaySeconds`, `periodSeconds`, `failureThreshold`

---

### 9. Resource Requests and Limits
**Files:** All `*-deployment.yaml` files

Resource management prevents any single pod from consuming all node resources.

```yaml
resources:
  requests:     # Minimum guaranteed resources
    cpu: 100m
    memory: 128Mi
  limits:       # Maximum allowed resources
    cpu: 500m
    memory: 512Mi
```

**Key Concepts:** QoS classes (Guaranteed, Burstable, BestEffort), scheduling based on requests, OOMKill based on limits.

---

### 10. NetworkPolicies
**File:** `manifests/04-network-policies/network-policies.yaml`

NetworkPolicies control pod-to-pod communication at the network level.

```yaml
# Only backend pods can reach the database
spec:
  podSelector:
    matchLabels:
      tier: database
  ingress:
    - from:
        - podSelector:
            matchLabels:
              tier: backend
      ports:
        - port: 5432
```

**Key Concepts:** Default deny, ingress/egress rules, pod selectors, namespace selectors. Requires a CNI that supports NetworkPolicies (Calico, Cilium).

---

### 11. Labels and Selectors
**Used throughout all manifests**

Labels are key-value pairs attached to resources. Selectors filter resources by labels.

```yaml
# Labels applied to all resources
labels:
  app: taskmanager    # Application name
  tier: frontend      # Which tier (frontend/backend/database)

# Service selector: routes traffic to pods with matching labels
selector:
  app: taskmanager
  tier: backend
```

**Key Concepts:** Equality-based selectors, set-based selectors, label conventions (app.kubernetes.io/*).

---

### 12. Volumes and Volume Mounts

**Volume types used:**

| Type | Where | Purpose |
|---|---|---|
| `persistentVolumeClaim` | Database | Persist PostgreSQL data |
| `configMap` | All tiers | Inject config files and app code |
| `emptyDir` | Backend | Share data between init and main containers |

**Key Concept:** `subPath` — mounts a single key from a ConfigMap as a file without replacing the entire directory.

---

## Concept Map

```
                    Namespace (taskmanager)
                           │
        ┌──────────────────┼──────────────────┐
        │                  │                  │
   Deployment          Deployment         Deployment
   (frontend)          (backend)          (postgres)
        │                  │                  │
   ┌────┴────┐       ┌────┴────┐       ┌────┴────┐
   │ Probes  │       │ Probes  │       │ Probes  │
   │ Limits  │       │ Limits  │       │ Limits  │
   │ Volumes │       │ Volumes │       │ Volumes │
   │ Labels  │       │ InitCtr │       │ PVC     │
   └────┬────┘       │ Labels  │       │ Labels  │
        │            └────┬────┘       └────┬────┘
   Service            Service            Service
   (NodePort)         (ClusterIP)        (ClusterIP)
        │                  │                  │
        └──── NetworkPolicy ──── NetworkPolicy ┘
              (who can talk to whom)

   ConfigMaps ──── Nginx conf, HTML, Flask code, SQL init
   Secrets ─────── Database credentials
```

---

## Exam Tips (CKA/CKAD)

1. **Create from scratch:** Practice creating all these resources using `kubectl create` imperative commands, then converting to YAML with `--dry-run=client -o yaml`
2. **Debugging flow:** `get pods` → `describe pod` → `logs` → `exec` → `get events`
3. **Service types:** Know when to use ClusterIP, NodePort, LoadBalancer, ExternalName
4. **Probe types:** Know the difference between liveness, readiness, and startup probes
5. **NetworkPolicy:** Practice creating allow/deny rules with different selectors
6. **Resource limits:** Understand how requests affect scheduling and limits affect runtime
