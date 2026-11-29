"""
This file contains useful global constants that are used throughout the project.
"""

from math import pi

ATOMS_PER_NUC_CORE = (
    19  # Atoms in each nucleosome core.  Not counting any DNA or patches
)
N_FIXED_DNA_PER_SIDE = 5  # Fixed DNA atoms (type 2) per side (in or out)
N_PATCHES_PER_SIDE = 9  # Number of patches per side (in or out)
CORE_ATOM_TYPE = 23  # Atom type of nucleosome core centre bead
TYPE_2_ATOM_NUC = 7  # Possibly spurious DNA type atom in nucleosome core list in the given initial conditions generator
TIMESTEP_LINE_START = "ITEM: TIMESTEP"  # Identifier for the line in the dump file marking the start of a frame
LJ_TO_M = 2.5e-9  # From the meetings with Chris 1LJ unit of distance is 2.5 nm
FF_INTERACTION_RANGE = 3.32  # 3.32 sigma, value used by Matthew
FF_ANGLE_THRESHOLD = (
    pi / 4
)  # FIXME: Add the real thershold. Ask Chris for the actual value.

WRAPPING_THRESHOLD = 0.7  # sigma
