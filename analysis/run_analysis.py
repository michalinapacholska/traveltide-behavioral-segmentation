"""Reproduce the audited segmentation using a locally held, authorized CSV.
Only aggregate results are written. No row-level data is distributed."""
from pathlib import Path
import argparse
import json
import sqlite3

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
FIELDS = """session_id user_id trip_id session_start session_end cancellation
flight_discount flight_discount_amount hotel_discount flight_booked hotel_booked
has_children home_airport_lat home_airport_lon destination_airport_lat
destination_airport_lon seats checked_bags departure_time base_fare_usd
nights check_in_time check_out_time""".split()
METRICS = {
    "pct_flight_discount": "Flight discount flag share",
    "pct_hotel_discount": "Hotel discount flag share",
    "ads_per_km": "Flight savings per km",
    "avg_checked_bags": "Checked bags",
    "avg_seats": "Party size proxy",
    "long_haul_share": "Long-haul share",
    "cancel_rate": "Cancellation event share",
    "avg_lead_days": "Booking lead time (days)",
    "flights_cnt": "Flight bookings",
    "avg_nights": "Hotel nights",
    "hotels_cnt": "Hotel bookings",
    "bundle_rate": "Bundle share",
    "has_children": "Has children share",
}
BOOL = ["cancellation","flight_discount","hotel_discount","flight_booked","hotel_booked","has_children"]
DATES = ["session_start","session_end","departure_time","check_in_time","check_out_time"]

def load(source):
    d = pd.read_csv(source, usecols=FIELDS, dtype={"session_id":"string","user_id":"string","trip_id":"string"})
    assert d.session_id.notna().all() and d.session_id.is_unique, "Expected unique, non-null sessions"
    assert d.user_id.notna().all(), "Missing user identifier"
    for col in BOOL:
        raw = d[col].astype("string").str.strip().str.lower()
        d[col] = raw.map({"true":1,"false":0,"1":1,"0":0,"1.0":1,"0.0":0}).astype("Int64")
        assert (raw.isna() | d[col].notna()).all(), f"Unexpected boolean in {col}"
    assert d[["cancellation","flight_booked","hotel_booked","flight_discount","hotel_discount"]].notna().all().all(), "Missing behavioral flag"
    for col in DATES:
        d[col] = pd.to_datetime(d[col], format="mixed", errors="coerce").dt.strftime("%Y-%m-%d %H:%M:%S")
    for col in set(FIELDS)-set(BOOL)-set(DATES)-{"session_id","user_id","trip_id"}:
        d[col] = pd.to_numeric(d[col], errors="coerce")
    return d

def run(source, out):
    out.mkdir(parents=True, exist_ok=True)
    d = load(source)
    with sqlite3.connect(":memory:") as conn:
        d.to_sql("sessions", conn, index=False)
        conn.execute("CREATE INDEX sessions_user_idx ON sessions(user_id)")
        conn.executescript((ROOT/"sql/01_segmentation.sql").read_text())
        result = pd.read_sql_query("SELECT f.*, a.perk_assigned, a.best_rank FROM user_features f LEFT JOIN assignments a USING(user_id)", conn)
        n_sessions, n_users, events = conn.execute("SELECT COUNT(*), COUNT(DISTINCT user_id), SUM(cancellation) FROM eligible").fetchone()
        n_assign, unique_assign = conn.execute("SELECT COUNT(*), COUNT(DISTINCT user_id) FROM assignments").fetchone()
    assert n_users > 0 and n_assign == unique_assign == n_users == len(result), "Exactly one assignment per eligible user required"
    assert result.perk_assigned.notna().all()
    assert result.sessions_cnt.ge(8).all() and result.cancel_rate.between(0,1).all()
    assert result.best_rank.ge(1).all()
    assert set(result.perk_assigned)=={"exclusive_discount","free_checked_bag","no_cancellation_fees","free_hotel_meal","free_night_with_flight"}, "All five segments expected in this project dataset"
    summary = result.groupby("perk_assigned").size().rename("users").reset_index().sort_values("users",ascending=False)
    summary["pct_users"] = 100 * summary.users / n_users
    summary.to_csv(out/"segment_summary.csv",index=False,float_format="%.4f")
    selected = list(METRICS)
    profiles = result.groupby("perk_assigned")[selected].mean().reset_index().merge(summary,on="perk_assigned")
    profiles.to_csv(out/"segment_profiles.csv",index=False,float_format="%.6f")
    means = result[selected].mean()
    lifts = profiles.melt(id_vars=["perk_assigned","users","pct_users"],value_vars=selected,var_name="metric",value_name="segment_mean")
    lifts["overall_mean"] = lifts.metric.map(means)
    lifts["relative_difference"] = (lifts.segment_mean - lifts.overall_mean) / lifts.overall_mean.replace(0,np.nan)
    lifts.to_csv(out/"segment_driver_lifts.csv",index=False,float_format="%.6f")
    validation = {"input_rows":len(d),"eligible_sessions":n_sessions,"eligible_users":n_users,
                  "cancellation_events_before_exclusions":events,"users_with_nonzero_cancellation_rate":int(result.cancel_rate.gt(0).sum()),
                  "assigned_users":n_assign,"unique_assigned_users":unique_assign,"segments":len(summary),
                  "missing_assignments":int(result.perk_assigned.isna().sum()),"duplicate_assignments":n_assign-unique_assign,
                  "metric_nonmissing_user_counts":result[selected].count().to_dict()}
    (out/"validation_summary.json").write_text(json.dumps(validation,indent=2)+"\n")
    print(summary.to_string(index=False))
    print(json.dumps(validation,indent=2))
    return summary, lifts

if __name__ == "__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--input", type=Path, required=True,help="Authorized joined TravelTide session CSV (not included)")
    p.add_argument("--out",type=Path,default=ROOT/"results")
    args=p.parse_args()
    run(args.input,args.out)
