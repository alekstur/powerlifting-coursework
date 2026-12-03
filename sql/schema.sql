-- Исходный снимок и строки CSV.
CREATE SCHEMA IF NOT EXISTS staging;

CREATE TABLE IF NOT EXISTS staging.snapshots (
    snapshot_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sha256 text NOT NULL UNIQUE CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    file_name text NOT NULL,
    size_bytes bigint NOT NULL CHECK (size_bytes > 0),
    record_count bigint NOT NULL CHECK (record_count > 0),
    loaded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    manifest jsonb NOT NULL
);

CREATE TABLE IF NOT EXISTS staging.raw_results (
    snapshot_id bigint NOT NULL REFERENCES staging.snapshots(snapshot_id),
    source_row_number bigint NOT NULL CHECK (source_row_number > 0),
    "Name" text NOT NULL,
    "Sex" text NOT NULL,
    "Event" text NOT NULL,
    "Equipment" text NOT NULL,
    "Age" text NOT NULL,
    "AgeClass" text NOT NULL,
    "BirthYearClass" text NOT NULL,
    "Division" text NOT NULL,
    "BodyweightKg" text NOT NULL,
    "WeightClassKg" text NOT NULL,
    "Squat1Kg" text NOT NULL,
    "Squat2Kg" text NOT NULL,
    "Squat3Kg" text NOT NULL,
    "Squat4Kg" text NOT NULL,
    "Best3SquatKg" text NOT NULL,
    "Bench1Kg" text NOT NULL,
    "Bench2Kg" text NOT NULL,
    "Bench3Kg" text NOT NULL,
    "Bench4Kg" text NOT NULL,
    "Best3BenchKg" text NOT NULL,
    "Deadlift1Kg" text NOT NULL,
    "Deadlift2Kg" text NOT NULL,
    "Deadlift3Kg" text NOT NULL,
    "Deadlift4Kg" text NOT NULL,
    "Best3DeadliftKg" text NOT NULL,
    "TotalKg" text NOT NULL,
    "Place" text NOT NULL,
    "Dots" text NOT NULL,
    "Wilks" text NOT NULL,
    "Glossbrenner" text NOT NULL,
    "Goodlift" text NOT NULL,
    "Tested" text NOT NULL,
    "Country" text NOT NULL,
    "State" text NOT NULL,
    "Federation" text NOT NULL,
    "ParentFederation" text NOT NULL,
    "Date" text NOT NULL,
    "MeetCountry" text NOT NULL,
    "MeetState" text NOT NULL,
    "MeetTown" text NOT NULL,
    "MeetName" text NOT NULL,
    "Sanctioned" text NOT NULL,
    PRIMARY KEY (snapshot_id, source_row_number)
);

COMMENT ON TABLE staging.snapshots IS 'Одна строка на полностью загруженный снимок; ключ SHA-256 уникален';
COMMENT ON TABLE staging.raw_results IS 'Одна строка исходного CSV без очистки и дедупликации';
COMMENT ON COLUMN staging.raw_results.source_row_number IS 'Номер записи CSV, начиная с 1, без заголовка';

-- load: core

DROP SCHEMA IF EXISTS mart CASCADE;
DROP SCHEMA IF EXISTS core CASCADE;
CREATE SCHEMA core;
CREATE SCHEMA mart;
CREATE TABLE core.entries (
    snapshot_id bigint,
    entry_id bigint PRIMARY KEY,
    performance_id bigint,
    source_entry_count integer CHECK (source_entry_count > 0),
    sex text, event text, equipment text,
    age numeric, bodyweight_kg numeric, total_kg numeric,
    best3_squat_kg numeric, best3_bench_kg numeric, best3_deadlift_kg numeric,
    best3_sum_kg numeric, total_difference_kg numeric,
    meet_date date, meet_year integer, federation text, meet_country text, tested text,
    place_status text, is_partial_snapshot_year boolean,
    age_is_valid boolean, age_is_approximate boolean, age_crosses_group_boundary boolean,
    age_group_id integer, age_group_label text,
    bodyweight_band_id integer, bodyweight_band_label text,
    eligible_participation boolean, eligible_result boolean,
    eligible_attempts boolean, eligible_lift_contribution boolean,
    CHECK (performance_id <= entry_id)
);
CREATE TABLE core.attempts (
    snapshot_id bigint, performance_id bigint, lift text,
    attempt_number integer CHECK (attempt_number BETWEEN 1 AND 4),
    signed_weight_kg numeric, attempted_weight_kg numeric,
    successful boolean, is_standard_attempt boolean, outcome_known boolean,
    CHECK (attempted_weight_kg = abs(signed_weight_kg))
);

-- load: marts
CREATE INDEX ON core.entries(performance_id);
CREATE UNIQUE INDEX ON core.attempts(performance_id, lift, attempt_number);
CREATE VIEW core.entry_links AS
SELECT snapshot_id, entry_id, performance_id, source_entry_count FROM core.entries;
CREATE VIEW core.performances AS
SELECT * FROM core.entries WHERE entry_id = performance_id;
CREATE VIEW mart.participation AS
SELECT * FROM core.performances WHERE eligible_participation;
CREATE VIEW mart.results AS
SELECT * FROM mart.participation WHERE eligible_result;
CREATE VIEW mart.lift_contributions AS
SELECT performance_id, best3_squat_kg / best3_sum_kg AS squat_share,
       best3_bench_kg / best3_sum_kg AS bench_share, best3_deadlift_kg / best3_sum_kg AS deadlift_share
FROM mart.results WHERE eligible_lift_contribution;
CREATE VIEW mart.attempt_results AS
SELECT a.performance_id, a.lift, a.attempt_number, a.attempted_weight_kg, a.successful,
       CASE WHEN a.successful THEN 1 ELSE 0 END AS success_count, 1 AS observed_count
FROM core.attempts a JOIN mart.participation p USING(performance_id)
WHERE p.eligible_attempts AND a.is_standard_attempt AND a.outcome_known;

-- Данные дашборда
CREATE TABLE mart.dashboard_performances AS
select performance_id, sex, meet_date, meet_year, is_partial_snapshot_year,
    coalesce(federation,'Неизвестно') as federation,
    coalesce(meet_country,'Неизвестно') as meet_country,
    bodyweight_kg, coalesce(bodyweight_band_id,99) as bodyweight_band_id,
    coalesce(bodyweight_band_label,'Неизвестно') as bodyweight_band_label,
    age, coalesce(age_group_id,99) as age_group_id,
    coalesce(age_group_label,'Неизвестно') as age_group_label,
    age_is_approximate, age_crosses_group_boundary,
    bodyweight_band_id is not null as known_weight,
    age_group_id is not null as known_age,
    place_status, coalesce(tested,'Не указано') as tested,
    eligible_result, eligible_attempts, eligible_lift_contribution,
    case when eligible_result then total_kg end as result_total_kg,
    case when eligible_lift_contribution then best3_squat_kg/best3_sum_kg end as squat_share,
    case when eligible_lift_contribution then best3_bench_kg/best3_sum_kg end as bench_share,
    case when eligible_lift_contribution then best3_deadlift_kg/best3_sum_kg end as deadlift_share
from mart.participation;

CREATE UNIQUE INDEX dashboard_performances_0_idx ON mart.dashboard_performances (performance_id);

CREATE INDEX dashboard_performances_1_idx ON mart.dashboard_performances (sex, meet_year);

ANALYZE mart.dashboard_performances;

CREATE TABLE mart.dashboard_attempts AS
select a.performance_id,case a.lift when 'squat' then 'Приседание' when 'bench' then 'Жим' else 'Тяга' end as lift,
    case a.lift when 'squat' then 1 when 'bench' then 2 else 3 end as lift_order,a.attempt_number,a.success_count,a.observed_count,
    p.sex,p.meet_year,p.meet_date,p.is_partial_snapshot_year,p.federation,
    p.bodyweight_band_id,p.bodyweight_band_label,p.age_group_id,p.age_group_label,
    p.eligible_result
from mart.attempt_results a join mart.dashboard_performances p using(performance_id);

CREATE INDEX dashboard_attempts_0_idx ON mart.dashboard_attempts (performance_id);

CREATE INDEX dashboard_attempts_1_idx ON mart.dashboard_attempts (sex, meet_year);

ANALYZE mart.dashboard_attempts;

CREATE VIEW mart.dashboard_contributions AS
select p.*,v.lift,v.lift_order,v.share
from mart.dashboard_performances p
cross join lateral(values
    ('Приседание',1,p.squat_share),('Жим',2,p.bench_share),('Тяга',3,p.deadlift_share)
) v(lift,lift_order,share)
where p.eligible_lift_contribution;

CREATE VIEW mart.dashboard_attempt_coverage AS
with observed as (
    select performance_id,lift,count(*) as known_count
    from mart.dashboard_attempts group by performance_id,lift
)
select p.performance_id,p.sex,p.meet_year,p.meet_date,p.is_partial_snapshot_year,p.federation,
    p.bodyweight_band_id,p.bodyweight_band_label,p.age_group_id,p.age_group_label,
    l.lift,l.lift_order,coalesce(a.known_count,0) as known_count,
    case when a.known_count>0 then 1 else 0 end as has_attempts
from mart.dashboard_performances p
cross join (values('Приседание',1),('Жим',2),('Тяга',3)) l(lift,lift_order)
left join observed a on a.performance_id=p.performance_id and a.lift=l.lift
where p.eligible_attempts;
