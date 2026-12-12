"""50 fictional but believable Egyptian drivers for SafeDrive demo mode.

    python tools/demo_data/make_drivers.py
writes hospital-website/backend/app/data/demo_drivers.json. Every contact's
phone is the placeholder {TEAM_PHONE}; the backend swaps in the team number
from the DEMO_CONTACT_PHONE environment variable, so no real number is in git.
"""

import json
import random
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / "hospital-website" / "backend" / "app" / "demo_data" / "demo_drivers.json"

MALE_FIRST = ["Ahmed", "Mohamed", "Mahmoud", "Omar", "Youssef", "Mostafa", "Karim", "Hassan", "Ali", "Amr",
              "Khaled", "Tarek", "Sherif", "Hesham", "Islam", "Walid", "Ibrahim", "Mina", "Bishoy", "Ziad",
              "Hazem", "Adham", "Seif", "Ayman", "Essam"]
FEMALE_FIRST = ["Mariam", "Nour", "Salma", "Fatma", "Aya", "Yasmin", "Habiba", "Mona", "Rania", "Dina",
                "Hoda", "Heba", "Sara", "Nada", "Reem", "Mai", "Marina", "Laila", "Farida", "Amira",
                "Shaimaa", "Esraa", "Doaa", "Hana", "Malak"]
FAMILY = ["Hassan", "Abdelrahman", "Mostafa", "Ibrahim", "El-Sayed", "Fawzy", "Adel", "Samir", "Farouk",
          "Mansour", "Shawky", "Gamal", "Nabil", "Ramadan", "Soliman", "Zaki", "Fahmy", "Ezzat", "Hamdy",
          "Saad", "Lotfy", "Rizk", "Tawfik", "Wahba", "Girgis", "Habib", "Khalil", "Nasser", "Kamal", "Youssef"]

# Rough Egyptian distribution, O+ most common.
BLOOD = [("O+", 34), ("A+", 28), ("B+", 20), ("AB+", 8), ("O-", 4), ("A-", 3), ("B-", 2), ("AB-", 1)]

CONDITIONS = [
    ("Type 2 diabetes", "Metformin 500 mg twice daily"),
    ("Hypertension", "Amlodipine 5 mg daily"),
    ("Asthma", "Salbutamol inhaler as needed"),
    ("Hepatitis C (treated)", ""),
    ("Epilepsy", "Levetiracetam 500 mg twice daily"),
    ("Coronary artery disease", "Aspirin 75 mg daily; Atorvastatin 20 mg"),
    ("Hypothyroidism", "Levothyroxine 50 mcg daily"),
    ("Anemia", "Iron supplement daily"),
]
ALLERGIES = ["None known", "None known", "None known", "Penicillin", "Sulfa drugs", "Aspirin", "Latex", "Peanuts"]


def _contacts(rnd: random.Random, age: int, gender: str, family: str) -> list[dict]:
    pool = []
    if age < 35:
        pool += [("Mother", rnd.choice(FEMALE_FIRST)), ("Father", rnd.choice(MALE_FIRST))]
    if age >= 25:
        pool += [("Wife" if gender == "male" else "Husband", rnd.choice(FEMALE_FIRST if gender == "male" else MALE_FIRST))]
    if age >= 45:
        pool += [("Son", rnd.choice(MALE_FIRST)), ("Daughter", rnd.choice(FEMALE_FIRST))]
    pool += [("Brother", rnd.choice(MALE_FIRST)), ("Sister", rnd.choice(FEMALE_FIRST)), ("Friend", rnd.choice(MALE_FIRST + FEMALE_FIRST))]
    rnd.shuffle(pool)
    picked = pool[: rnd.randint(1, 3)]
    out = []
    for i, (relation, first) in enumerate(picked):
        last = family if relation in {"Father", "Brother", "Sister", "Son", "Daughter"} else rnd.choice(FAMILY)
        out.append({"full_name": f"{first} {last}", "relation": relation, "phone": "{TEAM_PHONE}", "is_primary": i == 0})
    return out


def make_drivers(n: int = 50, seed: int = 2026) -> list[dict]:
    rnd = random.Random(seed)
    # Fixed quota per blood type (scaled to n), shuffled: keeps the mix realistic at any n.
    blood_pop = [b for b, w in BLOOD for _ in range(max(1, round(w * n / 100)))]
    while len(blood_pop) < n:
        blood_pop.append("O+")
    blood_pop = blood_pop[:n]
    rnd.shuffle(blood_pop)
    drivers = []
    for i in range(1, n + 1):
        gender = rnd.choice(["male", "male", "female"])
        first = rnd.choice(MALE_FIRST if gender == "male" else FEMALE_FIRST)
        family = rnd.choice(FAMILY)
        age = max(18, min(75, int(rnd.gauss(38, 13))))
        conds = rnd.sample(CONDITIONS, k=rnd.choice([0, 0, 0, 1, 1, 2])) if age > 25 else rnd.sample(CONDITIONS[2:4], k=rnd.choice([0, 0, 1]))
        drivers.append({
            "code": f"drv-{i:03d}",
            "full_name": f"{first} {family}",
            "age": age,
            "gender": gender,
            "blood_type": blood_pop[i - 1],
            "conditions": ", ".join(c for c, _ in conds),
            "medications": "; ".join(m for _, m in conds if m),
            "allergies": rnd.choice(ALLERGIES),
            "contacts": _contacts(rnd, age, gender, family),
        })
    return drivers


if __name__ == "__main__":
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(make_drivers(), ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"50 drivers -> {out}")
