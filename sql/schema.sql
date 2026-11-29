-- Структура для загрузки подготовленных в Python данных.
DROP SCHEMA IF EXISTS mart CASCADE;
DROP SCHEMA IF EXISTS core CASCADE;
CREATE SCHEMA core;
CREATE SCHEMA mart;
CREATE TABLE core.entries (
    snapshot_id bigint,
    entry_id bigint,
    age numeric,
    bodyweight_kg numeric,
    squat1_kg numeric,
    squat2_kg numeric,
    squat3_kg numeric,
    squat4_kg numeric,
    bench1_kg numeric,
    bench2_kg numeric,
    bench3_kg numeric,
    bench4_kg numeric,
    deadlift1_kg numeric,
    deadlift2_kg numeric,
    deadlift3_kg numeric,
    deadlift4_kg numeric,
    best3_squat_kg numeric,
    best3_bench_kg numeric,
    best3_deadlift_kg numeric,
    total_kg numeric,
    dots numeric,
    wilks numeric,
    glossbrenner numeric,
    goodlift numeric,
    lifter_name text,
    sex text,
    event text,
    equipment text,
    reported_age_class text,
    reported_birth_year_class text,
    division text,
    reported_weight_class text,
    place text,
    tested text,
    lifter_country text,
    lifter_state text,
    federation text,
    parent_federation text,
    meet_country text,
    meet_state text,
    meet_town text,
    meet_name text,
    sanctioned text,
    meet_date date,
    snapshot_date date,
    place_status text,
    reported_weight_bound_kg numeric,
    weight_class_format_ok boolean,
    canonical_key bytea,
    invalid_numeric_fields text[],
    invalid_date boolean,
    age_is_valid boolean,
    reported_weight_class_valid boolean,
    reported_weight_bound_kind text,
    is_primary_scope boolean,
    best3_sum_kg numeric,
    meet_year integer,
    is_partial_snapshot_year boolean,
    age_is_approximate boolean,
    age_group_id integer,
    age_group_label text,
    age_crosses_group_boundary boolean,
    bodyweight_band_id integer,
    bodyweight_band_label text,
    total_difference_kg numeric,
    eligible_participation boolean,
    eligible_result boolean,
    eligible_attempts boolean,
    eligible_lift_contribution boolean,
    performance_id bigint,
    source_entry_count bigint
);
CREATE TABLE core.attempts (snapshot_id bigint, performance_id bigint, lift text,
    attempt_number integer, signed_weight_kg numeric, attempted_weight_kg numeric,
    successful boolean, is_standard_attempt boolean, outcome_known boolean);
CREATE TABLE mart.age_groups (age_group_id integer PRIMARY KEY, age_group_label text,
    lower_inclusive_age integer, upper_inclusive_age integer, sort_order integer);
CREATE TABLE mart.bodyweight_bands (bodyweight_band_id integer PRIMARY KEY, bodyweight_band_label text,
    lower_exclusive_kg numeric, upper_inclusive_kg numeric, sort_order integer);

-- load: marts
CREATE UNIQUE INDEX entries_entry_id ON core.entries(entry_id);
CREATE INDEX entries_performance_id ON core.entries(performance_id);
CREATE UNIQUE INDEX attempts_key ON core.attempts(performance_id,lift,attempt_number);
ANALYZE core.entries;
ANALYZE core.attempts;

CREATE VIEW core.entry_links AS
SELECT snapshot_id,entry_id,performance_id,source_entry_count FROM core.entries;

CREATE VIEW core.performances AS
SELECT * FROM core.entries WHERE entry_id=performance_id;
-- 5. Все учитываемые выступления.
DROP VIEW IF EXISTS mart.participation CASCADE;
CREATE VIEW mart.participation AS
-- Все учитываемые выступления SBD/Raw, отдельно M и F; неявки исключены.
select performance_id, snapshot_id, source_entry_count, sex, meet_date, meet_year,
    is_partial_snapshot_year, federation, parent_federation, meet_country,
    reported_weight_class, reported_weight_class_valid, reported_weight_bound_kg,
    reported_weight_bound_kind, bodyweight_kg, bodyweight_band_id, bodyweight_band_label,
    age, age_is_valid, age_is_approximate, age_crosses_group_boundary, age_group_id, age_group_label,
    reported_age_class, reported_birth_year_class, place_status, tested, sanctioned,
    total_kg, best3_squat_kg, best3_bench_kg, best3_deadlift_kg, best3_sum_kg, total_difference_kg,
    eligible_result, eligible_attempts, eligible_lift_contribution
from core.performances
where eligible_participation;

-- 6. Положительные суммы.
DROP VIEW IF EXISTS mart.results CASCADE;
CREATE VIEW mart.results AS
-- Для сравнения сумм оставляем только пригодный положительный результат.
select *, bodyweight_band_id is not null as eligible_weight_comparison,
    bodyweight_band_id is not null and age_group_id is not null as eligible_age_weight_comparison
from mart.participation
where eligible_result;

-- 7. Доли упражнений.
DROP VIEW IF EXISTS mart.lift_contributions CASCADE;
CREATE VIEW mart.lift_contributions AS
-- Доля упражнения = его лучший результат / сумма трёх упражнений.
select performance_id, best3_squat_kg, best3_bench_kg, best3_deadlift_kg, best3_sum_kg, total_kg,
    best3_squat_kg / best3_sum_kg as squat_share,
    best3_bench_kg / best3_sum_kg as bench_share,
    best3_deadlift_kg / best3_sum_kg as deadlift_share
from mart.results
where eligible_lift_contribution;

-- 8. Известные стандартные попытки.
DROP VIEW IF EXISTS mart.attempt_results CASCADE;
CREATE VIEW mart.attempt_results AS
-- Для успешности берём известные попытки 1–3, даже если итоговой суммы нет.
select a.performance_id, a.lift, a.attempt_number, a.attempted_weight_kg, a.successful,
    case when a.successful then 1 else 0 end as success_count,
    1 as observed_count
from core.attempts a
join mart.participation p using (performance_id)
where p.eligible_attempts and a.is_standard_attempt and a.outcome_known;

-- 9. Выступления для дашборда.
DROP TABLE IF EXISTS mart.dashboard_performances CASCADE;
CREATE TABLE mart.dashboard_performances AS
-- Одна строка на выступление. Неизвестные группы имеют отдельные подписи.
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

-- 10. Попытки для дашборда.
DROP TABLE IF EXISTS mart.dashboard_attempts CASCADE;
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

-- 11. Доли для графика упражнений.
DROP VIEW IF EXISTS mart.dashboard_contributions CASCADE;
CREATE VIEW mart.dashboard_contributions AS
-- Из трёх долей в одной записи получаем три строки для графика упражнений.
select p.*,v.lift,v.lift_order,v.share
from mart.dashboard_performances p
cross join lateral(values
    ('Приседание',1,p.squat_share),('Жим',2,p.bench_share),('Тяга',3,p.deadlift_share)
) v(lift,lift_order,share)
where p.eligible_lift_contribution;

-- 12. Полнота сведений о попытках.
DROP VIEW IF EXISTS mart.dashboard_attempt_coverage CASCADE;
CREATE VIEW mart.dashboard_attempt_coverage AS
-- Для каждого выступления и упражнения считаем число известных попыток.
-- LEFT JOIN сохраняет также выступления без сведений о попытках.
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
