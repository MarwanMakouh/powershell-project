-- 002_unique_constraints.sql - unique indexes for natural keys
--
-- SQLite cannot add a constraint to an existing table (there is no
-- ALTER TABLE ... ADD CONSTRAINT). A UNIQUE index enforces the same rule:
-- an INSERT or UPDATE that would create a duplicate fails.
--
-- COLLATE NOCASE: 'PSBAR-CAFE' and 'psbar-cafe' are the same computer, and
-- 'Leffe Blond' and 'leffe blond' are the same product.
--
-- When a database already contains duplicates, creating the index fails and
-- Update-PSBarSchema rolls this whole migration back. Remove the duplicates
-- first, then run the migration again.
--
-- Already unique since 001_initial.sql, so no extra index is created for:
--   Supplier (Name)                       UNIQUE column constraint
--   StockCountLine (CountId, ProductId)   PRIMARY KEY: a product appears
--                                         only once per stock count
--   Location (Name)                       UNIQUE column constraint
-- A second index on the same columns would add no protection, only extra
-- work on every insert.

-- One location per computer: the central host finds an endpoint by HostName.
CREATE UNIQUE INDEX UX_Location_HostName ON Location (HostName COLLATE NOCASE);

-- The product name identifies a product in counts, deliveries and orders.
CREATE UNIQUE INDEX UX_Product_Name ON Product (Name COLLATE NOCASE);
