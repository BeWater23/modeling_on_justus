import os
import subprocess
import shutil

# Define the directory where your .xyz files are located (optional)
# xyz_directory = '/path/to/xyz/files/'

# Copy the template SLURM file to a new file with the proper name
slurm_file = "crest_run.slurm"
shutil.copy("/home/st/st_st/st_ac143876/modeling_on_justus/crest.slurm", slurm_file)

def run_crest_jobs():
    # Get a list of all .xyz files in the current directory
    xyz_files = [f for f in os.listdir() if f.endswith('.xyz') and not f.startswith('.')]

    # Open the list_of_files.txt in append mode
    with open("list_of_files.txt", "a") as file_list:
        for xyz_file in xyz_files:
            # Extract the base name (without the .xyz extension)
            filename = os.path.splitext(xyz_file)[0]
            print(f"Processing file: {xyz_file}")

            # Construct the sbatch command to submit the job
            command = [
                "sbatch", 
                "--job-name", f"crest_{filename}",
                slurm_file, 
                filename, 
            ]
            
            # Submit the job using subprocess
            subprocess.run(command)
            
            # Append the filename to list_of_files.txt
            file_list.write(f"{filename}\n")

            print(f"Job for {filename} submitted.")
    
    print("All jobs have been submitted.")

# Run the function if this script is executed
if __name__ == "__main__":
    run_crest_jobs()

