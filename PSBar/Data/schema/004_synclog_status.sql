-- 004_synclog_status.sql - the statuses of Sync-PSBarData in SyncLog
--
-- 001_initial.sql only allowed Status 'Running', 'Succeeded' or 'Failed'.
-- Sync-PSBarData writes one row per endpoint with the status of its result:
--   Running              the sync of this endpoint has started (a row that
--                        stays 'Running' means the central host stopped
--                        halfway)
--   Synced               everything is in and confirmed
--   NothingToSync        the endpoint had nothing waiting
--   PartiallySynced      rows were rejected, or the round limit was reached
--   PendingConfirmation  saved centrally, but the endpoint did not confirm
--   Unreachable          no connection with the endpoint
--   Failed               saving centrally failed; the rows stay open on the
--                        endpoint and come again with the next sync
--
-- SQLite cannot change a CHECK constraint (there is no ALTER TABLE ... ALTER
-- CONSTRAINT). The table is rebuilt instead, the way the SQLite manual
-- describes it: create the new table, copy the rows, drop the old table and
-- rename the new one. Update-PSBarSchema runs this inside one transaction,
-- so a failure leaves the old table as it was.
--
-- Old rows keep their data; 'Succeeded' becomes 'Synced'. No other table
-- refers to SyncLog, so dropping it breaks no foreign key.

CREATE TABLE SyncLog_new (
    Id               TEXT    NOT NULL PRIMARY KEY,
    LocationId       TEXT    NOT NULL REFERENCES Location (Id),
    StartedUtc       TEXT    NOT NULL,
    EndedUtc         TEXT,
    RowsPulled       INTEGER NOT NULL DEFAULT 0 CHECK (RowsPulled >= 0),
    Status           TEXT    NOT NULL CHECK (Status IN ('Running', 'Synced', 'NothingToSync', 'PartiallySynced',
                                                        'PendingConfirmation', 'Unreachable', 'Failed')),
    ClockSkewSec     INTEGER,
    CountsPulled     INTEGER NOT NULL DEFAULT 0 CHECK (CountsPulled >= 0),
    DeliveriesPulled INTEGER NOT NULL DEFAULT 0 CHECK (DeliveriesPulled >= 0),
    RowsRejected     INTEGER NOT NULL DEFAULT 0 CHECK (RowsRejected >= 0),
    Message          TEXT
);

INSERT INTO SyncLog_new (Id, LocationId, StartedUtc, EndedUtc, RowsPulled, Status, ClockSkewSec,
                         CountsPulled, DeliveriesPulled, RowsRejected, Message)
SELECT Id, LocationId, StartedUtc, EndedUtc, RowsPulled,
       CASE Status WHEN 'Succeeded' THEN 'Synced' ELSE Status END,
       ClockSkewSec, CountsPulled, DeliveriesPulled, RowsRejected, Message
  FROM SyncLog;

DROP TABLE SyncLog;

ALTER TABLE SyncLog_new RENAME TO SyncLog;

-- Dropping the old table also dropped its index (003_sync_details.sql).
CREATE INDEX IX_SyncLog_Location_Started ON SyncLog (LocationId, StartedUtc);
