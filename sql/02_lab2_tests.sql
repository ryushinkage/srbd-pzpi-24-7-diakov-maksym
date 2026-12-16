USE WarehouseDB;
GO

-- TEST 1: Audit multiple updated rows
BEGIN TRANSACTION;

UPDATE dbo.Shipments
SET DispatchNo = DispatchNo + 10000
WHERE ShipmentId IN (1, 2);

SELECT *
FROM dbo.ShipmentLogs
ORDER BY LogId;

ROLLBACK TRANSACTION;
GO

-- TEST 2: Block weekend insertion
EXEC sys.sp_set_session_context
    @key = N'WarehouseTestTime',
    @value = N'2026-12-19T10:00:00';

BEGIN TRY
    INSERT INTO dbo.Products (
        WarehouseId,
        SupplierId,
        Name,
        UnitPrice,
        StockQuantity
    )
    VALUES
        (1, 1, N'Weekend Test 1', 100, 10),
        (1, 1, N'Weekend Test 2', 200, 20);
END TRY
BEGIN CATCH
    SELECT
        ERROR_NUMBER() AS ErrorNumber,
        ERROR_MESSAGE() AS ErrorMessage;
END CATCH;

SELECT * FROM dbo.ProductInsertAttempts;

SELECT COUNT(*) AS WeekendProductsInserted
FROM dbo.Products
WHERE Name LIKE N'Weekend Test%';
GO

-- TEST 3: Block insertion outside working hours
EXEC sys.sp_set_session_context
    @key = N'WarehouseTestTime',
    @value = N'2026-12-16T20:00:00';

BEGIN TRY
    INSERT INTO dbo.Products (
        WarehouseId,
        SupplierId,
        Name,
        UnitPrice,
        StockQuantity
    )
    VALUES
        (1, 1, N'Evening Test', 100, 10);
END TRY
BEGIN CATCH
    SELECT
        ERROR_NUMBER() AS ErrorNumber,
        ERROR_MESSAGE() AS ErrorMessage;
END CATCH;

SELECT * FROM dbo.ProductInsertAttempts;
GO

-- TEST 4: Allow insertion during working hours
EXEC sys.sp_set_session_context
    @key = N'WarehouseTestTime',
    @value = N'2026-12-16T10:00:00';

BEGIN TRANSACTION;

INSERT INTO dbo.Products (
    WarehouseId,
    SupplierId,
    Name,
    UnitPrice,
    StockQuantity
)
VALUES
    (1, 1, N'Working Hours Test', 100, 10);

SELECT *
FROM dbo.Products
WHERE Name = N'Working Hours Test';

ROLLBACK TRANSACTION;

EXEC sys.sp_set_session_context
    @key = N'WarehouseTestTime',
    @value = NULL;
GO

-- TEST 5: Variant 0
BEGIN TRANSACTION;

DELETE FROM dbo.Shipments
WHERE ShipmentId IN (1, 2, 3, 4);

SELECT *
FROM dbo.ShipmentCopies
ORDER BY ShipmentId;

ROLLBACK TRANSACTION;
GO

-- TEST 6: List all triggers
SELECT
    OBJECT_NAME(t.parent_id) AS TableName,
    t.name AS TriggerName,
    e.type_desc AS TriggerEvent,
    CASE
        WHEN t.is_instead_of_trigger = 1
            THEN 'INSTEAD OF'
        ELSE 'AFTER'
    END AS TriggerType,
    t.is_disabled AS IsDisabled
FROM sys.triggers t
JOIN sys.trigger_events e
    ON t.object_id = e.object_id
WHERE t.parent_class = 1;
GO
