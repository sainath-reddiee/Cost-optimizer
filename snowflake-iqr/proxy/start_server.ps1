$env:SNOWFLAKE_ACCOUNT = "BPXADHC-GD29924"
$env:SNOWFLAKE_USER = "SAINATH"
$env:SNOWFLAKE_PASSWORD = "Sainath@reddy098"
$env:SNOWFLAKE_ROLE = "IQR_ADMIN_ROLE"
$env:SNOWFLAKE_WAREHOUSE = "IQR_WH"
$env:SNOWFLAKE_DATABASE = "IQR_APP"
$env:SNOWFLAKE_SCHEMA = "APP"

Write-Host "Credentials set. Starting Proxy Server..." -ForegroundColor Green
py -3.11 main.py
