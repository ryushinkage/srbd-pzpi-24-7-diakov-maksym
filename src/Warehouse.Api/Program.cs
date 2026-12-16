using System.Data;
using Dapper;
using Microsoft.Data.SqlClient;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddProblemDetails();

var connectionString =
    builder.Configuration.GetConnectionString("WarehouseDb")
    ?? throw new InvalidOperationException(
        "WarehouseDb connection string is missing.");

builder.Services.AddScoped(
    _ => new SqlConnection(connectionString));

var app = builder.Build();

app.UseExceptionHandler();
app.UseSwagger();
app.UseSwaggerUI();
app.UseDefaultFiles();
app.UseStaticFiles();

const string productsQuery = """
    SELECT
        p.ProductId,
        p.Name,
        p.WarehouseId,
        w.Name AS WarehouseName,
        p.SupplierId,
        s.Name AS SupplierName,
        p.UnitPrice,
        p.StockQuantity,
        p.Description
    FROM dbo.Products p
    JOIN dbo.Warehouses w
        ON w.WarehouseId = p.WarehouseId
    JOIN dbo.Suppliers s
        ON s.SupplierId = p.SupplierId
    """;

app.MapGet("/api/health", async (SqlConnection db) =>
{
    var database = await db.ExecuteScalarAsync<string>(
        "SELECT DB_NAME()");

    return Results.Ok(new
    {
        status = "healthy",
        database
    });
})
.WithTags("Health");

app.MapGet("/api/products", async (SqlConnection db) =>
{
    var products = await db.QueryAsync<ProductDto>(
        productsQuery + " ORDER BY p.ProductId");

    return Results.Ok(products);
})
.WithTags("Products");

app.MapGet("/api/products/{id:int}",
    async (int id, SqlConnection db) =>
{
    var product = await db.QuerySingleOrDefaultAsync<ProductDto>(
        productsQuery + " WHERE p.ProductId = @Id",
        new { Id = id });

    if (product is null)
        return Results.NotFound(new
        {
            message = "Product not found."
        });

    var shipments = await db.QueryAsync<ShipmentDto>(
        """
        SELECT
            ShipmentId,
            DispatchNo,
            ProductId,
            ShippedOn,
            Quantity,
            UnitPrice
        FROM dbo.Shipments
        WHERE ProductId = @Id
        ORDER BY ShippedOn DESC, ShipmentId DESC
        """,
        new { Id = id });

    return Results.Ok(new
    {
        product,
        shipments
    });
})
.WithTags("Products");

app.MapGet("/api/reports/most-expensive",
    async (DateOnly date, SqlConnection db) =>
{
    var result = await db.ExecuteScalarAsync<string>(
        """
        SELECT dbo.fn_MostExpensiveShippedProduct(@Date)
        """,
        new
        {
            Date = date.ToDateTime(TimeOnly.MinValue)
        });

    return Results.Ok(new
    {
        date,
        result
    });
})
.WithTags("Reports");

app.MapGet("/api/reports/shipments",
    async (DateOnly date, SqlConnection db) =>
{
    var result = await db.QueryAsync<ShipmentReportDto>(
        """
        SELECT *
        FROM dbo.fn_ShipmentsByDate(@Date)
        ORDER BY ShipmentId
        """,
        new
        {
            Date = date.ToDateTime(TimeOnly.MinValue)
        });

    return Results.Ok(result);
})
.WithTags("Reports");

app.MapPost("/api/shipments",
    async (CreateShipmentRequest request, SqlConnection db) =>
{
    try
    {
        var shipment = await db.QuerySingleAsync<ShipmentDto>(
            "dbo.usp_RegisterShipment",
            new
            {
                request.ProductName,
                request.DispatchNo,
                request.Quantity
            },
            commandType: CommandType.StoredProcedure);

        return Results.Ok(shipment);
    }
    catch (SqlException ex)
        when (ex.Number is >= 50001 and <= 50004)
    {
        var status = ex.Number switch
        {
            50003 => 404,
            50004 => 409,
            _ => 400
        };

        return Results.Json(new
        {
            code = ex.Number,
            message = ex.Message
        }, statusCode: status);
    }
})
.WithTags("Shipments");

app.Run();

public sealed record ProductDto(
    int ProductId,
    string Name,
    int WarehouseId,
    string WarehouseName,
    int SupplierId,
    string SupplierName,
    decimal UnitPrice,
    int StockQuantity,
    string? Description);

public sealed record ShipmentDto(
    int ShipmentId,
    int DispatchNo,
    int ProductId,
    DateTime ShippedOn,
    int Quantity,
    decimal UnitPrice)
{
    public decimal TotalAmount => Quantity * UnitPrice;
}

public sealed record ShipmentReportDto(
    int ShipmentId,
    int DispatchNo,
    string ProductName,
    string WarehouseName,
    DateTime ShippedOn,
    int Quantity,
    decimal UnitPrice,
    decimal TotalAmount);

public sealed record CreateShipmentRequest(
    string ProductName,
    int? DispatchNo = null,
    int Quantity = 1);
