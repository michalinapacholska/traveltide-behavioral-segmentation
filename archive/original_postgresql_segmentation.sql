-- Historical 2025 submission SQL, preserved for transparency.
-- NOT the corrected pipeline. See README and archive/notes.md.
WITH
-- 0) Cohort
sessions_2023 AS (
  SELECT *
  FROM public.sessions s
  WHERE s.session_start > '2023-01-04'
    AND s.session_start IS NOT NULL
    AND s.session_end   IS NOT NULL
),
filtered_user AS (
  SELECT s.user_id
  FROM sessions_2023 s
  GROUP BY s.user_id
  HAVING COUNT(*) > 7
),
-- 1) Join base tables
base AS (
  SELECT
    s.session_id, s.user_id, s.trip_id, s.session_start, s.session_end, s.page_clicks,
    s.flight_discount, s.flight_discount_amount, s.hotel_discount, s.hotel_discount_amount,
    s.flight_booked, s.hotel_booked, s.cancellation,
    u.has_children, u.home_city, u.home_airport_lat, u.home_airport_lon,
    f.seats, f.checked_bags, f.departure_time, f.destination_airport_lat, f.destination_airport_lon, f.base_fare_usd,
    h.hotel_name, h.nights, h.check_in_time, h.check_out_time, h.hotel_per_room_usd
  FROM sessions_2023 s
  JOIN filtered_user fu        ON fu.user_id = s.user_id
  LEFT JOIN public.users   u   ON u.user_id  = s.user_id
  LEFT JOIN public.flights f   ON f.trip_id  = s.trip_id
  LEFT JOIN public.hotels  h   ON h.trip_id  = s.trip_id
),
-- 2) Exclude cancelled trips (for spend/savings logic)
cancelled_trips AS ( SELECT DISTINCT trip_id FROM base WHERE cancellation = TRUE ),
clean AS (
  SELECT * FROM base
  WHERE trip_id IS NULL OR trip_id NOT IN (SELECT trip_id FROM cancelled_trips)
),
-- 3) Per-session enrichments
enriched AS (
  SELECT
    c.*,
    /* nights_use: prefer stated nights; else compute from check-in/out; floor at 1 */
    CASE
      WHEN c.nights IS NOT NULL AND c.nights > 0 THEN c.nights
      WHEN c.check_in_time IS NOT NULL AND c.check_out_time IS NOT NULL
        THEN GREATEST(1, CEIL(EXTRACT(EPOCH FROM (c.check_out_time - c.check_in_time))/86400.0))::int
      ELSE c.nights
    END AS nights_use,
    /* haversine distance (km) */
    CASE
      WHEN c.destination_airport_lat IS NOT NULL AND c.destination_airport_lon IS NOT NULL
       AND c.home_airport_lat IS NOT NULL AND c.home_airport_lon IS NOT NULL
      THEN 2.0 * 6371.0 * ASIN(
             SQRT(
               POWER(SIN(((c.destination_airport_lat - c.home_airport_lat)*pi()/180.0)/2.0),2) +
               COS(c.home_airport_lat*pi()/180.0)*COS(c.destination_airport_lat*pi()/180.0)*
               POWER(SIN(((c.destination_airport_lon - c.home_airport_lon)*pi()/180.0)/2.0),2)
             )
           )
      ELSE NULL
    END AS distance_km,
    /* dollars saved (only if flight booked + discount + fare present) */
    CASE
      WHEN c.flight_booked AND c.flight_discount AND c.base_fare_usd IS NOT NULL
      THEN (c.flight_discount_amount::numeric * c.base_fare_usd::numeric)
      ELSE 0::numeric
    END AS flight_dollars_saved,
    /* lead time (days) when booked */
    CASE
      WHEN c.flight_booked AND c.departure_time IS NOT NULL
      THEN (c.departure_time::date - c.session_start::date)
      ELSE NULL
    END AS flight_lead_days
  FROM clean c
),
-- 4) User-level features
f AS (
  SELECT
    e.user_id,
    /* price sensitivity */
    AVG(e.flight_discount::int)::numeric               AS pct_flight_discount,
    AVG(e.hotel_discount::int)::numeric                AS pct_hotel_discount,
    CASE
      WHEN COALESCE(SUM(e.distance_km),0) = 0 THEN 0::numeric
      ELSE SUM(e.flight_dollars_saved)::numeric / NULLIF(SUM(e.distance_km),0)
    END AS ads_per_km,
    /* free checked bag */
    AVG(NULLIF(e.checked_bags,0))::numeric            AS avg_checked_bags,
    AVG(e.seats)::numeric                              AS avg_seats_w,
    AVG(CASE WHEN e.distance_km IS NOT NULL THEN (e.distance_km >= 3000)::int END)::numeric AS long_haul_share,
    /* free cancellation */
    AVG(e.cancellation::int)::numeric                 AS cancel_rate,
    AVG(e.flight_lead_days)::numeric                  AS avg_lead_time_days,
    COUNT(DISTINCT CASE WHEN e.flight_booked THEN e.trip_id END) AS flights_cnt,
    /* free hotel meal */
    AVG(e.nights_use)::numeric                        AS avg_nights_w,
    COUNT(DISTINCT CASE WHEN e.hotel_booked THEN e.trip_id END)  AS hotels_cnt,
    /* free night with flight */
    AVG( (e.flight_booked::int) * (e.hotel_booked::int) )::numeric AS bundle_rate,
    /* boolean safely aggregated */
    (MAX((e.has_children)::int) = 1) AS has_children
  FROM enriched e
  GROUP BY e.user_id
),
-- 5) Min–max scaling (0–1)
scaled AS (
  SELECT
    f.*,
    (pct_flight_discount - MIN(pct_flight_discount) OVER ())
      / NULLIF(MAX(pct_flight_discount) OVER () - MIN(pct_flight_discount) OVER (),0) AS s_pct_flight_disc,
    (ads_per_km - MIN(ads_per_km) OVER ())
      / NULLIF(MAX(ads_per_km) OVER () - MIN(ads_per_km) OVER (),0) AS s_ads_per_km,
    (pct_hotel_discount - MIN(pct_hotel_discount) OVER ())
      / NULLIF(MAX(pct_hotel_discount) OVER () - MIN(pct_hotel_discount) OVER (),0) AS s_pct_hotel_disc,
    (avg_checked_bags - MIN(avg_checked_bags) OVER ())
      / NULLIF(MAX(avg_checked_bags) OVER () - MIN(avg_checked_bags) OVER (),0) AS s_avg_checked_bags,
    (avg_seats_w - MIN(avg_seats_w) OVER ())
      / NULLIF(MAX(avg_seats_w) OVER () - MIN(avg_seats_w) OVER (),0) AS s_avg_seats,
    (long_haul_share - MIN(long_haul_share) OVER ())
      / NULLIF(MAX(long_haul_share) OVER () - MIN(long_haul_share) OVER (),0) AS s_long_haul_share,
    (cancel_rate - MIN(cancel_rate) OVER ())
      / NULLIF(MAX(cancel_rate) OVER () - MIN(cancel_rate) OVER (),0) AS s_cancel_rate,
    (avg_lead_time_days - MIN(avg_lead_time_days) OVER ())
      / NULLIF(MAX(avg_lead_time_days) OVER () - MIN(avg_lead_time_days) OVER (),0) AS s_lead_time,
    (flights_cnt - MIN(flights_cnt) OVER ())
      / NULLIF(MAX(flights_cnt) OVER () - MIN(flights_cnt) OVER (),0) AS s_flights_cnt,
    (avg_nights_w - MIN(avg_nights_w) OVER ())
      / NULLIF(MAX(avg_nights_w) OVER () - MIN(avg_nights_w) OVER (),0) AS s_avg_nights,
    (hotels_cnt - MIN(hotels_cnt) OVER ())
      / NULLIF(MAX(hotels_cnt) OVER () - MIN(hotels_cnt) OVER (),0) AS s_hotels_cnt,
    (bundle_rate - MIN(bundle_rate) OVER ())
      / NULLIF(MAX(bundle_rate) OVER () - MIN(bundle_rate) OVER (),0) AS s_bundle_rate
  FROM f
),
-- 6) Perk indices
indices AS (
  SELECT
    user_id,
    /* exclusive discount */
    (
      COALESCE(s_pct_flight_disc,0) + COALESCE(s_ads_per_km,0) + COALESCE(s_pct_hotel_disc,0)
    ) / NULLIF(
          (CASE WHEN s_pct_flight_disc IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_ads_per_km      IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_pct_hotel_disc  IS NOT NULL THEN 1 ELSE 0 END), 0) AS discount_index,
    /* free checked bag */
    (
      COALESCE(s_avg_checked_bags,0) + COALESCE(s_avg_seats,0) + COALESCE(s_long_haul_share,0)
    ) / NULLIF(
          (CASE WHEN s_avg_checked_bags IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_avg_seats        IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_long_haul_share  IS NOT NULL THEN 1 ELSE 0 END), 0) AS free_bag_index,
    /* no cancellation fees */
    (
      COALESCE(s_cancel_rate,0) + COALESCE(s_lead_time,0) + COALESCE(s_flights_cnt,0)
    ) / NULLIF(
          (CASE WHEN s_cancel_rate IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_lead_time   IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_flights_cnt IS NOT NULL THEN 1 ELSE 0 END), 0) AS free_cancel_index,
    /* free hotel meal */
    (
      COALESCE(s_avg_nights,0) + COALESCE(s_hotels_cnt,0) + COALESCE((has_children::int),0)
    ) / NULLIF(
          (CASE WHEN s_avg_nights IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_hotels_cnt  IS NOT NULL THEN 1 ELSE 0 END)
        + 1, 0) AS free_meal_index,
    /* free night with flight */
    (
      COALESCE(s_bundle_rate,0) + COALESCE(s_hotels_cnt,0) + COALESCE(s_avg_nights,0)
    ) / NULLIF(
          (CASE WHEN s_bundle_rate IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_hotels_cnt  IS NOT NULL THEN 1 ELSE 0 END)
        + (CASE WHEN s_avg_nights  IS NOT NULL THEN 1 ELSE 0 END), 0) AS free_night_index
  FROM scaled
),
-- 7) Ranks within each perk
ranks AS (
  SELECT user_id,
         RANK() OVER (ORDER BY discount_index    DESC) AS r_discount,
         RANK() OVER (ORDER BY free_bag_index    DESC) AS r_free_bag,
         RANK() OVER (ORDER BY free_cancel_index DESC) AS r_free_cancel,
         RANK() OVER (ORDER BY free_meal_index   DESC) AS r_free_meal,
         RANK() OVER (ORDER BY free_night_index  DESC) AS r_free_night
  FROM indices
),
-- 8) Fuzzy → crisp: pick minimum rank (ties break by perk name for determinism)
assign AS (
  SELECT user_id, perk, r,
         ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY r ASC, perk) AS rn
  FROM (
    SELECT user_id, 'exclusive_discount'     AS perk, r_discount    AS r FROM ranks
    UNION ALL SELECT user_id, 'free_checked_bag'       , r_free_bag    FROM ranks
    UNION ALL SELECT user_id, 'no_cancellation_fees'   , r_free_cancel FROM ranks
    UNION ALL SELECT user_id, 'free_hotel_meal'        , r_free_meal   FROM ranks
    UNION ALL SELECT user_id, 'free_night_with_flight' , r_free_night  FROM ranks
  ) z
),
perk_assignment_tmp AS (
  SELECT user_id, perk AS perk_assigned, r AS best_rank
  FROM assign
  WHERE rn = 1
)
SELECT * FROM perk_assignment_tmp
ORDER BY best_rank, user_id;
