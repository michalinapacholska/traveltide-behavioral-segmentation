-- Corrected, reproducible SQL analysis using an authorized prejoined session CSV.
-- SQLite 3.35+ with math functions. Loaded by analysis/run_analysis.py.
-- The 2025 project was originally built using PostgreSQL (see archive).
CREATE TEMP TABLE eligible AS
WITH cohort AS (
    SELECT user_id
    FROM sessions
    WHERE session_start > '2023-01-04 00:00:00'
      AND session_end IS NOT NULL
    GROUP BY user_id
    HAVING COUNT(*) >= 8
)
SELECT s.*
FROM sessions s
JOIN cohort c USING (user_id)
WHERE s.session_start > '2023-01-04 00:00:00'
  AND s.session_end IS NOT NULL;

CREATE TEMP TABLE user_features AS
WITH cancellations AS (
    SELECT DISTINCT trip_id FROM eligible
    WHERE cancellation = 1 AND trip_id IS NOT NULL
),
-- Keep cancellation behavior BEFORE filtering out cancelled trips.
all_behavior AS (
    SELECT user_id, COUNT(*) AS sessions_cnt,
           AVG(cancellation * 1.0) AS cancel_rate,
           MAX(has_children) AS has_children
    FROM eligible GROUP BY user_id
),
active AS (
    SELECT e.* FROM eligible e
    WHERE e.cancellation = 0 AND
          NOT EXISTS (SELECT 1 FROM cancellations c WHERE c.trip_id = e.trip_id)
),
enriched AS (
    SELECT *,
        CASE WHEN flight_booked = 1
              AND home_airport_lat IS NOT NULL AND home_airport_lon IS NOT NULL
              AND destination_airport_lat IS NOT NULL AND destination_airport_lon IS NOT NULL
              AND ABS(home_airport_lat) <= 90 AND ABS(destination_airport_lat) <= 90
              AND ABS(home_airport_lon) <= 180 AND ABS(destination_airport_lon) <= 180
        THEN 2.0 * 6371.0 * ASIN(SQRT(MIN(1.0,
             POWER(SIN((destination_airport_lat - home_airport_lat)*PI()/360.0),2)
             + COS(home_airport_lat*PI()/180.0)*COS(destination_airport_lat*PI()/180.0)
             * POWER(SIN((destination_airport_lon-home_airport_lon)*PI()/360.0),2))))
        END AS distance_km,
        CASE WHEN flight_booked = 1 AND DATE(departure_time) >= DATE(session_start)
             THEN julianday(DATE(departure_time))-julianday(DATE(session_start)) END AS lead_days,
        CASE WHEN hotel_booked = 1 AND nights > 0 THEN nights
             WHEN hotel_booked = 1 AND julianday(check_out_time) > julianday(check_in_time)
             THEN CEIL(julianday(check_out_time)-julianday(check_in_time)) END AS valid_nights
    FROM active
),
per_user AS (
    SELECT user_id,
        AVG(flight_discount * 1.0) AS pct_flight_discount,
        AVG(hotel_discount * 1.0) AS pct_hotel_discount,
        SUM(CASE WHEN distance_km IS NOT NULL AND base_fare_usd >= 0
            THEN CASE WHEN flight_discount = 1 AND flight_discount_amount BETWEEN 0 AND 1
                      THEN flight_discount_amount * base_fare_usd
                      WHEN flight_discount = 0 THEN 0 END END)
        / NULLIF(SUM(CASE WHEN base_fare_usd >= 0 AND
            (flight_discount = 0 OR flight_discount_amount BETWEEN 0 AND 1)
            THEN distance_km END), 0) AS ads_per_km,
        AVG(CASE WHEN flight_booked = 1 AND checked_bags >= 0 THEN checked_bags END) AS avg_checked_bags,
        AVG(CASE WHEN flight_booked = 1 AND seats > 0 THEN seats END) AS avg_seats,
        AVG(CASE WHEN distance_km IS NOT NULL THEN (distance_km >= 3000)*1.0 END) AS long_haul_share,
        AVG(lead_days) AS avg_lead_days,
        COUNT(DISTINCT CASE WHEN flight_booked = 1 THEN trip_id END) AS flights_cnt,
        AVG(valid_nights) AS avg_nights,
        COUNT(DISTINCT CASE WHEN hotel_booked = 1 THEN trip_id END) AS hotels_cnt,
        AVG(1.0 * flight_booked * hotel_booked) AS bundle_rate
    FROM enriched GROUP BY user_id
)
SELECT a.user_id, a.sessions_cnt, a.cancel_rate, a.has_children,
       p.pct_flight_discount, p.pct_hotel_discount, p.ads_per_km, p.avg_checked_bags,
       p.avg_seats, p.long_haul_share, p.avg_lead_days,
       COALESCE(p.flights_cnt,0) AS flights_cnt, p.avg_nights,
       COALESCE(p.hotels_cnt,0) AS hotels_cnt, p.bundle_rate
FROM all_behavior a LEFT JOIN per_user p USING (user_id);

-- Min-max scale with decimal division; constant/missing drivers are unavailable.
CREATE TEMP VIEW scaled AS
SELECT user_features.*,
       1.0 * (pct_flight_discount - MIN(pct_flight_discount) OVER ()) / NULLIF(MAX(pct_flight_discount) OVER () - MIN(pct_flight_discount) OVER (),0) AS s_pct_flight_discount,
       1.0 * (pct_hotel_discount - MIN(pct_hotel_discount) OVER ()) / NULLIF(MAX(pct_hotel_discount) OVER () - MIN(pct_hotel_discount) OVER (),0) AS s_pct_hotel_discount,
       1.0 * (ads_per_km - MIN(ads_per_km) OVER ()) / NULLIF(MAX(ads_per_km) OVER () - MIN(ads_per_km) OVER (),0) AS s_ads_per_km,
       1.0 * (avg_checked_bags - MIN(avg_checked_bags) OVER ()) / NULLIF(MAX(avg_checked_bags) OVER () - MIN(avg_checked_bags) OVER (),0) AS s_avg_checked_bags,
       1.0 * (avg_seats - MIN(avg_seats) OVER ()) / NULLIF(MAX(avg_seats) OVER () - MIN(avg_seats) OVER (),0) AS s_avg_seats,
       1.0 * (long_haul_share - MIN(long_haul_share) OVER ()) / NULLIF(MAX(long_haul_share) OVER () - MIN(long_haul_share) OVER (),0) AS s_long_haul_share,
       1.0 * (cancel_rate - MIN(cancel_rate) OVER ()) / NULLIF(MAX(cancel_rate) OVER () - MIN(cancel_rate) OVER (),0) AS s_cancel_rate,
       1.0 * (avg_lead_days - MIN(avg_lead_days) OVER ()) / NULLIF(MAX(avg_lead_days) OVER () - MIN(avg_lead_days) OVER (),0) AS s_avg_lead_days,
       1.0 * (flights_cnt - MIN(flights_cnt) OVER ()) / NULLIF(MAX(flights_cnt) OVER () - MIN(flights_cnt) OVER (),0) AS s_flights_cnt,
       1.0 * (avg_nights - MIN(avg_nights) OVER ()) / NULLIF(MAX(avg_nights) OVER () - MIN(avg_nights) OVER (),0) AS s_avg_nights,
       1.0 * (hotels_cnt - MIN(hotels_cnt) OVER ()) / NULLIF(MAX(hotels_cnt) OVER () - MIN(hotels_cnt) OVER (),0) AS s_hotels_cnt,
       1.0 * (bundle_rate - MIN(bundle_rate) OVER ()) / NULLIF(MAX(bundle_rate) OVER () - MIN(bundle_rate) OVER (),0) AS s_bundle_rate
FROM user_features;

-- Equal-weight means of available drivers.
CREATE TEMP VIEW indices AS
SELECT user_id,
       (COALESCE(s_pct_flight_discount,0) + COALESCE(s_pct_hotel_discount,0) + COALESCE(s_ads_per_km,0)) / NULLIF((s_pct_flight_discount IS NOT NULL) + (s_pct_hotel_discount IS NOT NULL) + (s_ads_per_km IS NOT NULL),0) AS exclusive_discount,
       (COALESCE(s_avg_checked_bags,0) + COALESCE(s_avg_seats,0) + COALESCE(s_long_haul_share,0)) / NULLIF((s_avg_checked_bags IS NOT NULL) + (s_avg_seats IS NOT NULL) + (s_long_haul_share IS NOT NULL),0) AS free_checked_bag,
       (COALESCE(s_cancel_rate,0) + COALESCE(s_avg_lead_days,0) + COALESCE(s_flights_cnt,0)) / NULLIF((s_cancel_rate IS NOT NULL) + (s_avg_lead_days IS NOT NULL) + (s_flights_cnt IS NOT NULL),0) AS no_cancellation_fees,
       (COALESCE(s_avg_nights,0) + COALESCE(s_hotels_cnt,0) + COALESCE(has_children,0)) / NULLIF((s_avg_nights IS NOT NULL) + (s_hotels_cnt IS NOT NULL) + (has_children IS NOT NULL),0) AS free_hotel_meal,
       (COALESCE(s_bundle_rate,0) + COALESCE(s_hotels_cnt,0) + COALESCE(s_avg_nights,0)) / NULLIF((s_bundle_rate IS NOT NULL) + (s_hotels_cnt IS NOT NULL) + (s_avg_nights IS NOT NULL),0) AS free_night_with_flight
FROM scaled;

-- Rank within each perk, not across incomparable raw scores.
-- Missing scores never receive an assignment. Alphabetic tie-break is deterministic.
CREATE TEMP TABLE assignments AS
WITH ranks AS (
SELECT user_id,
       exclusive_discount, RANK() OVER (ORDER BY exclusive_discount DESC NULLS LAST) AS r_exclusive_discount,
       free_checked_bag, RANK() OVER (ORDER BY free_checked_bag DESC NULLS LAST) AS r_free_checked_bag,
       no_cancellation_fees, RANK() OVER (ORDER BY no_cancellation_fees DESC NULLS LAST) AS r_no_cancellation_fees,
       free_hotel_meal, RANK() OVER (ORDER BY free_hotel_meal DESC NULLS LAST) AS r_free_hotel_meal,
       free_night_with_flight, RANK() OVER (ORDER BY free_night_with_flight DESC NULLS LAST) AS r_free_night_with_flight
FROM indices
), candidates AS (
SELECT user_id, 'exclusive_discount' AS perk_assigned, r_exclusive_discount AS best_rank FROM ranks WHERE exclusive_discount IS NOT NULL
UNION ALL
SELECT user_id, 'free_checked_bag' AS perk_assigned, r_free_checked_bag AS best_rank FROM ranks WHERE free_checked_bag IS NOT NULL
UNION ALL
SELECT user_id, 'no_cancellation_fees' AS perk_assigned, r_no_cancellation_fees AS best_rank FROM ranks WHERE no_cancellation_fees IS NOT NULL
UNION ALL
SELECT user_id, 'free_hotel_meal' AS perk_assigned, r_free_hotel_meal AS best_rank FROM ranks WHERE free_hotel_meal IS NOT NULL
UNION ALL
SELECT user_id, 'free_night_with_flight' AS perk_assigned, r_free_night_with_flight AS best_rank FROM ranks WHERE free_night_with_flight IS NOT NULL
), ordered AS (
 SELECT *, ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY best_rank, perk_assigned) AS rn
 FROM candidates
)
SELECT user_id, perk_assigned, best_rank FROM ordered WHERE rn = 1;
