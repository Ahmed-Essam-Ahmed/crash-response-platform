import os
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(__file__))

import make_drivers as md  # noqa: E402

BLOOD = {"O+", "A+", "B+", "AB+", "O-", "A-", "B-", "AB-"}


def test_fifty_unique_drivers():
    d = md.make_drivers()
    assert len(d) == 50
    assert [x["code"] for x in d] == [f"drv-{i:03d}" for i in range(1, 51)]


def test_fields_plausible():
    for x in md.make_drivers():
        assert 18 <= x["age"] <= 75
        assert x["gender"] in {"male", "female"}
        first = x["full_name"].split()[0]
        assert first in (md.MALE_FIRST if x["gender"] == "male" else md.FEMALE_FIRST)
        assert x["blood_type"] in BLOOD


def test_o_positive_most_common():
    counts = Counter(x["blood_type"] for x in md.make_drivers())
    assert counts.most_common(1)[0][0] == "O+"


def test_contacts_point_to_team_phone():
    for x in md.make_drivers():
        assert 1 <= len(x["contacts"]) <= 3
        assert sum(1 for c in x["contacts"] if c["is_primary"]) == 1
        assert all(c["phone"] == "{TEAM_PHONE}" for c in x["contacts"])
        assert all(c["full_name"] and c["relation"] for c in x["contacts"])


def test_conditions_have_matching_medications():
    for x in md.make_drivers():
        if "Type 2 diabetes" in x["conditions"]:
            assert "Metformin" in x["medications"]


def test_deterministic():
    assert md.make_drivers(seed=2026) == md.make_drivers(seed=2026)
