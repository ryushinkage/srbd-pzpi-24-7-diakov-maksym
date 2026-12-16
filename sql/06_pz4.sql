USE master;
GO

IF DB_ID(N'PZ4RecoveryDB') IS NOT NULL
    THROW 51000, 'PZ4RecoveryDB already exists. Stop to protect existing data.', 1;
GO

CREATE DATABASE PZ4RecoveryDB;
GO

ALTER DATABASE PZ4RecoveryDB SET RECOVERY FULL;
GO

USE PZ4RecoveryDB;
GO

CREATE TABLE dbo.Warehouses (
    WarehouseId INT PRIMARY KEY,
    Name NVARCHAR(100) NOT NULL
);

CREATE TABLE dbo.Products (
    ProductId INT PRIMARY KEY,
    WarehouseId INT REFERENCES dbo.Warehouses(WarehouseId),
    Name NVARCHAR(100) NOT NULL,
    StockQuantity INT NOT NULL
);

CREATE TABLE dbo.RestoreMarkers (
    MarkerId INT PRIMARY KEY,
    Name NVARCHAR(100)
);

INSERT INTO dbo.Warehouses
VALUES (1, N'Central Hub');

INSERT INTO dbo.Products
VALUES
    (1, 1, N'Barcode Scanner', 20),
    (2, 1, N'Thermal Printer', 10);
GO

USE master;
GO

SET NOCOUNT ON;

DECLARE @Root NVARCHAR(400) = N'$(BackupDir)';
DECLARE @Started DATETIME = GETDATE();

DECLARE @Full1 NVARCHAR(500) = @Root + N'/Full1.bak';
DECLARE @Log1 NVARCHAR(500) = @Root + N'/Log1.trn';
DECLARE @Log2 NVARCHAR(500) = @Root + N'/Log2.trn';
DECLARE @MarkFull NVARCHAR(500) = @Root + N'/MarkFull.bak';
DECLARE @MarkLog NVARCHAR(500) = @Root + N'/MarkLog.trn';

DECLARE @T1 DATETIME, @TStop DATETIME, @T2 DATETIME;

PRINT 'STEP 1: Initial database';

SELECT name, recovery_model_desc, state_desc
FROM sys.databases
WHERE name = N'PZ4RecoveryDB';

SELECT * FROM PZ4RecoveryDB.dbo.Products;

PRINT 'STEP 2: Full backup';

BACKUP DATABASE PZ4RecoveryDB
TO DISK = @Full1
WITH INIT, CHECKSUM;

RESTORE VERIFYONLY FROM DISK = @Full1 WITH CHECKSUM;

WAITFOR DELAY '00:00:02';

PRINT 'STEP 3: First change';

INSERT INTO PZ4RecoveryDB.dbo.Products
VALUES (3, 1, N'Packing Tape', 100);

WAITFOR DELAY '00:00:02';

SET @T1 = GETDATE();

BACKUP LOG PZ4RecoveryDB
TO DISK = @Log1
WITH INIT, CHECKSUM;

RESTORE VERIFYONLY FROM DISK = @Log1 WITH CHECKSUM;

WAITFOR DELAY '00:00:02';

SET @TStop = GETDATE();

WAITFOR DELAY '00:00:02';

PRINT 'STEP 4: Second change';

UPDATE PZ4RecoveryDB.dbo.Products
SET StockQuantity = 25
WHERE ProductId = 1;

WAITFOR DELAY '00:00:02';

SET @T2 = GETDATE();

WAITFOR DELAY '00:00:02';

-- Technical transaction after T2 to establish a clear boundary
INSERT INTO PZ4RecoveryDB.dbo.RestoreMarkers
VALUES (1, N'After T2');

BACKUP LOG PZ4RecoveryDB
TO DISK = @Log2
WITH INIT, CHECKSUM;

RESTORE VERIFYONLY FROM DISK = @Log2 WITH CHECKSUM;

SELECT @T1 AS T1, @TStop AS T_stop, @T2 AS T2;

SELECT * FROM PZ4RecoveryDB.dbo.Products;

PRINT 'STEP 5: Restore to T_stop';

DROP DATABASE PZ4RecoveryDB;

RESTORE DATABASE PZ4RecoveryDB
FROM DISK = @Full1
WITH NORECOVERY, CHECKSUM;

SELECT name, state_desc
FROM sys.databases
WHERE name = N'PZ4RecoveryDB';

RESTORE LOG PZ4RecoveryDB
FROM DISK = @Log1
WITH NORECOVERY, CHECKSUM;

RESTORE LOG PZ4RecoveryDB
FROM DISK = @Log2
WITH STOPAT = @TStop, RECOVERY, CHECKSUM;

SELECT name, state_desc
FROM sys.databases
WHERE name = N'PZ4RecoveryDB';

EXEC(N'SELECT * FROM PZ4RecoveryDB.dbo.Products ORDER BY ProductId;');

PRINT 'STEP 6: Variant 2 - restore to T2';

DROP DATABASE PZ4RecoveryDB;

RESTORE DATABASE PZ4RecoveryDB
FROM DISK = @Full1
WITH NORECOVERY, CHECKSUM;

RESTORE LOG PZ4RecoveryDB
FROM DISK = @Log1
WITH NORECOVERY, CHECKSUM;

RESTORE LOG PZ4RecoveryDB
FROM DISK = @Log2
WITH STOPAT = @T2, RECOVERY, CHECKSUM;

EXEC(N'SELECT * FROM PZ4RecoveryDB.dbo.Products ORDER BY ProductId;');
EXEC(N'SELECT COUNT(*) AS MarkersAfterT2 FROM PZ4RecoveryDB.dbo.RestoreMarkers;');

PRINT 'STEP 7: Marked transaction';

BACKUP DATABASE PZ4RecoveryDB
TO DISK = @MarkFull
WITH INIT, CHECKSUM;

EXEC(N'
USE PZ4RecoveryDB;

BEGIN TRANSACTION BeforeDispatch
WITH MARK ''Before warehouse dispatch'';

UPDATE dbo.Products
SET StockQuantity = 99
WHERE ProductId = 1;

COMMIT TRANSACTION;
');

BACKUP LOG PZ4RecoveryDB
TO DISK = @MarkLog
WITH INIT, CHECKSUM;

RESTORE VERIFYONLY FROM DISK = @MarkLog WITH CHECKSUM;

PRINT 'STEP 8: Simulated data loss';

EXEC(N'
DELETE FROM PZ4RecoveryDB.dbo.Products;
SELECT COUNT(*) AS RowsAfterDelete FROM PZ4RecoveryDB.dbo.Products;
');

PRINT 'STEP 9: Restore to marked transaction';

DROP DATABASE PZ4RecoveryDB;

RESTORE DATABASE PZ4RecoveryDB
FROM DISK = @MarkFull
WITH NORECOVERY, CHECKSUM;

RESTORE LOG PZ4RecoveryDB
FROM DISK = @MarkLog
WITH STOPATMARK = 'BeforeDispatch', RECOVERY, CHECKSUM;

EXEC(N'SELECT * FROM PZ4RecoveryDB.dbo.Products ORDER BY ProductId;');

PRINT 'STEP 10: Final database state';

SELECT name, recovery_model_desc, state_desc
FROM sys.databases
WHERE name = N'PZ4RecoveryDB';

SELECT database_name,
       type AS BackupType,
       backup_start_date,
       backup_finish_date,
       CAST(backup_size / 1048576.0 AS DECIMAL(10, 2)) AS SizeMB
FROM msdb.dbo.backupset
WHERE database_name = N'PZ4RecoveryDB'
  AND backup_start_date >= @Started
ORDER BY backup_start_date;

GO
