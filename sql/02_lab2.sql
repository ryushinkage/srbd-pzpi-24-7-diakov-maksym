USE WarehouseDB;
GO

-- 2.3.1: Audit table
CREATE TABLE dbo.ShipmentLogs (
    LogId INT IDENTITY PRIMARY KEY,
    ShipmentId INT NOT NULL,
    OldDispatchNo INT NOT NULL,
    NewDispatchNo INT NOT NULL,
    OldQuantity INT NOT NULL,
    NewQuantity INT NOT NULL,
    ModifiedAt DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO

-- Audit trigger
CREATE OR ALTER TRIGGER dbo.tr_ShipmentsAudit
ON dbo.Shipments
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.ShipmentLogs (
        ShipmentId,
        OldDispatchNo,
        NewDispatchNo,
        OldQuantity,
        NewQuantity
    )
    SELECT
        i.ShipmentId,
        d.DispatchNo,
        i.DispatchNo,
        d.Quantity,
        i.Quantity
    FROM inserted i
    JOIN deleted d
        ON i.ShipmentId = d.ShipmentId;
END;
GO

-- 2.3.2: Table for logging blocked attempts
CREATE TABLE dbo.ProductInsertAttempts (
    AttemptId INT IDENTITY PRIMARY KEY,
    ProductName NVARCHAR(100),
    AttemptedAt DATETIME2 NOT NULL,
    Reason NVARCHAR(100) NOT NULL,
    LoginName NVARCHAR(128) NOT NULL
);
GO

-- Insert protection trigger
CREATE OR ALTER TRIGGER dbo.tr_ProductsWorkingHours
ON dbo.Products
INSTEAD OF INSERT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @Now DATETIME2 = SYSDATETIME();

    -- Administrator-only test clock
    IF IS_MEMBER('db_owner') = 1
        OR IS_SRVROLEMEMBER('sysadmin') = 1
    BEGIN
        SET @Now = COALESCE(
            TRY_CONVERT(
                DATETIME2,
                CONVERT(
                    NVARCHAR(40),
                    SESSION_CONTEXT(N'WarehouseTestTime')
                ),
                126
            ),
            @Now
        );
    END;

    DECLARE @Day INT =
        DATEDIFF(DAY, '19000101', CAST(@Now AS DATE)) % 7;

    DECLARE @Hour INT = DATEPART(HOUR, @Now);
    DECLARE @Reason NVARCHAR(100);

    IF @Day IN (5, 6)
        SET @Reason = N'Weekend';
    ELSE IF @Hour < 8 OR @Hour >= 18
        SET @Reason = N'Outside working hours';

    IF @Reason IS NOT NULL
    BEGIN
        INSERT INTO dbo.ProductInsertAttempts (
            ProductName,
            AttemptedAt,
            Reason,
            LoginName
        )
        SELECT
            Name,
            @Now,
            @Reason,
            ORIGINAL_LOGIN()
        FROM inserted;

        RAISERROR(
            N'Product registration is prohibited outside working hours.',
            10,
            1
        );

        RETURN;
    END;

    INSERT INTO dbo.Products (
        WarehouseId,
        SupplierId,
        Name,
        UnitPrice,
        StockQuantity,
        Description
    )
    SELECT
        WarehouseId,
        SupplierId,
        Name,
        UnitPrice,
        StockQuantity,
        Description
    FROM inserted;
END;
GO

-- 2.3.4, Variant 0: Archive table
CREATE TABLE dbo.ShipmentCopies (
    CopyId INT IDENTITY PRIMARY KEY,
    ShipmentId INT NOT NULL,
    DispatchNo INT NOT NULL,
    ProductId INT NOT NULL,
    TotalAmount DECIMAL(19,2) NOT NULL,
    CopiedAt DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO

-- Copy every second deleted row
CREATE OR ALTER TRIGGER dbo.tr_ShipmentsDeleteCopy
ON dbo.Shipments
AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH RankedDeleted AS (
        SELECT
            ShipmentId,
            DispatchNo,
            ProductId,
            Quantity,
            UnitPrice,
            ROW_NUMBER() OVER (
                ORDER BY ShipmentId
            ) AS RowNum
        FROM deleted
    )
    INSERT INTO dbo.ShipmentCopies (
        ShipmentId,
        DispatchNo,
        ProductId,
        TotalAmount
    )
    SELECT
        ShipmentId,
        DispatchNo,
        ProductId,
        Quantity * UnitPrice
    FROM RankedDeleted
    WHERE RowNum % 2 = 0;
END;
GO

