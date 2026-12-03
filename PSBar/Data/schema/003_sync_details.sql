-- 003_sync_details.sql - details per synchronization run in SyncLog
--
-- SyncLog (only filled on the central host) gets one row per sync run with
-- an endpoint. These columns say what that run did:
--   CountsPulled      stock counts (each with its lines) taken over
--   DeliveriesPulled  deliveries taken over
--   RowsRejected      rows that were refused, for example a count for an
--                     unknown product; they stay on the endpoint
--   Message           the error of a failed run, or a short summary
-- RowsPulled (from 001_initial.sql) stays: the total number of rows.
--
-- ALTER TABLE ... ADD COLUMN keeps the existing rows. A NOT NULL column needs
-- a default, so the runs logged before this migration get 0.
--
-- The meaning of SyncedUtc in StockCount and Delivery differs per host:
--   on an endpoint      NULL until the central host has pulled the row,
--                       then the time of that pull
--   on the central host the time at which the row arrived centrally, so a
--                       row can be traced back to the sync run (SyncLog)
--                       that brought it in
-- SQLite has no column comments, so this is documented here.

ALTER TABLE SyncLog ADD COLUMN CountsPulled     INTEGER NOT NULL DEFAULT 0 CHECK (CountsPulled >= 0);
ALTER TABLE SyncLog ADD COLUMN DeliveriesPulled INTEGER NOT NULL DEFAULT 0 CHECK (DeliveriesPulled >= 0);
ALTER TABLE SyncLog ADD COLUMN RowsRejected     INTEGER NOT NULL DEFAULT 0 CHECK (RowsRejected >= 0);
ALTER TABLE SyncLog ADD COLUMN Message          TEXT;

-- The sync history of one location in time order (Get-PSBarSyncLog), and the
-- last successful run per location (the status check for stale syncs).
CREATE INDEX IX_SyncLog_Location_Started ON SyncLog (LocationId, StartedUtc);
