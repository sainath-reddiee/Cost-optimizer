import os

# List of required variables
required_vars = [
    'SNOWFLAKE_ACCOUNT',
    'SNOWFLAKE_USER',
    'SNOWFLAKE_PASSWORD',
    'SNOWFLAKE_ROLE',
    'SNOWFLAKE_WAREHOUSE'
]

print("--- Checking Environment Variables ---")
all_good = True

for var in required_vars:
    value = os.getenv(var)
    if not value or value == 'your_account' or value == '':
        print(f"❌ {var} is MISSING or default")
        all_good = False
    else:
        # Show first 2 chars then masked
        masked = value[:2] + "****" if len(value) > 2 else "****"
        print(f"✅ {var} is SET ({masked})")

if all_good:
    print("\n🚀 Ready to launch! Run: py -3.11 main.py")
else:
    print("\n⚠️  Some variables are missing. Please run:")
    print('$env:SNOWFLAKE_ACCOUNT = "xy12345.us-east-1"')
    print('$env:SNOWFLAKE_USER = "..."')
    print('etc...')
