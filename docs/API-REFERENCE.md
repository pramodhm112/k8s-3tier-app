# API Reference

Base URL: `http://<NODE_IP>:30080`

All endpoints are prefixed with `/api/`. Requests go through the Nginx reverse proxy on the frontend tier, which forwards them to the Flask backend.

---

## Health Check

### `GET /api/health`

Returns the health status of the backend API and its database connection.

**Response (200 - Healthy):**
```json
{
  "status": "healthy",
  "service": "task-manager-api",
  "database": "connected"
}
```

**Response (503 - Unhealthy):**
```json
{
  "status": "unhealthy",
  "service": "task-manager-api",
  "database": "disconnected",
  "error": "connection refused"
}
```

**Usage:** Kubernetes liveness and readiness probes hit this endpoint every 5-15 seconds.

```bash
curl http://<NODE_IP>:30080/api/health
```

---

## Tasks

### `GET /api/tasks`

Returns all tasks, ordered by creation date (newest first).

**Response (200):**
```json
[
  {
    "id": 1,
    "title": "Set up Kubernetes cluster",
    "description": "Configure multi-node K8s cluster with kubeadm",
    "status": "completed",
    "priority": "high",
    "created_at": "2026-02-15T10:30:00",
    "updated_at": "2026-02-15T10:30:00"
  },
  {
    "id": 2,
    "title": "Deploy 3-tier application",
    "description": "Deploy frontend, backend, and database tiers",
    "status": "in_progress",
    "priority": "high",
    "created_at": "2026-02-15T10:30:00",
    "updated_at": "2026-02-15T10:30:00"
  }
]
```

```bash
curl http://<NODE_IP>:30080/api/tasks
```

---

### `POST /api/tasks`

Create a new task.

**Request Body:**
```json
{
  "title": "Learn Kubernetes",                    // REQUIRED
  "description": "Complete CKA certification",    // optional, defaults to ""
  "status": "pending",                            // optional: pending|in_progress|completed
  "priority": "high"                              // optional: low|medium|high
}
```

**Response (201 - Created):**
```json
{
  "id": 6,
  "title": "Learn Kubernetes",
  "description": "Complete CKA certification",
  "status": "pending",
  "priority": "high",
  "created_at": "2026-02-15T14:22:00",
  "updated_at": "2026-02-15T14:22:00"
}
```

**Response (400 - Bad Request):**
```json
{
  "error": "Title is required"
}
```

```bash
curl -X POST http://<NODE_IP>:30080/api/tasks \
  -H "Content-Type: application/json" \
  -d '{"title":"Learn Kubernetes","description":"Complete CKA cert","priority":"high"}'
```

---

### `GET /api/tasks/:id`

Retrieve a single task by ID.

**Response (200):**
```json
{
  "id": 1,
  "title": "Set up Kubernetes cluster",
  "description": "Configure multi-node K8s cluster with kubeadm",
  "status": "completed",
  "priority": "high",
  "created_at": "2026-02-15T10:30:00",
  "updated_at": "2026-02-15T10:30:00"
}
```

**Response (404):**
```json
{
  "error": "Task not found"
}
```

```bash
curl http://<NODE_IP>:30080/api/tasks/1
```

---

### `PUT /api/tasks/:id`

Update an existing task. Only the fields you include will be updated.

**Request Body (partial update):**
```json
{
  "status": "completed"
}
```

**Request Body (full update):**
```json
{
  "title": "Updated title",
  "description": "Updated description",
  "status": "in_progress",
  "priority": "low"
}
```

**Response (200):**
```json
{
  "id": 1,
  "title": "Updated title",
  "description": "Updated description",
  "status": "in_progress",
  "priority": "low",
  "created_at": "2026-02-15T10:30:00",
  "updated_at": "2026-02-15T15:00:00"
}
```

```bash
# Mark task as completed
curl -X PUT http://<NODE_IP>:30080/api/tasks/1 \
  -H "Content-Type: application/json" \
  -d '{"status":"completed"}'

# Change priority
curl -X PUT http://<NODE_IP>:30080/api/tasks/2 \
  -H "Content-Type: application/json" \
  -d '{"priority":"low"}'
```

---

### `DELETE /api/tasks/:id`

Delete a task by ID.

**Response (200):**
```json
{
  "message": "Task 1 deleted successfully"
}
```

**Response (404):**
```json
{
  "error": "Task not found"
}
```

```bash
curl -X DELETE http://<NODE_IP>:30080/api/tasks/1
```

---

## Statistics

### `GET /api/stats`

Returns aggregated task counts, useful for the dashboard.

**Response (200):**
```json
{
  "total": 5,
  "pending": 3,
  "in_progress": 1,
  "completed": 1,
  "high_priority": 2,
  "medium_priority": 2,
  "low_priority": 1
}
```

```bash
curl http://<NODE_IP>:30080/api/stats
```

---

## Data Model

### Task Object

| Field | Type | Constraints | Default |
|---|---|---|---|
| `id` | integer | Primary key, auto-increment | auto |
| `title` | string(255) | NOT NULL | — |
| `description` | text | nullable | `""` |
| `status` | string(20) | `pending`, `in_progress`, `completed` | `pending` |
| `priority` | string(10) | `low`, `medium`, `high` | `medium` |
| `created_at` | timestamp | auto-set | `CURRENT_TIMESTAMP` |
| `updated_at` | timestamp | auto-updated via trigger | `CURRENT_TIMESTAMP` |

---

## Error Responses

All errors follow a consistent format:

```json
{
  "error": "Human-readable error message"
}
```

| Status Code | Meaning |
|---|---|
| 200 | Success |
| 201 | Created (new task) |
| 400 | Bad request (missing title, no update fields) |
| 404 | Task not found |
| 500 | Internal server error (DB connection failure, etc.) |
| 503 | Service unavailable (health check failed) |
