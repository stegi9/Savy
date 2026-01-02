-- ============================================================================
-- MIGRATION: Add fields for optimization features
-- ============================================================================
-- Run this in MySQL Workbench after selecting savy_db
-- ============================================================================

USE savy_db;

-- ============================================================================
-- Step 1: Update recurring_bills table
-- ============================================================================

-- Add provider field if it doesn't exist
ALTER TABLE recurring_bills
ADD COLUMN provider VARCHAR(255) NULL AFTER category;

-- ============================================================================
-- Step 2: Update optimization_leads table
-- ============================================================================

-- Add new fields to optimization_leads
ALTER TABLE optimization_leads
ADD COLUMN bill_category VARCHAR(100) NULL AFTER bill_id,
ADD COLUMN savings_amount DECIMAL(10,2) NULL AFTER optimized_cost,
ADD COLUMN partner_offer_details VARCHAR(500) NULL AFTER partner_name;

-- ============================================================================
-- Step 3: Insert sample recurring bills for testing
-- ============================================================================

-- Clear existing bills (optional)
-- DELETE FROM recurring_bills WHERE user_id = '00000000-0000-0000-0000-000000000001';

-- Insert sample bills for demo user
INSERT INTO recurring_bills (id, user_id, name, amount, due_day, category, provider, is_active, created_at, updated_at)
VALUES 
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Energia Elettrica', 85.00, 15, 'energy', 'Enel Servizio Elettrico', TRUE, NOW(), NOW()),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Internet Casa', 35.00, 5, 'telco', 'TIM', TRUE, NOW(), NOW()),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Piano Mobile', 25.00, 10, 'telco', 'Vodafone', TRUE, NOW(), NOW()),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Gas Metano', 65.00, 20, 'gas', 'Eni Gas', TRUE, NOW(), NOW()),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Netflix', 12.99, 1, 'subscriptions', 'Netflix', TRUE, NOW(), NOW()),
    (UUID(), '00000000-0000-0000-0000-000000000001', 'Spotify', 9.99, 1, 'subscriptions', 'Spotify', TRUE, NOW(), NOW());

-- ============================================================================
-- Verify the changes
-- ============================================================================

SELECT 'recurring_bills' AS table_name, COUNT(*) AS row_count FROM recurring_bills
WHERE user_id = '00000000-0000-0000-0000-000000000001';

SELECT * FROM recurring_bills 
WHERE user_id = '00000000-0000-0000-0000-000000000001';

-- ============================================================================

