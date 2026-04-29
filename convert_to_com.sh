#!/bin/bash

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <charge> <multiplicity>"
    exit 1
fi

ml chem/openbabel/3.1.1

CHARGE="$1"
MULTIPLICITY="$2"

for xyz_file in *.xyz; do
    base="${xyz_file%.*}"
    echo "Processing $xyz_file..."

    # Convert .xyz to .com (split molecules with -m)
    obabel -ixyz "$xyz_file" -O "${base}-.com" -m

    # Loop over generated .com files (e.g., base-1.com, base-2.com)
    for com_file in ${base}-*.com; do
        [ -e "$com_file" ] || continue

        # Replace the existing charge/multiplicity line with user input
        sed -i -E "s/^[[:space:]]*[-+]?[0-9]+[[:space:]]+[-+]?[0-9]+[[:space:]]*\$/${CHARGE} ${MULTIPLICITY}/" "$com_file"

    done
done

echo "All .com files updated with charge=$CHARGE and multiplicity=$MULTIPLICITY."

