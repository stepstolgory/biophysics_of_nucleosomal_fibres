# This file has the code for detecting and quantifying unwrapping


import argparse
from pathlib import Path

import numpy as np

from mphys.constants import FF_ANGLE_THRESHOLD, FF_INTERACTION_RANGE, WRAPPING_THRESHOLD
from mphys.data_loader import load_dump_timestep
from mphys.funcs import partner_gaps, store_data_to_csv
from mphys.nucleosome import Nucleosome, reconstruct_nucleosomes
from matplotlib import pyplot as plt


def find_unwrappings(
    times,
    in_patch_list,
    out_patch_list,
    in_dna_list,
    out_dna_list,
    frames,
    r_cut=WRAPPING_THRESHOLD,
    verbose=False,
):

    times = np.array(times)

    # (F, N, A, C) frames, nucleosomes, atoms, columns
    in_patch_list = np.array(in_patch_list)
    out_patch_list = np.array(out_patch_list)

    in_dna_list = np.array(in_dna_list)
    out_dna_list = np.array(out_dna_list)

    frames = np.array(frames)

    in_patch_positions = in_patch_list[:, :, :, 2:5]
    in_dna_positions = in_dna_list[:, :, :, 2:5]
    out_patch_positions = out_patch_list[:, :, :, 2:5]
    out_dna_positions = out_dna_list[:, :, :, 2:5]

    # Frames contain all of the nucleosomes for all timesteps in the dump file. (F, N)
    r2_cut = r_cut**2

    d_in = in_patch_positions - in_dna_positions  # (F, N, DNA, 3)
    dist2_in = (d_in * d_in).sum(axis=3)  # (F, N, DNA)
    d_out = out_patch_positions - out_dna_positions
    dist2_out = (d_out * d_out).sum(axis=3)

    unwrapped_in = np.sum(dist2_in > r2_cut, axis=2)  # (F, N)
    unwrapped_out = np.sum(dist2_out > r2_cut, axis=2)
    for f, nucs in enumerate(frames):
        for n, nuc in enumerate(nucs):
            nuc.unwrapped_in = int(unwrapped_in[f, n])
            nuc.unwrapped_out = int(unwrapped_out[f, n])

    return unwrapped_in, unwrapped_out


def write_outputs(
    prefix: Path,
    times: list,
    unwrapped_in: np.ndarray,
    unwrapped_out: np.ndarray,
    r_cut: float,
    source: str,
) -> None:
    prefix.parent.mkdir(parents=True, exist_ok=True)
    times = np.asarray(times, dtype=int)
    n_nucs = unwrapped_in.shape[1]

    store_data_to_csv(
        np.column_stack((times, unwrapped_in, unwrapped_out)),  # (F, 1 + 2N)
        f"{prefix}_unwrapped.dat",
        ["#", "timestep"]
        + [f"in_{i}" for i in range(n_nucs)]
        + [f"out_{i}" for i in range(n_nucs)],
    )


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("filepath", type=str, help="Path to dump file")
    parser.add_argument(
        "--skip", type=int, default=0, help="Skip this many frames from the dump"
    )
    parser.add_argument(
        "-o",
        "--out",
        type=str,
        default=None,
        help="Output prefix, e.g. data_files/sweep04/E8.0_I0.2_W20.0_r1 Writes <prefix>_unwrapped.dat",
    )
    args = parser.parse_args()

    times = []
    frames = []
    in_patch_list = []
    out_patch_list = []
    in_dna_list = []
    out_dna_list = []

    for chunk_params, chunk_data in load_dump_timestep(args.filepath, skip=args.skip):
        nucs: list[Nucleosome] = reconstruct_nucleosomes(chunk_data)
        frames.append(nucs)
        times.append(chunk_params["timestep"])
        # Atom IDs start at 1 and the data is sorted by ID, so row = ID - 1
        in_patch_list.append(chunk_data[[nuc.patches_in - 1 for nuc in nucs]])
        out_patch_list.append(chunk_data[[nuc.patches_out - 1 for nuc in nucs]])
        in_dna_list.append(chunk_data[[nuc.dna_in - 1 for nuc in nucs]])
        out_dna_list.append(chunk_data[[nuc.dna_out - 1 for nuc in nucs]])

    unwrapped_in, unwrapped_out = find_unwrappings(
        times,
        in_patch_list,
        out_patch_list,
        in_dna_list,
        out_dna_list,
        frames,
    )

    if args.out is not None:
        write_outputs(
            Path(args.out),
            times,
            unwrapped_in,
            unwrapped_out,
            WRAPPING_THRESHOLD,
            args.filepath,
        )
        print(f"Saved {args.out}_unwrapped.dat")


if __name__ == "__main__":
    main()
