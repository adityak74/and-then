"""Numbers that the letter recipes share. Change one here and every letter follows."""
from types import SimpleNamespace


class Style(SimpleNamespace):
    def but(self, **k):
        d = dict(self.__dict__)
        d.update(k)
        return Style(**d)


REGULAR = Style(
    name='Regular', bold=False, italic=False, slant=0,
    s=82,      # lowercase stem
    c=90,      # capital stem
    t=51,      # lowercase thin stroke (top and foot of a bowl)
    ct=57,     # capital thin stroke
    j=37,      # where an arch or bowl leaves its stem
    x=492, asc=742, cap=672, desc=-226, ov=10,
    fl=4,      # flare at a plain foot
    flag=32,   # how far a stroke comes in from the left at its head
    toe=42,    # how far the last stroke goes out to the right at its foot
    tt=33,     # thickness of that toe
    ft=33,     # thickness of a capital's flag
    w=10,      # extra width per counter
    pen=20,    # slope of the cut on lowercase heads
    tilt=13,   # lean of the counters: the pen's angle
    sb=79, SB=88,  # white beside a straight stem, lowercase and capital
    space=238,
)

BOLD = REGULAR.but(
    name='Bold', bold=True,
    s=134, c=146, t=70, ct=80, j=50, fl=4, flag=30, toe=40, tt=46, ft=48, w=0, tilt=15,
    sb=55, SB=66, space=240,
)

ITALIC = REGULAR.but(
    name='Italic', italic=True, slant=8.5, s=79, c=88, t=48, ct=55, j=32, flag=26, toe=34,
    sb=67, SB=81, space=232,
)

BOLD_ITALIC = ITALIC.but(
    name='Bold Italic', bold=True, s=126, c=138, t=66, ct=76, j=43, flag=26, toe=32, tt=50, ft=46, w=2, tilt=14,
    sb=47, SB=62, space=228,
)
