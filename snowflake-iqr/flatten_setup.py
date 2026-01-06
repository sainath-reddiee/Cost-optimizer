import os

def flatten_setup():
    base_dir = r"c:\Users\satyasainath.p\Cost optimizer\snowflake-iqr"
    setup_path = os.path.join(base_dir, "setup.sql")
    output_path = os.path.join(base_dir, "setup_flattened.sql")

    with open(setup_path, 'r', encoding='utf-8') as f:
        lines = f.readlines()

    flattened_content = []
    
    for line in lines:
        if line.strip().startswith('!source'):
            # Extract relative path
            rel_path = line.strip().split(' ', 1)[1]
            abs_path = os.path.join(base_dir, rel_path)
            
            flattened_content.append(f"-- START OF IMPORT: {rel_path} --\n")
            try:
                with open(abs_path, 'r', encoding='utf-8') as imported_file:
                    flattened_content.append(imported_file.read())
            except Exception as e:
                flattened_content.append(f"-- ERROR IMPORTING {rel_path}: {str(e)} --\n")
            flattened_content.append(f"\n-- END OF IMPORT: {rel_path} --\n")
        else:
            flattened_content.append(line)

    with open(output_path, 'w', encoding='utf-8') as f:
        f.writelines(flattened_content)

    print(f"Created {output_path}")

if __name__ == "__main__":
    flatten_setup()
