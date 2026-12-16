USE WarehouseDB;
GO

-- Example 3.4.1: every second item above a quantity threshold
CREATE OR ALTER FUNCTION dbo.fn_PZ3_EverySecondProduct (
    @MinQuantity INT
)
RETURNS @Result TABLE (
    ProductId INT,
    ProductName NVARCHAR(100),
    SupplierName NVARCHAR(100),
    WarehouseName NVARCHAR(100),
    TotalQuantity BIGINT
)
AS
BEGIN
    DECLARE @Position INT = 1;

    DECLARE @Id INT,
            @Name NVARCHAR(100),
            @Supplier NVARCHAR(100),
            @Warehouse NVARCHAR(100),
            @Quantity BIGINT;

    DECLARE product_cursor CURSOR LOCAL SCROLL STATIC READ_ONLY FOR
        SELECT p.ProductId, p.Name, sp.Name, w.Name,
               SUM(CONVERT(BIGINT, s.Quantity))
        FROM dbo.Products p
        JOIN dbo.Shipments s ON p.ProductId = s.ProductId
        JOIN dbo.Suppliers sp ON p.SupplierId = sp.SupplierId
        JOIN dbo.Warehouses w ON p.WarehouseId = w.WarehouseId
        GROUP BY p.ProductId, p.Name, sp.Name, w.Name
        HAVING SUM(CONVERT(BIGINT, s.Quantity)) > @MinQuantity
        ORDER BY p.ProductId;

    OPEN product_cursor;

    FETCH ABSOLUTE @Position FROM product_cursor
        INTO @Id, @Name, @Supplier, @Warehouse, @Quantity;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        INSERT INTO @Result
        VALUES (@Id, @Name, @Supplier, @Warehouse, @Quantity);

        SET @Position += 2;

        FETCH ABSOLUTE @Position FROM product_cursor
            INTO @Id, @Name, @Supplier, @Warehouse, @Quantity;
    END;

    CLOSE product_cursor;
    DEALLOCATE product_cursor;

    RETURN;
END;
GO

-- Variant 1: shipments of every sixth product below amount K
CREATE OR ALTER FUNCTION dbo.fn_PZ3_EverySixthShipment (
    @MaxAmount DECIMAL(19, 2)
)
RETURNS @Result TABLE (
    ProductId INT,
    ProductName NVARCHAR(100),
    ShipmentId INT,
    DispatchNo INT,
    ShippedOn DATE,
    Quantity INT,
    UnitPrice DECIMAL(12, 2),
    TotalAmount DECIMAL(19, 2)
)
AS
BEGIN
    DECLARE @Position INT = 6;
    DECLARE @Id INT, @Name NVARCHAR(100);

    DECLARE product_cursor CURSOR LOCAL SCROLL STATIC READ_ONLY FOR
        SELECT ProductId, Name
        FROM dbo.Products
        ORDER BY ProductId;

    OPEN product_cursor;

    FETCH ABSOLUTE @Position FROM product_cursor
        INTO @Id, @Name;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        INSERT INTO @Result
        SELECT
            @Id,
            @Name,
            ShipmentId,
            DispatchNo,
            ShippedOn,
            Quantity,
            UnitPrice,
            Quantity * UnitPrice
        FROM dbo.Shipments
        WHERE ProductId = @Id
          AND Quantity * UnitPrice < @MaxAmount;

        SET @Position += 6;

        FETCH ABSOLUTE @Position FROM product_cursor
            INTO @Id, @Name;
    END;

    CLOSE product_cursor;
    DEALLOCATE product_cursor;

    RETURN;
END;
GO

-- Procedure for calling the function
CREATE OR ALTER PROCEDURE dbo.usp_PZ3_ShipmentReport
    @MaxAmount DECIMAL(19, 2)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT *
    FROM dbo.fn_PZ3_EverySixthShipment(@MaxAmount)
    ORDER BY ProductId, ShipmentId;
END;
GO

-- TEST 1: Original shipments
SELECT *
FROM dbo.Shipments;
GO

-- TEST 2: Every second product
SELECT *
FROM dbo.fn_PZ3_EverySecondProduct(0);
GO

-- TEST 3: Variant 1
SELECT *
FROM dbo.fn_PZ3_EverySixthShipment(2000);
GO

-- TEST 4: Strict amount boundary
SELECT *
FROM dbo.fn_PZ3_EverySixthShipment(1800);
GO

-- TEST 5: Procedure execution
EXEC dbo.usp_PZ3_ShipmentReport @MaxAmount = 5000;
GO
