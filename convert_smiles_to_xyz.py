#!/usr/bin/env python3
"""Convert SMILES from an Excel spreadsheet into RDKit-generated XYZ files."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

import pandas as pd
from rdkit import Chem
from rdkit.Chem import AllChem


SMILES_COLUMN_CANDIDATES = ("smiles", "smile", "canonical_smiles", "structure")
NAME_COLUMN_CANDIDATES = ("id", "name", "compound", "compound_id", "identifier")


def pick_column(columns: list[str], requested: str | None, candidates: tuple[str, ...], label: str) -> str:
    """Pick a user-requested column, or infer one from common column names."""
    if requested:
        if requested not in columns:
            raise ValueError(f"{label} column '{requested}' was not found. Available columns: {columns}")
        return requested

    normalized = {str(column).strip().lower(): column for column in columns}
    for candidate in candidates:
        if candidate in normalized:
            return normalized[candidate]

    raise ValueError(
        f"Could not infer the {label} column. Use --{label}-col. Available columns: {columns}"
    )


def safe_filename(value: object, fallback: str) -> str:
    """Convert a spreadsheet value into a conservative filesystem-safe stem."""
    text = "" if pd.isna(value) else str(value).strip()
    if not text:
        text = fallback
    text = re.sub(r"[^\w.-]+", "_", text)
    text = text.strip("._")
    return text or fallback


def unique_xyz_path(output_dir: Path, stem: str, used_stems: set[str], overwrite: bool) -> Path:
    """Return a unique .xyz path unless overwrite mode is requested."""
    if overwrite:
        used_stems.add(stem)
        return output_dir / f"{stem}.xyz"

    candidate = stem
    suffix = 2
    while candidate in used_stems or (output_dir / f"{candidate}.xyz").exists():
        candidate = f"{stem}_{suffix}"
        suffix += 1
    used_stems.add(candidate)
    return output_dir / f"{candidate}.xyz"


def embed_molecule(smiles: str, max_attempts: int, seed: int) -> Chem.Mol:
    """Build a hydrogenated 3D RDKit molecule from a SMILES string."""
    mol = Chem.MolFromSmiles(smiles)
    if mol is None:
        raise ValueError("RDKit could not parse the SMILES")

    mol = Chem.AddHs(mol)

    status = AllChem.EmbedMolecule(
        mol,
        maxAttempts=max_attempts,
        randomSeed=seed,
        useExpTorsionAnglePrefs=True,
        useBasicKnowledge=True,
        useMacrocycleTorsions=True,
        useMacrocycle14config=True,
        ETversion=2,
    )
    if status != 0:
        raise ValueError("RDKit 3D embedding failed")

    if AllChem.MMFFHasAllMoleculeParams(mol):
        AllChem.MMFFOptimizeMolecule(mol, mmffVariant="MMFF94s", maxIters=500)
    else:
        AllChem.UFFOptimizeMolecule(mol, maxIters=500)

    return mol


def convert(args: argparse.Namespace) -> int:
    input_path = Path(args.input)
    output_dir = Path(args.output_dir) if args.output_dir else input_path.parent
    output_dir.mkdir(parents=True, exist_ok=True)
    output_label = str(output_dir) if str(output_dir) else "."

    sheet = int(args.sheet) if isinstance(args.sheet, str) and args.sheet.isdigit() else args.sheet
    df = pd.read_excel(input_path, sheet_name=sheet)
    if df.empty:
        raise ValueError(f"No rows found in {input_path}")

    columns = [str(column) for column in df.columns]
    df.columns = columns
    smiles_col = pick_column(columns, args.smiles_col, SMILES_COLUMN_CANDIDATES, "smiles")
    name_col = pick_column(columns, args.name_col, NAME_COLUMN_CANDIDATES, "name")

    used_stems: set[str] = set()
    failures: list[str] = []
    written = 0

    for row_number, row in df.iterrows():
        smiles_value = row.get(smiles_col)
        if pd.isna(smiles_value) or not str(smiles_value).strip():
            failures.append(f"row {row_number + 2}: blank SMILES")
            continue

        smiles = str(smiles_value).strip()
        stem = safe_filename(row.get(name_col), fallback=f"row_{row_number + 2}")
        xyz_path = unique_xyz_path(output_dir, stem, used_stems, args.overwrite)

        try:
            mol = embed_molecule(smiles, max_attempts=args.max_attempts, seed=args.seed)
            xyz_path.write_text(Chem.MolToXYZBlock(mol), encoding="utf-8")
            written += 1
        except Exception as exc:
            failures.append(f"row {row_number + 2} ({stem}): {exc}")

    if failures:
        log_path = output_dir / "conversion_failures.txt"
        log_path.write_text("\n".join(failures) + "\n", encoding="utf-8")
        print(f"Wrote {written} XYZ file(s) to {output_label}")
        print(f"{len(failures)} row(s) failed; details written to {log_path}", file=sys.stderr)
        return 1

    log_path = output_dir / "conversion_failures.txt"
    if log_path.exists():
        log_path.unlink()

    print(f"Wrote {written} XYZ file(s) to {output_label}")
    return 0


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Convert SMILES rows from an Excel workbook to named RDKit XYZ files."
    )
    parser.add_argument("-i", "--input", default="smiles.xlsx", help="Input .xlsx file")
    parser.add_argument(
        "-o",
        "--output-dir",
        help="Directory for .xyz output files. Defaults to the input workbook's folder.",
    )
    parser.add_argument("--sheet", default=0, help="Sheet name or zero-based index to read")
    parser.add_argument("--smiles-col", help="Column containing SMILES strings")
    parser.add_argument("--name-col", help="Column used for output filenames")
    parser.add_argument("--max-attempts", type=int, default=1000, help="RDKit embedding attempts per molecule")
    parser.add_argument("--seed", type=int, default=61453, help="Random seed for reproducible 3D coordinates")
    parser.add_argument("--overwrite", action="store_true", help="Overwrite existing .xyz files")
    return parser.parse_args()


if __name__ == "__main__":
    try:
        raise SystemExit(convert(parse_args()))
    except Exception as error:
        print(f"Error: {error}", file=sys.stderr)
        raise SystemExit(1)
