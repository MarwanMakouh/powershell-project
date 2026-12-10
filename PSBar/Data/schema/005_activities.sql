-- 005_activities.sql - the activity calendar
--
-- An activity (a party, a sports day, an exam period) makes the consumption at
-- a location rise or fall for a while. The calendar is managed on the central
-- host; every endpoint receives the activities of its own location and the
-- ones for all locations with the catalog (Get-PSBarCatalog).
--
--   ActivityType    the kind of activity, with the factor to start from:
--                   1.5 means 50 percent more consumption than normal
--   Activity        one activity: its type, its location (NULL: all
--                   locations), and when it starts and ends (UTC)
--   ActivityFactor  the factor learned per activity type and product
--                   category, with the number of activities it is based on.
--                   Only used on the central host.
--
-- Must work on SQLite 3.8.8.3 (Windows PowerShell 5.1): plain tables, CHECK
-- constraints and indexes only.
--
-- The times are ISO 8601 text in UTC with a fixed layout
-- (2026-12-20T13:00:00Z), so comparing the text compares the time: the CHECK
-- on EndUtc > StartUtc is a check on the moments themselves.

CREATE TABLE ActivityType (
    Id            TEXT NOT NULL PRIMARY KEY,
    Name          TEXT NOT NULL,
    DefaultFactor REAL NOT NULL DEFAULT 1.5 CHECK (DefaultFactor > 0)
);

-- 'Feest' and 'feest' are the same type.
CREATE UNIQUE INDEX UX_ActivityType_Name ON ActivityType (Name COLLATE NOCASE);

CREATE TABLE Activity (
    Id             TEXT NOT NULL PRIMARY KEY,
    ActivityTypeId TEXT NOT NULL REFERENCES ActivityType (Id),
    -- NULL: the activity applies to every location.
    LocationId     TEXT REFERENCES Location (Id),
    Name           TEXT NOT NULL,
    StartUtc       TEXT NOT NULL,
    EndUtc         TEXT NOT NULL,
    Notes          TEXT,
    CHECK (EndUtc > StartUtc)
);

-- The activities in a period, and the activities of one location in a period.
CREATE INDEX IX_Activity_Start ON Activity (StartUtc);
CREATE INDEX IX_Activity_Location_Start ON Activity (LocationId, StartUtc);

CREATE TABLE ActivityFactor (
    ActivityTypeId TEXT    NOT NULL REFERENCES ActivityType (Id),
    Category       TEXT    NOT NULL,
    Factor         REAL    NOT NULL CHECK (Factor > 0),
    SampleCount    INTEGER NOT NULL DEFAULT 0 CHECK (SampleCount >= 0),
    UpdatedUtc     TEXT    NOT NULL,
    PRIMARY KEY (ActivityTypeId, Category)
);
