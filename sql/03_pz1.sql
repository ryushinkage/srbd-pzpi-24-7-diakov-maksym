USE WarehouseDB;
GO

SET NOCOUNT ON;

IF SCHEMA_ID(N'pz1') IS NULL
    EXEC(N'CREATE SCHEMA pz1');

IF OBJECT_ID(N'pz1.MetadataHeap', N'U') IS NULL
    CREATE TABLE pz1.MetadataHeap (Id INT);
GO

CREATE OR ALTER VIEW pz1.vw_ProductStock AS
SELECT ProductId, Name, StockQuantity
FROM dbo.Products;
GO

-- Task 6: Views modified today in user databases
PRINT 'TASK 6';

CREATE TABLE #ModifiedViews (
    DatabaseName SYSNAME,
    SchemaName SYSNAME,
    ViewName SYSNAME,
    ModifiedAt DATETIME
);

DECLARE @db SYSNAME, @sql NVARCHAR(MAX);

DECLARE db_cursor CURSOR LOCAL FAST_FORWARD FOR
SELECT name
FROM sys.databases
WHERE database_id > 4
    AND state_desc = 'ONLINE'
    AND HAS_DBACCESS(name) = 1;

OPEN db_cursor;
FETCH NEXT FROM db_cursor INTO @db;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = N'
    INSERT INTO #ModifiedViews
    SELECT @DatabaseName, s.name, v.name, v.modify_date
    FROM ' + QUOTENAME(@db) + N'.sys.views v
    JOIN ' + QUOTENAME(@db) + N'.sys.schemas s
        ON v.schema_id = s.schema_id
    WHERE v.is_ms_shipped = 0
      AND v.modify_date >= CONVERT(date, GETDATE())
      AND v.modify_date < DATEADD(day, 1, CONVERT(date, GETDATE()));';

    EXEC sp_executesql @sql,
        N'@DatabaseName SYSNAME',
        @DatabaseName = @db;

    FETCH NEXT FROM db_cursor INTO @db;
END;

CLOSE db_cursor;
DEALLOCATE db_cursor;

SELECT * FROM #ModifiedViews;
DROP TABLE #ModifiedViews;

-- Task 9: Indexes
PRINT 'TASK 9';

SELECT OBJECT_SCHEMA_NAME(i.object_id) AS SchemaName,
       t.name AS TableName,
       i.name AS IndexName,
       i.type_desc AS IndexType
FROM sys.indexes i
JOIN sys.tables t ON i.object_id = t.object_id
WHERE i.index_id > 0 AND t.is_ms_shipped = 0;

-- Task 12: Foreign keys
PRINT 'TASK 12';

SELECT name AS ForeignKey,
       OBJECT_NAME(parent_object_id) AS ChildTable,
       OBJECT_NAME(referenced_object_id) AS ParentTable
FROM sys.foreign_keys;

-- Task 15: Tables with only parent tables
PRINT 'TASK 15';

SELECT t.name AS TableName
FROM sys.tables t
WHERE EXISTS (
    SELECT 1 FROM sys.foreign_keys f
    WHERE f.parent_object_id = t.object_id
)
AND NOT EXISTS (
    SELECT 1 FROM sys.foreign_keys f
    WHERE f.referenced_object_id = t.object_id
);

-- Task 2: Stored procedures
PRINT 'TASK 2';

SELECT name AS ProcedureName
FROM sys.procedures
WHERE is_ms_shipped = 0;

-- Task 5: Constraints
PRINT 'TASK 5';

SELECT name AS ConstraintName,
       type_desc AS ConstraintType,
       OBJECT_NAME(parent_object_id) AS TableName
FROM sys.objects
WHERE type IN ('C', 'D', 'F', 'PK', 'UQ', 'EC');

-- Task 8: Heap tables
PRINT 'TASK 8';

SELECT t.name AS HeapTable
FROM sys.tables t
JOIN sys.indexes i ON t.object_id = i.object_id
WHERE i.index_id = 0 AND t.is_ms_shipped = 0;

-- Task 11: Identity columns
PRINT 'TASK 11';

SELECT OBJECT_NAME(ic.object_id) AS TableName,
       ic.name AS ColumnName,
       seed_value AS SeedValue,
       increment_value AS IncrementValue
FROM sys.identity_columns ic JOIN sys.tables t ON ic.object_id = t.object_id WHERE t.is_ms_shipped = 0;

-- Task 14: Dependent tables
PRINT 'TASK 14';

SELECT t.name AS TableName
FROM sys.tables t
WHERE EXISTS (
    SELECT 1 FROM sys.foreign_keys f
    WHERE f.parent_object_id = t.object_id
       OR f.referenced_object_id = t.object_id
);

-- Task 1: All user tables
PRINT 'TASK 1';

SELECT SCHEMA_NAME(schema_id) AS SchemaName,
       name AS TableName
FROM sys.tables
WHERE is_ms_shipped = 0
ORDER BY SchemaName, TableName;
GO

