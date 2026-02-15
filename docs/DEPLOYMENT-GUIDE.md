# Deployment Guide

## Prerequisites

- A running Kubernetes cluster (KodeKloud Playground, Minikube, Kind, or any standard cluster)
- `kubectl` configured and connected to the cluster
- Cluster nodes must have internet access (to pull container images)

---

## Option 1: Automated Deployment (Recommended)

The deploy script handles everything including dependency ordering and health-check waits.

```bash
# Navigate to the scripts directory
cd k8s-3tier-app/scripts

# Make the script executable
chmod +x deploy.sh

# Deploy all tiers
./deploy.sh
```

The script will:
1. Run pre-flight checks (kubectl, cluster connectivity)
2. Create the `taskmanager` namespace
3. Deploy PostgreSQL and wait for it to be ready
4. Deploy the Flask API backend and wait for dependencies to install
5. Deploy the Nginx frontend
6. Apply NetworkPolicies
7. Print the access URL

### Script Options

```bash
./deploy.sh              # Deploy everything
./deploy.sh --status     # Show current status of all resources
./deploy.sh --cleanup    # Remove all resources (deletes namespace)
./deploy.sh --help       # Show usage help
```

---

## Option 2: Manual Deployment (Step by Step)

Use this approach to understand each resource being created.

### Step 1: Create the Namespace

```bash
kubectl apply -f manifests/00-namespace/namespace.yaml

# Verify
kubectl get namespaces | grep taskmanager
```

### Step 2: Deploy the Database Tier

Deploy in this order — Secret and ConfigMap must exist before the Deployment references them.

```bash
# Create database credentials
kubectl apply -f manifests/01-database/postgres-secret.yaml

# Create the initialization SQL script
kubectl apply -f manifests/01-database/postgres-configmap.yaml

# Create persistent storage
kubectl apply -f manifests/01-database/postgres-pvc.yaml

# Deploy PostgreSQL
kubectl apply -f manifests/01-database/postgres-deployment.yaml

# Wait for the database to be ready
kubectl wait --for=condition=Ready pod -l app=taskmanager,tier=database \
    -n taskmanager --timeout=120s

# Verify database is running
kubectl get pods -n taskmanager -l tier=database
kubectl logs -l tier=database -n taskmanager | tail -5
```

### Step 3: Deploy the Backend Tier

The backend depends on the database being available.

```bash
# Deploy the Flask application code
kubectl apply -f manifests/02-backend/backend-configmap.yaml

# Deploy the backend pods and service
kubectl apply -f manifests/02-backend/backend-deployment.yaml

# Wait for backend to be ready (init container installs Python dependencies)
kubectl wait --for=condition=Ready pod -l app=taskmanager,tier=backend \
    -n taskmanager --timeout=180s

# Verify backend is running
kubectl get pods -n taskmanager -l tier=backend

# Check init container completed successfully
kubectl logs -l tier=backend -n taskmanager -c install-deps | tail -3
```

### Step 4: Deploy the Frontend Tier

```bash
# Deploy Nginx configuration (reverse proxy + static files)
kubectl apply -f manifests/03-frontend/nginx-configmap.yaml

# Deploy the HTML/CSS/JS frontend
kubectl apply -f manifests/03-frontend/frontend-html-configmap.yaml

# Deploy frontend pods and NodePort service
kubectl apply -f manifests/03-frontend/frontend-deployment.yaml

# Wait for frontend to be ready
kubectl wait --for=condition=Ready pod -l app=taskmanager,tier=frontend \
    -n taskmanager --timeout=60s

# Verify
kubectl get pods -n taskmanager -l tier=frontend
kubectl get svc -n taskmanager frontend-service
```

### Step 5: Apply Network Policies

```bash
kubectl apply -f manifests/04-network-policies/network-policies.yaml

# Verify policies are created
kubectl get networkpolicies -n taskmanager
```

### Step 6: Verify Everything

```bash
# All resources
kubectl get all -n taskmanager

# Check PVC is bound
kubectl get pvc -n taskmanager

# Test the API
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
curl http://${NODE_IP}:30080/api/health
```

---

## Accessing the Application

### Get the Node IP

```bash
# Method 1: From kubectl
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
echo "App URL: http://${NODE_IP}:30080"

# Method 2: List all node IPs
kubectl get nodes -o wide
```

### Access Points

| What | URL |
|---|---|
| Web Dashboard | `http://<NODE_IP>:30080` |
| API Health Check | `http://<NODE_IP>:30080/api/health` |
| List Tasks | `http://<NODE_IP>:30080/api/tasks` |
| Task Statistics | `http://<NODE_IP>:30080/api/stats` |

### KodeKloud Playground Specific

In the KodeKloud playground, you can access the application by:
1. Getting the node IP from the terminal: `kubectl get nodes -o wide`
2. Using the built-in port access feature if available
3. Using `curl` directly from the terminal

---

## Updating the Application

### Update Frontend HTML

```bash
# Edit the ConfigMap
kubectl edit configmap frontend-html -n taskmanager

# Restart frontend pods to pick up changes
kubectl rollout restart deployment frontend -n taskmanager
```

### Update Backend Code

```bash
# Edit the ConfigMap
kubectl edit configmap backend-code -n taskmanager

# Restart backend pods (will re-run init container)
kubectl rollout restart deployment backend -n taskmanager
```

### Update Database Schema

```bash
# Connect to PostgreSQL directly
kubectl exec -it deploy/postgres -n taskmanager -- psql -U taskuser -d taskdb

# Run SQL commands interactively
taskdb=# ALTER TABLE tasks ADD COLUMN assignee VARCHAR(100);
taskdb=# \q
```

---

## Scaling

```bash
# Scale backend to 4 replicas
kubectl scale deployment backend -n taskmanager --replicas=4

# Scale frontend to 3 replicas
kubectl scale deployment frontend -n taskmanager --replicas=3

# Verify
kubectl get pods -n taskmanager
```

---

## Cleanup

```bash
# Option 1: Using the script
./scripts/deploy.sh --cleanup

# Option 2: Delete the namespace (removes everything)
kubectl delete namespace taskmanager

# Option 3: Delete individual tiers (reverse order)
kubectl delete -f manifests/04-network-policies/
kubectl delete -f manifests/03-frontend/
kubectl delete -f manifests/02-backend/
kubectl delete -f manifests/01-database/
kubectl delete -f manifests/00-namespace/
```
