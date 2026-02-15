"""
Task Manager REST API - Backend Tier

This Flask application serves as the middle tier in our 3-tier architecture.
It connects to PostgreSQL (Tier 3) and exposes REST endpoints consumed by
the Frontend (Tier 1).

Endpoints:
  GET    /api/health       - Health check endpoint for Kubernetes probes
  GET    /api/tasks        - List all tasks
  POST   /api/tasks        - Create a new task
  GET    /api/tasks/<id>   - Get a specific task
  PUT    /api/tasks/<id>   - Update an existing task
  DELETE /api/tasks/<id>   - Delete a task
  GET    /api/stats        - Get task statistics (counts by status)
"""

import os
import json
import logging
from datetime import datetime
from flask import Flask, request, jsonify
from flask_cors import CORS
import psycopg2
from psycopg2.extras import RealDictCursor

# Configure logging for better observability in Kubernetes
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s [%(levelname)s] %(message)s'
)
logger = logging.getLogger(__name__)

app = Flask(__name__)
# Enable CORS so the frontend (served from a different port/service) can call this API
CORS(app)


def get_db_connection():
    """
    Create a database connection using environment variables.
    These env vars are injected by Kubernetes from our Secret.
    Using RealDictCursor returns rows as dictionaries instead of tuples.
    """
    conn = psycopg2.connect(
        host=os.environ.get('DB_HOST', 'postgres-service'),
        port=os.environ.get('DB_PORT', '5432'),
        database=os.environ.get('POSTGRES_DB', 'taskdb'),
        user=os.environ.get('POSTGRES_USER', 'taskuser'),
        password=os.environ.get('POSTGRES_PASSWORD', 'taskpass123'),
        cursor_factory=RealDictCursor
    )
    return conn


def serialize_task(task):
    """Convert a task dictionary to JSON-serializable format."""
    result = dict(task)
    for key, value in result.items():
        if isinstance(value, datetime):
            result[key] = value.isoformat()
    return result


# ──────────────────────────────────────────────────────
# Health Check Endpoint - Used by Kubernetes probes
# ──────────────────────────────────────────────────────
@app.route('/api/health', methods=['GET'])
def health_check():
    """
    Health check that verifies both the API and database connectivity.
    Kubernetes liveness and readiness probes hit this endpoint.
    """
    try:
        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute('SELECT 1')
        cur.close()
        conn.close()
        return jsonify({
            'status': 'healthy',
            'service': 'task-manager-api',
            'database': 'connected'
        }), 200
    except Exception as e:
        logger.error(f"Health check failed: {e}")
        return jsonify({
            'status': 'unhealthy',
            'service': 'task-manager-api',
            'database': 'disconnected',
            'error': str(e)
        }), 503


# ──────────────────────────────────────────────────────
# GET /api/tasks - List all tasks
# ──────────────────────────────────────────────────────
@app.route('/api/tasks', methods=['GET'])
def get_tasks():
    """Retrieve all tasks, ordered by creation date (newest first)."""
    try:
        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute('SELECT * FROM tasks ORDER BY created_at DESC')
        tasks = cur.fetchall()
        cur.close()
        conn.close()
        return jsonify([serialize_task(t) for t in tasks]), 200
    except Exception as e:
        logger.error(f"Error fetching tasks: {e}")
        return jsonify({'error': str(e)}), 500


# ──────────────────────────────────────────────────────
# POST /api/tasks - Create a new task
# ──────────────────────────────────────────────────────
@app.route('/api/tasks', methods=['POST'])
def create_task():
    """
    Create a new task from JSON body.
    Required field: title
    Optional fields: description, status, priority
    """
    try:
        data = request.get_json()
        if not data or 'title' not in data:
            return jsonify({'error': 'Title is required'}), 400

        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute(
            """INSERT INTO tasks (title, description, status, priority)
               VALUES (%s, %s, %s, %s) RETURNING *""",
            (
                data['title'],
                data.get('description', ''),
                data.get('status', 'pending'),
                data.get('priority', 'medium')
            )
        )
        task = cur.fetchone()
        conn.commit()
        cur.close()
        conn.close()
        logger.info(f"Task created: {task['id']} - {task['title']}")
        return jsonify(serialize_task(task)), 201
    except Exception as e:
        logger.error(f"Error creating task: {e}")
        return jsonify({'error': str(e)}), 500


# ──────────────────────────────────────────────────────
# GET /api/tasks/<id> - Get a specific task
# ──────────────────────────────────────────────────────
@app.route('/api/tasks/<int:task_id>', methods=['GET'])
def get_task(task_id):
    """Retrieve a single task by its ID."""
    try:
        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute('SELECT * FROM tasks WHERE id = %s', (task_id,))
        task = cur.fetchone()
        cur.close()
        conn.close()
        if task is None:
            return jsonify({'error': 'Task not found'}), 404
        return jsonify(serialize_task(task)), 200
    except Exception as e:
        logger.error(f"Error fetching task {task_id}: {e}")
        return jsonify({'error': str(e)}), 500


# ──────────────────────────────────────────────────────
# PUT /api/tasks/<id> - Update a task
# ──────────────────────────────────────────────────────
@app.route('/api/tasks/<int:task_id>', methods=['PUT'])
def update_task(task_id):
    """Update an existing task. Only provided fields are updated."""
    try:
        data = request.get_json()
        if not data:
            return jsonify({'error': 'No data provided'}), 400

        conn = get_db_connection()
        cur = conn.cursor()

        # Build dynamic UPDATE query based on provided fields
        update_fields = []
        values = []
        for field in ['title', 'description', 'status', 'priority']:
            if field in data:
                update_fields.append(f"{field} = %s")
                values.append(data[field])

        if not update_fields:
            return jsonify({'error': 'No valid fields to update'}), 400

        values.append(task_id)
        query = f"UPDATE tasks SET {', '.join(update_fields)} WHERE id = %s RETURNING *"
        cur.execute(query, values)
        task = cur.fetchone()
        conn.commit()
        cur.close()
        conn.close()

        if task is None:
            return jsonify({'error': 'Task not found'}), 404

        logger.info(f"Task updated: {task_id}")
        return jsonify(serialize_task(task)), 200
    except Exception as e:
        logger.error(f"Error updating task {task_id}: {e}")
        return jsonify({'error': str(e)}), 500


# ──────────────────────────────────────────────────────
# DELETE /api/tasks/<id> - Delete a task
# ──────────────────────────────────────────────────────
@app.route('/api/tasks/<int:task_id>', methods=['DELETE'])
def delete_task(task_id):
    """Delete a task by its ID."""
    try:
        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute('DELETE FROM tasks WHERE id = %s RETURNING id', (task_id,))
        deleted = cur.fetchone()
        conn.commit()
        cur.close()
        conn.close()
        if deleted is None:
            return jsonify({'error': 'Task not found'}), 404
        logger.info(f"Task deleted: {task_id}")
        return jsonify({'message': f'Task {task_id} deleted successfully'}), 200
    except Exception as e:
        logger.error(f"Error deleting task {task_id}: {e}")
        return jsonify({'error': str(e)}), 500


# ──────────────────────────────────────────────────────
# GET /api/stats - Task statistics
# ──────────────────────────────────────────────────────
@app.route('/api/stats', methods=['GET'])
def get_stats():
    """Get aggregated task statistics - useful for the dashboard."""
    try:
        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute("""
            SELECT 
                COUNT(*) as total,
                COUNT(*) FILTER (WHERE status = 'pending') as pending,
                COUNT(*) FILTER (WHERE status = 'in_progress') as in_progress,
                COUNT(*) FILTER (WHERE status = 'completed') as completed,
                COUNT(*) FILTER (WHERE priority = 'high') as high_priority,
                COUNT(*) FILTER (WHERE priority = 'medium') as medium_priority,
                COUNT(*) FILTER (WHERE priority = 'low') as low_priority
            FROM tasks
        """)
        stats = cur.fetchone()
        cur.close()
        conn.close()
        return jsonify(dict(stats)), 200
    except Exception as e:
        logger.error(f"Error fetching stats: {e}")
        return jsonify({'error': str(e)}), 500


if __name__ == '__main__':
    # Listen on all interfaces (0.0.0.0) so the Kubernetes Service can route to us
    # Port 5000 is the standard Flask development port
    logger.info("Starting Task Manager API on port 5000...")
    app.run(host='0.0.0.0', port=5000, debug=False)
