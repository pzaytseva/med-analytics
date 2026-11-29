CREATE SCHEMA IF NOT EXISTS med_base;						
CREATE SCHEMA IF NOT EXISTS med_analytics;						
						
SET search_path TO med_base, med_analytics;						
						
-- БАЗОВАЯ СХЕМА: med_base						
						
-- 1. Branches — филиалы						
-- ============================================================						
CREATE TABLE med_base.Branches (						
branch_id INT NOT NULL,						
branch_name VARCHAR(100) NOT NULL,						
city VARCHAR(100) NOT NULL,						
opening_date DATE NULL,						
region VARCHAR(100) NULL;						
branch_status VARCHAR(30) NOT NULL,						
CONSTRAINT pk_branches PRIMARY KEY (branch_id),						
CONSTRAINT chk_branches_status						
CHECK (branch_status IN ('Действует', 'Временно приостановлен', 'Закрыт'))						
);						
						
-- ============================================================						
-- 2. Equipment — оборудование						
-- ============================================================						
CREATE TABLE med_base.Equipment (						
equipment_id INT NOT NULL,						
branch_id INT NOT NULL,						
equipment_type VARCHAR(50) NOT NULL,						
model VARCHAR(100) NULL,						
commissioning_date DATE NULL,						
equipment_status VARCHAR(30) NOT NULL,						
purchase_cost DECIMAL(12,2) NULL,						
CONSTRAINT pk_equipment PRIMARY KEY (equipment_id),						
CONSTRAINT fk_equipment_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT chk_equipment_type						
CHECK (equipment_type IN ('МРТ', 'КТ', 'Другое')),						
CONSTRAINT chk_equipment_status						
CHECK (equipment_status IN ('Работает', 'На обслуживании', 'Выведен из эксплуатации')),						
CONSTRAINT chk_equipment_cost						
CHECK (purchase_cost IS NULL OR purchase_cost >= 0)						
);						
						
CREATE INDEX idx_equipment_branch ON med_base.Equipment (branch_id);						
						
-- ============================================================						
-- 3. Services — медицинские услуги						
-- ============================================================						
CREATE TABLE med_base.Services (						
service_id INT NOT NULL,						
service_name VARCHAR(100) NOT NULL,						
service_type VARCHAR(50) NOT NULL,						
service_category VARCHAR(50) NULL,						
standard_duration_min INT NOT NULL,						
standard_price DECIMAL(10,2) NOT NULL,						
is_active BOOLEAN NOT NULL DEFAULT TRUE,						
CONSTRAINT pk_services PRIMARY KEY (service_id),						
CONSTRAINT chk_services_type						
CHECK (service_type IN ('МРТ', 'КТ', 'УЗИ', 'Консультация', 'Другое')),						
CONSTRAINT chk_services_duration						
CHECK (standard_duration_min > 0),						
CONSTRAINT chk_services_price						
CHECK (standard_price >= 0)						
);						
						
CREATE INDEX idx_services_type ON med_base.Services (service_type);						
						
-- ============================================================						
-- 4. Doctors — врачи						
-- ============================================================						
CREATE TABLE med_base.Doctors (						
doctor_id INT NOT NULL,						
full_name VARCHAR(150) NOT NULL,						
specialisation VARCHAR(100) NOT NULL,						
employment_status VARCHAR(30) NOT NULL,						
CONSTRAINT pk_doctors PRIMARY KEY (doctor_id),						
CONSTRAINT chk_doctors_status						
CHECK (employment_status IN ('Работает', 'Не работает'))						
);						
						
-- ============================================================						
-- 5. Patients — пациенты						
-- ============================================================						
CREATE TABLE med_base.Patients (						
patient_id INT GENERATED ALWAYS AS IDENTITY,						
registration_date DATE NOT NULL,						
acquisition_channel VARCHAR(50) NULL,						
gender VARCHAR(10) NULL,						
birth_year SMALLINT NULL,						
CONSTRAINT pk_patients PRIMARY KEY (patient_id)						
);						
						
CREATE INDEX idx_patients_registration						
ON med_base.Patients (registration_date);						
CREATE INDEX idx_patients_acquisition						
ON med_base.Patients (acquisition_channel);						
						
-- ============================================================						
-- 6. PatientVisits — визиты пациентов						
-- ============================================================						
						
CREATE TABLE med_base.PatientVisits (						
visit_id INT GENERATED ALWAYS AS IDENTITY,						
patient_id INT NOT NULL,						
branch_id INT NOT NULL,						
doctor_id INT NOT NULL,						
service_id INT NOT NULL,						
-- Новые поля для связи						
encounter_id INT NULL, -- тип INT (совпадает с Encounters)						
equipment_id INT NULL, -- тип INT (совпадает с Equipment)						
visit_date DATE NOT NULL,						
revenue_amount DECIMAL(12,2) NULL,						
paid_amount DECIMAL(12,2) NULL,						
payment_source VARCHAR(30) NOT NULL,						
						
-- Первичный ключ						
CONSTRAINT pk_patient_visits PRIMARY KEY (visit_id),						
-- Уникальность для связи 1:1 (один визит = один encounter)						
CONSTRAINT uq_patientvisits_encounter UNIQUE (encounter_id),						
						
-- Старые внешние ключи (связи)						
CONSTRAINT fk_visits_patient						
FOREIGN KEY (patient_id) REFERENCES med_base.Patients (patient_id),						
CONSTRAINT fk_visits_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT fk_visits_doctor						
FOREIGN KEY (doctor_id) REFERENCES med_base.Doctors (doctor_id),						
CONSTRAINT fk_visits_service						
FOREIGN KEY (service_id) REFERENCES med_base.Services (service_id),						
-- Новые внешние ключи						
CONSTRAINT fk_visits_encounter						
FOREIGN KEY (encounter_id) REFERENCES med_base.Encounters (encounter_id)						
ON DELETE SET NULL ON UPDATE CASCADE,						
CONSTRAINT fk_visits_equipment						
FOREIGN KEY (equipment_id) REFERENCES med_base.Equipment (equipment_id)						
ON DELETE SET NULL ON UPDATE CASCADE,						
						
-- Проверки (CHECK), которые у вас сломались в старом скрипте						
CONSTRAINT chk_visits_payment_source						
CHECK (payment_source IN ('ОМС', 'ДМС', 'Касса', 'Другое')),						
CONSTRAINT chk_visits_revenue						
CHECK (revenue_amount IS NULL OR revenue_amount >= 0),						
CONSTRAINT chk_visits_paid						
CHECK (paid_amount IS NULL OR paid_amount >= 0)						
);						
						
-- Возвращаем индексы для быстрой работы аналитики						
CREATE INDEX idx_visits_patient_date ON med_base.PatientVisits (patient_id, visit_date);						
CREATE INDEX idx_visits_branch_date ON med_base.PatientVisits (branch_id, visit_date);						
CREATE INDEX idx_visits_doctor_date ON med_base.PatientVisits (doctor_id, visit_date);						
CREATE INDEX idx_visits_service_date ON med_base.PatientVisits (service_id, visit_date);						
CREATE INDEX idx_visits_payment_source ON med_base.PatientVisits (payment_source);						
-- Новые индексы для оборудования и случаев (нужны для вопросов 4 и 5)						
CREATE INDEX idx_visits_encounter_id ON med_base.PatientVisits (encounter_id);						
CREATE INDEX idx_visits_equipment_id ON med_base.PatientVisits (equipment_id);						
-- ============================================================						
-- 7. MonthlyCosts — ежемесячные расходы						
-- ============================================================						
CREATE TABLE med_base.MonthlyCosts (						
cost_id INT GENERATED ALWAYS AS IDENTITY,						
branch_id INT NOT NULL,						
period_month DATE NOT NULL,						
cost_category VARCHAR(50) NOT NULL,						
cost_amount DECIMAL(12,2) NOT NULL,						
CONSTRAINT pk_monthly_costs PRIMARY KEY (cost_id),						
CONSTRAINT fk_costs_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT chk_costs_category						
CHECK (cost_category IN (						
Зарплата',						
Содержание центра',						
Аренда',						
Обслуживание оборудования',						
Расходные материалы',						
Коммунальные расходы',						
Административные расходы',						
Прочее'						
)),						
CONSTRAINT chk_costs_amount						
CHECK (cost_amount >= 0),						
CONSTRAINT chk_costs_month_first_day						
CHECK (EXTRACT(DAY FROM period_month) = 1),						
CONSTRAINT uq_costs_natural						
UNIQUE (branch_id, period_month, cost_category)						
);						
						
CREATE INDEX idx_costs_period ON med_base.MonthlyCosts (period_month);						
						
-- ============================================================						
-- 8. MonthlyStaffing — ежемесячный персонал						
-- ============================================================						
CREATE TABLE med_base.MonthlyStaffing (						
staffing_id INT GENERATED ALWAYS AS IDENTITY,						
branch_id INT NOT NULL,						
period_month DATE NOT NULL,						
staff_category VARCHAR(50) NOT NULL,						
contract_fte DECIMAL(6,2) NOT NULL,						
salary_accrued DECIMAL(12,2) NOT NULL,						
salary_paid DECIMAL(12,2) NOT NULL,						
bonus_amount DECIMAL(12,2) NOT NULL,						
CONSTRAINT pk_monthly_staffing PRIMARY KEY (staffing_id),						
CONSTRAINT fk_staffing_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT chk_staffing_category						
CHECK (staff_category IN (						
Врачи', 'Администраторы', 'Операторы',						
Менеджеры', 'Управленческий персонал'						
)),						
CONSTRAINT chk_staffing_fte						
CHECK (contract_fte >= 0),						
CONSTRAINT chk_staffing_salary						
CHECK (salary_accrued >= 0 AND salary_paid >= 0 AND bonus_amount >= 0),						
CONSTRAINT chk_staffing_bonus_le_accrued						
CHECK (bonus_amount <= salary_accrued),						
CONSTRAINT chk_staffing_month_first_day						
CHECK (EXTRACT(DAY FROM period_month) = 1),						
CONSTRAINT uq_staffing_natural						
UNIQUE (branch_id, period_month, staff_category)						
);						
						
CREATE INDEX idx_staffing_period ON med_base.MonthlyStaffing (period_month);						
						
-- ============================================================						
-- 9. Encounters — ежемесячный персонал						
-- ============================================================						
						
CREATE TABLE med_base.Encounters (						
encounter_id INT GENERATED ALWAYS AS IDENTITY,						
patient_id INT NOT NULL,						
branch_id INT NOT NULL,						
encounter_date DATE NOT NULL,						
CONSTRAINT pk_encounters PRIMARY KEY (encounter_id),						
CONSTRAINT fk_enc_patient						
FOREIGN KEY (patient_id) REFERENCES med_base.Patients (patient_id),						
CONSTRAINT fk_enc_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id)						
);						
						
-- ============================================================						
-- АНАЛИТИЧЕСКАЯ СХЕМА: med_analytics						
-- ============================================================						
						
-- ============================================================						
-- 10. MonthlyOperations — операционная деятельность						
-- ============================================================						
CREATE TABLE med_analytics.MonthlyOperations (						
operation_id INT GENERATED ALWAYS AS IDENTITY,						
branch_id INT NOT NULL,						
doctor_id INT NOT NULL,						
period_month DATE NOT NULL,						
service_id INT NOT NULL,						
examinations_count INT NOT NULL,						
CONSTRAINT pk_monthly_operations PRIMARY KEY (operation_id),						
CONSTRAINT fk_operations_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT fk_operations_doctor						
FOREIGN KEY (doctor_id) REFERENCES med_base.Doctors (doctor_id),						
CONSTRAINT fk_operations_service						
FOREIGN KEY (service_id) REFERENCES med_base.Services (service_id),						
CONSTRAINT chk_operations_count						
CHECK (examinations_count >= 0),						
CONSTRAINT chk_operations_month_first_day						
CHECK (EXTRACT(DAY FROM period_month) = 1),						
CONSTRAINT uq_operations_natural						
UNIQUE (branch_id, doctor_id, period_month, service_id)						
);						
						
CREATE INDEX idx_operations_branch_period						
ON med_analytics.MonthlyOperations (branch_id, period_month);						
CREATE INDEX idx_operations_period						
ON med_analytics.MonthlyOperations (period_month);						
CREATE INDEX idx_operations_doctor_period						
ON med_analytics.MonthlyOperations (doctor_id, period_month);						
CREATE INDEX idx_operations_service_period						
ON med_analytics.MonthlyOperations (service_id, period_month);						
						
-- ============================================================						
-- 11. MonthlyRevenue — ежемесячная выручка						
-- ============================================================						
CREATE TABLE med_analytics.MonthlyRevenue (						
revenue_id INT GENERATED ALWAYS AS IDENTITY,						
branch_id INT NOT NULL,						
period_month DATE NOT NULL,						
service_id INT NOT NULL,						
payment_source VARCHAR(30) NOT NULL,						
revenue_amount DECIMAL(12,2) NOT NULL,						
paid_amount DECIMAL(12,2) NOT NULL,						
CONSTRAINT pk_monthly_revenue PRIMARY KEY (revenue_id),						
CONSTRAINT fk_revenue_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT fk_revenue_service						
FOREIGN KEY (service_id) REFERENCES med_base.Services (service_id),						
CONSTRAINT chk_revenue_payment_source						
CHECK (payment_source IN ('ОМС', 'ДМС', 'Касса', 'Другое')),						
CONSTRAINT chk_revenue_amounts						
CHECK (revenue_amount >= 0 AND paid_amount >= 0),						
CONSTRAINT chk_revenue_month_first_day						
CHECK (EXTRACT(DAY FROM period_month) = 1),						
CONSTRAINT uq_revenue_natural						
UNIQUE (branch_id, period_month, service_id, payment_source)						
);						
						
CREATE INDEX idx_revenue_period ON med_analytics.MonthlyRevenue (period_month);						
CREATE INDEX idx_revenue_branch_period						
ON med_analytics.MonthlyRevenue (branch_id, period_month);						
						
-- ============================================================						
-- 12. MonthlyBranchForecast — прогнозная оценка филиала						
-- ============================================================						
CREATE TABLE IF NOT EXISTS med_analytics.monthly_branch_forecast (						
forecast_id INT GENERATED ALWAYS AS IDENTITY,						
branch_id INT NOT NULL,						
period_month DATE NOT NULL,						
profitability_group SMALLINT NOT NULL,						
previous_profitability_group SMALLINT NULL,						
visits_count INT NOT NULL,						
average_visit_price DECIMAL(12,2) NOT NULL,						
estimated_profit DECIMAL(14,2) NOT NULL,						
CONSTRAINT pk_monthly_branch_forecast PRIMARY KEY (forecast_id),						
CONSTRAINT fk_forecast_branch						
FOREIGN KEY (branch_id) REFERENCES med_base.Branches (branch_id),						
CONSTRAINT chk_forecast_group						
CHECK (profitability_group BETWEEN 1 AND 4),						
CONSTRAINT chk_forecast_prev_group						
CHECK (previous_profitability_group BETWEEN 1 AND 4						
OR previous_profitability_group IS NULL),						
CONSTRAINT chk_forecast_visits						
CHECK (visits_count >= 0),						
CONSTRAINT chk_forecast_avg_price						
CHECK (average_visit_price >= 0),						
CONSTRAINT chk_forecast_month_first_day						
CHECK (EXTRACT(DAY FROM period_month) = 1),						
CONSTRAINT uq_forecast_natural						
UNIQUE (branch_id, period_month)						
);						
						
CREATE INDEX IF NOT EXISTS idx_forecast_period						
ON med_analytics.monthly_branch_forecast (period_month);						
CREATE INDEX IF NOT EXISTS idx_forecast_group						
ON med_analytics.monthly_branch_forecast (profitability_group, period_month);						