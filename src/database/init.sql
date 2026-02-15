-- ═══════════════════════════════════════════════════════════
-- Task Manager Database Schema - PostgreSQL
-- This script runs automatically on first container startup
-- via /docker-entrypoint-initdb.d/ mount
-- ═══════════════════════════════════════════════════════════

-- Create the tasks table for our Task Manager application
CREATE TABLE IF NOT EXISTS tasks (
    id SERIAL PRIMARY KEY,
    title VARCHAR(255) NOT NULL,
    description TEXT,
    status VARCHAR(20) DEFAULT 'pending' CHECK (status IN ('pending', 'in_progress', 'completed')),
    priority VARCHAR(10) DEFAULT 'medium' CHECK (priority IN ('low', 'medium', 'high')),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Create a function to auto-update the updated_at timestamp
CREATE OR REPLACE FUNCTION update_modified_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Attach the trigger to the tasks table
CREATE TRIGGER update_tasks_modtime
    BEFORE UPDATE ON tasks
    FOR EACH ROW
    EXECUTE FUNCTION update_modified_column();

-- Insert some sample tasks to demonstrate the application
INSERT INTO tasks (title, description, status, priority) VALUES
    ('Set up Kubernetes cluster', 'Configure multi-node K8s cluster with kubeadm', 'completed', 'high'),
    ('Deploy 3-tier application', 'Deploy frontend, backend, and database tiers', 'in_progress', 'high'),
    ('Configure monitoring', 'Set up Prometheus and Grafana for cluster monitoring', 'pending', 'medium'),
    ('Implement CI/CD pipeline', 'Create Jenkins/GitHub Actions pipeline for automated deployments', 'pending', 'medium'),
    ('Write documentation', 'Document the architecture and deployment procedures', 'pending', 'low');
