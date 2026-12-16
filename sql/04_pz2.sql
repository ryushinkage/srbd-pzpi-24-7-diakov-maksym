USE master;
GO
IF DB_ID(N'IndexPracticeDB') IS NULL
    CREATE DATABASE IndexPracticeDB;
GO

USE IndexPracticeDB;
GO

IF OBJECT_ID(N'dbo.Goods', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Goods (
        Id INT NOT NULL,
        Label NVARCHAR(100),
        Manufacturer NVARCHAR(50),
        Price FLOAT,
        Quantity INT,
        InputDate DATE
    );

    WITH Numbers AS (
        SELECT TOP (500000)
            ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
        FROM sys.all_objects a
        CROSS JOIN sys.all_objects b
    )
    INSERT INTO dbo.Goods
        (Id, Label, Manufacturer, Price, Quantity, InputDate)
    SELECT
        n,
        CONCAT(N'Product_', n),
        CONCAT(N'Manuf_', (CHECKSUM(NEWID()) & 2147483647) % 1000),
        (CHECKSUM(NEWID()) & 2147483647) % 500,
        (CHECKSUM(NEWID()) & 2147483647) % 1000 + 1,
        DATEADD(DAY, -((CHECKSUM(NEWID()) & 2147483647) % 365),
            CONVERT(DATE, GETDATE()))
    FROM Numbers;
END;
GO

SELECT COUNT(*) AS TotalRows FROM dbo.Goods;
SELECT TOP 10 * FROM dbo.Goods;
GO
