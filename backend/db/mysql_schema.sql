-- ============================================================================
-- SAVY - MySQL Database Schema
-- ============================================================================
-- Version: 2.0.0
-- Architecture: Repository-Service-Controller
-- ============================================================================

-- Create database if not exists
CREATE DATABASE IF NOT EXISTS savy_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE savy_db;

-- ============================================================================
-- PROFILES TABLE (Users)
-- ============================================================================

CREATE TABLE IF NOT EXISTS profiles (
    id CHAR(36) PRIMARY KEY,
    full_name VARCHAR(255) NOT NULL,
    current_balance DECIMAL(10,2) DEFAULT 0.00,
    currency VARCHAR(3) DEFAULT 'EUR',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX idx_created_at (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- USER_CATEGORIES TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS user_categories (
    id CHAR(36) PRIMARY KEY,
    user_id CHAR(36) NOT NULL,
    name VARCHAR(100) NOT NULL,
    icon VARCHAR(50),
    color VARCHAR(7),
    budget_monthly DECIMAL(10,2),
    is_system BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE,
    INDEX idx_user_id (user_id),
    INDEX idx_created_at (created_at),
    UNIQUE KEY unique_user_category (user_id, name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- TRANSACTIONS TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS transactions (
    id CHAR(36) PRIMARY KEY,
    user_id CHAR(36) NOT NULL,
    amount DECIMAL(10,2) NOT NULL,
    category VARCHAR(100) NOT NULL,
    subcategory VARCHAR(100),
    merchant VARCHAR(255),
    description TEXT,
    transaction_date DATE NOT NULL,
    -- AI Categorization fields
    ai_confidence FLOAT,
    ai_context TEXT,
    needs_review BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE,
    INDEX idx_user_id (user_id),
    INDEX idx_transaction_date (transaction_date),
    INDEX idx_category (category)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- RECURRING_BILLS TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS recurring_bills (
    id CHAR(36) PRIMARY KEY,
    user_id CHAR(36) NOT NULL,
    name VARCHAR(255) NOT NULL,
    amount DECIMAL(10,2) NOT NULL,
    due_day INT,
    category VARCHAR(100),
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE,
    INDEX idx_user_id (user_id),
    INDEX idx_is_active (is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- PARTNERS TABLE (Optimization Providers)
-- ============================================================================

CREATE TABLE IF NOT EXISTS partners (
    id CHAR(36) PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    category VARCHAR(100) NOT NULL,
    description TEXT,
    affiliate_url VARCHAR(500),
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX idx_category (category),
    INDEX idx_is_active (is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- OPTIMIZATION_LEADS TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS optimization_leads (
    id CHAR(36) PRIMARY KEY,
    user_id CHAR(36) NOT NULL,
    bill_id CHAR(36),
    current_cost DECIMAL(10,2),
    optimized_cost DECIMAL(10,2),
    partner_name VARCHAR(255),
    status VARCHAR(50) DEFAULT 'pending',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE,
    FOREIGN KEY (bill_id) REFERENCES recurring_bills(id) ON DELETE CASCADE,
    INDEX idx_user_id (user_id),
    INDEX idx_status (status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ============================================================================
-- SEED DATA: Demo User
-- ============================================================================

INSERT INTO profiles (id, full_name, current_balance, currency, created_at, updated_at)
VALUES (
    '00000000-0000-0000-0000-000000000001',
    'Demo User',
    1500.00,
    'EUR',
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
) ON DUPLICATE KEY UPDATE
    full_name = VALUES(full_name),
    current_balance = VALUES(current_balance);

-- ============================================================================
-- SEED DATA: Default System Categories for Demo User
-- ============================================================================

INSERT INTO user_categories (id, user_id, name, icon, color, is_system) VALUES
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Alimentari', 'shopping_cart', '#10B981', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Trasporti', 'directions_car', '#3B82F6', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Ristoranti', 'restaurant', '#F59E0B', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Bollette', 'receipt', '#EF4444', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Intrattenimento', 'movie', '#8B5CF6', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Shopping', 'shopping_bag', '#EC4899', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Salute', 'health_and_safety', '#06B6D4', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Casa', 'home', '#F97316', TRUE),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Altro', 'category', '#6B7280', TRUE)
ON DUPLICATE KEY UPDATE
    name = VALUES(name);

-- ============================================================================
-- SEED DATA: Sample Partners
-- ============================================================================

INSERT INTO partners (id, name, category, description, affiliate_url, is_active) VALUES
    (UUID(), 'Eni Luce & Gas', 'energy', 'Fornitore energia elettrica e gas', 'https://partner.example.com/eni', TRUE),
    (UUID(), 'Enel Energia', 'energy', 'Fornitore energia elettrica', 'https://partner.example.com/enel', TRUE),
    (UUID(), 'Iliad', 'telco', 'Operatore mobile low-cost', 'https://partner.example.com/iliad', TRUE),
    (UUID(), 'ho.mobile', 'telco', 'Operatore mobile virtuale', 'https://partner.example.com/ho', TRUE)
ON DUPLICATE KEY UPDATE
    name = VALUES(name);

-- ============================================================================
-- SUCCESS MESSAGE
-- ============================================================================

SELECT '✅ MySQL Schema created successfully!' AS message;
SELECT 'Demo user UUID: 00000000-0000-0000-0000-000000000001' AS info;
SELECT 'Database: savy_db' AS database_name;


