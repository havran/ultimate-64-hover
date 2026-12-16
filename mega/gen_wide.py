"""Write mega/wide.inc and mega/wide_hi.inc: the tables of mega/wide.asm."""
import gen_shires
import ref_wide


def main():
    gen_shires.main(ref_wide, "wide", cpat_high=True)


if __name__ == "__main__":
    main()
