USE WarehouseDB;
GO

-- Table contents
SELECT * FROM dbo.Warehouses;
SELECT * FROM dbo.Suppliers;
SELECT * FROM dbo.Products;
SELECT * FROM dbo.Shipments;
GO

-- 1.3.1: Built-in functions
SELECT Name, UPPER(Name) AS UpperName
FROM dbo.Products;

SELECT CONVERT(VARCHAR(10), GETDATE(), 104)
    AS FormattedDate;
GO

-- 1.3.3: Scalar functions
SELECT dbo.fn_ProductsBelowAverage() AS BelowAverage;

SELECT dbo.fn_CountProductsBelowPrice(200)
    AS BelowSpecifiedPrice;
GO

-- Variant 6
SELECT dbo.fn_MostExpensiveShippedProduct('2026-12-10')
    AS MostExpensiveProduct;

SELECT dbo.fn_MostExpensiveShippedProduct('2026-01-01')
    AS NoShipments;
GO

-- Table-valued function
SELECT *
FROM dbo.fn_ShipmentsByDate('2026-12-10');
GO

-- Procedures
BEGIN TRANSACTION;

EXEC dbo.usp_AddWarehouse
    @Name = N'Test Warehouse',
    @Location = N'Prague';

SELECT * FROM dbo.Warehouses;

EXEC dbo.usp_RegisterShipment
    @ProductName = N'USB-C Cable';

EXEC dbo.usp_ShipProduct
    @ProductId = 1,
    @DispatchNo = 1010,
    @Quantity = 2;

SELECT * FROM dbo.Shipments;
SELECT * FROM dbo.Products;

ROLLBACK TRANSACTION;
GO

-- User-defined exception
BEGIN TRY
    EXEC dbo.usp_RegisterShipment
        @ProductName = N'Unknown Product';
END TRY
BEGIN CATCH
    SELECT
        ERROR_NUMBER() AS ErrorNumber,
        ERROR_MESSAGE() AS ErrorMessage;
END CATCH;
GO
