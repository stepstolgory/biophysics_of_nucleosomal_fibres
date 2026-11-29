# This file has the code for detecting and quantifying unwrapping


import argparse
from pathlib import Path

import numpy as np

from mphys.constants import FF_ANGLE_THRESHOLD, FF_INTERACTION_RANGE, WRAPPING_THRESHOLD
from mphys.data_loader import load_dump_timestep
from mphys.funcs import partner_gaps, store_data_to_csv
from mphys.nucleosome import Nucleosome, reconstruct_nucleosomes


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

    d_in = in_patch_positions - in_dna_positions
    dist2_in = (d_in * d_in).sum(axis=3)
    d_out = out_patch_positions - out_dna_positions
    dist2_out = (d_out * d_out).sum(axis=3)

    print([d for d in dist2_in[0, -1] if d > r2_cut])
    print([d for d in dist2_out[0, -1] if d > r2_cut])


def main():
    times = []
    frames = []
    in_patch_list = []
    out_patch_list = []
    in_dna_list = []
    out_dna_list = []

    for chunk_params, chunk_data in load_dump_timestep("dump.nucleosomes", skip=2999):
        nucs: list[Nucleosome] = reconstruct_nucleosomes(chunk_data)
        frames.append(nucs)
        times.append(chunk_params["timestep"])
        # Atom IDs start at 1 and the data is sorted by ID, so row = ID - 1
        in_patch_list.append(chunk_data[[nuc.patches_in - 1 for nuc in nucs]])
        out_patch_list.append(chunk_data[[nuc.patches_out - 1 for nuc in nucs]])
        in_dna_list.append(chunk_data[[nuc.dna_in - 1 for nuc in nucs]])
        out_dna_list.append(chunk_data[[nuc.dna_out - 1 for nuc in nucs]])
        break

    find_unwrappings(
        times,
        in_patch_list,
        out_patch_list,
        in_dna_list,
        out_dna_list,
        frames,
    )


if __name__ == "__main__":
    main()
