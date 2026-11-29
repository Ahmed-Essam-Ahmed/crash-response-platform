"""SafeDrive — Random Forest experiment (FR-19, report section "ML comparison").

Trains a Random Forest on the data-logger CSVs and compares it against the
rule-based engine on classes 1-4 (safely collectable). Outputs a confusion
matrix and feature importances for the report.

Usage:
  pip install pandas scikit-learn matplotlib
  python tools/train_rf.py <folder-with-logger-csvs>

Each CSV = one labeled recording from the app's data-logger
(timestamp,ax,ay,az,gx,gy,gz,speed,latitude,longitude,label).
"""

import sys
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import classification_report, confusion_matrix
from sklearn.model_selection import train_test_split

WINDOW_S = 2.0   # sliding window length (design §4 preprocessing)
OVERLAP = 0.5    # 50 %


def windows(df: pd.DataFrame):
    """Yield (features, label) per sliding window of one recording."""
    t = (df["timestamp"] - df["timestamp"].iloc[0]) / 1000.0
    step = WINDOW_S * (1 - OVERLAP)
    start = 0.0
    while start + WINDOW_S <= t.iloc[-1]:
        w = df[(t >= start) & (t < start + WINDOW_S)]
        start += step
        if len(w) < 20:
            continue
        mag = np.sqrt(w.ax**2 + w.ay**2 + w.az**2)
        gyro = np.sqrt(w.gx**2 + w.gy**2 + w.gz**2)
        dt = np.diff(w["timestamp"]) / 1000.0
        jerk = np.abs(np.diff(mag)) / np.where(dt > 0, dt, np.nan)
        speed = w["speed"].dropna()
        yield {
            "peak_accel": mag.max(),
            "mean_accel": mag.mean(),
            "std_ax": w.ax.std(), "std_ay": w.ay.std(), "std_az": w.az.std(),
            "jerk_max": np.nanmax(jerk) if len(jerk) else 0.0,
            "gyro_energy": (gyro**2).mean(),
            "gyro_peak": gyro.max(),
            "speed_delta": (speed.iloc[0] - speed.iloc[-1]) if len(speed) > 1 else 0.0,
            "dominant_axis_ratio": max(w.ax.abs().mean(), w.ay.abs().mean(),
                                       w.az.abs().mean()) / max(mag.mean(), 1e-6),
        }, w["label"].iloc[0]


def main(folder: str):
    rows, labels = [], []
    for csv in sorted(Path(folder).glob("*.csv")):
        df = pd.read_csv(csv)
        for feats, label in windows(df):
            rows.append(feats)
            labels.append(label)
    X = pd.DataFrame(rows)
    y = pd.Series(labels)
    print(f"{len(X)} windows, classes: {sorted(y.unique())}")

    Xtr, Xte, ytr, yte = train_test_split(
        X, y, test_size=0.3, stratify=y, random_state=42)
    rf = RandomForestClassifier(n_estimators=200, random_state=42)
    rf.fit(Xtr, ytr)

    pred = rf.predict(Xte)
    print("\n=== Classification report ===")
    print(classification_report(yte, pred))
    print("=== Confusion matrix ===")
    print(pd.DataFrame(confusion_matrix(yte, pred, labels=rf.classes_),
                       index=rf.classes_, columns=rf.classes_))
    print("\n=== Feature importances ===")
    print(pd.Series(rf.feature_importances_, index=X.columns)
          .sort_values(ascending=False).round(3))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python tools/train_rf.py <csv-folder>")
    main(sys.argv[1])
