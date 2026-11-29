-- 001_initial.sql - initial PSBar schema
--
-- One schema for all hosts: the central host and every endpoint create the
-- same tables. Some tables are only filled on one kind of host (see SyncLog),
-- but one schema keeps migrations, tests and synchronization simple.
--
-- Conventions:
--   keys        GUIDs stored as TEXT
--   timestamps  ISO 8601 in UTC stored as TEXT, e.g. 2026-11-27T10:15:30Z
--   quantities  INTEGER
--   booleans    INTEGER 0 or 1
--
-- Applied by Update-PSBarSchema inside one transaction, together with the
-- row in SchemaVersion. Do not put BEGIN or COMMIT in a migration file.

CREATE TABLE IF NOT EXISTS SchemaVersion (
    Version    INTEGER PRIMARY KEY,
    AppliedUtc TEXT    NOT NULL
);

CREATE TABLE Location (
    Id       TEXT    NOT NULL PRIMARY KEY,
    Name     TEXT    NOT NULL UNIQUE,
    HostName TEXT    NOT NULL,
    Active   INTEGER NOT NULL DEFAULT 1 CHECK (Active IN (0, 1))
);

CREATE TABLE Supplier (
    Id           TEXT    NOT NULL PRIMARY KEY,
    Name         TEXT    NOT NULL UNIQUE,
    Email        TEXT,
    LeadTimeDays INTEGER NOT NULL DEFAULT 0 CHECK (LeadTimeDays >= 0),
    ReviewDays   INTEGER NOT NULL DEFAULT 7 CHECK (ReviewDays >= 1)
);

CREATE TABLE Product (
    Id         TEXT    NOT NULL PRIMARY KEY,
    Name       TEXT    NOT NULL,
    Category   TEXT    NOT NULL,
    SupplierId TEXT    REFERENCES Supplier (Id),
    PackSize   INTEGER NOT NULL DEFAULT 1 CHECK (PackSize >= 1),
    MinStock   INTEGER NOT NULL DEFAULT 0 CHECK (MinStock >= 0),
    Active     INTEGER NOT NULL DEFAULT 1 CHECK (Active IN (0, 1)),
    UpdatedUtc TEXT    NOT NULL
);

-- A stock count is made on an endpoint and pulled by the central host.
-- SyncedUtc stays NULL until the central host has pulled the row.
CREATE TABLE StockCount (
    Id         TEXT NOT NULL PRIMARY KEY,
    LocationId TEXT NOT NULL REFERENCES Location (Id),
    CountedUtc TEXT NOT NULL,
    CountedBy  TEXT NOT NULL,
    SyncedUtc  TEXT
);

-- One line per product in a count. Deleting a count deletes its lines.
CREATE TABLE StockCountLine (
    CountId   TEXT    NOT NULL REFERENCES StockCount (Id) ON DELETE CASCADE,
    ProductId TEXT    NOT NULL REFERENCES Product (Id),
    Quantity  INTEGER NOT NULL CHECK (Quantity >= 0),
    PRIMARY KEY (CountId, ProductId)
);

-- A delivery is registered on an endpoint and pulled by the central host.
CREATE TABLE Delivery (
    Id           TEXT    NOT NULL PRIMARY KEY,
    LocationId   TEXT    NOT NULL REFERENCES Location (Id),
    ProductId    TEXT    NOT NULL REFERENCES Product (Id),
    Quantity     INTEGER NOT NULL CHECK (Quantity >= 0),
    DeliveredUtc TEXT    NOT NULL,
    RegisteredBy TEXT    NOT NULL,
    SyncedUtc    TEXT
);

-- Only used on the central host: one row per synchronization run with an
-- endpoint. It is part of the same schema so that every host has exactly the
-- same schema and the same migrations.
CREATE TABLE SyncLog (
    Id           TEXT    NOT NULL PRIMARY KEY,
    LocationId   TEXT    NOT NULL REFERENCES Location (Id),
    StartedUtc   TEXT    NOT NULL,
    EndedUtc     TEXT,
    RowsPulled   INTEGER NOT NULL DEFAULT 0 CHECK (RowsPulled >= 0),
    Status       TEXT    NOT NULL CHECK (Status IN ('Running', 'Succeeded', 'Failed')),
    ClockSkewSec INTEGER
);

-- Counts per location in time order (history, latest count).
CREATE INDEX IX_StockCount_Location_Counted ON StockCount (LocationId, CountedUtc);

-- Partial indexes: only the rows that are not synchronized yet. The
-- synchronization looks for exactly these rows (WHERE SyncedUtc IS NULL).
CREATE INDEX IX_StockCount_Unsynced ON StockCount (CountedUtc) WHERE SyncedUtc IS NULL;
CREATE INDEX IX_Delivery_Unsynced   ON Delivery (DeliveredUtc) WHERE SyncedUtc IS NULL;
