-- =====================================================================
-- ГЕНЕРАЦИЯ ТЕСТОВЫХ ДАННЫХ ДЛЯ med_base (+ прогноз в med_analytics)
-- PostgreSQL. Запускать целиком в DBeaver: Alt+X (Execute script).
--
-- ВНИМАНИЕ: скрипт ОЧИЩАЕТ все таблицы med_base и прогноз и заполняет заново.
-- Время работы: ~5–15 минут, итог ~4–5 млн строк в PatientVisits.
--
-- Служебная схема med_gen хранит «профили» филиалов и регионов
-- (какие перегружены, где завышен прогноз и т.д.) — это ответы к вопросам.
-- Её можно удалить в конце (последняя строка скрипта).
-- =====================================================================

SELECT setseed(0.2026);   -- одинаковый результат при повторном запуске

DROP SCHEMA IF EXISTS med_gen CASCADE;
CREATE SCHEMA med_gen;

TRUNCATE med_base.PatientVisits, med_base.Encounters, med_base.Patients,
         med_base.MonthlyCosts, med_base.MonthlyStaffing,
         med_base.Equipment, med_base.Doctors, med_base.Services, med_base.Branches,
         med_analytics.monthly_branch_forecast
RESTART IDENTITY CASCADE;

-- Нормальное распределение N(0,1) (метод Бокса–Мюллера)
CREATE FUNCTION med_gen.z() RETURNS numeric LANGUAGE sql VOLATILE AS
$$ SELECT (sqrt(-2 * ln(1 - random())) * cos(2 * pi() * random()))::numeric $$;

-- Период: январь 2024 — ноябрь 2026
CREATE TABLE med_gen.params AS
SELECT DATE '2024-01-01' AS d_start, DATE '2026-11-30' AS d_end, DATE '2026-11-25' AS today;

-- =====================================================================
-- 1. РЕГИОНЫ (30): цены, материалы, зарплаты, особенности
-- =====================================================================
CREATE TABLE med_gen.regions (
  region TEXT PRIMARY KEY,
  cities TEXT[],            -- по одному городу на каждый центр
  price_coef NUMERIC,       -- уровень прайса
  material_coef NUMERIC,    -- стоимость материалов и запчастей
  salary_coef NUMERIC,      -- уровень зарплат
  cash_only BOOLEAN,        -- только касса (нет ОМС/ДМС), чек выше
  omc_cut_date DATE,        -- с этой даты ОМС в регионе убрали
  omc_bad_payer BOOLEAN,    -- фонд ОМС платит плохо -> большая дебиторка
  revenue_tier TEXT         -- 'сильно выше' / 'выше' / 'обычный'
);

INSERT INTO med_gen.regions VALUES
-- 2 региона по 5 центров
('Москва',                 ARRAY['Москва','Москва','Москва','Москва','Москва'],                         1.55, 1.30, 1.75, false, NULL, false, 'сильно выше'),
('Санкт-Петербург',        ARRAY['Санкт-Петербург','Санкт-Петербург','Санкт-Петербург','Санкт-Петербург','Санкт-Петербург'], 1.35, 1.20, 1.45, false, NULL, false, 'сильно выше'),
-- 10 регионов по 3 центра
('Московская область',     ARRAY['Химки','Подольск','Балашиха'],                1.30, 1.25, 1.40, false, NULL, false, 'сильно выше'),
('Краснодарский край',     ARRAY['Краснодар','Сочи','Новороссийск'],            1.15, 1.05, 1.05, false, NULL, false, 'выше'),
('Свердловская область',   ARRAY['Екатеринбург','Екатеринбург','Нижний Тагил'], 1.12, 1.05, 1.05, false, NULL, false, 'выше'),
('Республика Татарстан',   ARRAY['Казань','Казань','Набережные Челны'],         1.12, 0.92, 1.00, false, NULL, false, 'выше'),
('Новосибирская область',  ARRAY['Новосибирск','Новосибирск','Новосибирск'],    1.10, 1.08, 1.10, false, NULL, false, 'выше'),
('Нижегородская область',  ARRAY['Нижний Новгород','Нижний Новгород','Дзержинск'],1.00, 1.00, 1.00, false, NULL, false, 'обычный'),
('Самарская область',      ARRAY['Самара','Самара','Тольятти'],                 0.98, 0.98, 1.08, false, NULL, false, 'обычный'),
('Ростовская область',     ARRAY['Ростов-на-Дону','Ростов-на-Дону','Таганрог'], 0.97, 0.95, 0.95, false, DATE '2025-10-01', false, 'обычный'),
('Республика Башкортостан',ARRAY['Уфа','Уфа','Стерлитамак'],                    0.95, 0.95, 0.95, false, NULL, false, 'обычный'),
('Челябинская область',    ARRAY['Челябинск','Челябинск','Магнитогорск'],       0.95, 1.00, 1.08, false, NULL, false, 'обычный'),
-- 2 региона по 2 центра
('Красноярский край',      ARRAY['Красноярск','Красноярск'],                    1.02, 1.10, 1.05, false, NULL, false, 'обычный'),
('Пермский край',          ARRAY['Пермь','Пермь'],                              0.95, 0.98, 0.95, false, NULL, false, 'обычный'),
-- 16 регионов по 1 центру
('Тюменская область',      ARRAY['Тюмень'],          1.18, 1.05, 1.10, false, NULL, false, 'выше'),
('Приморский край',        ARRAY['Владивосток'],     1.15, 1.25, 1.10, false, NULL, false, 'выше'),
('Хабаровский край',       ARRAY['Хабаровск'],       1.12, 1.22, 1.05, false, NULL, false, 'выше'),
('Воронежская область',    ARRAY['Воронеж'],         0.92, 0.95, 0.92, false, NULL, false, 'обычный'),
('Волгоградская область',  ARRAY['Волгоград'],       0.90, 0.95, 0.90, false, DATE '2025-10-01', false, 'обычный'),
('Саратовская область',    ARRAY['Саратов'],         0.88, 0.92, 0.88, false, DATE '2026-01-01', false, 'обычный'),
('Омская область',         ARRAY['Омск'],            0.90, 1.00, 0.98, false, NULL, true,  'обычный'),
('Иркутская область',      ARRAY['Иркутск'],         0.95, 1.10, 1.05, false, NULL, true,  'обычный'),
('Ленинградская область',  ARRAY['Гатчина'],         1.00, 1.05, 1.08, false, NULL, false, 'обычный'),
('Калининградская область',ARRAY['Калининград'],     0.97, 1.28, 0.95, true,  NULL, false, 'обычный'),
('Ярославская область',    ARRAY['Ярославль'],       0.93, 0.95, 0.92, true,  NULL, false, 'обычный'),
('Тульская область',       ARRAY['Тула'],            0.94, 0.95, 0.92, true,  NULL, false, 'обычный'),
('Владимирская область',   ARRAY['Владимир'],        0.88, 0.95, 0.95, false, NULL, false, 'обычный'),
('Кемеровская область',    ARRAY['Кемерово'],        0.90, 1.05, 1.00, false, NULL, true,  'обычный'),
('Ставропольский край',    ARRAY['Ставрополь'],      0.90, 0.92, 0.88, false, NULL, false, 'обычный'),
('Белгородская область',   ARRAY['Белгород'],        0.92, 0.95, 0.90, false, NULL, false, 'обычный');

-- =====================================================================
-- 2. ПРОФИЛИ ФИЛИАЛОВ (60)
-- =====================================================================
CREATE TABLE med_gen.branch_profile AS
WITH b AS (
  SELECT row_number() OVER (ORDER BY r.ord, c.n) AS branch_id,
         r.region, c.city
  FROM (SELECT region, cities, row_number() OVER () AS ord FROM med_gen.regions) r
  CROSS JOIN LATERAL unnest(r.cities) WITH ORDINALITY AS c(city, n)
)
SELECT b.*, random()::numeric AS u1, random()::numeric AS u2, random()::numeric AS u3, random()::numeric AS u4, random()::numeric AS u5
FROM b;

ALTER TABLE med_gen.branch_profile
  ADD COLUMN load_class TEXT, ADD COLUMN base_load NUMERIC,
  ADD COLUMN n_mri INT, ADD COLUMN has_ct BOOLEAN, ADD COLUMN old_equipment BOOLEAN,
  ADD COLUMN shock_type TEXT, ADD COLUMN shock_date DATE, ADD COLUMN rent_base NUMERIC,
  ADD COLUMN n_doctors INT;

-- Загрузка: 5 перегруженных, 40 средних, 15 недогруженных
-- (недогруженные — не в Москве, Петербурге и Московской области)
WITH r AS (SELECT branch_id, row_number() OVER (ORDER BY u1) AS rn FROM med_gen.branch_profile)
UPDATE med_gen.branch_profile p SET load_class = 'перегружен'
FROM r WHERE r.branch_id = p.branch_id AND r.rn <= 5;

WITH r AS (
  SELECT p.branch_id, row_number() OVER (ORDER BY p.u1) AS rn
  FROM med_gen.branch_profile p JOIN med_gen.regions g USING (region)
  WHERE p.load_class IS NULL AND g.revenue_tier <> 'сильно выше')
UPDATE med_gen.branch_profile p SET load_class = 'недогружен'
FROM r WHERE r.branch_id = p.branch_id AND r.rn <= 15;

UPDATE med_gen.branch_profile SET load_class = 'средний' WHERE load_class IS NULL;

-- Средняя загрузка аппарата (исследований в день)
UPDATE med_gen.branch_profile SET base_load = CASE load_class
  WHEN 'перегружен' THEN 55 + 5 * u2
  WHEN 'недогружен' THEN 18 + 5 * u2
  ELSE 30 + 15 * u2 END;

-- Оборудование: 1–2 МРТ везде, КТ в 25 филиалах; 80% филиалов со старыми аппаратами
UPDATE med_gen.branch_profile p SET n_mri = CASE WHEN g.revenue_tier = 'сильно выше' OR p.u3 < 0.42 THEN 2 ELSE 1 END
FROM med_gen.regions g WHERE g.region = p.region;
WITH r AS (SELECT branch_id, row_number() OVER (ORDER BY u4) AS rn FROM med_gen.branch_profile)
UPDATE med_gen.branch_profile p SET has_ct = (r.rn <= 25) FROM r WHERE r.branch_id = p.branch_id;
WITH r AS (SELECT branch_id, row_number() OVER (ORDER BY u5) AS rn FROM med_gen.branch_profile)
UPDATE med_gen.branch_profile p SET old_equipment = (r.rn <= 48) FROM r WHERE r.branch_id = p.branch_id;

-- 15 филиалов с завышенным прогнозом:
--   5 — отмена ОМС (Ростовская, Волгоградская, Саратовская области)
--   5 — конкуренты (число исследований падает)
--   5 — долгий простой МРТ
UPDATE med_gen.branch_profile p SET shock_type = 'отмена ОМС', shock_date = r.omc_cut_date
FROM med_gen.regions r WHERE r.region = p.region AND r.omc_cut_date IS NOT NULL;

WITH c AS (
  SELECT p.branch_id, row_number() OVER (ORDER BY random()) AS rn
  FROM med_gen.branch_profile p JOIN med_gen.regions r USING (region)
  WHERE p.shock_type IS NULL AND NOT r.cash_only AND p.load_class = 'средний')
UPDATE med_gen.branch_profile p
SET shock_type = 'конкуренты', shock_date = DATE '2025-06-01' + (floor(random()::numeric * 270))::int
FROM c WHERE c.branch_id = p.branch_id AND c.rn <= 5;

-- простой МРТ — в филиалах с одним МРТ, чтобы потеря была заметна
WITH c AS (
  SELECT p.branch_id, row_number() OVER (ORDER BY random()) AS rn
  FROM med_gen.branch_profile p JOIN med_gen.regions r USING (region)
  WHERE p.shock_type IS NULL AND NOT r.cash_only AND p.load_class = 'средний' AND p.n_mri = 1)
UPDATE med_gen.branch_profile p
SET shock_type = 'простой МРТ', shock_date = DATE '2025-09-01' + (floor(random()::numeric * 180))::int
FROM c WHERE c.branch_id = p.branch_id AND c.rn <= 5;

-- Аренда (руб/мес в 2024) и число врачей
UPDATE med_gen.branch_profile p
SET rent_base = round((600000 + 130000 * (n_mri + has_ct::int)) * r.price_coef * (0.9 + 0.3 * random()::numeric), -3),
    n_doctors = CASE WHEN n_mri + has_ct::int = 1 THEN 4 ELSE 5 END
FROM med_gen.regions r WHERE r.region = p.region;

-- =====================================================================
-- 3. BRANCHES
-- =====================================================================
INSERT INTO med_base.Branches (branch_id, branch_name, city, opening_date, branch_status, region)
SELECT p.branch_id,
       'ДЦ ' || p.city || ', ' ||
       (ARRAY['ул. Ленина','пр. Мира','ул. Гагарина','ул. Садовая','ул. Советская','ул. Победы',
              'пр. Строителей','ул. Пушкина','ул. Лесная','ул. Центральная','ул. Молодёжная','наб. Речная'])
       [1 + (p.branch_id * 7) % 12] || ', ' || (5 + (p.branch_id * 13) % 90),
       p.city,
       CASE WHEN p.old_equipment THEN DATE '2016-09-01' + (floor(p.u2 * 1100))::int
            ELSE DATE '2021-03-01' + (floor(p.u2 * 500))::int END,
       'Действует',
       p.region
FROM med_gen.branch_profile p;

-- =====================================================================
-- 4. SERVICES (первые 4 — как в исходной таблице)
-- =====================================================================
INSERT INTO med_base.Services VALUES
 (1,  'МРТ головного мозга',                  'МРТ','Нейровизуализация',30, 5500, TRUE),
 (2,  'МРТ шейного отдела позвоночника',      'МРТ','Нейровизуализация',25, 5000, TRUE),
 (3,  'МРТ грудного отдела позвоночника',     'МРТ','Нейровизуализация',30, 5200, TRUE),
 (4,  'МРТ поясничного отдела позвоночника',  'МРТ','Нейровизуализация',25, 5000, TRUE),
 (5,  'МРТ коленного сустава',                'МРТ','Суставы',          25, 4800, TRUE),
 (6,  'МРТ органов брюшной полости',          'МРТ','Внутренние органы',35, 6500, TRUE),
 (7,  'МРТ органов малого таза',              'МРТ','Внутренние органы',35, 6500, TRUE),
 (8,  'МРТ головного мозга с контрастом',     'МРТ','Нейровизуализация',40, 9500, TRUE),
 (9,  'КТ органов грудной клетки',            'КТ', 'Грудная клетка',   15, 3800, TRUE),
 (10, 'КТ головного мозга',                   'КТ', 'Нейровизуализация',15, 3500, TRUE),
 (11, 'КТ органов брюшной полости',           'КТ', 'Внутренние органы',20, 4500, TRUE),
 (12, 'КТ с контрастированием',               'КТ', 'Внутренние органы',25, 7500, TRUE),
 (13, 'КТ придаточных пазух носа',            'КТ', 'ЛОР',              10, 3000, TRUE);

-- Популярность услуг (для выбора услуги в визите)
CREATE TABLE med_gen.service_weights AS
WITH w(service_id, w) AS (VALUES
  (1,22),(2,15),(3,6),(4,20),(5,14),(6,9),(7,8),(8,6),
  (9,35),(10,20),(11,20),(12,12),(13,13))
SELECT s.service_id, s.service_type, s.standard_price,
       coalesce(sum(w.w) OVER (PARTITION BY s.service_type ORDER BY s.service_id
                               ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)::numeric
         / sum(w.w) OVER (PARTITION BY s.service_type) AS lo,
       sum(w.w) OVER (PARTITION BY s.service_type ORDER BY s.service_id)::numeric
         / sum(w.w) OVER (PARTITION BY s.service_type) AS hi
FROM med_base.Services s JOIN w USING (service_id);

-- =====================================================================
-- 5. DOCTORS: 4–5 на филиал; часть врачей уволилась и заменена новыми
-- =====================================================================
CREATE TABLE med_gen.doctor_slots AS
SELECT p.branch_id, s.slot,
       0.6 + 0.8 * random()::numeric                                  AS weight,
       CASE WHEN random()::numeric < 0.2
            THEN DATE '2024-04-01' + (floor(random()::numeric * 880))::int END AS switch_date
FROM med_gen.branch_profile p
CROSS JOIN LATERAL generate_series(1, p.n_doctors) AS s(slot);

ALTER TABLE med_gen.doctor_slots ADD COLUMN lo NUMERIC, ADD COLUMN hi NUMERIC,
  ADD COLUMN doc_old INT, ADD COLUMN doc_new INT;

WITH c AS (
  SELECT branch_id, slot,
         coalesce(sum(weight) OVER (PARTITION BY branch_id ORDER BY slot
                  ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) / sum(weight) OVER (PARTITION BY branch_id) AS lo,
         sum(weight) OVER (PARTITION BY branch_id ORDER BY slot) / sum(weight) OVER (PARTITION BY branch_id) AS hi,
         row_number() OVER (ORDER BY branch_id, slot) AS rn
  FROM med_gen.doctor_slots)
UPDATE med_gen.doctor_slots d SET lo = c.lo, hi = c.hi, doc_old = c.rn
FROM c WHERE c.branch_id = d.branch_id AND c.slot = d.slot;

WITH c AS (
  SELECT branch_id, slot, (SELECT max(doc_old) FROM med_gen.doctor_slots)
                          + row_number() OVER (ORDER BY branch_id, slot) AS id
  FROM med_gen.doctor_slots WHERE switch_date IS NOT NULL)
UPDATE med_gen.doctor_slots d SET doc_new = c.id
FROM c WHERE c.branch_id = d.branch_id AND c.slot = d.slot;

INSERT INTO med_base.Doctors (doctor_id, full_name, specialisation, employment_status)
SELECT id,
       CASE WHEN g THEN sur || 'а' ELSE sur END || ' ' ||
       CASE WHEN g THEN (ARRAY['Анна','Мария','Елена','Ольга','Наталья','Екатерина','Татьяна','Ирина',
                               'Светлана','Юлия','Анастасия','Марина','Ксения','Дарья','Виктория'])[1 + floor(random()::numeric*15)::int]
                   ELSE (ARRAY['Александр','Дмитрий','Максим','Сергей','Андрей','Алексей','Артём','Илья',
                               'Кирилл','Михаил','Никита','Иван','Евгений','Павел','Роман'])[1 + floor(random()::numeric*15)::int] END || ' ' ||
       (ARRAY['Александров','Сергеев','Андреев','Дмитриев','Викторов','Владимиров',
              'Николаев','Игорев','Олегов','Михайлов'])[1 + floor(random()::numeric*10)::int] ||
       CASE WHEN g THEN 'на' ELSE 'ич' END,
       'Врач-рентгенолог',
       status
FROM (
  SELECT doc_old AS id, CASE WHEN switch_date IS NULL THEN 'Работает' ELSE 'Не работает' END AS status
  FROM med_gen.doctor_slots
  UNION ALL
  SELECT doc_new, 'Работает' FROM med_gen.doctor_slots WHERE doc_new IS NOT NULL
) d
CROSS JOIN LATERAL (SELECT random()::numeric < 0.55 AS g,
  (ARRAY['Иванов','Смирнов','Кузнецов','Попов','Васильев','Петров','Соколов','Михайлов','Новиков',
         'Фёдоров','Морозов','Волков','Алексеев','Лебедев','Семёнов','Егоров','Павлов','Козлов',
         'Степанов','Николаев','Орлов','Андреев','Макаров','Никитин','Захаров','Зайцев','Соловьёв',
         'Борисов','Яковлев','Григорьев','Романов','Воробьёв','Сергеев','Фролов','Дмитриев',
         'Королёв','Гусев','Киселёв','Ильин','Белов'])[1 + floor(random()::numeric*40)::int] AS sur
  WHERE d.id IS NOT NULL) x;

-- =====================================================================
-- 6. EQUIPMENT: 3 модели разной стоимости; 80% филиалов — аппараты 7–10 лет
-- =====================================================================
CREATE TABLE med_gen.equipment AS
SELECT row_number() OVER (ORDER BY p.branch_id, m.k) AS equipment_id,
       p.branch_id, m.eq_type, p.old_equipment,
       CASE WHEN m.eq_type = 'КТ' THEN 'Canon Aquilion Lightning 80'
            WHEN random()::numeric < 0.5 THEN 'Siemens Magnetom Aera 1.5T'
            ELSE 'Philips Ingenia 1.5T' END AS model,
       CASE WHEN p.old_equipment THEN DATE '2016-11-01' + (floor(random()::numeric * 1090))::int
            ELSE DATE '2021-05-01' + (floor(random()::numeric * 540))::int END AS commissioning_date
FROM med_gen.branch_profile p
CROSS JOIN LATERAL (
  SELECT k, CASE WHEN k <= p.n_mri THEN 'МРТ' ELSE 'КТ' END AS eq_type
  FROM generate_series(1, p.n_mri + p.has_ct::int) AS k) m;

ALTER TABLE med_gen.equipment ADD COLUMN purchase_cost NUMERIC;
UPDATE med_gen.equipment SET purchase_cost = round(
  CASE model WHEN 'Siemens Magnetom Aera 1.5T' THEN 125000000
             WHEN 'Philips Ingenia 1.5T'       THEN 95000000
             ELSE 48000000 END
  * CASE WHEN old_equipment THEN 0.62 ELSE 0.85 END   -- раньше аппараты стоили дешевле (курс)
  * (0.95 + 0.1 * random()::numeric), -4);

-- Простои: старые аппараты ломаются чаще и дольше; ремонт стоит денег
CREATE TABLE med_gen.equipment_downtime AS
SELECT e.equipment_id, e.branch_id, s.d_start,
       s.d_start + (CASE WHEN e.old_equipment THEN 3 + floor(random()::numeric*13) ELSE 1 + floor(random()::numeric*4) END)::int AS d_end,
       round(CASE WHEN e.eq_type = 'МРТ'
                  THEN (CASE WHEN e.old_equipment THEN 1500000 + random()::numeric*2500000 ELSE 400000 + random()::numeric*600000 END)
                  ELSE (CASE WHEN e.old_equipment THEN 700000 + random()::numeric*1300000 ELSE 200000 + random()::numeric*300000 END) END, -3) AS repair_cost,
       'плановый/аварийный ремонт'::text AS reason
FROM med_gen.equipment e
CROSS JOIN LATERAL (
  SELECT (m::date + (floor(random()::numeric*25))::int) AS d_start, random()::numeric AS u
  FROM generate_series(DATE '2024-01-01', DATE '2026-11-01', INTERVAL '1 month') m) s
WHERE s.u < CASE WHEN e.old_equipment THEN 0.13 ELSE 0.03 END;

-- 5 филиалов «простой МРТ»: единственный МРТ стоит 120–180 дней
INSERT INTO med_gen.equipment_downtime
SELECT DISTINCT ON (p.branch_id) e.equipment_id, p.branch_id, p.shock_date,
       p.shock_date + (120 + floor(random()::numeric*60))::int,
       round(6000000 + random()::numeric*4000000, -3), 'длительный простой МРТ'
FROM med_gen.branch_profile p JOIN med_gen.equipment e USING (branch_id)
WHERE p.shock_type = 'простой МРТ' AND e.eq_type = 'МРТ'
ORDER BY p.branch_id, e.equipment_id;

-- 3 старых аппарата прямо сейчас на обслуживании
INSERT INTO med_gen.equipment_downtime
SELECT e.equipment_id, e.branch_id, DATE '2026-11-10' + (floor(random()::numeric*10))::int, DATE '2026-12-15',
       round(2000000 + random()::numeric*2000000, -3), 'ремонт (идёт сейчас)'
FROM med_gen.equipment e
WHERE e.old_equipment AND e.branch_id NOT IN (SELECT branch_id FROM med_gen.equipment_downtime WHERE d_end >= DATE '2026-11-01')
ORDER BY random() LIMIT 3;

INSERT INTO med_base.Equipment (equipment_id, branch_id, equipment_type, model, commissioning_date, equipment_status, purchase_cost)
SELECT e.equipment_id, e.branch_id, e.eq_type, e.model, e.commissioning_date,
       CASE WHEN EXISTS (SELECT 1 FROM med_gen.equipment_downtime t
                         WHERE t.equipment_id = e.equipment_id AND DATE '2026-11-25' BETWEEN t.d_start AND t.d_end)
            THEN 'На обслуживании' ELSE 'Работает' END,
       e.purchase_cost
FROM med_gen.equipment e;

-- =====================================================================
-- 7. ЗАГРУЗКА АППАРАТОВ ПО ДНЯМ (нормальное распределение)
-- =====================================================================
CREATE TABLE med_gen.machine_day AS
WITH days AS (
  SELECT d::date AS d,
         (ARRAY[0.80,1.00,1.05,1.05,0.92,0.92,0.88,0.90,1.05,1.10,1.08,0.98])[extract(month FROM d)::int] AS season,
         CASE extract(isodow FROM d) WHEN 6 THEN 0.90 WHEN 7 THEN 0.75 ELSE 1.05 END AS dow,
         1 + 0.04 * (d::date - DATE '2024-01-01') / 365.0 AS trend
  FROM generate_series(DATE '2024-01-01', DATE '2026-11-30', INTERVAL '1 day') d
),
base AS (
  SELECT e.equipment_id, e.branch_id, e.eq_type, dd.d,
         p.base_load * CASE WHEN e.eq_type = 'КТ' THEN 0.9 ELSE 1 END * dd.season * dd.dow * dd.trend AS mu_plan,
         CASE WHEN p.shock_type = 'конкуренты' AND dd.d >= p.shock_date
                THEN 1 - 0.32 * least(1, (dd.d - p.shock_date) / 180.0)
              WHEN p.shock_type = 'отмена ОМС' AND dd.d >= p.shock_date
                THEN 0.72
              ELSE 1 END AS shock_k,
         EXISTS (SELECT 1 FROM med_gen.equipment_downtime t
                 WHERE t.equipment_id = e.equipment_id AND dd.d BETWEEN t.d_start AND t.d_end) AS is_down
  FROM med_gen.equipment e
  JOIN med_gen.branch_profile p USING (branch_id)
  CROSS JOIN days dd
)
SELECT equipment_id, branch_id, eq_type, d, mu_plan,
       CASE WHEN is_down THEN 0
            ELSE greatest(0, round(mu_plan * shock_k * (1 + 0.12 * med_gen.z())))::int END AS studies
FROM base;

-- =====================================================================
-- 8. ОБРАЩЕНИЯ (приходы): ~35 пациентов на 40 исследований
--    часть пациентов делает 2 исследования за приход
-- =====================================================================
CREATE TABLE med_gen.enc AS
SELECT row_number() OVER () AS enc_key,
       md.branch_id, md.equipment_id, md.eq_type, md.d,
       CASE WHEN k <= md.studies - round(md.studies / 1.143) THEN 2 ELSE 1 END AS n_studies,
       random()::numeric AS u_pay, random()::numeric AS u_ret, random()::numeric AS u_gap1, random()::numeric AS u_gap2,
       random()::numeric AS u_br, random()::numeric AS u_br2, random()::numeric AS u_pick, random()::numeric AS u_ord
FROM med_gen.machine_day md
CROSS JOIN LATERAL generate_series(1, round(md.studies / 1.143)::int) AS k
WHERE md.studies > 0;

-- Источник оплаты: структура зависит от региона и даты отмены ОМС
ALTER TABLE med_gen.enc ADD COLUMN pay TEXT;
UPDATE med_gen.enc e SET pay = CASE
    WHEN r.cash_only THEN 'Касса'
    WHEN r.omc_cut_date IS NOT NULL AND e.d >= r.omc_cut_date THEN
         CASE WHEN e.u_pay < 0.27 THEN 'ДМС' WHEN e.u_pay < 0.96 THEN 'Касса' ELSE 'Другое' END
    ELSE CASE WHEN e.u_pay < 0.38 THEN 'ОМС'
              WHEN e.u_pay < 0.38 + CASE WHEN r.price_coef >= 1.3 THEN 0.27 ELSE 0.17 END THEN 'ДМС'
              WHEN e.u_pay < 0.97 THEN 'Касса' ELSE 'Другое' END END
FROM med_gen.branch_profile p JOIN med_gen.regions r USING (region)
WHERE p.branch_id = e.branch_id;

-- Повторные визиты: ~37% пациентов возвращаются за 2 года, ~10% — за полгода,
-- 80% — в тот же филиал, ОМС-пациенты возвращаются чаще
ALTER TABLE med_gen.enc ADD COLUMN is_ret BOOLEAN, ADD COLUMN target_d DATE, ADD COLUMN src_branch INT;
UPDATE med_gen.enc SET
  target_d = d - CASE WHEN u_gap1 < 0.22 THEN 14 + floor(u_gap2 * 166) ELSE 181 + floor(u_gap2 * 549) END::int;
UPDATE med_gen.enc SET is_ret = (u_ret < 0.45 AND target_d >= DATE '2024-01-01');

-- Филиал первого визита для «вернувшихся»: 80% тот же, иначе другой в регионе (или любой)
CREATE TABLE med_gen.branch_alt AS
SELECT a.branch_id, b.branch_id AS alt_branch,
       row_number() OVER (PARTITION BY a.branch_id ORDER BY b.branch_id) - 1 AS alt_idx,
       count(*) OVER (PARTITION BY a.branch_id) AS n_alt
FROM med_gen.branch_profile a JOIN med_gen.branch_profile b
  ON a.region = b.region AND a.branch_id <> b.branch_id;

UPDATE med_gen.enc e SET src_branch = CASE
    WHEN e.u_br < 0.8 THEN e.branch_id
    ELSE coalesce(
      (SELECT ba.alt_branch FROM med_gen.branch_alt ba
       WHERE ba.branch_id = e.branch_id AND ba.alt_idx = floor(e.u_br2 * ba.n_alt)),
      1 + ((e.branch_id - 1 + 1 + floor(e.u_br2 * 59)::int) % 60)) END
WHERE e.is_ret;

-- Кандидаты: первые визиты, ОМС стоят первыми (чтобы ОМС возвращались чаще)
CREATE TABLE med_gen.cand AS
SELECT branch_id, d, enc_key, pay,
       row_number() OVER (PARTITION BY branch_id, d ORDER BY (pay = 'ОМС') DESC, u_ord) AS rn,
       count(*) OVER (PARTITION BY branch_id, d) AS n
FROM med_gen.enc WHERE NOT is_ret;
CREATE INDEX ON med_gen.cand (branch_id, d, rn);

ALTER TABLE med_gen.enc ADD COLUMN origin_key BIGINT;
UPDATE med_gen.enc e SET origin_key = c.enc_key
FROM (SELECT DISTINCT branch_id, d, n FROM med_gen.cand) cn
JOIN med_gen.cand c ON c.branch_id = cn.branch_id AND c.d = cn.d
WHERE e.is_ret AND cn.branch_id = e.src_branch AND cn.d = e.target_d
  AND c.rn = 1 + floor(power(e.u_pick, 1.8) * cn.n)::int;

UPDATE med_gen.enc SET is_ret = false WHERE is_ret AND origin_key IS NULL;

-- Номера пациентов
ALTER TABLE med_gen.enc ADD COLUMN patient_id INT, ADD COLUMN encounter_id INT;
WITH n AS (SELECT enc_key, row_number() OVER (ORDER BY d, enc_key) AS pid FROM med_gen.enc WHERE NOT is_ret)
UPDATE med_gen.enc e SET patient_id = n.pid FROM n WHERE n.enc_key = e.enc_key;

UPDATE med_gen.enc e SET patient_id = o.patient_id,
  pay = CASE WHEN r.cash_only THEN 'Касса'
             WHEN o.pay = 'ОМС' AND r.omc_cut_date IS NOT NULL AND e.d >= r.omc_cut_date THEN 'Касса'
             ELSE o.pay END
FROM med_gen.enc o, med_gen.branch_profile p, med_gen.regions r
WHERE e.is_ret AND o.enc_key = e.origin_key AND p.branch_id = e.branch_id AND r.region = p.region;

WITH n AS (SELECT enc_key, row_number() OVER (ORDER BY d, enc_key) AS eid FROM med_gen.enc)
UPDATE med_gen.enc e SET encounter_id = n.eid FROM n WHERE n.enc_key = e.enc_key;

-- =====================================================================
-- 9. PATIENTS
-- =====================================================================
INSERT INTO med_base.Patients (patient_id, registration_date, acquisition_channel, gender, birth_year)
OVERRIDING SYSTEM VALUE
SELECT patient_id, d,
       CASE pay WHEN 'ОМС' THEN 'Направление по ОМС'
                WHEN 'ДМС' THEN 'Страховая компания'
                WHEN 'Другое' THEN 'Другое'
                ELSE (ARRAY['Сайт','Агрегатор','Рекомендация','Реклама','Направление врача'])[1 + floor(random()::numeric*5)::int] END,
       CASE WHEN random()::numeric < 0.56 THEN 'Ж' ELSE 'М' END,
       least(2008, greatest(1935, round(1976 + 15 * med_gen.z())))::smallint
FROM med_gen.enc WHERE NOT is_ret;

SELECT setval(pg_get_serial_sequence('med_base.patients', 'patient_id'), (SELECT max(patient_id) FROM med_base.Patients));

-- =====================================================================
-- 10. ENCOUNTERS
-- =====================================================================
INSERT INTO med_base.Encounters (encounter_id, patient_id, branch_id, encounter_date)
OVERRIDING SYSTEM VALUE
SELECT encounter_id, patient_id, branch_id, d FROM med_gen.enc ORDER BY encounter_id;

SELECT setval(pg_get_serial_sequence('med_base.encounters', 'encounter_id'), (SELECT max(encounter_id) FROM med_base.Encounters));

-- =====================================================================
-- 11. PATIENT VISITS (одна строка = одно исследование)
--     encounter_id оставляем пустым; приход = пациент + филиал + дата
-- =====================================================================
INSERT INTO med_base.PatientVisits
  (patient_id, branch_id, doctor_id, service_id, encounter_id, equipment_id,
   visit_date, revenue_amount, paid_amount, payment_source)
SELECT v.patient_id, v.branch_id,
       CASE WHEN ds.switch_date IS NOT NULL AND v.d >= ds.switch_date THEN ds.doc_new ELSE ds.doc_old END,
       sw.service_id, NULL, v.equipment_id, v.d,
       rv.revenue,
       CASE WHEN v.u_paid < v.p_paid THEN rv.revenue ELSE 0 END,
       v.pay
FROM (
  SELECT e.patient_id, e.branch_id, e.equipment_id, e.eq_type, e.d, e.pay,
         random()::numeric AS u_svc, random()::numeric AS u_doc, random()::numeric AS u_paid, random()::numeric AS u_price,
         -- вероятность, что исследование уже оплачено (на 25.11.2026)
         CASE e.pay
           WHEN 'Касса' THEN 1.0
           WHEN 'Другое' THEN 0.95
           WHEN 'ДМС' THEN CASE WHEN e.d >= DATE '2026-11-01' THEN 0.5
                                WHEN e.d >= DATE '2026-10-01' THEN 0.85 ELSE 0.98 END
           ELSE CASE WHEN e.d >= DATE '2026-11-01' THEN 0.10
                     WHEN e.d >= DATE '2026-10-01' THEN 0.40
                     WHEN e.d >= DATE '2026-09-01' THEN 0.70
                     WHEN e.d >= DATE '2026-08-01' THEN 0.85
                     ELSE CASE WHEN r.omc_bad_payer THEN 0.78 ELSE 0.95 END END
         END AS p_paid,
         r.price_coef, r.cash_only
  FROM med_gen.enc e
  JOIN med_gen.branch_profile p USING (branch_id)
  JOIN med_gen.regions r ON r.region = p.region
  CROSS JOIN LATERAL generate_series(1, e.n_studies) AS s(k)
) v
JOIN med_gen.service_weights sw
  ON sw.service_type = v.eq_type AND v.u_svc >= sw.lo AND v.u_svc < sw.hi
JOIN med_gen.doctor_slots ds
  ON ds.branch_id = v.branch_id AND v.u_doc >= ds.lo AND v.u_doc < ds.hi
CROSS JOIN LATERAL (
  SELECT round(sw.standard_price * v.price_coef
               * CASE v.pay WHEN 'ОМС' THEN 0.60 WHEN 'ДМС' THEN 1.10 WHEN 'Другое' THEN 0.90 ELSE 1.0 END
               * CASE WHEN v.cash_only THEN 1.15 ELSE 1 END
               * power(1.07, extract(year FROM v.d) - 2024)
               * 0.85 * (0.97 + 0.06 * v.u_price) / 10) * 10 AS revenue
) rv;

-- =====================================================================
-- 12. ПОМЕСЯЧНЫЕ ИТОГИ ФИЛИАЛОВ (служебные — для персонала, затрат, прогноза)
-- =====================================================================
CREATE TABLE med_gen.branch_month AS
SELECT b.branch_id, m::date AS period_month,
       coalesce(v.studies, 0) AS studies,
       coalesce(v.mri_studies, 0) AS mri_studies,
       coalesce(v.revenue, 0) AS revenue,
       coalesce(v.noncash_rev, 0) AS cash_dms_rev,
       coalesce(np.new_patients, 0) AS new_patients
FROM med_gen.branch_profile b
CROSS JOIN generate_series(DATE '2024-01-01', DATE '2026-11-01', INTERVAL '1 month') m
LEFT JOIN (
  SELECT branch_id, date_trunc('month', visit_date)::date AS pm, count(*) AS studies,
         count(*) FILTER (WHERE e.equipment_type = 'МРТ') AS mri_studies,
         sum(revenue_amount) AS revenue,
         sum(revenue_amount) FILTER (WHERE payment_source IN ('Касса','ДМС')) AS noncash_rev
  FROM med_base.PatientVisits pv JOIN med_base.Equipment e USING (equipment_id, branch_id)
  GROUP BY 1, 2) v ON v.branch_id = b.branch_id AND v.pm = m::date
LEFT JOIN (
  SELECT branch_id, date_trunc('month', d)::date AS pm, count(*) AS new_patients
  FROM med_gen.enc WHERE NOT is_ret GROUP BY 1, 2) np ON np.branch_id = b.branch_id AND np.pm = m::date;

-- =====================================================================
-- 13. MONTHLY STAFFING: ~27 сотрудников (22 / 27 / 31 в зависимости от числа аппаратов)
-- =====================================================================
CREATE TABLE med_gen.staff_plan AS
SELECT p.branch_id, c.cat, c.ord,
       CASE c.cat
         WHEN 'Врачи' THEN p.n_doctors
         WHEN 'Операторы' THEN 2 * (p.n_mri + p.has_ct::int) + 1
         WHEN 'Менеджеры' THEN CASE WHEN p.n_mri + p.has_ct::int = 1 THEN 2 ELSE 3 END
         WHEN 'Управленческий персонал' THEN CASE WHEN p.n_mri + p.has_ct::int = 1 THEN 2 ELSE 3 END
       END AS headcount,
       c.base_salary
FROM med_gen.branch_profile p
CROSS JOIN (VALUES ('Врачи',1,102000),('Администраторы',2,33000),('Операторы',3,48000),
                   ('Менеджеры',4,41000),('Управленческий персонал',5,82000)) c(cat, ord, base_salary);

UPDATE med_gen.staff_plan s SET headcount =
  CASE WHEN p.n_mri + p.has_ct::int = 1 THEN 22 WHEN p.n_mri + p.has_ct::int = 2 THEN 27 ELSE 31 END
  - (SELECT sum(headcount) FROM med_gen.staff_plan s2 WHERE s2.branch_id = s.branch_id AND s2.cat <> 'Администраторы')
FROM med_gen.branch_profile p
WHERE p.branch_id = s.branch_id AND s.cat = 'Администраторы';

INSERT INTO med_base.MonthlyStaffing
  (branch_id, period_month, staff_category, contract_fte, salary_accrued, salary_paid, bonus_amount)
SELECT x.branch_id, x.period_month, x.cat, x.fte,
       x.base + x.bonus,
       CASE WHEN x.period_month = DATE '2026-11-01' THEN round(x.base * 0.45, 2) ELSE x.base + x.bonus END,
       x.bonus
FROM (
  SELECT s.branch_id, bm.period_month, s.cat,
         round(s.headcount * (0.92 + 0.08 * random()::numeric), 2) AS fte,
         round(s.headcount * s.base_salary * r.salary_coef
               * power(1.08, extract(year FROM bm.period_month) - 2024), 2) AS base,
         round(CASE WHEN s.cat = 'Менеджеры' THEN bm.new_patients * 80 * r.salary_coef
                    ELSE s.headcount * s.base_salary * r.salary_coef
                         * power(1.08, extract(year FROM bm.period_month) - 2024)
                         * CASE p.load_class WHEN 'перегружен' THEN 0.15 WHEN 'средний' THEN 0.08 ELSE 0.03 END
               END, 2) AS bonus
  FROM med_gen.staff_plan s
  JOIN med_gen.branch_profile p USING (branch_id)
  JOIN med_gen.regions r ON r.region = p.region
  JOIN med_gen.branch_month bm ON bm.branch_id = s.branch_id
) x
ORDER BY x.branch_id, x.period_month;

-- =====================================================================
-- 14. MONTHLY COSTS
-- =====================================================================
CREATE TABLE med_gen.costs_calc AS
SELECT bm.branch_id, bm.period_month,
       (SELECT sum(salary_accrued) FROM med_base.MonthlyStaffing ms
        WHERE ms.branch_id = bm.branch_id AND ms.period_month = bm.period_month) AS c_salary,
       round(p.rent_base * power(1.06, extract(year FROM bm.period_month) - 2024), 2) AS c_rent,
       round((150000 + 70000 * random()::numeric) * r.price_coef, 2) AS c_upkeep,
       -- обслуживание: старые аппараты дороже (запчасти, гелий) + ремонты по простоям
       round(r.material_coef * (
          (SELECT sum(CASE WHEN e.eq_type = 'МРТ' THEN (CASE WHEN e.old_equipment THEN 770000 ELSE 510000 END)
                           ELSE (CASE WHEN e.old_equipment THEN 340000 ELSE 210000 END) END)
           FROM med_gen.equipment e WHERE e.branch_id = bm.branch_id) * (0.95 + 0.1 * random()::numeric)
          + coalesce((SELECT sum(t.repair_cost) FROM med_gen.equipment_downtime t
                      WHERE t.branch_id = bm.branch_id AND date_trunc('month', t.d_start) = bm.period_month), 0)), 2) AS c_maint,
       round(r.material_coef * (bm.mri_studies * 550 + (bm.studies - bm.mri_studies) * 720)
             * power(1.06, extract(year FROM bm.period_month) - 2024), 2) AS c_materials,
       round((50000 + 95000 * (p.n_mri + p.has_ct::int)) * (0.9 + 0.2 * random()::numeric)
             * CASE WHEN extract(month FROM bm.period_month) IN (12,1,2) THEN 1.2 ELSE 1 END, 2) AS c_util,
       round(bm.cash_dms_rev * 0.018 + 100000 * r.price_coef, 2) AS c_admin,   -- банк + администрирование
       round((75000 + 130000 * random()::numeric) * r.price_coef, 2) AS c_other         -- услуги сторонних организаций
FROM med_gen.branch_month bm
JOIN med_gen.branch_profile p USING (branch_id)
JOIN med_gen.regions r ON r.region = p.region;

INSERT INTO med_base.MonthlyCosts (branch_id, period_month, cost_category, cost_amount)
SELECT branch_id, period_month, cat, amt
FROM med_gen.costs_calc
CROSS JOIN LATERAL (VALUES
  ('Зарплата', c_salary), ('Аренда', c_rent), ('Содержание центра', c_upkeep),
  ('Обслуживание оборудования', c_maint), ('Расходные материалы', c_materials),
  ('Коммунальные расходы', c_util), ('Административные расходы', c_admin), ('Прочее', c_other)) v(cat, amt)
ORDER BY branch_id, period_month;

-- =====================================================================
-- 15. ПРОГНОЗ (med_analytics.monthly_branch_forecast)
--     План строится «как будто всё идёт как обычно»: без конкурентов,
--     без отмены ОМС, без долгих простоев МРТ. Поэтому у 15 филиалов он завышен.
-- =====================================================================
CREATE TABLE med_gen.forecast_calc AS
WITH plan_vol AS (   -- плановое число исследований: обычная загрузка, обычные простои
  SELECT md.branch_id, date_trunc('month', md.d)::date AS period_month,
         sum(md.mu_plan * CASE WHEN e.old_equipment THEN 0.96 ELSE 0.995 END) AS plan_studies
  FROM med_gen.machine_day md JOIN med_gen.equipment e USING (equipment_id) GROUP BY 1, 2
),
act AS (
  SELECT branch_id, date_trunc('month', visit_date)::date AS period_month, avg(revenue_amount) AS price
  FROM med_base.PatientVisits GROUP BY 1, 2
),
plan_price AS (      -- средний чек: тот же месяц прошлого года + индексация 7%; в 2024 — средний за 2024
  SELECT a.branch_id, a.period_month,
         coalesce(prev.price * 1.07,
                  avg(a.price) FILTER (WHERE a.period_month < DATE '2025-01-01') OVER (PARTITION BY a.branch_id)) AS price
  FROM act a
  LEFT JOIN act prev ON prev.branch_id = a.branch_id AND prev.period_month = (a.period_month - INTERVAL '1 year')::date
),
big_repairs AS (     -- внеплановые крупные ремонты в план не попадают
  SELECT branch_id, date_trunc('month', d_start)::date AS period_month, sum(repair_cost) AS amt
  FROM med_gen.equipment_downtime WHERE reason <> 'плановый/аварийный ремонт' GROUP BY 1, 2
),
plan_cost AS (       -- затраты: факт, но материалы — по плановому объёму
  SELECT cc.branch_id, cc.period_month,
         cc.c_salary + cc.c_rent + cc.c_upkeep + cc.c_maint + cc.c_util + cc.c_admin + cc.c_other
         - coalesce(br.amt, 0)
         + pv.plan_studies * cc.c_materials / nullif(bm.studies, 0) AS cost_plan
  FROM med_gen.costs_calc cc
  JOIN med_gen.branch_month bm USING (branch_id, period_month)
  JOIN plan_vol pv USING (branch_id, period_month)
  LEFT JOIN big_repairs br USING (branch_id, period_month)
)
SELECT pv.branch_id, pv.period_month,
       round(pv.plan_studies * (1 + 0.03 * med_gen.z()))::int AS visits_count,
       round(pp.price * (1 + 0.015 * med_gen.z()), 2) AS avg_price,
       pc.cost_plan * (1 + 0.015 * med_gen.z()) AS cost_plan
FROM plan_vol pv
JOIN plan_price pp USING (branch_id, period_month)
JOIN plan_cost pc USING (branch_id, period_month);

INSERT INTO med_analytics.monthly_branch_forecast
  (branch_id, period_month, profitability_group, previous_profitability_group,
   visits_count, average_visit_price, estimated_profit)
SELECT branch_id, period_month, grp,
       lag(grp) OVER (PARTITION BY branch_id ORDER BY period_month),
       visits_count, avg_price, est_profit
FROM (
  SELECT f.*, round(f.visits_count * f.avg_price - f.cost_plan, 2) AS est_profit,
         ntile(4) OVER (PARTITION BY f.period_month ORDER BY f.visits_count * f.avg_price - f.cost_plan DESC) AS grp
  FROM med_gen.forecast_calc f) x
ORDER BY branch_id, period_month;

-- =====================================================================
-- 16. УБОРКА: большие служебные таблицы больше не нужны
-- =====================================================================
DROP TABLE med_gen.machine_day, med_gen.enc, med_gen.cand, med_gen.branch_alt;
ANALYZE;

-- «Ответы» остаются в med_gen: regions, branch_profile, equipment, equipment_downtime.
-- Чтобы удалить их, раскомментируйте:
-- DROP SCHEMA med_gen CASCADE;
