$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Data

$builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
$builder["Data Source"] = '127.0.0.1,14333'
$builder["Initial Catalog"] = 'IndexPracticeDB'
$builder["User ID"] = 'sa'
$builder["Password"] = $env:MSSQL_SA_PASSWORD
$builder["Encrypt"] = $true
$builder["TrustServerCertificate"] = $true

$conn = New-Object System.Data.SqlClient.SqlConnection
$conn.ConnectionString = $builder.ToString()

$output = Join-Path (Get-Location).Path 'results\pz2'
New-Item -ItemType Directory -Force $output | Out-Null

$global:Pz2Messages = New-Object 'System.Collections.Generic.List[string]'

$handler = [System.Data.SqlClient.SqlInfoMessageEventHandler] {
    param($sender, $eventArgs)

    foreach ($err in $eventArgs.Errors) {
        $global:Pz2Messages.Add($err.Message)
    }
}

$conn.add_InfoMessage($handler)

function Invoke-SqlNonQuery {
    param([string]$Sql)

    $command = $conn.CreateCommand()
    $command.CommandText = $Sql
    $command.CommandTimeout = 0

    try {
        [void]$command.ExecuteNonQuery()
    }
    finally {
        $command.Dispose()
    }
}

$indexes = @{
    IX_Price = 'CREATE NONCLUSTERED INDEX IX_Price ON dbo.Goods(Price) INCLUDE(Id, Label, Manufacturer);'
    IX_QuantityPrice = 'CREATE NONCLUSTERED INDEX IX_QuantityPrice ON dbo.Goods(Quantity, Price) INCLUDE(Id, Label);'
    IX_Manufacturer = 'CREATE NONCLUSTERED INDEX IX_Manufacturer ON dbo.Goods(Manufacturer) INCLUDE(Label);'
    CX_Id = 'CREATE CLUSTERED INDEX CX_Id ON dbo.Goods(Id);'
}

$configs = [ordered]@{
    Heap = @()
    Price = @('IX_Price')
    QuantityPrice = @('IX_QuantityPrice')
    Manufacturer = @('IX_Manufacturer')
    Clustered = @('CX_Id')
    AllNonclustered = @('IX_Price', 'IX_QuantityPrice', 'IX_Manufacturer')
    AllIndexes = @('CX_Id', 'IX_Price', 'IX_QuantityPrice', 'IX_Manufacturer')
}

$queries = [ordered]@{
    Q1 = 'SELECT Id, Label, Manufacturer FROM dbo.Goods WHERE Price < 100;'
    Q2 = 'SELECT Id, Label, Quantity FROM dbo.Goods WHERE Price > 100.0 AND Quantity < 100;'
    Q3 = 'SELECT Manufacturer, COUNT(Label) AS [Count] FROM dbo.Goods GROUP BY Manufacturer;'
}

$results = New-Object 'System.Collections.Generic.List[object]'

try {
    $conn.Open()

    foreach ($config in $configs.GetEnumerator()) {

        Write-Host "`nTesting $($config.Key)..." -ForegroundColor Cyan

        Invoke-SqlNonQuery @"
DROP INDEX IF EXISTS IX_Price ON dbo.Goods;
DROP INDEX IF EXISTS IX_QuantityPrice ON dbo.Goods;
DROP INDEX IF EXISTS IX_Manufacturer ON dbo.Goods;
DROP INDEX IF EXISTS CX_Id ON dbo.Goods;
"@

        foreach ($index in $config.Value) {
            Invoke-SqlNonQuery $indexes[$index]
        }

        Invoke-SqlNonQuery 'SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;'

        foreach ($query in $queries.GetEnumerator()) {

            $global:Pz2Messages.Clear()

            $tag = "$($config.Key)_$($query.Key)"
            $command = $conn.CreateCommand()
            $command.CommandText = $query.Value
            $command.CommandTimeout = 0

            $rows = 0
            $reader = $command.ExecuteReader()

            try {
                do {
                    if ($reader.FieldCount -gt 0) {

                        $isPlan = $reader.FieldCount -eq 1 -and (
                            $reader.GetDataTypeName(0) -eq 'xml' -or
                            $reader.GetName(0) -match 'Showplan'
                        )

                        while ($reader.Read()) {
                            if ($isPlan) {
                                if ($reader.GetDataTypeName(0) -eq 'xml') {
                                    $plan = $reader.GetSqlXml(0).Value
                                }
                                else {
                                    $plan = $reader.GetValue(0).ToString()
                                }

                                $plan | Set-Content -Encoding UTF8 `
                                    (Join-Path $output "$tag.sqlplan")
                            }
                            else {
                                $rows++
                            }
                        }
                    }
                } while ($reader.NextResult())
            }
            finally {
                $reader.Dispose()
                $command.Dispose()
            }

            $raw = $global:Pz2Messages -join "`n"

            $raw | Set-Content -Encoding UTF8 `
                (Join-Path $output "$tag.txt")

            $readMatches = [regex]::Matches(
                $raw,
                "Table 'Goods'\.\s+Scan count \d+,\s+logical reads (\d+)",
                'IgnoreCase'
            )

            $reads = $null
            if ($readMatches.Count -gt 0) {
                $reads = 0
                foreach ($match in $readMatches) {
                    $reads += [int]$match.Groups[1].Value
                }
            }

            $times = [regex]::Matches(
                $raw,
                'SQL Server Execution Times:\s*CPU time = (\d+) ms,\s*elapsed time = (\d+) ms',
                'IgnoreCase'
            )

            $cpu = $null
            $elapsed = $null

            if ($times.Count -gt 0) {
                $last = $times[$times.Count - 1]
                $cpu = [int]$last.Groups[1].Value
                $elapsed = [int]$last.Groups[2].Value
            }

            $result = [PSCustomObject]@{
                Configuration = $config.Key
                Query = $query.Key
                Rows = $rows
                LogicalReads = $reads
                CPUms = $cpu
                Elapsedms = $elapsed
            }

            $results.Add($result)

            $result | Format-Table -AutoSize
        }

        Invoke-SqlNonQuery 'SET STATISTICS XML OFF; SET STATISTICS IO OFF; SET STATISTICS TIME OFF;'
    }
}
finally {
    $conn.remove_InfoMessage($handler)
    $conn.Dispose()
}

$results | Export-Csv `
    (Join-Path $output 'benchmark.csv') `
    -NoTypeInformation -Encoding UTF8

$results | Format-Table -AutoSize

