# Fix Python Environment
# You have a conflicting package 'snowflake' installed. 
# We need to remove it and reinstall the correct 'snowflake-connector-python'.

Write-Host "Cleaning up Python environment..." -ForegroundColor Yellow

# Uninstall the conflicting package
pip uninstall -y snowflake

# Uninstall the connector just to be clean
pip uninstall -y snowflake-connector-python

# Reinstall the correct packages from requirements.txt
Write-Host "Reinstalling dependencies..." -ForegroundColor Yellow
pip install -r requirements.txt

# Verify the specific package is gone and connector is there
$hasConflict = pip show snowflake 2>$null
if ($hasConflict) {
    Write-Host "ERROR: Conflicting 'snowflake' package still exists. Please run 'pip uninstall snowflake -y' manually." -ForegroundColor Red
} else {
    Write-Host "SUCCESS: Environment fixed! You can now run 'python main.py'" -ForegroundColor Green
}
