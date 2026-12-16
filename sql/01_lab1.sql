IF DB_ID(N'WarehouseDB') IS NULL
    CREATE DATABASE WarehouseDB;
GO

USE WarehouseDB;
GO

CREATE TABLE dbo.Warehouses (
    WarehouseId INT IDENTITY PRIMARY KEY,
    Name NVARCHAR(100) NOT NULL,
    Location NVARCHAR(150) NOT NULL,
    Description NVARCHAR(500)
);

CREATE TABLE dbo.Suppliers (
    SupplierId INT IDENTITY PRIMARY KEY,
    Name NVARCHAR(100) NOT NULL,
    Country NVARCHAR(100) NOT NULL
);

CREATE TABLE dbo.Products (
    ProductId INT IDENTITY PRIMARY KEY,
    WarehouseId INT NOT NULL
        REFERENCES dbo.Warehouses(WarehouseId),
    SupplierId INT NOT NULL
        REFERENCES dbo.Suppliers(SupplierId),
    Name NVARCHAR(100) NOT NULL,
    UnitPrice DECIMAL(12,2) NOT NULL CHECK (UnitPrice > 0),
    StockQuantity INT NOT NULL CHECK (StockQuantity >= 0),
    Description NVARCHAR(500)
);

CREATE TABLE dbo.Shipments (
    ShipmentId INT IDENTITY PRIMARY KEY,
    DispatchNo INT NOT NULL CHECK (DispatchNo > 0),
    ProductId INT NOT NULL
        REFERENCES dbo.Products(ProductId),
    ShippedOn DATE NOT NULL DEFAULT CAST(GETDATE() AS DATE),
    Quantity INT NOT NULL CHECK (Quantity > 0),
    UnitPrice DECIMAL(12,2) NOT NULL CHECK (UnitPrice > 0)
);

CREATE INDEX IX_Shipments_DispatchNo
    ON dbo.Shipments(DispatchNo);

CREATE INDEX IX_Shipments_ShippedOn
    ON dbo.Shipments(ShippedOn);
GO

INSERT INTO dbo.Warehouses (Name, Location)
VALUES
    (N'Central Hub', N'Prague'),
    (N'East Hub', N'Brno'),
    (N'West Hub', N'Plzen'),
    (N'North Hub', N'Liberec'),
    (N'South Hub', N'Ceske Budejovice');

INSERT INTO dbo.Suppliers (Name, Country)
VALUES
    (N'Zebra', N'USA'),
    (N'Anker', N'China'),
    (N'Baseus', N'China'),
    (N'Tesa', N'Germany'),
    (N'Avery', N'USA');

INSERT INTO dbo.Products
    (WarehouseId, SupplierId, Name, UnitPrice, StockQuantity)
VALUES
    (1, 1, N'Barcode Scanner', 2400, 25),
    (1, 1, N'Thermal Printer', 2400, 10),
    (2, 2, N'USB-C Cable', 180, 150),
    (2, 3, N'USB-C Cable', 200, 80),
    (3, 4, N'Packing Tape', 60, 300),
    (4, 5, N'Shipping Labels', 120, 200);

INSERT INTO dbo.Shipments
    (DispatchNo, ProductId, ShippedOn, Quantity, UnitPrice)
VALUES
    (1001, 1, '2026-12-10', 2, 2400),
    (1001, 2, '2026-12-10', 1, 2400),
    (1002, 3, '2026-12-10', 10, 180),
    (1003, 4, '2026-12-11', 5, 200),
    (1003, 5, '2026-12-11', 20, 60),
    (1004, 6, '2026-12-11', 15, 120);
GO

-- 1.3.2.1: Add warehouse
CREATE OR ALTER PROCEDURE dbo.usp_AddWarehouse
    @Name NVARCHAR(100),
    @Location NVARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.Warehouses (Name, Location)
    VALUES (@Name, @Location);
END;
GO

-- 1.3.2.2: Register shipment by product ID
CREATE OR ALTER PROCEDURE dbo.usp_ShipProduct
    @ProductId INT,
    @DispatchNo INT = NULL,
    @Quantity INT = 1,
    @ShippedOn DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Quantity IS NULL OR @Quantity <= 0
        THROW 50001, N'Quantity must be positive.', 1;

    IF @DispatchNo <= 0
        THROW 50002, N'Invalid dispatch number.', 1;

    DECLARE @Price DECIMAL(12,2);
    DECLARE @Stock INT;
    DECLARE @ShipmentId INT;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT
            @Price = UnitPrice,
            @Stock = StockQuantity
        FROM dbo.Products WITH (UPDLOCK, HOLDLOCK)
        WHERE ProductId = @ProductId;

        IF @Price IS NULL
            THROW 50003, N'Product not found.', 1;

        IF @Stock < @Quantity
            THROW 50004, N'Insufficient stock.', 1;

        IF @DispatchNo IS NULL
        BEGIN
            SELECT @DispatchNo = ISNULL(MAX(DispatchNo), 0) + 1
            FROM dbo.Shipments WITH (UPDLOCK, HOLDLOCK);
        END;

        UPDATE dbo.Products
        SET StockQuantity = StockQuantity - @Quantity
        WHERE ProductId = @ProductId;

        INSERT INTO dbo.Shipments
            (DispatchNo, ProductId, ShippedOn, Quantity, UnitPrice)
        VALUES
            (@DispatchNo, @ProductId,
             ISNULL(@ShippedOn, CAST(GETDATE() AS DATE)),
             @Quantity, @Price);

        SET @ShipmentId = CAST(SCOPE_IDENTITY() AS INT);

        COMMIT TRANSACTION;

        SELECT *
        FROM dbo.Shipments
        WHERE ShipmentId = @ShipmentId;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH;
END;
GO

-- 1.3.3.1: Products cheaper than average
CREATE OR ALTER FUNCTION dbo.fn_ProductsBelowAverage()
RETURNS INT
AS
BEGIN
    DECLARE @Result INT;

    SELECT @Result = COUNT(*)
    FROM dbo.Products
    WHERE UnitPrice < (
        SELECT AVG(UnitPrice)
        FROM dbo.Products
    );

    RETURN @Result;
END;
GO

-- 1.3.3.2: Products cheaper than specified price
CREATE OR ALTER FUNCTION dbo.fn_CountProductsBelowPrice(
    @Price DECIMAL(12,2)
)
RETURNS INT
AS
BEGIN
    DECLARE @Result INT;

    SELECT @Result = COUNT(*)
    FROM dbo.Products
    WHERE UnitPrice < @Price;

    RETURN @Result;
END;
GO

-- Variant 6: Most expensive shipped product
CREATE OR ALTER FUNCTION dbo.fn_MostExpensiveShippedProduct(
    @Date DATE
)
RETURNS NVARCHAR(200)
AS
BEGIN
    DECLARE @Result NVARCHAR(200);

    IF @Date IS NULL
        RETURN N'Дата не вказана';

    SELECT TOP (1) @Result = p.Name
    FROM dbo.Shipments s
    JOIN dbo.Products p ON p.ProductId = s.ProductId
    WHERE s.ShippedOn = @Date
    ORDER BY s.UnitPrice DESC, p.Name, p.ProductId;

    RETURN ISNULL(
        @Result,
        N'Товар не був відвантажений у '
        + CONVERT(NVARCHAR(10), @Date, 23)
    );
END;
GO

-- Table-valued function
CREATE OR ALTER FUNCTION dbo.fn_ShipmentsByDate(
    @Date DATE
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        s.ShipmentId,
        s.DispatchNo,
        p.Name AS ProductName,
        w.Name AS WarehouseName,
        s.ShippedOn,
        s.Quantity,
        s.UnitPrice,
        CAST(s.Quantity * s.UnitPrice AS DECIMAL(19,2))
            AS TotalAmount
    FROM dbo.Shipments s
    JOIN dbo.Products p ON p.ProductId = s.ProductId
    JOIN dbo.Warehouses w ON w.WarehouseId = p.WarehouseId
    WHERE s.ShippedOn = @Date
);
GO

-- Variant 15: Register shipment by product name
CREATE OR ALTER PROCEDURE dbo.usp_RegisterShipment
    @ProductName NVARCHAR(100),
    @DispatchNo INT = NULL,
    @Quantity INT = 1
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ProductId INT;

    SELECT TOP (1) @ProductId = p.ProductId
    FROM dbo.Products p
    JOIN dbo.Suppliers s ON s.SupplierId = p.SupplierId
    WHERE p.Name = @ProductName
    ORDER BY s.Name, p.ProductId;

    IF @ProductId IS NULL
        THROW 50003, N'Product not found.', 1;

    EXEC dbo.usp_ShipProduct
        @ProductId = @ProductId,
        @DispatchNo = @DispatchNo,
        @Quantity = @Quantity;
END;
GO
