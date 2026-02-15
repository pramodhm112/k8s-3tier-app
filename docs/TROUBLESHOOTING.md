# Troubleshooting Guide

## Quick Diagnostics

Run these commands first to get an overview of what's happening:

```bash
# Check all resources at a glance
kubectl get all -n taskmanager

# Check pod status (look for CrashLoopBackOff, ImagePullBackOff, Pending)
kubectl get pods -n taskmanager -o wide

# Check events for recent issues
kubectl get events -n taskmanager --sort-by='.lastTimestamp' | tail -20
```

---

## Common Issues

### 1. Pods Stuck in `Pending` State

**Symptoms:** Pods show `Pending` status and never move to `Running`.

**Diagnosis:**
```bash
kubectl describe pod <pod-name> -n taskmanager
# Look at the Events section at the bottom
```

**Common Causes:**
- **Insufficient resources:** Node doesn't have enough CPU/memory. Reduce resource requests in the deployment YAML.
- **PVC not bound:** The PersistentVolumeClaim can't find a matching PersistentVolume.
  ```bash
  kubectl get pvc -n taskmanager
  kubectl get pv
  kubectl get storageclass
  ```
- **No matching nodes:** Taints/tolerations or nodeSelector preventing scheduling.

---

### 2. Pods in `CrashLoopBackOff`

**Symptoms:** Pod starts, crashes, restarts, crashes again.

**Diagnosis:**
```bash
# Check current pod logs
kubectl logs <pod-name> -n taskmanager

# Check previous crash logs
kubectl logs <pod-name> -n taskmanager --previous

# For backend: check the init container logs
kubectl logs <pod-name> -n taskmanager -c install-deps
```

**Common Causes:**
- **Backend can't connect to database:** Database isn't ready yet. Redeploy or wait.
  ```bash
  # Check if DB is ready
  kubectl exec -it deploy/postgres -n taskmanager -- pg_isready -U taskuser -d taskdb
  ```
- **Init container failed:** Python dependency installation failed (network issue).
  ```bash
  kubectl logs -l tier=backend -n taskmanager -c install-deps
  ```
- **Database init script error:** SQL syntax error in the ConfigMap.
  ```bash
  kubectl logs -l tier=database -n taskmanager
  ```

---

### 3. Frontend Returns 502 Bad Gateway

**Symptoms:** The HTML page loads but API calls show 502 errors.

**Diagnosis:**
```bash
# Check if backend pods are running
kubectl get pods -n taskmanager -l tier=backend

# Check backend logs
kubectl logs -l tier=backend -n taskmanager

# Test backend service from within the cluster
kubectl run test-curl --rm -it --image=curlimages/curl -n taskmanager -- \
  curl -s http://backend-service:5000/api/health
```

**Common Causes:**
- Backend pods not ready yet (init container still installing dependencies)
- Backend crashed (check logs)
- Backend service selector doesn't match pod labels

---

### 4. Frontend Returns 504 Gateway Timeout

**Symptoms:** API calls hang and then return 504.

**Diagnosis:**
```bash
# Check if backend is slow or hanging
kubectl exec -it deploy/frontend -n taskmanager -- \
  curl -v --max-time 10 http://backend-service:5000/api/health

# Check backend resource usage
kubectl top pods -n taskmanager
```

**Common Causes:**
- Database query taking too long
- Backend overwhelmed (scale up replicas)
- Nginx proxy timeout too short

---

### 5. Database Data Lost After Pod Restart

**Diagnosis:**
```bash
# Check if PVC is bound
kubectl get pvc -n taskmanager

# Check if the PV still exists
kubectl get pv

# Check the pod's volume mounts
kubectl describe pod -l tier=database -n taskmanager | grep -A5 "Mounts"
```

**Common Causes:**
- PVC was deleted and recreated (data lives on the PV)
- `subPath: pgdata` missing in volumeMount (causes permission errors on some drivers)
- StorageClass set to `Delete` reclaim policy

---

### 6. Network Policy Blocking Legitimate Traffic

**Symptoms:** Backend can't reach database, or frontend can't reach backend, but pods are running fine.

**Diagnosis:**
```bash
# List network policies
kubectl get networkpolicies -n taskmanager

# Describe them
kubectl describe networkpolicy db-allow-backend-only -n taskmanager
kubectl describe networkpolicy backend-allow-frontend-only -n taskmanager

# Test: Can backend reach database?
kubectl exec -it deploy/backend -n taskmanager -- sh -c \
  "PYTHONPATH=/app/deps python -c \"import psycopg2; c=psycopg2.connect(host='postgres-service',user='taskuser',password='taskpass123',dbname='taskdb'); print('OK')\""

# Temporarily remove network policies to test
kubectl delete networkpolicies --all -n taskmanager
```

**Note:** NetworkPolicies require a CNI plugin that supports them (Calico, Cilium, Weave). The default Kubernetes CNI (kubenet) does NOT enforce NetworkPolicies — they'll be created but have no effect.

---

### 7. ImagePullBackOff

**Symptoms:** Pod shows `ImagePullBackOff` or `ErrImagePull`.

**Diagnosis:**
```bash
kubectl describe pod <pod-name> -n taskmanager | grep -A5 "Events"
```

**Common Causes:**
- No internet access on cluster nodes
- Image name typo in the deployment YAML
- Docker Hub rate limiting (use `docker.io/library/` prefix)

---

## Debugging Commands Reference

```bash
# ── Pod Debugging ────────────────────────────────
# Shell into a running pod
kubectl exec -it deploy/backend -n taskmanager -- sh
kubectl exec -it deploy/frontend -n taskmanager -- sh
kubectl exec -it deploy/postgres -n taskmanager -- bash

# View real-time logs
kubectl logs -f deploy/backend -n taskmanager
kubectl logs -f deploy/frontend -n taskmanager
kubectl logs -f deploy/postgres -n taskmanager

# ── Database Debugging ───────────────────────────
# Connect to PostgreSQL interactively
kubectl exec -it deploy/postgres -n taskmanager -- psql -U taskuser -d taskdb

# List tables
kubectl exec -it deploy/postgres -n taskmanager -- psql -U taskuser -d taskdb -c "\dt"

# Count tasks
kubectl exec -it deploy/postgres -n taskmanager -- psql -U taskuser -d taskdb -c "SELECT COUNT(*) FROM tasks"

# ── Service & DNS Debugging ──────────────────────
# Test DNS resolution
kubectl run dns-test --rm -it --image=busybox -n taskmanager -- nslookup postgres-service
kubectl run dns-test --rm -it --image=busybox -n taskmanager -- nslookup backend-service

# Test HTTP connectivity
kubectl run test-curl --rm -it --image=curlimages/curl -n taskmanager -- \
  curl -s http://backend-service:5000/api/tasks

# ── Resource Usage ───────────────────────────────
kubectl top pods -n taskmanager
kubectl top nodes

# ── Events ───────────────────────────────────────
kubectl get events -n taskmanager --sort-by='.lastTimestamp'

# ── Describe Everything ─────────────────────────
kubectl describe pods -n taskmanager
kubectl describe svc -n taskmanager
kubectl describe pvc -n taskmanager
```

---

## Full Reset

If everything is broken and you want a clean start:

```bash
# Delete everything
kubectl delete namespace taskmanager

# Wait for namespace to fully terminate
kubectl get ns taskmanager   # should show "Terminating" then disappear

# Redeploy
cd scripts && ./deploy.sh
```
