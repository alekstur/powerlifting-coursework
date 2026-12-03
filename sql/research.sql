-- study: 01_weight
-- 1. Сумма по массе
SELECT sex, bodyweight_band_id, bodyweight_band_label, COUNT(*) AS n,
       AVG(total_kg) AS mean_kg,
       percentile_cont(0.25) WITHIN GROUP (ORDER BY total_kg) AS q1_kg,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY total_kg) AS median_kg,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY total_kg) AS q3_kg
FROM mart.results
WHERE meet_year BETWEEN 2015 AND 2025 AND bodyweight_band_id IS NOT NULL
GROUP BY sex, bodyweight_band_id, bodyweight_band_label
ORDER BY sex, bodyweight_band_id;

-- study: 02_age_weight
-- 2. Сумма по возрасту и массе
SELECT sex, bodyweight_band_id, age_group_id, COUNT(*) AS n,
       percentile_cont(0.25) WITHIN GROUP (ORDER BY total_kg) AS q1_kg,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY total_kg) AS median_kg,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY total_kg) AS q3_kg
FROM mart.results
WHERE meet_year BETWEEN 2015 AND 2025 AND bodyweight_band_id IS NOT NULL AND age_group_id IS NOT NULL
GROUP BY sex, bodyweight_band_id, age_group_id
ORDER BY sex, bodyweight_band_id, age_group_id;

-- study: 03_contributions
-- 3. Средние индивидуальные доли упражнений
SELECT sex, COUNT(*) AS n,
       AVG(best3_squat_kg / best3_sum_kg) AS squat_mean_share,
       AVG(best3_bench_kg / best3_sum_kg) AS bench_mean_share,
       AVG(best3_deadlift_kg / best3_sum_kg) AS deadlift_mean_share
FROM mart.results
WHERE meet_year BETWEEN 2015 AND 2025 AND eligible_lift_contribution
GROUP BY sex ORDER BY sex;

-- study: 04_yearly_groups
-- 4. Динамика в двух сопоставимых группах из курсовой
SELECT sex, federation, bodyweight_band_id, age_group_id, meet_year, COUNT(*) AS n,
       percentile_cont(0.25) WITHIN GROUP (ORDER BY total_kg) AS q1_kg,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY total_kg) AS median_kg,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY total_kg) AS q3_kg
FROM mart.results
WHERE meet_year BETWEEN 2015 AND 2025 AND age_group_id = 3
  AND ((sex = 'F' AND bodyweight_band_id = 3 AND federation = 'USAPL')
    OR (sex = 'M' AND bodyweight_band_id = 5 AND federation = 'USPA'))
GROUP BY sex, federation, bodyweight_band_id, age_group_id, meet_year
ORDER BY sex, meet_year;

-- study: 05_counts
-- 5. Число выступлений: год 0 означает весь период
SELECT sex, 0 AS meet_year, bodyweight_band_id, COUNT(*) AS n
FROM mart.participation WHERE meet_year BETWEEN 2015 AND 2025
GROUP BY sex, bodyweight_band_id
UNION ALL
SELECT sex, meet_year, bodyweight_band_id, COUNT(*) AS n
FROM mart.participation WHERE meet_year BETWEEN 2015 AND 2025
GROUP BY sex, meet_year, bodyweight_band_id
ORDER BY sex, meet_year, bodyweight_band_id;

-- study: 06_dispersion
-- 6. Разброс внутри групп массы и возраста
SELECT sex, bodyweight_band_id, age_group_id, COUNT(*) AS n,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY total_kg) AS median_kg,
       percentile_cont(0.9) WITHIN GROUP (ORDER BY total_kg) AS p90_kg,
       MAX(total_kg) AS max_kg,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY total_kg)
       - percentile_cont(0.25) WITHIN GROUP (ORDER BY total_kg) AS iqr_kg
FROM mart.results
WHERE meet_year BETWEEN 2015 AND 2025 AND bodyweight_band_id IS NOT NULL AND age_group_id IS NOT NULL
GROUP BY sex, bodyweight_band_id, age_group_id
ORDER BY sex, bodyweight_band_id, age_group_id;

-- study: 07_attempts
-- 7. Успешность: попытка 0 означает итог по упражнению
SELECT p.sex, a.lift, 0 AS attempt_number, COUNT(*) AS observed_n,
       SUM(a.success_count) AS successful_n, AVG(a.success_count::numeric) AS success_rate
FROM mart.attempt_results a JOIN mart.participation p USING(performance_id)
WHERE p.meet_year BETWEEN 2015 AND 2025
GROUP BY p.sex, a.lift
UNION ALL
SELECT p.sex, a.lift, a.attempt_number, COUNT(*) AS observed_n,
       SUM(a.success_count) AS successful_n, AVG(a.success_count::numeric) AS success_rate
FROM mart.attempt_results a JOIN mart.participation p USING(performance_id)
WHERE p.meet_year BETWEEN 2015 AND 2025
GROUP BY p.sex, a.lift, a.attempt_number
ORDER BY sex, lift, attempt_number;
