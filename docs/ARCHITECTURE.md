# Architecture Guide

## Overview

This project implements a classic **3-tier web application** architecture deployed entirely on Kubernetes. Each tier is isolated in its own set of pods, communicates only with its adjacent tier, and is secured via Kubernetes NetworkPolicies.

---

## Architecture Diagram

```
  ┌─────────────────────────────────────────────────────────────────────┐
  │                      KUBERNETES CLUSTER                             │
  │                      Namespace: taskmanager                         │
  │                                                                     │
  │  ┌───────────────────────────────────────────────────────────────┐  │
  │  │                    TIER 1: FRONTEND                           │  │
  │  │                                                               │  │
  │  │  ┌─────────────────┐       ┌─────────────────┐               │  │
  │  │  │   Nginx Pod     │       │   Nginx Pod     │               │  │
  │  │  │   (Replica 1)   │       │   (Replica 2)   │               │  │
  │  │  │                 │       │                 │               │  │
  │  │  │  • Static HTML  │       │  • Static HTML  │               │  │
  │  │  │  • Reverse Proxy│       │  • Reverse Proxy│               │  │
  │  │  └────────┬────────┘       └────────┬────────┘               │  │
  │  │           │                         │                         │  │
  │  │  ┌────────┴─────────────────────────┴────────┐               │  │
  │  │  │  frontend-service (NodePort :30080 → :80) │ ◄── Browser   │  │
  │  │  └──────────────────┬────────────────────────┘               │  │
  │  └─────────────────────┼────────────────────────────────────────┘  │
  │                        │  /api/* reverse proxy                      │
  │                        ▼                                            │
  │  ┌───────────────────────────────────────────────────────────────┐  │
  │  │                    TIER 2: BACKEND API                        │  │
  │  │                                                               │  │
  │  │  ┌─────────────────┐       ┌─────────────────┐               │  │
  │  │  │   Flask Pod     │       │   Flask Pod     │               │  │
  │  │  │   (Replica 1)   │       │   (Replica 2)   │               │  │
  │  │  │                 │       │                 │               │  │
  │  │  │  • REST API     │       │  • REST API     │               │  │
  │  │  │  • Init Ctnr    │       │  • Init Ctnr    │               │  │
  │  │  └────────┬────────┘       └────────┬────────┘               │  │
  │  │           │                         │                         │  │
  │  │  ┌────────┴─────────────────────────┴────────┐               │  │
  │  │  │  backend-service (ClusterIP :5000)        │               │  │
  │  │  └──────────────────┬────────────────────────┘               │  │
  │  └─────────────────────┼────────────────────────────────────────┘  │
  │                        │  SQL queries (psycopg2)                    │
  │                        ▼                                            │
  │  ┌───────────────────────────────────────────────────────────────┐  │
  │  │                    TIER 3: DATABASE                           │  │
  │  │                                                               │  │
  │  │  ┌──────────────────────────────────────────┐                │  │
  │  │  │   PostgreSQL 15 Pod                      │                │  │
  │  │  │                                          │                │  │
  │  │  │  • Auto-initialized schema               │                │  │
  │  │  │  • Trigger-based updated_at              │                │  │
  │  │  │  • 5 sample records                      │                │  │
  │  │  │  • PersistentVolumeClaim (1Gi)           │                │  │
  │  │  └──────────────────────────────────────────┘                │  │
  │  │                                                               │  │
  │  │  ┌──────────────────────────────────────────┐                │  │
  │  │  │  postgres-service (ClusterIP :5432)      │                │  │
  │  │  └──────────────────────────────────────────┘                │  │
  │  └───────────────────────────────────────────────────────────────┘  │
  └─────────────────────────────────────────────────────────────────────┘
```

---

## Tier Details

### Tier 1 — Frontend (Presentation Layer)

| Property | Value |
|---|---|
| Image | `nginx:1.25-alpine` |
| Replicas | 2 |
| Service Type | NodePort (port 30080) |
| Responsibilities | Serve static HTML/CSS/JS, reverse proxy `/api/*` to backend |

Nginx serves a dual purpose here. It acts as a static file server for the single-page Task Manager dashboard, and simultaneously reverse-proxies all `/api/*` requests to the backend Flask service. This means the browser only ever communicates with Nginx — the backend is never directly exposed. This is a standard production pattern used by companies like Netflix and Airbnb.

**Key Config (default.conf):**
```nginx
upstream backend_api {
    server backend-service.taskmanager.svc.cluster.local:5000;
}

location /api/ {
    proxy_pass http://backend_api;
}
```

### Tier 2 — Backend API (Application Logic Layer)

| Property | Value |
|---|---|
| Image | `python:3.11-slim` |
| Replicas | 2 |
| Service Type | ClusterIP (port 5000) |
| Framework | Flask 3.0 with Flask-CORS |
| DB Driver | psycopg2-binary 2.9.9 |
| Responsibilities | REST API, business logic, database queries |

The backend uses an **init container pattern** — since we cannot build custom Docker images in the playground, the init container installs Python dependencies (`pip install`) into a shared `emptyDir` volume, then the main container uses those installed packages. The Flask app code itself is injected via a ConfigMap.

**Init Container Flow:**
```
┌──────────────────┐     ┌──────────────────┐
│   Init Container │     │   Main Container │
│   python:3.11    │     │   python:3.11    │
│                  │     │                  │
│  pip install     │────►│  PYTHONPATH=     │
│  --target=/deps  │     │  /app/deps       │
│  flask psycopg2  │     │  python app.py   │
└──────────────────┘     └──────────────────┘
        │                        │
        └────── emptyDir ────────┘
              (shared volume)
```

### Tier 3 — Database (Data Layer)

| Property | Value |
|---|---|
| Image | `postgres:15-alpine` |
| Replicas | 1 |
| Service Type | ClusterIP (port 5432) |
| Storage | PersistentVolumeClaim (1Gi, ReadWriteOnce) |
| Credentials | Kubernetes Secret (base64 encoded) |
| Responsibilities | Data persistence, schema management, query execution |

PostgreSQL auto-initializes on first start using a SQL script mounted from a ConfigMap into `/docker-entrypoint-initdb.d/`. The PersistentVolumeClaim ensures data survives pod restarts. The `Recreate` deployment strategy prevents two pods from trying to mount the same PVC simultaneously.

---

## Network Security

```
  NetworkPolicy: db-allow-backend-only
  ┌──────────────┐    ALLOW     ┌──────────────┐
  │   Backend    │ ──────────► │   Database   │
  │   (tier:     │   port 5432  │   (tier:     │
  │    backend)  │              │    database) │
  └──────────────┘              └──────────────┘
                                       ▲
  ┌──────────────┐    DENY             │
  │   Frontend   │ ─────── ✗ ──────────┘
  │   (tier:     │
  │    frontend) │
  └──────────────┘

  NetworkPolicy: backend-allow-frontend-only
  ┌──────────────┐    ALLOW     ┌──────────────┐
  │   Frontend   │ ──────────► │   Backend    │
  │   (tier:     │   port 5000  │   (tier:     │
  │    frontend) │              │    backend)  │
  └──────────────┘              └──────────────┘
```

Two NetworkPolicies enforce strict tier isolation, ensuring that the only allowed traffic flow is: **Frontend → Backend → Database**. Any other pod-to-pod communication is denied.

---

## Data Flow (User Creates a Task)

```
1. User fills form → clicks "Add Task"
2. Browser sends POST /api/tasks to Nginx (:30080)
3. Nginx matches /api/* → proxy_pass to backend-service:5000
4. Kubernetes Service routes to one of 2 Flask pods
5. Flask validates JSON → opens psycopg2 connection to postgres-service:5432
6. Kubernetes Service routes to the PostgreSQL pod
7. PostgreSQL executes INSERT ... RETURNING * → returns new task
8. Flask serializes response → returns JSON 201
9. Nginx forwards JSON response to browser
10. JavaScript updates the dashboard (stats + task list)
```

---

## Resource Summary

| Resource Type | Count | Names |
|---|---|---|
| Namespace | 1 | taskmanager |
| Deployments | 3 | frontend, backend, postgres |
| Services | 3 | frontend-service, backend-service, postgres-service |
| ConfigMaps | 4 | nginx-config, frontend-html, backend-code, postgres-init |
| Secrets | 1 | postgres-secret |
| PVCs | 1 | postgres-pvc |
| NetworkPolicies | 2 | db-allow-backend-only, backend-allow-frontend-only |
| **Total Pods** | **5** | **2 frontend + 2 backend + 1 database** |
