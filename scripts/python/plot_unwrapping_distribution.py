"""
Quick look at the distribution of unwrapped DNA beads per nucleosome side, P(n).

Reads _unwrapped.dat files (one row per frame: timestep, in_0 ... in_{N-1}, out_0 ... out_{N-1}),
drops the first part of each run as equilibration, pools all nucleosomes and frames, and plots
P(n) and -ln P(n) for the in and out sides. Several files are drawn on the same axes.

Usage:
    python plot_unwrapping_distribution.py FILE [FILE ...] [--skip 0.2] [--out PATH] [--show]
    python plot_unwrapping_distribution.py data_files/sweep05/*_unwrapped.dat --show
"""

import argparse
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np

from mphys.constants import N_PATCHES_PER_SIDE
from mphys.funcs import read_table
from mphys.plotting import default_out, savefig, use_style


def load_counts(path: Path, skip: float) -> tuple[np.ndarray, np.ndarray]:
    """Return the in and out counts after equilibration, each as a flat array"""
    names, data = read_table(path)
    in_cols = [i for i, n in enumerate(names) if n.startswith("in_")]
    out_cols = [i for i, n in enumerate(names) if n.startswith("out_")]

    first = int(skip * len(data))
    data = data[first:]
    return data[:, in_cols].astype(int).ravel(), data[:, out_cols].astype(int).ravel()


def distribution(counts: np.ndarray) -> np.ndarray:
    """P(n) for n = 0 ... N_PATCHES_PER_SIDE"""
    hist = np.bincount(counts, minlength=N_PATCHES_PER_SIDE + 1)
    return hist / hist.sum()


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("files", nargs="+", type=Path, help="_unwrapped.dat files")
    parser.add_argument(
        "--skip",
        type=float,
        default=0.2,
        help="Fraction of frames at the start of each run to drop (default 0.2)",
    )
    parser.add_argument("--out", type=Path, default=None, help="Where to save the plot")
    parser.add_argument(
        "--show", action="store_true", help="Display the plot instead of saving it"
    )
    args = parser.parse_args()

    use_style()
    n = np.arange(N_PATCHES_PER_SIDE + 1)
    fig, (ax_p, ax_f) = plt.subplots(1, 2, figsize=(10, 4))

    # Every line gets the next colour in the style's cycle (C0 = blue, C1 = red, ...),
    # so with one file the in side is blue and the out side is red
    line = 0
    for path in args.files:
        counts_in, counts_out = load_counts(path, args.skip)
        for counts, side in ((counts_in, "in"), (counts_out, "out")):
            colour = f"C{line}"
            line += 1
            p = distribution(counts)
            label = f"{path.stem.removesuffix('_unwrapped')} ({side})"
            ax_p.plot(n, p, marker="o", color=colour, label=label)
            # -ln P is undefined where P = 0, so those points are left out
            with np.errstate(divide="ignore"):
                ax_f.plot(n, -np.log(p), marker="o", color=colour, label=label)

    ax_p.set_xlabel("Unwrapped beads per side, $n$")
    ax_p.set_ylabel("$P(n)$")
    ax_p.set_yscale("log")
    ax_p.legend(
        fontsize="x-small", loc="upper right"
    )  # P falls with n, so top right is empty

    ax_f.set_xlabel("Unwrapped beads per side, $n$")
    ax_f.set_ylabel(r"$-\ln P(n)$  ($k_BT$)")
    ax_f.legend(
        fontsize="x-small", loc="upper left"
    )  # -ln P rises with n, so top left is empty

    for ax in (ax_p, ax_f):
        ax.set_xticks(n)
    fig.tight_layout()

    if args.show:
        plt.show()
        return
    out = args.out or default_out(args.files[0], "unwrap_dist")
    savefig(fig, out)
    print(f"Saved {out}")


if __name__ == "__main__":
    main()
