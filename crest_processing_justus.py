import glob
import os
import shutil
import tarfile


RESULTS_DIR = "crest_results"

OUTPUT_FILES = {
    "crest": {
        "legacy_name": "{name}_crest_conformers.xyz",
        "archive_name": "crest_conformers.xyz",
        "result_name": "{name}_crest_conformers.xyz",
        "found_message": "CREST conformers for {name} found",
        "error_message": "CREST conformational error found for {name}",
    },
    "cluster": {
        "legacy_name": "{name}_crest_clustered.xyz",
        "archive_name": "crest_clustered.xyz",
        "result_name": "{name}_crest_clustered.xyz",
        "found_message": "CREST clustered conformers for {name} found",
        "error_message": "Error in CREST clustering found for {name}",
    },
    "lec": {
        "legacy_name": "{name}_lec.xyz",
        "archive_name": "crest_best.xyz",
        "result_name": "{name}_lec.xyz",
        "found_message": "LEC for {name} found",
        "error_message": "Error in LEC file search for {name}",
    },
}


def geometry_names():
    names = []
    for entry in os.listdir("."):
        name, ext = os.path.splitext(entry)
        if ext == ".xyz" and os.path.isfile(entry):
            names.append(name)
    return sorted(names)


def legacy_output_path(name, output_spec):
    subdirectory = os.path.join(f"{name}_output", "notchpeak.peaks")
    return os.path.join(subdirectory, output_spec["legacy_name"].format(name=name))


def archive_paths(name):
    paths = glob.glob(f"crest_{name}.*.tgz")
    paths.sort(key=os.path.getmtime, reverse=True)
    return paths


def copy_from_archive(name, output_spec):
    archive_member_name = output_spec["archive_name"]
    destination = os.path.join(
        RESULTS_DIR, output_spec["result_name"].format(name=name)
    )

    for archive_path in archive_paths(name):
        try:
            with tarfile.open(archive_path, "r:gz") as archive:
                for member in archive.getmembers():
                    if os.path.basename(member.name) != archive_member_name:
                        continue
                    source = archive.extractfile(member)
                    if source is None:
                        continue
                    with source, open(destination, "wb") as target:
                        shutil.copyfileobj(source, target)
                    return True
        except tarfile.TarError as error:
            print(f"Could not read {archive_path}: {error}")

    return False


def copy_output_file(name, output_kind):
    output_spec = OUTPUT_FILES[output_kind]
    destination = os.path.join(
        RESULTS_DIR, output_spec["result_name"].format(name=name)
    )
    source = legacy_output_path(name, output_spec)

    if os.path.isfile(source):
        shutil.copy(source, destination)
        return True

    return copy_from_archive(name, output_spec)


def find_output_file(name, output_kind, errors):
    output_spec = OUTPUT_FILES[output_kind]

    if copy_output_file(name, output_kind):
        print(output_spec["found_message"].format(name=name))
        return

    error = output_spec["error_message"].format(name=name)
    errors.append(error)
    print(error)


def main():
    os.makedirs(RESULTS_DIR, exist_ok=True)

    crest_errors = []
    clustering_errors = []
    lec_errors = []

    for name in geometry_names():
        print("Analyzing CREST output for " + name)
        print("---------------------------------------------------")
        find_output_file(name, "crest", crest_errors)
        find_output_file(name, "cluster", clustering_errors)
        find_output_file(name, "lec", lec_errors)
        print("\n")

    with open("crest_errors.error", "w") as error_file:
        error_file.write("CREST errors: \n")
        for error in crest_errors:
            error_file.write(error + "\n")

        error_file.write("\nClustering errors: \n")
        for error in clustering_errors:
            error_file.write(error + "\n")

        error_file.write("\nLEC errors: \n")
        for error in lec_errors:
            error_file.write(error + "\n")


if __name__ == "__main__":
    main()
