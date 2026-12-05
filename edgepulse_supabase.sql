-- ============================================================================
-- EDGEPULSE — AI-Powered Predictive Maintenance Platform
-- Supabase (PostgreSQL) Schema, Seed Data, Indexes & RLS Policies
-- ============================================================================

-- Enable UUID generation if needed
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 1. MACHINES CATALOG (Virtual & Physical Equipment Registry)
CREATE TABLE IF NOT EXISTS public.machines (
    id TEXT PRIMARY KEY, -- e.g. 'EM001', 'WP002', 'AC003', 'CB004'
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    location TEXT DEFAULT 'Plant Floor - Zone A',
    normal_voltage NUMERIC(8,2) NOT NULL,
    normal_current NUMERIC(8,2) NOT NULL,
    normal_vibration NUMERIC(8,3) NOT NULL,
    normal_temperature NUMERIC(8,2) NOT NULL,
    fault_voltage NUMERIC(8,2) NOT NULL,
    fault_current NUMERIC(8,2) NOT NULL,
    fault_vibration NUMERIC(8,3) NOT NULL,
    fault_temperature NUMERIC(8,2) NOT NULL,
    scale_voltage NUMERIC(8,4) NOT NULL,
    scale_current NUMERIC(8,4) NOT NULL,
    scale_vibration NUMERIC(8,4) NOT NULL,
    scale_temperature NUMERIC(8,4) NOT NULL,
    noise_voltage NUMERIC(8,3) NOT NULL,
    noise_current NUMERIC(8,3) NOT NULL,
    noise_vibration NUMERIC(8,3) NOT NULL,
    noise_temperature NUMERIC(8,3) NOT NULL,
    fault_labels JSONB NOT NULL DEFAULT '[]'::jsonb,
    warning_causes JSONB NOT NULL DEFAULT '[]'::jsonb,
    probable_causes JSONB NOT NULL DEFAULT '[]'::jsonb,
    warning_actions JSONB NOT NULL DEFAULT '[]'::jsonb,
    corrective_actions JSONB NOT NULL DEFAULT '[]'::jsonb,
    preventive_schedule JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. TELEMETRY READINGS (Time-Series Sensor Ingestion)
CREATE TABLE IF NOT EXISTS public.telemetry_readings (
    id BIGSERIAL PRIMARY KEY,
    machine_id TEXT NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    source_type TEXT NOT NULL DEFAULT 'simulated', -- 'simulated' | 'hardware_sensor'
    intensity_pct INTEGER NOT NULL DEFAULT 0 CHECK (intensity_pct BETWEEN 0 AND 100),
    frequency_mult NUMERIC(5,2) NOT NULL DEFAULT 1.00,
    software_stopped BOOLEAN NOT NULL DEFAULT FALSE,
    voltage NUMERIC(8,2) NOT NULL,
    current NUMERIC(8,2) NOT NULL,
    vibration NUMERIC(8,3) NOT NULL,
    temperature NUMERIC(8,2) NOT NULL,
    ema_voltage NUMERIC(8,2),
    ema_current NUMERIC(8,2),
    ema_vibration NUMERIC(8,3),
    ema_temperature NUMERIC(8,2),
    vib_std_dev NUMERIC(8,4),
    cur_std_dev NUMERIC(8,4),
    dominant_freq_hz NUMERIC(8,3)
);

-- 3. ANOMALY & HEALTH EVALUATIONS (Autoencoder MSE + Health Index + Risk)
CREATE TABLE IF NOT EXISTS public.health_evaluations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    machine_id TEXT NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE,
    telemetry_id BIGINT REFERENCES public.telemetry_readings(id) ON DELETE SET NULL,
    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ae_mse NUMERIC(10,5) NOT NULL,
    ae_normal_mean NUMERIC(10,5) NOT NULL,
    ae_anomaly_cutoff NUMERIC(10,5) NOT NULL,
    anomaly_detected BOOLEAN NOT NULL DEFAULT FALSE,
    err_share_voltage INTEGER NOT NULL DEFAULT 25,
    err_share_current INTEGER NOT NULL DEFAULT 25,
    err_share_vibration INTEGER NOT NULL DEFAULT 25,
    err_share_temperature INTEGER NOT NULL DEFAULT 25,
    health_index INTEGER NOT NULL CHECK (health_index BETWEEN 0 AND 100),
    health_band TEXT NOT NULL CHECK (health_band IN ('normal', 'warning', 'critical')),
    failure_risk_pct INTEGER NOT NULL CHECK (failure_risk_pct BETWEEN 0 AND 100),
    primary_driver TEXT
);

-- 4. AI DIAGNOSIS & MAINTENANCE RECOMMENDATIONS
CREATE TABLE IF NOT EXISTS public.diagnostic_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    machine_id TEXT NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE,
    evaluation_id UUID REFERENCES public.health_evaluations(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    health_band TEXT NOT NULL CHECK (health_band IN ('normal', 'warning', 'critical')),
    diag_headline TEXT NOT NULL,
    maint_headline TEXT NOT NULL,
    breaches JSONB NOT NULL DEFAULT '[]'::jsonb,
    probable_causes JSONB NOT NULL DEFAULT '[]'::jsonb,
    corrective_actions JSONB NOT NULL DEFAULT '[]'::jsonb,
    preventive_schedule JSONB NOT NULL DEFAULT '[]'::jsonb
);

-- 5. OPERATIONAL ALERTS & SOFTWARE STOP LOGS
CREATE TABLE IF NOT EXISTS public.operational_alerts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    machine_id TEXT NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    severity TEXT NOT NULL CHECK (severity IN ('normal', 'warning', 'critical')),
    param_key TEXT NOT NULL DEFAULT 'all', -- 'all' | 'voltage' | 'current' | 'vibration' | 'temperature'
    message TEXT NOT NULL,
    detail TEXT,
    acknowledged BOOLEAN NOT NULL DEFAULT FALSE,
    acknowledged_at TIMESTAMPTZ
);

-- Indexes for fast time-series & dashboard queries
CREATE INDEX IF NOT EXISTS idx_telemetry_machine_time
    ON public.telemetry_readings (machine_id, recorded_at DESC);

CREATE INDEX IF NOT EXISTS idx_health_eval_machine_time
    ON public.health_evaluations (machine_id, evaluated_at DESC);

CREATE INDEX IF NOT EXISTS idx_diag_reports_machine_time
    ON public.diagnostic_reports (machine_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_alerts_machine_time
    ON public.operational_alerts (machine_id, created_at DESC);

-- Auto-update updated_at trigger on machines
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_machines_updated_at ON public.machines;
CREATE TRIGGER trg_machines_updated_at
BEFORE UPDATE ON public.machines
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- Row Level Security (RLS) Setup for Supabase
ALTER TABLE public.machines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.telemetry_readings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.health_evaluations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.diagnostic_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.operational_alerts ENABLE ROW LEVEL SECURITY;

-- Permissive policies for anon/authenticated development & hackathon demo access
-- (Tighten these in production with role/tenant claims)
DROP POLICY IF EXISTS "Allow read/write machines" ON public.machines;
CREATE POLICY "Allow read/write machines" ON public.machines
    FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow read/write telemetry_readings" ON public.telemetry_readings;
CREATE POLICY "Allow read/write telemetry_readings" ON public.telemetry_readings
    FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow read/write health_evaluations" ON public.health_evaluations;
CREATE POLICY "Allow read/write health_evaluations" ON public.health_evaluations
    FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow read/write diagnostic_reports" ON public.diagnostic_reports;
CREATE POLICY "Allow read/write diagnostic_reports" ON public.diagnostic_reports
    FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow read/write operational_alerts" ON public.operational_alerts;
CREATE POLICY "Allow read/write operational_alerts" ON public.operational_alerts
    FOR ALL USING (true) WITH CHECK (true);

-- Seed Initial 4 Machines matching EDGEPULSE catalog
INSERT INTO public.machines (
    id, name, category,
    normal_voltage, normal_current, normal_vibration, normal_temperature,
    fault_voltage, fault_current, fault_vibration, fault_temperature,
    scale_voltage, scale_current, scale_vibration, scale_temperature,
    noise_voltage, noise_current, noise_vibration, noise_temperature,
    fault_labels, warning_causes, probable_causes,
    warning_actions, corrective_actions, preventive_schedule
) VALUES
(
    'EM001', 'Electric Motor', 'Rotating Machinery',
    415.0, 18.5, 1.800, 62.0,
    368.0, 34.8, 8.900, 104.0,
    5.8800, 2.0400, 0.8900, 5.2500,
    3.400, 1.150, 0.360, 2.100,
    '["Under-voltage drop", "Rotor bearing wear", "Thermal overload"]'::jsonb,
    '["Moderate line voltage sag reducing stator voltage margin.", "Early rotor bearing roughness elevating vibration and motor draw.", "Rising winding temperature from elevated continuous load."]'::jsonb,
    '["Supply voltage sag (toward 368 V vs 415 V nominal) increasing stator current draw.", "Degraded rotor bearing raceways producing severe mechanical vibration (toward 8.9 mm/s).", "Sustained over-current (toward 34.8 A) driving winding temperature into thermal overload (104 °C)."]'::jsonb,
    '["Monitor upstream 3-phase feeder stability and log voltage drop trends.", "Schedule preventive bearing inspection and check cooling fan intake clearance."]'::jsonb,
    '["Inspect 3-phase upstream supply feeder and transformer taps for under-voltage condition.", "Perform immediate rotor bearing vibration spectrum check and bearing replacement.", "Clear stator cooling vents and test thermal overload relay trip calibration."]'::jsonb,
    '["Run quarterly ultrasonic bearing lubrication and shaft alignment checks.", "Log winding insulation resistance (megger test) during scheduled downtime."]'::jsonb
),
(
    'WP002', 'Centrifugal Water Pump', 'Fluid Handling',
    415.0, 24.0, 2.300, 58.0,
    372.0, 42.5, 9.600, 98.0,
    5.3800, 2.3100, 0.9100, 5.0000,
    3.200, 1.250, 0.380, 2.000,
    '["Impeller cavitation", "Excessive vibration", "High motor current"]'::jsonb,
    '["Partial suction restriction causing early cavitation turbulence.", "Elevated pump shaft vibration increasing motor load current.", "Casing temperature rising above optimal hydraulic operating band."]'::jsonb,
    '["Low suction head or obstructed intake causing impeller cavitation (toward 9.6 mm/s).", "Mechanical seal or impeller imbalance loading drive motor (toward 42.5 A).", "Under-voltage (toward 372 V) compounding copper losses and casing heat (toward 98 °C)."]'::jsonb,
    '["Inspect suction strainer differential pressure and check intake valve opening.", "Verify pump-to-motor coupling alignment during next inspection shift."]'::jsonb,
    '["Clear suction strainer and verify NPSH margin to eliminate impeller cavitation.", "Inspect impeller vanes for erosion or debris and rebalance coupling assembly.", "Check motor starter contacts under load and verify supply voltage stability."]'::jsonb,
    '["Log suction/discharge differential pressure weekly against pump curve.", "Inspect mechanical seal flush lines and bearing housing temperatures every 250 hours."]'::jsonb
),
(
    'AC003', 'Air Compressor', 'Pneumatic Systems',
    415.0, 32.0, 3.100, 74.0,
    458.0, 56.0, 11.400, 118.0,
    5.3800, 3.0000, 1.0400, 5.5000,
    3.200, 1.500, 0.440, 2.300,
    '["Over-voltage spike", "Discharge valve failure", "Severe overheating"]'::jsonb,
    '["Line voltage trending upward toward over-voltage threshold.", "Discharge valve flutter increasing cyclic vibration and compressor current.", "Intercooler efficiency drop raising discharge gas temperature."]'::jsonb,
    '["Line over-voltage spike (toward 458 V) saturating motor core and raising current (toward 56.0 A).", "Stuck or leaking discharge reed/plate valve causing pressure oscillation (toward 11.4 mm/s).", "Compression re-breathing and poor heat rejection pushing temperature toward 118 °C."]'::jsonb,
    '["Check supply voltage regulator logs and clean intercooler external fins.", "Inspect discharge valve sound signature and verify compressor oil level."]'::jsonb,
    '["Isolate over-voltage supply condition and verify surge protection hardware.", "Depressurize air receiver and inspect/replace discharge valve plate and springs.", "Flush oil/air aftercooler core and replace degraded compressor lubricant."]'::jsonb,
    '["Drain moisture traps daily and monitor intake filter differential indicator.", "Perform scheduled valve plate carbon cleaning every 1,000 operating hours."]'::jsonb
),
(
    'CB004', 'Conveyor Belt System', 'Material Handling',
    415.0, 14.2, 1.500, 54.0,
    360.0, 29.4, 7.800, 92.0,
    6.8800, 1.9000, 0.7900, 4.7500,
    3.800, 1.050, 0.340, 1.900,
    '["Belt jam", "High friction", "Drive motor overload"]'::jsonb,
    '["Increased roller friction raising drive torque and motor current draw.", "Belt tracking drift creating mild mechanical vibration along frame.", "Gearbox temperature rising under sustained drag load."]'::jsonb,
    '["Material snag or roller seizure creating a belt jam and high friction (toward 7.8 mm/s).", "Locked drive torque elevating motor draw (toward 29.4 A) under a 360 V supply sag.", "Gearbox and drive pulley friction heating motor housing toward 92 °C."]'::jsonb,
    '["Inspect idler rollers for drag and verify belt tracking sensor alignment.", "Check gearbox oil sight glass and tension take-up pulley clearance."]'::jsonb,
    '["Clear conveyor belt path and replace seized idler rollers or pulley bearings.", "Re-tension conveyor belt, verify tracking alignment, and inspect gearbox oil.", "Test drive VFD overload trip settings and inspect supply feeder voltage."]'::jsonb,
    '["Verify belt tracking sensors and tension take-up assembly weekly.", "Inspect gearbox breather and roller bearings with thermal imaging monthly."]'::jsonb
)
ON CONFLICT (id) DO NOTHING;
