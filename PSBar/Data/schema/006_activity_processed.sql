-- 006_activity_processed.sql - which activities the factors have learned from
--
-- Update-PSBarActivityFactor learns from every activity that is over, once.
-- FactorProcessedUtc records when it did: NULL means the activity was not
-- used yet. Only used on the central host; the catalog does not send it.
--
-- ALTER TABLE ... ADD COLUMN works on SQLite 3.8.8.3 and keeps the existing
-- rows: they get NULL, so every activity that is over will be learned from.

ALTER TABLE Activity ADD COLUMN FactorProcessedUtc TEXT;
