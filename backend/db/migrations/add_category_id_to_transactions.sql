-- ============================================================================
-- MIGRATION: Add category_id to transactions table
-- ============================================================================
-- Run this in MySQL Workbench after selecting savy_db
-- NOTE: Some commands may fail if already executed - this is normal, just continue
-- ============================================================================

USE savy_db;

-- Step 1: Add category_id column (may fail if already exists - ignore error)
ALTER TABLE transactions
ADD COLUMN category_id CHAR(36) NULL AFTER user_id;

-- Step 2: Add index
ALTER TABLE transactions
ADD INDEX idx_transactions_category_id (category_id);

-- Step 3: Add foreign key constraint
ALTER TABLE transactions
ADD CONSTRAINT fk_transactions_category
    FOREIGN KEY (category_id)
    REFERENCES user_categories(id)
    ON DELETE SET NULL;

-- Step 4: Rename transaction_date to date (if column exists)
-- If you get error "Unknown column 'transaction_date'", it's already renamed - ignore it
ALTER TABLE transactions
CHANGE COLUMN transaction_date `date` DATE NOT NULL;

-- Step 5: Make category nullable (it's now fallback)
ALTER TABLE transactions
MODIFY COLUMN category VARCHAR(100) NULL;

-- ============================================================================
-- OPTIONAL: Migrate existing data (if any)
-- ============================================================================
-- If you have transactions with string categories, you can map them:
-- UPDATE transactions t
-- JOIN user_categories uc ON t.category = uc.name AND t.user_id = uc.user_id
-- SET t.category_id = uc.id
-- WHERE t.category_id IS NULL;

-- ============================================================================

