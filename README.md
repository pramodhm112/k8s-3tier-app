# ☸ Kubernetes 3-Tier Task Manager

A production-style **3-tier web application** built entirely with Kubernetes manifests, designed for the **KodeKloud Kubernetes Playground** (or any standard K8s cluster).

```
Browser ──► Nginx (Frontend) ──► Flask API (Backend) ──► PostgreSQL (Database)
            NodePort :30080       ClusterIP :5000         ClusterIP :5432
```

---

## Quick Start

```bash
cd scripts && chmod +x deploy.sh && ./deploy.sh
```

Access the app at `http://<NODE_IP>:30080` — the script prints the URL when done.

---

## What's Inside

| Tier | Technology | Image | Replicas | Service |
|---|---|---|---|---|
| **Frontend** | Nginx + HTML/CSS/JS | `nginx:1.25-alpine` | 2 | NodePort :30080 |
| **Backend** | Python Flask REST API | `python:3.11-slim` | 2 | ClusterIP :5000 |
| **Database** | PostgreSQL 15 | `postgres:15-alpine` | 1 | ClusterIP :5432 |

**Features:**
- Dark-themed Task Manager dashboard with real-time stats
- Full CRUD REST API (7 endpoints) with health checks
- Auto-initialized database schema with sample data
- Nginx reverse proxy (browser only talks to Nginx)
- Init container pattern for Python dependency management
- NetworkPolicies enforcing strict tier isolation
- PersistentVolumeClaim for database durability
- Liveness/Readiness probes on all tiers
- Resource requests and limits on all containers

---

## Project Structure

```
k8s-3tier-app/
│
├── manifests/                          # Kubernetes YAML manifests
│   ├── 00-namespace/
│   │   └── namespace.yaml              # taskmanager namespace
│   ├── 01-database/
│   │   ├── postgres-secret.yaml        # DB credentials (Secret)
│   │   ├── postgres-configmap.yaml     # Init SQL script (ConfigMap)
│   │   ├── postgres-pvc.yaml           # Persistent storage (PVC)
│   │   └── postgres-deployment.yaml    # PostgreSQL Deployment + Service
│   ├── 02-backend/
│   │   ├── backend-configmap.yaml      # Flask app code + requirements.txt
│   │   └── backend-deployment.yaml     # Backend Deployment + Service
│   ├── 03-frontend/
│   │   ├── nginx-configmap.yaml        # Nginx reverse proxy config
│   │   ├── frontend-html-configmap.yaml # HTML/CSS/JS application
│   │   └── frontend-deployment.yaml    # Frontend Deployment + NodePort Service
│   └── 04-network-policies/
│       └── network-policies.yaml       # Tier isolation rules
│
├── src/                                # Source code (standalone, readable copies)
│   ├── backend/
│   │   ├── app.py                      # Flask REST API (Python)
│   │   └── requirements.txt            # Python dependencies
│   ├── frontend/
│   │   ├── index.html                  # Task Manager dashboard (HTML/CSS/JS)
│   │   └── default.conf                # Nginx configuration
│   └── database/
│       └── init.sql                    # PostgreSQL schema + seed data
│
├── scripts/
│   └── deploy.sh                       # One-click deploy/cleanup/status script
│
├── docs/                               # Documentation
│   ├── ARCHITECTURE.md                 # Architecture diagrams and tier details
│   ├── DEPLOYMENT-GUIDE.md             # Step-by-step deployment instructions
│   ├── API-REFERENCE.md                # REST API documentation with examples
│   ├── TROUBLESHOOTING.md              # Common issues and debugging commands
│   └── KUBERNETES-CONCEPTS.md          # K8s concepts mapped to this project
│
└── README.md                           # This file
```

---

## Documentation

| Document | Description |
|---|---|
| [Architecture Guide](docs/ARCHITECTURE.md) | Diagrams, tier details, data flow, network security |
| [Deployment Guide](docs/DEPLOYMENT-GUIDE.md) | Automated and manual deployment steps, scaling, updates |
| [API Reference](docs/API-REFERENCE.md) | All 7 REST endpoints with request/response examples |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Common issues, debugging commands, full reset |
| [Kubernetes Concepts](docs/KUBERNETES-CONCEPTS.md) | Every K8s concept used, mapped to manifest files |

---

## Quick API Test

```bash
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')

# Health check
curl http://${NODE_IP}:30080/api/health

# List tasks
curl http://${NODE_IP}:30080/api/tasks

# Create a task
curl -X POST http://${NODE_IP}:30080/api/tasks \
  -H "Content-Type: application/json" \
  -d '{"title":"Learn K8s","priority":"high"}'

# Statistics
curl http://${NODE_IP}:30080/api/stats
```

---

## Script Usage

```bash
./scripts/deploy.sh              # Deploy everything
./scripts/deploy.sh --status     # Show deployment status
./scripts/deploy.sh --cleanup    # Remove all resources
./scripts/deploy.sh --help       # Show help
```

---

## Cleanup

```bash
./scripts/deploy.sh --cleanup
# or
kubectl delete namespace taskmanager
```
