
-- ALARMS
DROP TABLE IF EXISTS public.usecase_alarms CASCADE;
CREATE TABLE public.usecase_alarms (
    "timestamp" timestamp with time zone NOT NULL,
    plant text, segment text, productionline text, workcell text, resource text,
    productionorder text, article text, tool text, event_id text, message text,
    active_state boolean, severity numeric,
    time_end timestamp with time zone, time_ack timestamp with time zone
);
CREATE INDEX IF NOT EXISTS usecase_alarms_idx ON public.usecase_alarms ("timestamp" DESC);

-- AVAILABILITY
DROP TABLE IF EXISTS public.usecase_availability CASCADE;
CREATE TABLE public.usecase_availability (
    "timestamp" timestamp with time zone NOT NULL,
    plant text, segment text, productionline text, workcell text,
    article text, productionorder text, tool text,
    status text, time_end timestamp with time zone
);
CREATE INDEX IF NOT EXISTS usecase_availability_idx ON public.usecase_availability ("timestamp" DESC);

-- CPM P4
DROP TABLE IF EXISTS public.usecase_cpm_p4 CASCADE;
CREATE TABLE public.usecase_cpm_p4 (
    "timestamp" timestamp with time zone NOT NULL,
    article text, masscushion numeric, productionorder text, tool text,
    cycletime numeric, plant text, segment text, productionline text, workcell text
);
CREATE INDEX IF NOT EXISTS usecase_cpm_p4_idx ON public.usecase_cpm_p4 ("timestamp" DESC);

-- PERFORMANCE
DROP TABLE IF EXISTS public.usecase_performance CASCADE;
CREATE TABLE public.usecase_performance (
    "timestamp" timestamp with time zone NOT NULL,
    plant text, segment text, productionline text, workcell text,
    article text, productionorder text, tool text, status text,
    cycletime numeric, cavity numeric, targetcycletime text,
    inserted_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS usecase_performance_idx ON public.usecase_performance ("timestamp" DESC);
CREATE INDEX IF NOT EXISTS usecase_performance_workcell_idx ON public.usecase_performance (workcell);
CREATE INDEX IF NOT EXISTS usecase_performance_article_idx ON public.usecase_performance (article);
CREATE INDEX IF NOT EXISTS usecase_performance_order_idx ON public.usecase_performance (productionorder);
CREATE INDEX IF NOT EXISTS usecase_performance_tool_idx ON public.usecase_performance (tool);
CREATE INDEX IF NOT EXISTS usecase_performance_time_workcell_idx ON public.usecase_performance ("timestamp" DESC, workcell);

-- SCRAPRATE
DROP TABLE IF EXISTS public.usecase_scraprate CASCADE;
CREATE TABLE public.usecase_scraprate (
    "timestamp" timestamp with time zone NOT NULL,
    plant text, segment text, productionline text, workcell text,
    article text, productionorder text, type text, value integer,
    workcellstatus text, created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS usecase_scraprate_idx ON public.usecase_scraprate ("timestamp" DESC);



-- TIMESCALEDB HYPERTABELLEN
CREATE EXTENSION IF NOT EXISTS timescaledb;

SELECT create_hypertable('public.usecase_availability', 'timestamp', if_not_exists => TRUE);
SELECT create_hypertable('public.usecase_performance', 'timestamp', if_not_exists => TRUE);
SELECT create_hypertable('public.usecase_scraprate', 'timestamp', if_not_exists => TRUE);


-- CONTINUOUS AGGREGATES (1 Stunden Ebene)
-- 1h Aggregation: AVAILABILITY
DROP MATERIALIZED VIEW IF EXISTS public."1h_aggregated_availability" CASCADE;
CREATE MATERIALIZED VIEW public."1h_aggregated_availability"
WITH (timescaledb.continuous) AS
SELECT
    time_bucket('1 hour', "timestamp") AS bucket,
    workcell,
    SUM(EXTRACT(EPOCH FROM (time_end - "timestamp"))) FILTER (WHERE status = 'PRODUCTION') / 3600.0 AS uptime_hours,
    3600.0 / 3600.0 AS planned_production_hours
FROM public.usecase_availability
GROUP BY 1, 2;

-- 1h Aggregation: PERFORMANCE
DROP MATERIALIZED VIEW IF EXISTS public."1h_aggregated_performance" CASCADE;
CREATE MATERIALIZED VIEW public."1h_aggregated_performance"
WITH (timescaledb.continuous) AS
SELECT
    time_bucket('1 hour', "timestamp") AS bucket,
    workcell,
    AVG(cycletime) AS avg_cycletime,
    AVG(targetcycletime::numeric) AS target_cycletime,
    COUNT(*) AS total_cycles
FROM public.usecase_performance
GROUP BY 1, 2;

-- 1h Aggregation: QUALITY (based on Scraprate)
DROP MATERIALIZED VIEW IF EXISTS public."1h_aggregated_quality" CASCADE;
CREATE MATERIALIZED VIEW public."1h_aggregated_quality"
WITH (timescaledb.continuous) AS
SELECT
    time_bucket('1 hour', "timestamp") AS bucket,
    workcell,
    SUM(value) FILTER (WHERE type = 'GOOD_PART') AS good_parts,
    SUM(value) AS total_parts
FROM public.usecase_scraprate
GROUP BY 1, 2;


-- 1h_aggregated_oee: Combining the three factors
DROP VIEW IF EXISTS public."1h_aggregated_oee" CASCADE;
CREATE VIEW public."1h_aggregated_oee" AS
SELECT
    a.bucket,
    a.workcell,
    (a.uptime_hours / NULLIF(a.planned_production_hours, 0)) AS availability,
    ((p.target_cycletime * p.total_cycles) / NULLIF(a.uptime_hours * 3600, 0)) AS performance,
    (q.good_parts::numeric / NULLIF(q.total_parts, 0)) AS quality,
    (a.uptime_hours / NULLIF(a.planned_production_hours, 0)) *
    ((p.target_cycletime * p.total_cycles) / NULLIF(a.uptime_hours * 3600, 0)) *
    (q.good_parts::numeric / NULLIF(q.total_parts, 0)) AS oee
FROM public."1h_aggregated_availability" a
JOIN public."1h_aggregated_performance" p ON a.bucket = p.bucket AND a.workcell = p.workcell
JOIN public."1h_aggregated_quality" q ON a.bucket = q.bucket AND a.workcell = q.workcell;

-- 24h_aggregated_oee
DROP VIEW IF EXISTS public."24h_aggregated_oee" CASCADE;
CREATE VIEW public."24h_aggregated_oee" AS
SELECT
    time_bucket('1 day', bucket) AS day,
    workcell,
    AVG(availability) AS avg_availability,
    AVG(performance) AS avg_performance,
    AVG(quality) AS avg_quality,
    AVG(availability) * AVG(performance) * AVG(quality) AS oee
FROM public."1h_aggregated_oee"
GROUP BY 1, 2;

-- *** INSERTING ALARMS ***
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '0.0000 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'd410bfd71abecb4f908bba5fe5c2a980', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '0.0000 seconds') + interval '120.9806 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '3212.1362 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '325885f47dbc094c856a4a3791d9fbe3', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '3212.1362 seconds') + interval '188.3402 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '6184.9998 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '596be9fff713b749ad7f4858345af9e7', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '9640.1003 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '75c446b6ebe57a498b3bc42ce625670e', 'ST00: Initialisierung', false, '75', (NOW() - interval '9640.1003 seconds') + interval '0.8769 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '13462.6793 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '4e423b03582cbb4ab2bc31047ef60035', 'ST01: Kamera in Standby', false, '75', (NOW() - interval '13462.6793 seconds') + interval '4.3747 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '14850.7456 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '3596c0ab2f5e064e96147f05c960e5fd', 'ST00: Steuerung aus', false, '75', (NOW() - interval '14850.7456 seconds') + interval '4.5626 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '18922.0407 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '10b23c5c3ecf694eb93aa5167c40066e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '18922.0407 seconds') + interval '348.3886 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '24733.4765 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '4fed1e51a982854397f61c4ec586ba4f', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '24733.4765 seconds') + interval '102.3707 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '27801.8749 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'e7bcda4eedd35f45896b5843d3974115', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '29351.2988 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '0dbf511c5500584aa73c940ab7b6da12', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '29351.2988 seconds') + interval '0.4280 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '31029.8505 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '3fedf91fe146fa47bd37550db339ce08', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '31029.8505 seconds') + interval '132.6142 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '33030.2163 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'a3d0da09bbcf3945ab44490ed9d1e95a', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '33030.2163 seconds') + interval '161.4698 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '35111.7395 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '7195209a016a944dba018037083bc219', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '42644.9577 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'b7648857c242a8459c90aa23cb6c3f14', 'ST00: Warnung Maschine durch MES gestoppt', true, '150', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '44206.8673 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '4693516e89c7e740956194613a9e9b97', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '44206.8673 seconds') + interval '212.4750 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '53008.7386 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '1964533ef9d27040bf945469f5c2c16e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '53008.7386 seconds') + interval '159.0274 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '50045.3370 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '5fd03f24f7852d4189657830d1652f2f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '50045.3370 seconds') + interval '160.7592 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '51949.4507 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '789210c1f5a7644e9906be52adf2f7da', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '51949.4507 seconds') + interval '189.6113 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '54281.1876 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '311d08a5d087d446bf4cccf6d878c26f', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '54281.1876 seconds') + interval '141.5082 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '67216.5512 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '40ea77ab12f3094a97268db2d573e2fd', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '67216.5512 seconds') + interval '197.0935 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '59233.6101 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'e2b3dd91b5646548a12238bf37269fe5', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '59233.6101 seconds') + interval '217.0926 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '73076.2014 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '43fe948a6d17b442b1f2a28ba05d1612', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '73076.2014 seconds') + interval '212.6437 seconds', (NOW() - interval '73076.2014 seconds') + interval '0.7520 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '76816.1305 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'c9e2d4021353d448b92eaa772d21c07a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '76816.1305 seconds') + interval '188.0132 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '74638.2697 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '9f581b99d4babf48aca5258f13235edc', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '74638.2697 seconds') + interval '169.9217 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '83587.4444 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'd6f1f9f882171b4e909d4c96cf4a058f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '83587.4444 seconds') + interval '160.4677 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '89084.5689 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '393ccc11e9db1a4297b54062e73bea28', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '89084.5689 seconds') + interval '148.3133 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '88620.6261 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '5a7404b306476f4fa2ec4bf014790f78', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '88620.6261 seconds') + interval '113.5254 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '94520.5781 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '6e0402aa47a2184a83d8f96f30c9bfdd', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '94520.5781 seconds') + interval '194.1337 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '89454.8444 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'a5864d69fb525447af9064392178697d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '89454.8444 seconds') + interval '184.7363 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '87196.6737 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', '2db1d440ba112f44855cc1c54efccfdc', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '96690.6374 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', '5c2a50f81ad85845ace542a6cb5de60b', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '96690.6374 seconds') + interval '0.7025 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '101383.8158 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '277bbe6a37958e4bb179d924fdb1ea6f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '101383.8158 seconds') + interval '177.3003 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '110760.2153 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', 'f50ace5f77ee4b40a569ad0531953839', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '110760.2153 seconds') + interval '3975.7530 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '99990.3627 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '113899161d468649a784546b635cf47b', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '99437.3909 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '6928093a37de7442819f5a43d56b6252', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '99437.3909 seconds') + interval '0.7322 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '106249.9827 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', '5d4bd8df7a6e5e4582cf556a7d6ed8d7', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '106249.9827 seconds') + interval '204.9398 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '108303.9408 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'df4a6e2c8fbe564ca1863c6757e0c91a', 'ST01: Kamera in Standby', false, '75', (NOW() - interval '108303.9408 seconds') + interval '1.0533 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '124450.6230 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '477e2c66af2ae941a5bd5f6273978719', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '134021.4282 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '81f13d1b8d6c2a4a9369456937e08e20', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '134021.4282 seconds') + interval '121.0747 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '125091.3057 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '254b894b79f6064cbd528b4353875812', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '125091.3057 seconds') + interval '120.4060 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '119953.2823 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', 'efcfde543d704945abbb7d7da941a171', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '119953.2823 seconds') + interval '153.8092 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '140795.3208 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', 'a5ce4f4d1fe05a46a570ba1cd5b28126', 'ST00: Auftragsende', false, '75', (NOW() - interval '140795.3208 seconds') + interval '4660.0377 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '143997.9651 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '93c2c4798b31424c8d27b76f89688e1a', 'ST00: Kritische Warnung Letztschussentnahme durchführen', false, '225', (NOW() - interval '143997.9651 seconds') + interval '137.5101 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '139239.0393 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '61e9207d2bebac46a975005423a7a35e', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '139239.0393 seconds') + interval '199.2777 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '151536.6106 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '270630774b00294aa382bf30d1ff045c', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '151536.6106 seconds') + interval '344.2387 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '135367.3130 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '99b66f199f27a94781f4de1333b02668', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '135367.3130 seconds') + interval '163.4594 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '141080.6054 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '75e0971a95cf6c4f9f529553dd219d69', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '141080.6054 seconds') + interval '363.3922 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '155710.1520 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '2d1be62c2b26444fb34ba55699595771', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '155710.1520 seconds') + interval '362.5008 seconds', (NOW() - interval '155710.1520 seconds') + interval '0.9487 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '140882.9545 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'b52bd99f1d75ef418cd850413ec91e9f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '140882.9545 seconds') + interval '197.3105 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '168569.3024 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '360af0fdc4187242904424b1e8e76535', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '168569.3024 seconds') + interval '227.9316 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '150156.0222 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'e745d419e5de034eb1a896065f9a1061', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '150156.0222 seconds') + interval '135.8055 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '158599.6508 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '7d2177a37ecfbe448e5bd35bc3808c50', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '158599.6508 seconds') + interval '223.4464 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '165120.9554 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '79e5471fbd7bf3498793062c0ba1456c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '165120.9554 seconds') + interval '121.1896 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '171515.6392 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '2dd0829a264ab94da46966fcd45d5b52', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '171515.6392 seconds') + interval '161.9810 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '165242.0365 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '204b85fa804e5643ae019606b44931ea', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '165242.0365 seconds') + interval '279.7547 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '162679.7598 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'd90a05da676d504f84450c46f98b8020', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '162679.7598 seconds') + interval '254.2960 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '168726.7861 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'e20052f336c1094893a0fc0f1189e115', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '168180.7413 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '14ade50f96293f4cbf4dffa4fa616250', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '168180.7413 seconds') + interval '0.4371 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '170272.5501 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '756d8f7ef3a31749a18f0a43fb81f01a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '170272.5501 seconds') + interval '116.2898 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '207305.7288 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '1662402646841b459434c119da68005f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '207305.7288 seconds') + interval '151.3654 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '178313.5346 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'ce674592725a274995be96582a3b2c57', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '178313.5346 seconds') + interval '244.1037 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '217412.5553 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'bb475a2f0f7d904c977e805551724b5f', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '209437.6201 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'efe0f34ccdb0804689e1847e191cec23', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '209437.6201 seconds') + interval '120.1706 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '222839.8725 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'abbceb1569185d4693630a099b35db75', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '222839.8725 seconds') + interval '122.7972 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '219613.3090 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '393b2fa044abfe48b535cb18792d9cf4', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '219613.3090 seconds') + interval '207.3545 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '204943.1569 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'c5943d494fabb241b18f436303212d1a', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '204943.1569 seconds') + interval '169.7138 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '218474.1008 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '930fdbe465654748aef9a1166aa55411', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '217959.8857 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', 'ed9760ee187e35479f64fac7abe80c22', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '217959.8857 seconds') + interval '121.0863 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '238079.9370 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '45ef58d3e8020f42abd913869c50c198', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '238079.9370 seconds') + interval '213.2303 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '204046.9097 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '829516149b61c147805752a120d45d3d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '204046.9097 seconds') + interval '147.5228 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '237518.7428 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '422c65b066a4424c95d3764896f2681c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '237518.7428 seconds') + interval '144.6375 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '215638.6154 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '94a84c3b1e1f3c46a78a4843bc1aefc7', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '215638.6154 seconds') + interval '236.3983 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '213922.0362 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'c9a946fbe4d14740afbfcdfcb01b6369', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '213922.0362 seconds') + interval '1.8294 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '254825.5605 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '4e5fe46e3ffb0e419d08d1cfc5e4b1d8', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '254825.5605 seconds') + interval '1.8443 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '232781.9977 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '6d954f5bbfba334bbb19e0026b1ed206', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '232781.9977 seconds') + interval '5.9745 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '241837.2100 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'b5a27002fd583b49b15067284772bb1b', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '241837.2100 seconds') + interval '22.3814 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '267860.5958 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '49155b46b9ce234485d8e4255b27be72', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '267860.5958 seconds') + interval '42.3742 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '230322.0967 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '296caf520b90ad49879245133b458071', 'ST01: Störung Sortiertrommel Position', false, '300', (NOW() - interval '230322.0967 seconds') + interval '41.5348 seconds', (NOW() - interval '230322.0967 seconds') + interval '3.6564 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '238318.4966 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '106f8f710c0611408094be98c7faad18', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '238318.4966 seconds') + interval '205.9737 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '258935.2853 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '8ac91a737f75414d88d6569d33025930', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '258935.2853 seconds') + interval '188.1689 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '273358.9998 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'f799596a33352840a74f0168d1999553', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '273358.9998 seconds') + interval '142.5807 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '249913.1139 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '33ffdb618f32904b834cf53f799cc945', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '249913.1139 seconds') + interval '1.9094 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '291700.6881 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '4d7ab12be9c98649afd6741bbd228d54', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '291700.6881 seconds') + interval '1.3041 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '260855.9299 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '7534106a05da2f43a739550a09532b40', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '260855.9299 seconds') + interval '1.6945 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '280766.9833 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'ebd576229ddfdc469f0e4377d304ca6f', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '280766.9833 seconds') + interval '1.2104 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '293864.3158 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '0df45e78e339bb4e8330d35bc9d0790d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '293864.3158 seconds') + interval '1.3791 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '285583.8293 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '01516d1839aa5d46b3f2ed5db326284a', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '285583.8293 seconds') + interval '2.9868 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '256799.9487 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '31850a301128f34183028365574eab07', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '256799.9487 seconds') + interval '182.4288 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '307647.0596 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '7d2c91300f223941ad881a75c353e912', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '307647.0596 seconds') + interval '86.0397 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '302987.1101 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '19098d2a69451048ab91995035061a25', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '302987.1101 seconds') + interval '106.0489 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '276811.7686 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '5d09e23587914e4ca37dd5779bca0f57', 'ST01: Störung Kamera zu große Teile erkannt', false, '300', (NOW() - interval '276811.7686 seconds') + interval '102.5092 seconds', (NOW() - interval '276811.7686 seconds') + interval '1.4516 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '269023.2183 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '8daa9f28cf54004bb9183b3f53f7ad49', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '269023.2183 seconds') + interval '185.7789 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '299862.2746 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '9fce5881fa72754fa1e2492d661c3610', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '299862.2746 seconds') + interval '195.8191 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '281983.7064 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '085b764f5d32bd4da3be5b03de57d6dc', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '281983.7064 seconds') + interval '661.1284 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '288231.2368 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '3d1fb629c0f2f3428f13259515d00c0b', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '288231.2368 seconds') + interval '697.4326 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '299458.7713 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '89670acba693f743961119b597d4a7c6', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '299458.7713 seconds') + interval '717.5039 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '306271.5595 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '3eac9a23cfea5e4baca67df428398cf9', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '306271.5595 seconds') + interval '714.7808 seconds', (NOW() - interval '306271.5595 seconds') + interval '1.1771 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '317757.2084 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '996acc7807a73749ab3f853cd1f09b77', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '317757.2084 seconds') + interval '218.0102 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '291782.9412 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '898e06346536c64faf0512611175ad1c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '291782.9412 seconds') + interval '125.1742 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '304065.1538 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'bc304b3c58272147a811ff89ddac3396', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '304065.1538 seconds') + interval '191.4739 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '329732.0914 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '580e0392ed824841892a8cb894353aa2', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '329732.0914 seconds') + interval '120.9483 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '321703.0043 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '5eaf14e09fb47e40b96c5a9772795cf2', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '321703.0043 seconds') + interval '161.4089 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '314079.4050 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '6d9359bdc6fad14ba15ed854431ae00d', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '347970.2216 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '1b811068334dbb4ea61b0950eae68664', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '347970.2216 seconds') + interval '0.9424 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '323468.3553 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', 'd9d07a06691fbb4887fb731f67032634', 'ST00: Warnung Letztschussentnahme nach aktueller Teilekiste', false, '150', (NOW() - interval '323468.3553 seconds') + interval '6622.4228 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '363802.8122 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '79e767390885d942bd9de299bce4ffc7', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '363802.8122 seconds') + interval '124.7926 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '364111.2931 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'c7fbb2e1e3a33046a8076d0abb86bcf8', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '364111.2931 seconds') + interval '412.4343 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '317058.6135 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'b835e31410548f429f60b76cc5d59867', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '361165.1252 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'db283f4f604c9b449501d3212c93d079', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '361165.1252 seconds') + interval '0.9171 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '333973.9602 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'd5f8e35ba1b117488b07e306739a4a22', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '333973.9602 seconds') + interval '142.3028 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '388783.8704 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'b2299e28cc0bda499cfd876bc84c5244', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '388783.8704 seconds') + interval '237.0365 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '369608.4616 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '1ea842366f44dd448ea8b4c705188393', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '369608.4616 seconds') + interval '292.4079 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '336536.8729 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '5a99204f43d4de4083b8b43fa02b3b30', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '336536.8729 seconds') + interval '181.6937 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '395061.4828 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '19e363f9761ef048b1ecc9f7545848d2', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '395061.4828 seconds') + interval '167.8712 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '393729.7867 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'd55be307bf745b4489df6c68374ee931', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '393729.7867 seconds') + interval '210.2054 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '409006.9337 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '7947e60413d47c46b79605234d151e0c', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '409006.9337 seconds') + interval '120.8810 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '383293.6060 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'e70c8a11ebd8fd4eaf094474fb73e401', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '383293.6060 seconds') + interval '26.5555 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '394961.7480 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '2d0afb68d3e7f741b5af4a407d077016', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '372732.0855 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'e3dced795906d9479114e47be5edb60c', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '372732.0855 seconds') + interval '0.6044 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '367785.5646 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '2f1f206c016a9046a76a9a1b1f278501', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '356787.4520 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '89c7632d9b4b464ea124e7121530386d', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '356787.4520 seconds') + interval '120.9700 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '387378.2773 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '672a622a3d7f9d4c9feeb344efd69f71', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '387378.2773 seconds') + interval '61.7107 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '429011.3943 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '69feb815ff02464ebb4920678b48856a', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '429011.3943 seconds') + interval '81.6547 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '421188.0167 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '11ce686cf9f05a4883d8d52f77145b45', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '421188.0167 seconds') + interval '79.9299 seconds', (NOW() - interval '421188.0167 seconds') + interval '0.5972 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '407352.9543 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'cbaec56ca952f744a116726aa78cf37a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '407352.9543 seconds') + interval '194.8177 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '409315.3746 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'e741cb6699350d4bbfea710548ff19f4', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '409315.3746 seconds') + interval '228.2187 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '446257.3381 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '110f17f02896e0449532aa2e306621e2', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '446257.3381 seconds') + interval '225.1381 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '372898.0332 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', 'ec7e7893fa389b40987ba281f1a67258', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '372898.0332 seconds') + interval '139.8687 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '400534.4326 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '81dbb0c32a524347a26c05569903d05f', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '400534.4326 seconds') + interval '195.6454 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '424762.3683 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '5bd62069b985504b8b233e32498c9179', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '424762.3683 seconds') + interval '118.2268 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '399564.8272 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '272a460681b54c488f4a2104332fa677', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '399564.8272 seconds') + interval '115.0931 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '425985.3918 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '291c4224b97e2245b704be556d45351c', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '425985.3918 seconds') + interval '115.1031 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '470700.1864 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '4d2a3f3ddda52345a1b049497f12bc3d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '470700.1864 seconds') + interval '160.8231 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '399269.7717 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '589ba50721d159419ef9a73eb642609f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '399269.7717 seconds') + interval '286.2940 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '466788.3565 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '55819d1c2fdae54787fd642d35b2b56e', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '466788.3565 seconds') + interval '346.5524 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '445264.0596 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '7af449747f12a04ba3665b7624ea450a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '445264.0596 seconds') + interval '139.2161 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '402884.2110 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '6781306765febf48a3052b57786acf6c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '402884.2110 seconds') + interval '137.6699 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '481138.8444 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '5da67a103583c94db3fba803899be172', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '449472.0663 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'ffb64567c1c3e645a5d16d4da79e8a30', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '449472.0663 seconds') + interval '121.0195 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '480357.1096 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '32f85c3c4d2a034f9e62a56a6f063063', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '480357.1096 seconds') + interval '228.1654 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '444315.5785 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '14bbbf74ce65a8408f438801b2d3b3ad', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '444315.5785 seconds') + interval '224.5714 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '448815.6485 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'afd8ad0cb54c3246b15abd4e29366c47', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '448815.6485 seconds') + interval '267.9934 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '473243.7182 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'f26af44fc08bf7458f98544822a6c776', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '473243.7182 seconds') + interval '253.1345 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '439921.3561 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '2518252cbfd9014c87714d1d8f11f375', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '439921.3561 seconds') + interval '194.2907 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '447613.8438 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '33d9f674bd0c3a4f8f6cf42b23905555', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '447613.8438 seconds') + interval '222.7472 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '424881.7622 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '819c3b43956a1f4c9d1ca31f2963425b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '424881.7622 seconds') + interval '127.3473 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '462514.2227 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '0d8163363fbf9042870639576f0b9708', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '462514.2227 seconds') + interval '121.6008 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '470295.8328 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '516c3f69d9c32347af8a227781094c73', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '470295.8328 seconds') + interval '615.5812 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '477682.1673 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'f594d058675e5e4cb9c453341d10851e', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '477682.1673 seconds') + interval '635.5368 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '467488.0640 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'b5e6c117dfa2f949a19e9628b952877f', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '467488.0640 seconds') + interval '631.1425 seconds', (NOW() - interval '467488.0640 seconds') + interval '0.9592 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '445383.9277 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '3dfc3e3d2832eb4e8787d3c0f5ddac29', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '445383.9277 seconds') + interval '203.1885 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '485729.3579 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '97d6be5e5d648b44933b7b66eda38669', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '485729.3579 seconds') + interval '155.3004 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '505242.3475 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '9beb51f167ca3b4cbbe95b656e24bdae', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '505242.3475 seconds') + interval '187.2248 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '523317.6698 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'd802d218af72854db556434c5331c219', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '503416.3521 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '5bbb4cb940b44e49a38670f872270cb3', 'ST00: Warnung Maschine durch MES gestoppt', true, '150', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '508312.2049 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'bf9e5257451c974c8999af00d5f5af43', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '508312.2049 seconds') + interval '41.9208 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '462070.8769 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '38ea6bb3d2d17f48905f1cc44dae03c2', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '462070.8769 seconds') + interval '192.0938 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '499666.9714 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'e5f3a6dc60274346b8b07b407621a555', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '499666.9714 seconds') + interval '178.3520 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '496334.2577 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '1dceb7641f094247ab94cd7b0fd56313', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '496334.2577 seconds') + interval '179.4351 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '469021.6736 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '8c8c21c4c1fc7b43acaf483fa3d3ef0f', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '469021.6736 seconds') + interval '556.4753 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '484712.5023 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '703b54d23c99d742a03f0171df53099f', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '484712.5023 seconds') + interval '556.5164 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '556852.9760 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '0cb88af36c25824a91b4e1b0fb13fb58', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '556852.9760 seconds') + interval '159.4272 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '500450.5275 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '19406800cd14e442b9ae7732ab00674d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '500450.5275 seconds') + interval '181.6880 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '544751.5035 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '82e238c28565124daa92c0385a0c83f8', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '544751.5035 seconds') + interval '130.0904 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '490572.1523 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '5d04e742ed434a4d85f6ce64c0dc3425', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '490572.1523 seconds') + interval '164.7809 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '577672.5926 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'df659396f5dfd94ba1f9e097280cc5a6', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '577672.5926 seconds') + interval '136.0036 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '542714.5503 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '8142b8e7e21a3d46995c5106e095b4e6', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '542714.5503 seconds') + interval '513.2571 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '589276.3771 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '3b0a7aa414575f41aebe421c53c21518', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '589276.3771 seconds') + interval '513.3652 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '491860.6071 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'e733ad60eb6fa44d91539523d7ade56c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '491860.6071 seconds') + interval '182.2275 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '526508.1125 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '77b6023d83dadd40b9a2c6147b0b3014', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '526508.1125 seconds') + interval '102.3953 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '515582.1139 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'd685b89883bc384d939d16897badb66d', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '584555.8179 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '3b8b3a0807f82245acc91eecafc4e9c8', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '584555.8179 seconds') + interval '199.5881 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '566376.6770 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'd2705c1284b6fb46bf118121034f07fe', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '566376.6770 seconds') + interval '201.0868 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '567807.9363 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '0ec095abb73c184dbbb579ba3a96dfd6', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '567807.9363 seconds') + interval '128.6276 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '544861.3151 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '0f01be47653ddf4e8790337f693c8e69', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '544861.3151 seconds') + interval '96.0341 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '612528.5690 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'cbf70545a3c9c34e9f22a064b77fa141', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '612528.5690 seconds') + interval '180.0643 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '520311.3228 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'df921e78adaf2b478aa95fcb735f8646', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '520311.3228 seconds') + interval '166.5901 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '564118.4161 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '124d708e880cfc43b556918430fd1e6c', 'ST00: Auftragsende', false, '75', (NOW() - interval '564118.4161 seconds') + interval '1816.4180 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '570913.9658 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'ec84ff468179a844a74e21a0fd8c7213', 'ST00: Kritische Warnung Letztschussentnahme durchführen', false, '225', (NOW() - interval '570913.9658 seconds') + interval '1816.4710 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '632884.3441 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '9e8b673f4779ef4c9f6dcf6bc41bbe2d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '632884.3441 seconds') + interval '117.6658 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '548948.9485 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'c25c1eb43a785941841d2151dac142c6', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '548948.9485 seconds') + interval '142.6975 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '534287.1281 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '5bcb246333238c468f16547b95673e42', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '534287.1281 seconds') + interval '156.6338 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '569613.1371 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '441da35f03f3a34f8fdd129e01fca3da', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '569613.1371 seconds') + interval '170.9689 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '567837.7756 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '3bd9e4df4360ec4ebfb612d4eb6952a2', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '567837.7756 seconds') + interval '158.1141 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '587617.6828 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '5c94344e8e2dda43a45e9499b1dacb7f', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '587617.6828 seconds') + interval '146.6458 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '552994.6342 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '1548ed5eb35fa94c860b06e9a9b84e4b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '552994.6342 seconds') + interval '143.2440 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '625126.2257 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'a30c31227762ac439ffcd7237b772872', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '625126.2257 seconds') + interval '184.3227 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '654967.2486 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '5f3e72d6aa2d0d4298cca50202814609', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '654967.2486 seconds') + interval '110.7289 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '606231.1482 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'fbca8c5239f42040a130710de993194b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '606231.1482 seconds') + interval '214.0961 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '644214.6119 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '9b0d6719d9a1d74cb592f23b47c4ca42', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '644214.6119 seconds') + interval '245.5241 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '596825.1960 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '4599d52b6bb7f646afc7197463eb843c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '596825.1960 seconds') + interval '181.8434 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '660587.7252 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '5b80e81cbf237f448345966253567939', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '660587.7252 seconds') + interval '152.0246 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '670229.8826 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '72f4466c96e3114bb61b559540390e11', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '670229.8826 seconds') + interval '21.6543 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '613296.3710 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'bd0f60c343b1274f9ae2001ee405ea07', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '613296.3710 seconds') + interval '21.7780 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '603507.9584 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'a5befc3451c90f4e9f50c51dc99a3749', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '603507.9584 seconds') + interval '123.0604 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '584784.6625 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'dd62ebf5f778ba4397d993b2ea8138f9', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '584784.6625 seconds') + interval '150.1416 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '577227.8227 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '41c8ea174ab0914796248b4fd190561d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '577227.8227 seconds') + interval '150.1824 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '655547.5540 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'f61e741123aac6459b67cd3c0c4d64d3', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '655547.5540 seconds') + interval '269.9190 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '672232.7429 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '0bf5136b4f3fb2489126ed36d309c836', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '672232.7429 seconds') + interval '146.4471 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '591925.5554 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'fa65d986e06f4740b4fa269f14d1429a', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '591925.5554 seconds') + interval '245.3255 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '672629.0489 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'bd91bf6196edaa4a82f7e78c7f0971fb', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '672629.0489 seconds') + interval '175.6144 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '647659.0959 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '73d3a26fc00a1043be04a10da6ebc856', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '647659.0959 seconds') + interval '213.1057 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '700458.5551 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '4965ccf2b91e01448438ccb25ac14693', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '700458.5551 seconds') + interval '246.4006 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '620031.5934 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '67f8076cd53f0f45b5300c011d9acd05', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '620031.5934 seconds') + interval '181.8671 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '727444.8737 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '3e86efd71c7abc44afd873bf0f754cfe', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '727444.8737 seconds') + interval '176.0803 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '694891.7920 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'eab49cd48f66314fb0aa7e248e0d3b39', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '694891.7920 seconds') + interval '160.3970 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '734340.0098 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'fc1e113095d7d540abee4106c6889bee', 'ST00: Warnung Letztschussentnahme nach aktueller Teilekiste', false, '150', (NOW() - interval '734340.0098 seconds') + interval '2710.9781 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '649853.4718 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '5b19e53dad7df445a74cb90bfdda3833', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '649853.4718 seconds') + interval '146.9247 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '645746.8934 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '56c79354bd56c240b5e86e961b07d96a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '645746.8934 seconds') + interval '235.3700 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '681634.1188 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'f1546a2f6d598845a104bf41f767fe68', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '681634.1188 seconds') + interval '61.2828 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '638463.6601 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'c54535177d16f449adf2ba50b300cf26', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '638463.6601 seconds') + interval '247.9433 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '643543.1694 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '8f581a7f2de5344896916b95fc98d67f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '643543.1694 seconds') + interval '156.3511 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '756474.0682 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'fda64849cfd8e942a51f272abff81344', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '756474.0682 seconds') + interval '171.4109 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '728988.0177 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'eaf8f794f622c348a3c1599295ebb7a8', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '728988.0177 seconds') + interval '208.8706 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '721062.4461 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'bb81050fe1a89544b37766029718ff56', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '721062.4461 seconds') + interval '185.1227 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '695106.1668 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', 'd914acd8fecdc14598bffee6b9238f8b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '695106.1668 seconds') + interval '24.3466 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '688498.1250 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'ba82185433d6dc4eb43dae79996c5627', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '688498.1250 seconds') + interval '146.1246 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '675090.9212 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '79e4967348ffee47a5fa29fc4f924684', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '675090.9212 seconds') + interval '140.0694 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '734132.1307 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'a6ade77c7756af4fb04c096eff842205', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '734132.1307 seconds') + interval '179.1572 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '772106.9481 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '259c4d1281e0034883bfed4937b76354', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '772106.9481 seconds') + interval '3969.8649 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '703919.4138 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '271de353b5edc54695ee566e99e8eb1c', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '703919.4138 seconds') + interval '155.8126 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '700139.3432 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '676f444a7799e2409cd35a6582b8f299', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '700139.3432 seconds') + interval '172.7983 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '687252.2455 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'af5c75448133634eb39dd21895b1f335', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '687252.2455 seconds') + interval '191.7482 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '698294.1538 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '08ae5878b0ce8f49b2f0555091917e6c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '698294.1538 seconds') + interval '233.1578 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '733423.7671 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'bf8a1c34142e4c45916e435eacfba40d', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '733423.7671 seconds') + interval '217.5349 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '716911.7348 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'c39f1d60772fed42a7c51435bb28ac6c', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '716911.7348 seconds') + interval '242.3101 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '710275.1437 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '2b8ab85d0903e643b11623145f3e8e4a', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '710275.1437 seconds') + interval '189.2411 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '719826.9499 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'bfcca022d5f3824191403d0e9fd8af0e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '719826.9499 seconds') + interval '200.1626 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '677803.7166 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '344e3397bef1944ba0071417927683bf', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '677803.7166 seconds') + interval '194.8087 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '699881.3669 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', 'fbc04824cc03474087015733f302e491', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '699881.3669 seconds') + interval '76.8686 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '689580.7493 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '6560775e878b5f43973d750fa9312527', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '689580.7493 seconds') + interval '121.6929 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '785963.5005 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '2d9e6e72e350734ba90875d3f74a7f03', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '785963.5005 seconds') + interval '178.0085 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '698492.2874 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'e5e2daa0eb052f419c7b52dc395a8006', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '698492.2874 seconds') + interval '167.6968 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '740621.1486 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '558930d692969c4f8344f67e58804df6', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '740621.1486 seconds') + interval '171.6475 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '747915.6884 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '399eb9397d60d2449b92b5833f1ed8b8', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '747915.6884 seconds') + interval '251.8421 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '827956.2111 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '13247a0691e43643898e27034de5cb18', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '827956.2111 seconds') + interval '108.2281 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '825703.5579 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '79177b30f3a52a4cab286927d796ba65', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '825703.5579 seconds') + interval '108.2382 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '701290.9267 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '418fa773235a10499b17a105ddb9a14e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '701290.9267 seconds') + interval '119.8923 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '803096.1101 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'b60606ab840ea148bd9bc40d5fb55f62', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '803096.1101 seconds') + interval '182.2774 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '705588.5427 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', '6cc6d74855656a449aba7470e6251754', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '705588.5427 seconds') + interval '284.9483 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '849824.2944 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '0b639121e5bd82419fd1f57fc5269373', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '849824.2944 seconds') + interval '59.3445 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '855228.7412 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '03a30842e9849d4d9337a541e1e6e87f', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '855228.7412 seconds') + interval '59.3964 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '708659.7871 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '40b4c45307e6f746a96094e8e4f060d9', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '708659.7871 seconds') + interval '172.8969 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '845037.6987 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'd1c1e048dd430043a7f8fd6d436a0b2b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '845037.6987 seconds') + interval '135.8654 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '845286.8110 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '7b620a75779d9d40adcc4939ffabd922', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '845286.8110 seconds') + interval '183.0321 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '717300.4633 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '2354703f1762384e9bd1e96809416e2f', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '717300.4633 seconds') + interval '119.3610 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '747670.4897 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'c7f90e2d944b2e4081991bfa21eea191', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '747670.4897 seconds') + interval '151.5570 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '869929.2844 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '523a1fb889954349aa2dc6a965cdd192', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '869929.2844 seconds') + interval '204.2181 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '799706.0698 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'b0564de401c16c418f7a169cd72306ed', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '799706.0698 seconds') + interval '285.0245 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '857605.7925 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '2fd1ed52b756a84ca32c2f3aed73fc26', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '857605.7925 seconds') + interval '9.7028 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '889053.8819 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'cbfe0834c3c65b489d344d5a1904ee72', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '889053.8819 seconds') + interval '9.7191 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '765205.8726 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '21e8d6430302684e9e5c5cf3b020c233', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '765205.8726 seconds') + interval '98.6937 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '810104.2390 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'cb1b2da5a36de448af3e8db335767cd9', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '810104.2390 seconds') + interval '528.8730 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '757122.7628 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '002dc3a3e9272847b4d0204f4f38c236', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '757122.7628 seconds') + interval '36.4898 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '883129.8215 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'd7a1298bb8a967489882a1fa01ef3b00', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '883129.8215 seconds') + interval '36.5549 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '798178.7148 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '71197c037d790e408b9019652f830e13', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '798178.7148 seconds') + interval '135.4928 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '787037.7491 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '17b67064dd77f644ad970470b5e4c53f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '787037.7491 seconds') + interval '241.0160 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '847790.8244 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '9f280c1af7251b408905ab2cdd471831', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '847790.8244 seconds') + interval '73.4183 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '854545.0923 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '43ceaa2e1706834dafb863264d4ca37b', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '854545.0923 seconds') + interval '73.4287 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '826866.5667 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '2561f3f25cc034489d454ce04528b9f6', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '826866.5667 seconds') + interval '468.3207 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '767496.4724 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '66d98f6baf475045877b1ac38da1513e', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '767496.4724 seconds') + interval '120.2985 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '776405.0204 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '9d3159760b527140adc17c54056c2f51', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '776405.0204 seconds') + interval '11.2624 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '774654.9397 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'bd74e235fbf27b4ca7dbef2f7f44887e', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '774654.9397 seconds') + interval '11.3356 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '888649.6836 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'c4853aaeb95f5a4aa4d7dfcc4c1bf816', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '888649.6836 seconds') + interval '84.5383 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '849405.1697 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'f0ac88a356289a46b8f376462783a706', 'ST00: Hand / Stopp', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '918170.6078 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '6131a5e69cd28a4b84785300d2e22166', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '918170.6078 seconds') + interval '0.7476 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '888645.2000 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', 'be1bbdc9f3785147a6f3e7a9233c2996', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '888645.2000 seconds') + interval '157.3857 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '917258.1554 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '7f8821ebaa6b5e4e9a1c5fe64e801665', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '917258.1554 seconds') + interval '223.6810 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '790579.4813 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'cbf98a65f242db42a9c5dfc7a38b9f2b', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '790579.4813 seconds') + interval '255.5874 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '798332.6146 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'c0a3d651aa53fd4ca27e1862ccb9d134', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '798332.6146 seconds') + interval '255.6213 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '926491.1516 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '63a066c12708f1469762c457437ae524', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '926491.1516 seconds') + interval '226.9459 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '960440.0554 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '13f357780dc69e4497555e6b590d7c55', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '960440.0554 seconds') + interval '129.5747 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '839082.6164 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '7f20db5b55636243ab380f5605e8b83b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '839082.6164 seconds') + interval '132.3105 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '821042.7588 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'd77ca7da7fcba147a32f44d2413c7f76', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '821042.7588 seconds') + interval '120.4867 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '953911.6383 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '03a9c9e2bcb2414380941556c55cb65e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '953911.6383 seconds') + interval '210.8307 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '853210.8361 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '628850654af4ac439fff81450d55c810', 'ST00: Auftragsende', false, '75', (NOW() - interval '853210.8361 seconds') + interval '418.9527 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '881185.6456 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '010234ddc9a116448873c3b6393b92fb', 'ST00: Kritische Warnung Letztschussentnahme durchführen', false, '225', (NOW() - interval '881185.6456 seconds') + interval '65.4390 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '831782.4708 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'cf336a5b8311034caf3f3569117f5061', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '831782.4708 seconds') + interval '206.2035 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '825222.4726 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'ed50fef4559d8c4aaef684e93f52f4d0', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '825222.4726 seconds') + interval '132.7714 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '853754.1973 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '0aa233dd7c769b449731055369a3b58a', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '853754.1973 seconds') + interval '299.0785 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '902265.2635 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '44411d368640b54898ff83aaebcc3105', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '902265.2635 seconds') + interval '180.9755 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '865350.2370 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '79a7708e8f45c441bca4d9e784aab2b5', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '865350.2370 seconds') + interval '199.9927 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '879458.3810 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'db40692bc5ad024081c36c6fc9826746', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '879458.3810 seconds') + interval '138.3561 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '832803.9005 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '71ae0e46913bc24ea3bb9d1f55e7456b', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '832803.9005 seconds') + interval '138.4131 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '838591.4211 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '0d28bda9181f8f4eaf22f2a39407bc09', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '838591.4211 seconds') + interval '446.9803 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '947096.2654 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'a64adafa35ba0448ac5aab34a391ba3e', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '947096.2654 seconds') + interval '447.0787 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '838038.7622 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '7920e957bde6824ca79d1a3fd797f028', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '838038.7622 seconds') + interval '258.5140 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '996072.3688 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'db90989162fdb64cbb42d38900c1f378', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '996072.3688 seconds') + interval '215.4275 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '898358.0852 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'ebb3132241b93447b90a794f2dbd176f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '898358.0852 seconds') + interval '286.6004 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '913944.3937 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'a241d6bc493cc045a462f1209cf0cde6', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '913944.3937 seconds') + interval '216.2362 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '949052.4940 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '0935e217b930fc41859c3b3625d3e31e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '949052.4940 seconds') + interval '171.8080 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1028264.7136 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '2db35820c9544647a94df53d13155a11', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1028264.7136 seconds') + interval '210.0802 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '914434.2965 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'a95b8bfaf2b0754c8018af677cd4ea8b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '914434.2965 seconds') + interval '54.7781 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1038163.7284 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'e1d3322e3ee7f04fa55c4c411c330d01', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1038163.7284 seconds') + interval '255.2517 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '934154.2277 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '1c1ec44468384d4f8f7129aadb35609b', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '934154.2277 seconds') + interval '212.6425 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '938479.1749 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '945601bac7f8914bb6279eb6b7ba5344', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '938479.1749 seconds') + interval '240.1257 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1053267.0264 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'aa58f34c16aff446acc902b315d604d9', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1053267.0264 seconds') + interval '260.1404 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '899228.7352 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'a9a6db118077d74eb26707e7c0c03b0d', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '899228.7352 seconds') + interval '258.4216 seconds', (NOW() - interval '899228.7352 seconds') + interval '5.9911 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '997746.1873 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'b79544045d5b2c4f8940622b3dc8f853', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '997746.1873 seconds') + interval '177.4732 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '918508.4226 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'ab884da7a110dc4394797e41a39466cd', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '918508.4226 seconds') + interval '209.7820 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '925579.9369 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'b56a879efa72444293a57c3c477ac802', 'ST00: Warnung Letztschussentnahme nach aktueller Teilekiste', false, '150', (NOW() - interval '925579.9369 seconds') + interval '1894.7537 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1068172.5618 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '25424c79635b3645af3700117374b70a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1068172.5618 seconds') + interval '130.4921 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '943281.7347 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '5949821dc9beae47b11464025f4c564f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '943281.7347 seconds') + interval '219.4432 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1002312.3251 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '52d2ee01834e9547bbffc873575ae9d2', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1002312.3251 seconds') + interval '186.1322 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '993953.0777 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '9f95319e3743684b82fff51ad11a330c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '993953.0777 seconds') + interval '140.0483 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '952988.3172 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'c41b83b72105eb4287993314840e667d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '952988.3172 seconds') + interval '154.9468 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1002512.3165 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'bb9e9a03193b9d4baf307e718733661b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1002512.3165 seconds') + interval '206.5643 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '929581.9052 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '412dfa724d7c35428b021e0c33b16300', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '929581.9052 seconds') + interval '179.0729 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '990101.0814 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '4956fb76d9c052498bbdba60476b0468', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '990101.0814 seconds') + interval '112.5849 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '997727.9474 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'e4a69ccaa9e9094da6ffa13c7d4e76a0', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '997727.9474 seconds') + interval '131.7875 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '917349.2358 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '6f6997f01b1621488845b73db602189f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '917349.2358 seconds') + interval '95.8627 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '990102.5602 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', 'db4470981e807a43b80117235fb4a88b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '990102.5602 seconds') + interval '189.3493 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1035421.4961 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'db5c9c7a034eab4997b1772a7d7ac27b', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1035421.4961 seconds') + interval '145.1287 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '917366.8403 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'd46841ce907c8049b622559df047520f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '917366.8403 seconds') + interval '186.7171 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '921449.2092 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '595f571de5768349bdf00201eb794e2c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '921449.2092 seconds') + interval '154.2379 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '926093.1981 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '0abbd248cbc6354ea527602339ad7096', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '926093.1981 seconds') + interval '6.1961 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '996294.7866 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'a6c50bd178593a4dbb379c1bde49d5d2', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '996294.7866 seconds') + interval '6.2558 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1018025.8278 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '3203538d25e01f468e34a8a1343d3319', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1018025.8278 seconds') + interval '326.0777 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1027461.7510 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '0912fade483a45468da924f4bd91682a', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1027461.7510 seconds') + interval '2.6595 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1055213.3154 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '5dd6c064a1ce77438fd7a331519c4474', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1055213.3154 seconds') + interval '228.8570 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1000831.9281 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '2e0d0ffc4b04334688e74bc32b2aecce', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1000831.9281 seconds') + interval '237.7862 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1090722.4988 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '99af26ff05fcc7409af8472324d44dc1', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1090722.4988 seconds') + interval '220.2175 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1081426.1225 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '45899a74996eb84fbb8e717e27731924', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1081426.1225 seconds') + interval '148.7958 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1028747.2301 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'df31962804256c4fa5486f530effd228', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1028747.2301 seconds') + interval '191.9317 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1036911.0195 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '936c10990ff68f4f91e98ccf73aef0ff', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1036911.0195 seconds') + interval '205.3133 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1018189.8576 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'a919a1583144cc4abb8aa975d9a84c4b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1018189.8576 seconds') + interval '170.6661 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '969214.4546 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', 'a197f196ca16bf44b082d1f67b1e83e1', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '969214.4546 seconds') + interval '193.1373 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1101928.0964 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '7f54ff5de7eb404c999de9e4d195419c', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1101928.0964 seconds') + interval '73.2622 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '991473.1391 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'b1e87a6e03c27e4a8ac9351bf87e5c7f', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '991473.1391 seconds') + interval '90.8292 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '963466.5938 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '3464b228fb02124ea466ae4e396c5ce7', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '963466.5938 seconds') + interval '110.8075 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1133250.3577 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '162e13eae5542e4e8d56b9adf4e64b34', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '1133250.3577 seconds') + interval '107.2717 seconds', (NOW() - interval '1133250.3577 seconds') + interval '0.9087 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1089740.3580 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '375a01281d628e49ad11c012e895af5d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1089740.3580 seconds') + interval '208.3589 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1100825.5420 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'f4bf03da6cc9674b8a5a54c9e680fc85', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1100825.5420 seconds') + interval '107.9150 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1129822.3188 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '1ac94ec5bc88de409c43482c3f7144a9', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1129822.3188 seconds') + interval '108.0232 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1034638.7830 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '57a6d08d38e0c2428c2d8c6a5b1994dc', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '1034638.7830 seconds') + interval '229.2680 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1039532.1548 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '7ef1d69e1f3d354e88e9a355c2e08873', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1039532.1548 seconds') + interval '90.0467 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1040775.8161 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'aa5850a439a9e146ba7c213b189ecb26', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1040775.8161 seconds') + interval '90.0672 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1143274.9180 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'a955aa6fb3c4a243b390261f1fd45339', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1143274.9180 seconds') + interval '203.4588 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1139181.9569 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'ccb16120e6c3f6418bf65b18e9ffc496', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1139181.9569 seconds') + interval '223.0084 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1187828.4988 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '74d839dd14af944a97d15a92f1053ce8', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1187828.4988 seconds') + interval '228.4468 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1159399.5519 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '387b0d4cceadc44eb66791144b3597f8', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1159399.5519 seconds') + interval '194.1926 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1017095.1545 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '2368ac3fc7433742b3a4e3401b65f353', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1017095.1545 seconds') + interval '304.2597 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1169381.8906 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'cc864d71d35b914e915e4bb6f9f694db', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1169381.8906 seconds') + interval '120.5841 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1164102.9887 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '9ff1fb4ce5e59a4cab95df422d025e0d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1164102.9887 seconds') + interval '645.1348 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1124372.4777 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '4ff52075f74ec94d9beefe716fc17011', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1124372.4777 seconds') + interval '644.2507 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1032705.2104 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '2366370ce979694b8721250f91f97e63', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1032705.2104 seconds') + interval '128.2208 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1173961.6801 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'a5a2c5320dc21b418b092615017fbc0a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1173961.6801 seconds') + interval '100.0899 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1222218.2285 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '4d4bdc1f41ac2240971d396b9df07e55', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1222218.2285 seconds') + interval '218.6785 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1154490.5859 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '3f9027900d8a7a4998fa5d50bcf32689', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1154490.5859 seconds') + interval '178.2396 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1154001.8068 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'e78b5902d7059c47a36b9c10e5f4d11a', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1154001.8068 seconds') + interval '1308.8083 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1091807.5763 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'cb9d660fc5ddde43bdaeca5321487147', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1091807.5763 seconds') + interval '0.8227 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1242336.9396 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'b8f8d1e5b7e4294b95be8352e55b6d80', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1242336.9396 seconds') + interval '122.7285 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1037420.7642 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '8951d3ecff7cb544b1f56e9b0f6d7d2e', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1037420.7642 seconds') + interval '229.3782 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1193993.6089 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '7cb7ca9a6e96ee4884e89e5736dcd511', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1193993.6089 seconds') + interval '229.4371 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1057932.1747 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '0a27cccd3eca7443a838a2576ac55f9e', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1057932.1747 seconds') + interval '228.3214 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1235378.5806 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'e35d2e06914d7b4d8db85174a71d8345', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1235378.5806 seconds') + interval '307.2213 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1194274.7192 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '15f42b2a935d4946837cbb6e858afe3a', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1194274.7192 seconds') + interval '153.5513 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1260763.1767 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '39cdac0fb129744dbbabeb5c5f394811', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1260763.1767 seconds') + interval '190.8867 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1171092.1050 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'b255b50267cd8c45be9b8ada65eaff8f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1171092.1050 seconds') + interval '155.3230 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1280199.1075 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '65d00eaea3c74543b2335d2c6eb9018c', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '1280199.1075 seconds') + interval '145.5719 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1126375.8704 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'df04ae654778f640aec277a91988e926', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1126375.8704 seconds') + interval '302.2246 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1127734.8069 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'af2da24a8ad5294fa7a954f0ee38dee9', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1127734.8069 seconds') + interval '286.8269 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1204869.2327 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '0783f243eca5434ea57ac9f0fc7f10fd', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1204869.2327 seconds') + interval '237.8098 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1259748.0503 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', '4fb02671cbf1df4cab9b8154217cd721', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1259748.0503 seconds') + interval '257.2458 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1268023.1895 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '18a3f290f93fa74e8c5bea23fff9f3bf', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1268023.1895 seconds') + interval '173.3793 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1132090.9625 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '9ed643ae5e8f5e4681c33c24e23f02c3', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1132090.9625 seconds') + interval '193.7215 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1117692.6631 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '9741434de1b9504e897c2d27c3718321', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1117692.6631 seconds') + interval '182.2828 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1157761.6001 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'fbf948321b3c53499d068d752d400e42', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1157761.6001 seconds') + interval '125.4794 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1285630.1223 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'cd7bdd14516d0740bbba9f6dff2fc643', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1285630.1223 seconds') + interval '106.7797 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1119924.2811 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '60b8fde61fdc604ea8f30642a7bfec20', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1119924.2811 seconds') + interval '225.2585 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1164032.2990 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '1d84d91eef9eba4f95b83548476af27b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1164032.2990 seconds') + interval '116.0732 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1298642.4809 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'f44a9d6e9749cf48951d0b5ccd43f42e', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1298642.4809 seconds') + interval '203.2609 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1313260.1130 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'd66f279552d2eb47975afae3c1354e37', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1313260.1130 seconds') + interval '187.5895 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1305262.8631 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '6df60f09dd169e47871b8527d1846d3e', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1305262.8631 seconds') + interval '127.0471 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1307122.0548 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '08964df9fc4ab14f852ab48c4caeae7d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1307122.0548 seconds') + interval '181.7573 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1227972.2616 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'bd1732670b5dfd498fcf84576ff3a23f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1227972.2616 seconds') + interval '96.3068 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1218794.4827 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '1152622d57e82f49ad6f7c43670e7005', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1218794.4827 seconds') + interval '161.8473 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1319742.4367 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '83398758ff53ab4895d9ba15ab532a02', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1319742.4367 seconds') + interval '3190.0376 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1200997.8342 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'f5295d7ec1c86641b745da66bf3b6b37', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1200997.8342 seconds') + interval '3189.1357 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1248745.6905 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'd035b16b6b865244a29155a93d77296d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1248745.6905 seconds') + interval '286.1603 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1125979.0647 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'b4cce20b4580bf4380215ce59e88615c', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1125979.0647 seconds') + interval '286.2468 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1170900.2390 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'f393b8c76f67df4185c36545484c9fe4', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1170900.2390 seconds') + interval '166.8660 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1338209.6892 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '7fb3abc52bdbdf48826ed4c150d06ed5', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1338209.6892 seconds') + interval '169.4125 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1325867.9153 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'a5bdbe04d3e57246b92373f716b17159', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1325867.9153 seconds') + interval '150.6383 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1288027.3920 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '354a6328392e394391c39b26c3776a76', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1288027.3920 seconds') + interval '182.1927 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1330281.9385 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'a123dc0eefe77c4e9dc5516d57b5790e', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1330281.9385 seconds') + interval '167.7913 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1261168.6580 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '3bb66846739c1148b7359c5f65c8e839', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1261168.6580 seconds') + interval '167.9051 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1226834.4949 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'd135bc8cfe7e6b4e8226f498bfccc151', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1226834.4949 seconds') + interval '168.8604 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1138602.2768 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '3350fa591167ad4fab4f8b746383e645', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1138602.2768 seconds') + interval '172.0024 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1257836.1437 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '36880e1b776a254abde5e4713037bb9e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1257836.1437 seconds') + interval '131.9662 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1170069.7579 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'b57b8910b9b7054d957c833045f1971f', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1170069.7579 seconds') + interval '191.9435 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1209791.7970 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '271be43ee5cbdc449d6e89429fc79a3d', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '1209791.7970 seconds') + interval '191.1505 seconds', (NOW() - interval '1209791.7970 seconds') + interval '0.9264 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1206358.0468 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '61b19a45997ed04da5527f6d1bcc7f5d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1206358.0468 seconds') + interval '265.2599 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1381865.9704 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '53cf37e812738149b8e00c04fcf4d720', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1381865.9704 seconds') + interval '618.5559 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1310019.6772 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'f7c041144150194f835ddd15e9aed628', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1310019.6772 seconds') + interval '127.5228 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1262441.2349 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '0ada06d6f27a154e8c1cf32c6af8381b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1262441.2349 seconds') + interval '202.6154 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1165876.0381 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '7985d26b61894f49ab8b8c5c25aad50d', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1165876.0381 seconds') + interval '303.8159 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1276084.3782 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '8ff37a322da8dc4385f3d9230d2d236e', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1276084.3782 seconds') + interval '323.8817 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1371580.0586 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'b12ffa589192b14a897c122e212f995a', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '1371580.0586 seconds') + interval '322.0950 seconds', (NOW() - interval '1371580.0586 seconds') + interval '1.1009 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1365224.6377 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '8e396d75f814bc40a1f61e3cb1b60d71', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1365224.6377 seconds') + interval '153.2954 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1355929.8111 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '77dcce3e67f24344bfb26b0c81bd1317', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1355929.8111 seconds') + interval '187.3636 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1230919.7336 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '437e4028c422034fbddadfc317b62f9f', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '1230919.7336 seconds') + interval '192.5510 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1208550.7790 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '842be27b0300294c9e82d8c3b0b621e1', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1208550.7790 seconds') + interval '193.0990 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1326835.8758 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'b743ea4c00d79048992bbf1360ea3681', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1326835.8758 seconds') + interval '213.1225 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1372600.5747 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '3f1afb10e58233479ebabfc9edd8305b', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '1372600.5747 seconds') + interval '211.3892 seconds', (NOW() - interval '1372600.5747 seconds') + interval '6.7057 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1201765.4338 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '685e216fb84c094689edc98cab56d88c', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1201765.4338 seconds') + interval '165.0379 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1240832.0696 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'ac3e2723d473f44dab51b1e7840ea85d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1240832.0696 seconds') + interval '216.7888 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1397995.0682 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'd87cab82ca33a3428806f90c834e56ed', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1397995.0682 seconds') + interval '201.9666 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1237504.1288 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '2f6bb250135e654697706f6ab730005d', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1237504.1288 seconds') + interval '25.2778 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1207591.7492 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '5feb4545eb22e84c8d29b055a7361325', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1207591.7492 seconds') + interval '25.3075 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1252873.5549 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '216447634e88264e87ff1272352480e4', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1252873.5549 seconds') + interval '133.3275 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1296559.6143 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'e3e6b65439cfe54699806c5c0116fa56', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1296559.6143 seconds') + interval '162.8712 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1213345.6522 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '4cb9db8e98688e4ba970b94aa0ce5a9e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1213345.6522 seconds') + interval '178.2562 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1283144.2242 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '941c0f103ec052438b7061f13a921e63', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1283144.2242 seconds') + interval '173.3483 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1306291.4537 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000297936', '705-337-023', 'W-7053370901', 'a383f91bda18da4fa69478ed080495dd', 'ST01: Warnung Kamera im Einrichtungsmodus', false, '150', (NOW() - interval '1306291.4537 seconds') + interval '2.3768 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1344504.6951 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '8a33ced31aaf4c48aa914f4e4d77ee0a', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1344504.6951 seconds') + interval '31.2548 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1375820.3551 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '58f50b753453354bab2f994748b09874', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1375820.3551 seconds') + interval '377.7236 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1252583.3794 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '7b9148285b9faa4697ccba518d78e816', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1252583.3794 seconds') + interval '189.2103 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1280351.2794 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '5d5924624f5a1f41a6e51f62a9b7650e', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1280351.2794 seconds') + interval '38.1860 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1254273.5670 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '18f09b9a5234cd4d8a49ca0f0ff3dc81', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1254273.5670 seconds') + interval '151.7261 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1377307.9262 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '8dd6b662b5f8b843a31873f85a7ff61e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1377307.9262 seconds') + interval '202.7470 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1434024.6238 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '27f2df6ed9f73e48b986285b6b96bc57', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1434024.6238 seconds') + interval '207.8289 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1283082.7916 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '7d21113419aeca469bd70c2acbf81a35', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1283082.7916 seconds') + interval '201.2592 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1318415.9558 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'e28ad8fb6e455642b98d0211902d4604', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '1318415.9558 seconds') + interval '215.0889 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1266777.3388 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'd21084063f9979449046895d1b521e39', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1266777.3388 seconds') + interval '124.2565 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1298873.4735 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'aa4d2e1876cce641b81383af85ed58f7', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1298873.4735 seconds') + interval '1.7003 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1448816.6205 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '1c9ba8e12f1e2647b07d5e1dc3236fb2', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1448816.6205 seconds') + interval '1.4695 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1398658.1921 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '0a9cf76a89de8743a1db27903ab1eb42', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1398658.1921 seconds') + interval '19.7675 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1357872.8987 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '1959a2ef9e335a4da001936c674975a9', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1357872.8987 seconds') + interval '19.8112 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1359232.6997 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'a32dc171d0386246bd5c0cb1c29542a7', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1359232.6997 seconds') + interval '85.9604 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1488767.9857 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '9328ea61df2d5f4781ec82e56e4718ab', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1488767.9857 seconds') + interval '49.1766 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1495563.1212 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '12ac62695ba6f44aaa67c2336dcce435', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1495563.1212 seconds') + interval '77.8184 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1519437.4004 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '8fe13fb53cbb0e4091c5088e63d11562', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1519437.4004 seconds') + interval '97.8422 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1307728.1980 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'ce5373a58476b647b462aa1207613bd7', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '1307728.1980 seconds') + interval '97.9153 seconds', (NOW() - interval '1307728.1980 seconds') + interval '1.4051 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1480759.4144 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'ed637e6dc3369449bbdf2b67a912134f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1480759.4144 seconds') + interval '135.1599 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1543384.4071 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'baaacacc4cd9e94fb1778c1ac483bbdf', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1543384.4071 seconds') + interval '177.7357 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1299767.1473 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '1114c76df07dbf479ea7211c494b7357', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1299767.1473 seconds') + interval '180.6501 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1542411.4340 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'e36eb49850b44249b9097bebeef6b28d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1542411.4340 seconds') + interval '151.6729 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1458756.1006 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'abde0d01a5a93d4db1412b1ebbe98c4f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1458756.1006 seconds') + interval '100.7714 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1457838.5992 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'c7f8dc3a08e98547a22e15d7c0c0922b', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1457838.5992 seconds') + interval '3.3670 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1431318.6982 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '9f53ddec27277842ad7a005c9c466286', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1431318.6982 seconds') + interval '204.6514 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1435591.2781 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '91e81fd9343df540b26776b260dd3085', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1435591.2781 seconds') + interval '20.8069 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1424380.1843 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'b606257992cd2041bf717e967adf3510', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1424380.1843 seconds') + interval '40.8345 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1430928.7667 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'a5630648d35beb4382e0fa7652d2dd6d', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '1430928.7667 seconds') + interval '39.0683 seconds', (NOW() - interval '1430928.7667 seconds') + interval '0.2989 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1481048.5909 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '9fbef71243c47446bd90ef0cf108b56d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1481048.5909 seconds') + interval '298.7918 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1517411.1319 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'eff0973a776e5647877cb46665e90346', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1517411.1319 seconds') + interval '3.6025 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1578952.8174 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'bf84331c5b51a046811fc9186bc8e66f', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1578952.8174 seconds') + interval '15.0821 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1512327.7287 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '8d3a634363dc3646b335dc1fcf641c49', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1512327.7287 seconds') + interval '15.3093 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1518820.6131 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '5307fb3943b6f742a704696f9f90a61b', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1518820.6131 seconds') + interval '15.3800 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1547427.5882 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', 'b7a30825eb058b469334cc6021565c1a', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1547427.5882 seconds') + interval '240.6676 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1323526.4715 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '7a3abe930e91c246863c4d22681b4627', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1323526.4715 seconds') + interval '304.7064 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1334160.5705 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '44d78b49b60c024e8e432205de3b790b', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1334160.5705 seconds') + interval '227.6729 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1406909.0770 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'af646550176ae5409d0ba277b15c6801', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1406909.0770 seconds') + interval '295.7033 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1531314.4609 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '22985b87a9970049a1bbe6c2a5c48a79', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1531314.4609 seconds') + interval '225.9575 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1530213.2519 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'ff4e0f6eb313264eaf22a65e159ce507', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1530213.2519 seconds') + interval '179.7922 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1546951.2041 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'cdaaf1734f2f9d48a9945118015e8f4d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1546951.2041 seconds') + interval '114.9702 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1436320.2234 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '03d60dd925e7014b85b06fce34c8acab', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1436320.2234 seconds') + interval '248.0690 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1554578.6187 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '0012f6bf2d8605428e85fc11949e86c0', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1554578.6187 seconds') + interval '56.0312 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1383699.5570 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', 'f1b7beef7f11f14295ac036bd2700c75', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1383699.5570 seconds') + interval '216.2787 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1425434.8148 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '48756f228ed7ca4c90990739ace9b61b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1425434.8148 seconds') + interval '171.8168 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1417281.8668 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '7fda187d1beb924ab3771d422bd2660a', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1417281.8668 seconds') + interval '198.3107 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1399233.9749 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '3300a4f7fa27ad4ebb3a39f5ad6469d7', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '1399233.9749 seconds') + interval '210.0317 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1591356.5391 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '878e493057d0b44cbf36041a77e02a7f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1591356.5391 seconds') + interval '165.8574 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1639965.4840 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'f7fbf07d955b204fad273223bd5a8933', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1639965.4840 seconds') + interval '131.8299 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1381762.5399 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '3d6b6268117a154ab91cd314692a3646', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1381762.5399 seconds') + interval '83.5906 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1582151.3844 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'a50f966519f43c49a1d615007776403d', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1582151.3844 seconds') + interval '191.7865 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1457172.1124 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '6d8fff353b6fdd4e91ad45604bdea25d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1457172.1124 seconds') + interval '2121.1131 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1600348.7986 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '176e705925cb5f4da3a01635e5ecd538', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1600348.7986 seconds') + interval '2120.2688 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1542625.6844 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '17739cec331e474c95bab7aadd6c45b1', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1542625.6844 seconds') + interval '1881.9428 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1483182.8764 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '1390cf66fcb5254d9bf2c55cb18dd81c', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1483182.8764 seconds') + interval '1913.1215 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1644856.7256 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '9d5631ba79a37c4985b1e60b34a549b4', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1644856.7256 seconds') + interval '1933.1618 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1403423.3698 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '6c31ddd4b051344db6aef3f2e5893a80', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '1403423.3698 seconds') + interval '1932.3068 seconds', (NOW() - interval '1403423.3698 seconds') + interval '5.3158 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1540887.3212 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '0b3af36e13db164f81a56e60f3dc0311', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1540887.3212 seconds') + interval '227.0946 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1541697.2882 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', 'fcebf804a8a79b4fb39c3c250c7aae27', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1541697.2882 seconds') + interval '262.4101 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1573308.4054 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'e80bcbae5b6bbd48b62e7ad7c6785487', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1573308.4054 seconds') + interval '200.0279 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1493465.5553 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '0deec72f09ade54bb9762557756e251e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1493465.5553 seconds') + interval '259.7401 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1517226.1881 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '7ad2d51ef3184744a73f575ac7f77a97', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1517226.1881 seconds') + interval '166.4381 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1626747.5494 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'df3ab70b4bf01648af1a3e69d91bb72d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1626747.5494 seconds') + interval '157.5494 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1647954.3144 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '39914c9816b74a449b5dd9f76c91fe81', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1647954.3144 seconds') + interval '17.9093 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1674030.7393 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'd8c415103a04314b9146453fbb3b84d6', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1674030.7393 seconds') + interval '18.0481 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1477370.8836 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'ba5b331a72170442bd8670124cf23cf5', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1477370.8836 seconds') + interval '227.5252 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1600530.8187 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '1582ec067bcb89488f6ca12287a41c56', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1600530.8187 seconds') + interval '156.3042 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1552382.0220 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '633472924907af4abece6428c65e44af', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1552382.0220 seconds') + interval '42.4812 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1527873.2789 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'cf3cbc23907e0f46b8b0e8c6430e4767', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1527873.2789 seconds') + interval '42.4838 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1471371.4787 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', 'a5445144e3690949b16c1c56c5cb5c01', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1471371.4787 seconds') + interval '371.4863 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1675409.4364 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', 'e13b05372f7ef844ad38a000f9a78e19', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1675409.4364 seconds') + interval '371.5268 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1610368.6726 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', 'af1280665f826548a3eaa2d64ca2b04c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1610368.6726 seconds') + interval '191.5033 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1695552.7059 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '090b0600e981c548afced66f13696151', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1695552.7059 seconds') + interval '122.5899 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1640169.9174 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '8e1dbfbebe01d5409e6d3fe89891a94f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1640169.9174 seconds') + interval '188.8087 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1738596.9962 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '92600e773a6fb04ab34cbb94b8213d60', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1738596.9962 seconds') + interval '486.9760 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1468738.6670 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '8f5448bba0ad074f9bf54ef0995fbbc0', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1468738.6670 seconds') + interval '924.8354 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1705645.4956 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '8ec3484ab19861448945ad9050657251', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1705645.4956 seconds') + interval '924.0312 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1646137.6737 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'dc23f084e22a074da49df5b280d24f92', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1646137.6737 seconds') + interval '1001.7490 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1559813.2714 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'c812b4f2cd43dd4f9265e85c9e51ddeb', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1559813.2714 seconds') + interval '2.7425 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1456403.8864 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'fa4b1a79368b8c4a8d3d197cb40da10f', 'ST01: Störung Kamera zu große Teile erkannt', false, '300', (NOW() - interval '1456403.8864 seconds') + interval '1.8796 seconds', (NOW() - interval '1456403.8864 seconds') + interval '0.9767 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1758978.4029 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '8841021b116b7448abf35c655bbc8f5c', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1758978.4029 seconds') + interval '2.2884 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1645863.9161 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'cef1963073c01747aaa5e1c84535ccea', 'ST01: Störung Kamera zu große Teile erkannt', false, '300', (NOW() - interval '1645863.9161 seconds') + interval '1.4280 seconds', (NOW() - interval '1645863.9161 seconds') + interval '1.4275 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1729983.1535 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '95c0d472e850a84cac49d1e238df162e', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1729983.1535 seconds') + interval '1.9644 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1590418.5397 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'afc387f93b5acf4b88b06d4c25ee87f1', 'ST01: Störung Kamera zu große Teile erkannt', false, '300', (NOW() - interval '1590418.5397 seconds') + interval '1.2050 seconds', (NOW() - interval '1590418.5397 seconds') + interval '1.2053 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1697672.0852 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'e7be1a0b8a33ab4680c9d56ad22e523e', 'ST01: Störung Kamera zu große Teile erkannt', false, '300', (NOW() - interval '1697672.0852 seconds') + interval '5.4703 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1575051.8323 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '84a40a1150b43749b3741c0705370a11', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1575051.8323 seconds') + interval '6.4531 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1766738.7825 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '6ff86b5884e5ff4882cbbd01790e27c5', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1766738.7825 seconds') + interval '232.9518 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1472585.7934 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '0b92551cd7954e40b334c5715846f1f3', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1472585.7934 seconds') + interval '233.0068 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1583923.8577 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'c9f770ad55ccfc478cce805fdacdac8f', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1583923.8577 seconds') + interval '187.8185 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1651294.3713 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '3a849d1faa60b247a8001fb9d303bbf5', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1651294.3713 seconds') + interval '187.9342 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1664632.7004 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'b76ba41cf36a3740ab4d711d03a85a16', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1664632.7004 seconds') + interval '180.5930 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1532173.2539 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'ee1964f30977274690cfc67bac3fb180', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1532173.2539 seconds') + interval '25.6559 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1721226.2131 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '78dbc0598b5cbc44a27d4532f5345324', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1721226.2131 seconds') + interval '1371.3102 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1746063.2195 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '7b5d828885fa3443b232c7bd6628a003', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1746063.2195 seconds') + interval '1391.2646 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1565407.6150 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'bf3ed66527fe754d9b6bde8945bca162', 'ST01: Störung Kamera zu große Teile erkannt', false, '300', (NOW() - interval '1565407.6150 seconds') + interval '1385.9447 seconds', (NOW() - interval '1565407.6150 seconds') + interval '37.4365 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1593089.1529 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '606e412c1e668f4696b71e70fbf489fb', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1593089.1529 seconds') + interval '189.8741 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1647490.1832 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'bfebc581e8cc13449acec5d0e0214ed5', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '1647490.1832 seconds') + interval '90.8531 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1651431.5028 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '879fa7cb1cb19148a9e54dc4b3d498a5', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1651431.5028 seconds') + interval '217.4913 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1578883.0544 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '55d64e2c978c1148bfb34b29f3ab5375', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1578883.0544 seconds') + interval '202.9707 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1541983.5387 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'adc6e5071dd7c245ae2bd0036bd16ca9', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1541983.5387 seconds') + interval '220.4821 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1505620.9344 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '60dbae581b307c4daa199737059f7da2', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1505620.9344 seconds') + interval '219.6604 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1571420.5429 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'ff3f6fc4c114e442b4f2652b890c89d8', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1571420.5429 seconds') + interval '120.3331 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1518159.9801 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '88b7bb67ca4ce0428f7d2611e0db26d4', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1518159.9801 seconds') + interval '47.7476 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1714244.4039 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '67a91b769f954d4ebdaf010847a18614', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1714244.4039 seconds') + interval '480.8124 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1835316.6022 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '53b015c29fe9514a9ad894cbb9a947d3', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1835316.6022 seconds') + interval '3.8051 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1789647.6484 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '7426f195407f4d4c954e684b843a3a86', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1789647.6484 seconds') + interval '2.4489 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1812498.6550 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '59b5d817c5d5a64e8fd42867b1003304', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1812498.6550 seconds') + interval '200.8837 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1754683.3485 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '35870405e3b25e4d877a52794f33fa61', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1754683.3485 seconds') + interval '140.7457 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1532037.7216 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', 'ff65d4a3d81d0f46abc5d157ca7c4405', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1532037.7216 seconds') + interval '187.3614 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1835239.4313 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', 'd10ecf4bfb231e41b746849fbee48e26', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1835239.4313 seconds') + interval '1024.4035 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1603750.0936 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '248a29e3fa1a7d4cb069798811eef279', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '1603750.0936 seconds') + interval '135.4835 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1545112.7418 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '290ea3211d8eff4b855af2276364c62a', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1545112.7418 seconds') + interval '6189.4603 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1787142.6742 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'd5b3d26e81676044990f98392593635b', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1787142.6742 seconds') + interval '6200.9081 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1575851.3092 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '1b25ad33d1f5064e9d377e40538f0845', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1575851.3092 seconds') + interval '6220.8354 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1581290.7883 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '6f2809722b8cf746b9be2b2b9f980568', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1581290.7883 seconds') + interval '6220.0089 seconds', (NOW() - interval '1581290.7883 seconds') + interval '505.2718 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1634236.1272 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '17760e4a07a45044a74ba7744d3ccd38', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1634236.1272 seconds') + interval '174.7312 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1695401.3238 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '9b388fd8d6daaa419fabc691adc00fdb', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1695401.3238 seconds') + interval '307.5898 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1881495.6514 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'c89ff8d70e8eeb4eb95e2ac451c6c703', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1881495.6514 seconds') + interval '9244.1648 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1596320.4480 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '85d4744e36109042bf280b5204fcbd5a', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1596320.4480 seconds') + interval '9283.9543 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1688540.1452 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'ef949a9cdc80184690d31cbf6b2c0310', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1688540.1452 seconds') + interval '9303.9164 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1621543.2131 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '7ba78c9830ffe442b9ec63c7fd569ea9', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1621543.2131 seconds') + interval '9303.0658 seconds', (NOW() - interval '1621543.2131 seconds') + interval '751.8446 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1829167.2297 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '98631318d95dbd47a2dfb1ae63c0562e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1829167.2297 seconds') + interval '396.8086 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1661667.9097 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '8ba05a5bad43e748895f06517ba1bf42', 'ST01: Warnung Kamera Herzschlag Zeitüberschreitung', false, '150', (NOW() - interval '1661667.9097 seconds') + interval '0.9843 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1824159.2469 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '552bcd8e2f14e84796322e4370cb392e', 'ST01: Warnung Kamera Herzschlag Zeitüberschreitung', false, '150', (NOW() - interval '1824159.2469 seconds') + interval '1.0042 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1644214.7025 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'c4a486f9dd21f74ca8331ad80586ec8d', 'ST01: Warnung Kamera Herzschlag Zeitüberschreitung', false, '150', (NOW() - interval '1644214.7025 seconds') + interval '0.9812 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1896940.3670 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '032bb2a5b01dcb4ba0915aa6e585145f', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1896940.3670 seconds') + interval '2081.4211 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1862702.2529 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '3519152ca96a8a4a895391c22fd9e43c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1862702.2529 seconds') + interval '2307.7449 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1604880.5317 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', 'df4a88db2271a044949a813280559434', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1604880.5317 seconds') + interval '1336.5510 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1828298.0312 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '52c14590c1f8c046bcaa5bf0f2d63db1', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1828298.0312 seconds') + interval '20427.0243 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1894825.8000 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '16d1c4d46fc7e747b6281730ee920267', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1894825.8000 seconds') + interval '20478.7008 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1612272.2283 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '0a692f9ee144ab4ab784cb01db9f7f7d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1612272.2283 seconds') + interval '20499.3718 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1838253.9552 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'da87a836674aa1408ee838fff2e94f62', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1838253.9552 seconds') + interval '20498.5182 seconds', (NOW() - interval '1838253.9552 seconds') + interval '550.8547 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1649528.2106 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '87e2258c20a64d48b49114d1bb7d5987', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1649528.2106 seconds') + interval '151.6532 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1680264.5368 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'a16ab17bc8c9fb4c9b77af7383f8d2ff', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1680264.5368 seconds') + interval '159.3935 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1761431.9268 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', 'c09274e17082e34ebb1d32763963058a', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1761431.9268 seconds') + interval '1236.3118 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1845119.9364 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '7c359d7ccb2cdd41b9b09e1b7669e94e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1845119.9364 seconds') + interval '1721.8225 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1650015.6130 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'af406b2e47d47e49852a2e3c6d27ca15', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1650015.6130 seconds') + interval '18920.8343 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1888992.4478 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '99dfcc6f29de4b48b7b653332bdc2a14', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1888992.4478 seconds') + interval '18947.2647 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1944700.6249 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '8fd43d57b5743d4e8d0cb3734bb67a47', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1944700.6249 seconds') + interval '18967.2028 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1940765.9661 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'd1c5e14807f4c64cb3c1625e95f52205', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1940765.9661 seconds') + interval '18966.4190 seconds', (NOW() - interval '1940765.9661 seconds') + interval '1060.5312 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1641500.3135 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '0797bf270be5aa4d8537b4a81b084562', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1641500.3135 seconds') + interval '17083.8395 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1631059.2889 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '1e0382451aaf9b489b93b0ebb60c2174', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1631059.2889 seconds') + interval '17103.8631 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1695858.2999 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '58f582f3bc5ecf4099c83fabebaa1147', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1695858.2999 seconds') + interval '17102.1668 seconds', (NOW() - interval '1695858.2999 seconds') + interval '2425.1344 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1908605.9097 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '4e4361133917554fb189d119b89c8780', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1908605.9097 seconds') + interval '2006.6985 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1911948.0354 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'ab19df67c3dba142bdf4d40551074969', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1911948.0354 seconds') + interval '1845.5367 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1787742.3111 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '529afe23b9ac884f8975db93ff008fc1', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1787742.3111 seconds') + interval '20119.4295 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1828443.4282 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '64eddf7580ffb94a8b02185f57421da9', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1828443.4282 seconds') + interval '20149.1905 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1970729.1546 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '3cc6b12deca64d448cf93ac8fa20f2a6', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1970729.1546 seconds') + interval '20169.1473 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1731846.6218 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '81a3784d4556d04888fd4117d486af78', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1731846.6218 seconds') + interval '20168.3588 seconds', (NOW() - interval '1731846.6218 seconds') + interval '1213.4040 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1913839.1928 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'ed31ac522fffc7498fbbc967a51d4217', 'ST01: Warnung Box B nicht abgeholt', false, '150', (NOW() - interval '1913839.1928 seconds') + interval '5468.5246 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1837526.5125 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '8829e7ab144fd240873f00a0d934a050', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1837526.5125 seconds') + interval '13808.7964 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1665102.6262 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '8dc5ffab9ce6834c90b581625b04460c', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1665102.6262 seconds') + interval '13855.6787 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1751061.7186 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '40b1096f535a364dad9a0e5c8f9f5198', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1751061.7186 seconds') + interval '13875.7047 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1992227.5739 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '39240259f24ef542bb267ad5a4915650', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1992227.5739 seconds') + interval '14081.4978 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1970125.4913 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '93e202c27b128144b07f376697edb8c8', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1970125.4913 seconds') + interval '14112.8106 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1879545.4646 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '15a15904ce852142b74d896b898857bf', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1879545.4646 seconds') + interval '14132.8988 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1683781.5115 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '523901e1a387224a9b94e34414dbff7d', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1683781.5115 seconds') + interval '14131.1249 seconds', (NOW() - interval '1683781.5115 seconds') + interval '1338.9885 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1828234.6659 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'ad68691ec13cee4f834d2b09cfafb96f', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1828234.6659 seconds') + interval '3163.4895 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2003672.9714 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'a55c5a51f5dff0429dd18110772b2a65', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2003672.9714 seconds') + interval '2662.9194 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1847112.6871 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '42bc2ac8f63a8b4aa8f74645fc3a8d69', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1847112.6871 seconds') + interval '1378.2693 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1768799.0110 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '20127f5adf8a3b4fb53c16488203fd81', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1768799.0110 seconds') + interval '2447.7652 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1943444.3005 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '9315453ac1eb7748bcc1e97cf9ec5ffd', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '1943444.3005 seconds') + interval '2800.7469 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1741941.2432 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'd03de09e9e502345aff6c22f6ea49cd3', 'ST01: Warnung Box B nicht abgeholt', false, '150', (NOW() - interval '1741941.2432 seconds') + interval '6106.8108 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1966868.3763 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'c63d5130dd1abf41aaad13e35b64fed7', 'ST01: Warnung Box B nicht abgeholt', false, '150', (NOW() - interval '1966868.3763 seconds') + interval '6017.6092 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1788416.4485 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '9cc66df0fdfd9a45ba701f7e37c14058', 'ST01: Warnung Box C nicht abgeholt', false, '150', (NOW() - interval '1788416.4485 seconds') + interval '6024.7608 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1880793.1935 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '4ca4e04c2344c547ab2802898a4887ba', 'ST01: Warnung Box A nicht abgeholt', false, '150', (NOW() - interval '1880793.1935 seconds') + interval '6254.1970 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2054057.9826 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '71225d59b33c34408787eb6f9739f046', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2054057.9826 seconds') + interval '12432.8130 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2007986.3687 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'a90df12d936ef14d958d1c52657c1314', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2007986.3687 seconds') + interval '3396.1164 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2059808.8176 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'ff27d6537b1e1b44b5dd0436efbbe240', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2059808.8176 seconds') + interval '12452.8555 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1875223.0158 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', 'bee9fa640586dc49b8408be65cac55ab', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1875223.0158 seconds') + interval '2875.3741 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1995525.0602 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '35cfe0259b2b58489962ff439399c01e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1995525.0602 seconds') + interval '6374.5412 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1903116.9766 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'd984d52d37313d47870fb30395988c5c', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1903116.9766 seconds') + interval '21781.2092 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1942217.2904 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'fded89415bd4094ea9f11672050fec4a', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1942217.2904 seconds') + interval '21801.1734 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1793883.1898 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '61e55758072ff0478ba1cf107fdfa34e', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1793883.1898 seconds') + interval '3436.9385 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1826222.2624 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '9f437d4017c1bc4991b84d3041f0f762', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1826222.2624 seconds') + interval '3212.4805 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1971903.1679 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', 'bc719f6375e0a14d98187be2013dc59f', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1971903.1679 seconds') + interval '3387.7090 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2057383.8050 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '01218d20a9376e469597cb32c3a30b7e', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2057383.8050 seconds') + interval '26065.6295 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2018808.5849 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'e15b2069abe15d46ad588103ef554b2d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2018808.5849 seconds') + interval '26085.5950 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1785164.2355 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '0f729a697773764d895e503ba3cd4f4e', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '1785164.2355 seconds') + interval '26084.7689 seconds', (NOW() - interval '1785164.2355 seconds') + interval '3657.1139 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1776216.1180 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '67c919186bdd104d9b1a804ff5e7be2c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1776216.1180 seconds') + interval '3321.9947 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1769780.1646 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '9df1980d0b12734a9f30df35e93bd12a', 'ST01: Warnung Box A nicht abgeholt', false, '150', (NOW() - interval '1769780.1646 seconds') + interval '6559.2609 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1857040.9968 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '23900e63b1700748b3d9ef54618a895d', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '1857040.9968 seconds') + interval '14557.2013 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1804540.3787 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '4de461148f6cdd49a53b97123b5f0f71', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1804540.3787 seconds') + interval '14577.2039 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2004740.9745 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'd11dd2285fc8ac4ebbcaa52895cdac53', 'ST01: Störung keine leere Box zum Füllen', false, '300', (NOW() - interval '2004740.9745 seconds') + interval '14572.7190 seconds', (NOW() - interval '2004740.9745 seconds') + interval '3736.3766 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1838942.6510 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'e733f6187f9c0f4ab9e6871541151f5b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1838942.6510 seconds') + interval '3377.6983 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2085675.7068 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'f150f2326372f24297d43834af9e2f95', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '2085675.7068 seconds') + interval '3502.8328 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1789504.4962 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '536dbdd8f520a5438b84b044ec308436', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1789504.4962 seconds') + interval '7013.8707 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1868462.2897 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '8fff1727fc6b44458ac863fad2363d88', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1868462.2897 seconds') + interval '6923.8790 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1854224.7244 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '244b87a3d4d15c43a0840ce6f6b38186', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1854224.7244 seconds') + interval '6929.1454 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2098812.1099 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'd25622101eabe5479168d24addbaa38a', 'ST01: Warnung Box A nicht abgeholt', false, '150', (NOW() - interval '2098812.1099 seconds') + interval '7035.4869 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2053710.0777 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'ea26c6ed4ee8d74992639e81ba3da638', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2053710.0777 seconds') + interval '7160.5894 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1814975.5480 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '57e32e0a6506c34cbd46927c8d772f5d', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1814975.5480 seconds') + interval '3995.1094 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2000374.5581 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '694ea1249054274db9ce0ed0cf1af522', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2000374.5581 seconds') + interval '12955.1270 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2141382.4934 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '434c587d3846fb46b0d9caa45b274159', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2141382.4934 seconds') + interval '4073.8303 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1950962.4693 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '8f3283c6c4289e43ab5ab7205ef97189', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1950962.4693 seconds') + interval '12975.1101 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1904640.5249 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'f760af2ad7100d4bb18bed278f6f8e2a', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1904640.5249 seconds') + interval '3774.9770 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1908409.6600 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'dd488059fa996644bb40b0d93ca711e3', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1908409.6600 seconds') + interval '3792.6048 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1919112.2218 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'f77d1734557fbf479dc9055a59258366', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1919112.2218 seconds') + interval '3792.1780 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1832338.2938 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'dfc7e4be127eee4281563b38cfe347d8', 'ST01: Warnung Box B nicht abgeholt', false, '150', (NOW() - interval '1832338.2938 seconds') + interval '7432.8798 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1959865.9082 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'ce1f317fa09aff439cfc50c217af8742', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '1959865.9082 seconds') + interval '4182.3000 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2181313.6361 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '21d8d318eb57cb409b001b7755a78d79', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2181313.6361 seconds') + interval '7465.3098 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1818929.6942 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '5f8b9739554a0447a18b05656f93dc4e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1818929.6942 seconds') + interval '4274.5582 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1887075.4403 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'f28d06fd7cd93a4b83082bc0548ffb2b', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '1887075.4403 seconds') + interval '4392.7290 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2067392.0487 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '47c1742caf4d6043bb98ca416351f27e', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '2067392.0487 seconds') + interval '4303.8291 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2190688.5968 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '8dad63318fc7824e9f9be7422909eb01', 'ST00: Warnung Zeitüberschreitung MES Handschlag', false, '150', (NOW() - interval '2190688.5968 seconds') + interval '4460.4074 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2038634.4939 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '7d16d5672f88774387ebbf440d5e4504', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2038634.4939 seconds') + interval '4581.9358 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1850807.8545 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'c7bed6511b509949bcc6fc46f885fa3c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1850807.8545 seconds') + interval '7941.1459 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1853710.6023 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '7979d36d17193c4483d5c45075c11f3c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '1853710.6023 seconds') + interval '5172.0896 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1962521.3964 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '3c9437ac2ad83a4c967627acdc0e3b8a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1962521.3964 seconds') + interval '5110.5710 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2003486.4744 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '33d8f8e598ca9f47a2b319994365ac40', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2003486.4744 seconds') + interval '8339.6757 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2030411.3045 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'd13ac22e4db1534db7924a267f51a57f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2030411.3045 seconds') + interval '4982.5504 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1886775.9549 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '5d097da7b326cb4ca0f159327cf04413', 'ST00: Box B Sollstückzahl erreicht', true, '75', NULL, NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1974768.6995 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', '7b8be6395726204c95735dbce8916d25', 'ST00: Warnung Zwei-Augen-Prinzip-Prüfung noch nicht bestätigt', false, '150', (NOW() - interval '1974768.6995 seconds') + interval '7303.6632 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2189742.7370 seconds', '11', '04', '4LGD7405', 'DEMA1023', 'TU-087', '900000134077', '707-944-D11', 'W-7079440101', 'a1bc580a67cc6741b86030cfadfdbe60', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2189742.7370 seconds') + interval '15374.8858 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2190024.4537 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '61f6ea6c95f9d34f9d75263b2567393d', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2190024.4537 seconds') + interval '36.5038 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2043544.9945 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '57701246d9bbb142a5ebe540efc29f6e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2043544.9945 seconds') + interval '66.6972 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2122622.9743 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '4d7aa37533fffd4180c78a8505dae1b6', 'ST00: Warnung Zwei-Augen-Prinzip-Prüfung noch nicht bestätigt', false, '150', (NOW() - interval '2122622.9743 seconds') + interval '7499.4735 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2169158.1003 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'a7a782096040cc4ab2de2210d392ccf5', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2169158.1003 seconds') + interval '133.3758 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2231925.0357 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '53c68707fde95f42a13b96776de61b6e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2231925.0357 seconds') + interval '112.8067 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2005714.8923 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'c54e71982217cf4c8971b155717f84a3', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2005714.8923 seconds') + interval '139.2384 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2064906.8833 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '372425f3ddc5954db4572d5cf1205c21', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2064906.8833 seconds') + interval '113.9932 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1917376.9714 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'a28ebb7e99bd9b448be0ba9d2baaa97a', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1917376.9714 seconds') + interval '228.5742 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2204464.5588 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '7b75e826afba97498384a374634e9555', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2204464.5588 seconds') + interval '210.8764 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1931150.2332 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '41dc99d0beb27d4b9d3671664d7bf449', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '1931150.2332 seconds') + interval '170.9195 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1926722.3052 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'c985b04ae6ae154dba8ab881ed8d6f5a', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '1926722.3052 seconds') + interval '186.6972 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2135221.1279 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '859def8b0e7b5f45b152ae06d5f81efb', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2135221.1279 seconds') + interval '180.4773 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2223671.8585 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'c500682276d57948843f79060ab55e92', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2223671.8585 seconds') + interval '213.9194 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1884469.9384 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '391f6322f43dc340bbb9d8abb3e33788', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '1884469.9384 seconds') + interval '233.9597 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2209973.0840 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '7ba5fcc2a99ce04691148b595dce31ae', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '2209973.0840 seconds') + interval '233.1224 seconds', (NOW() - interval '2209973.0840 seconds') + interval '1.3888 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1916716.2764 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '97c33d51898e06418353e95769451005', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '1916716.2764 seconds') + interval '120.9695 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2046186.3723 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '3152236a0f2239468b07e36bf9f79f18', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2046186.3723 seconds') + interval '98.4584 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2199271.5374 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', 'fff1ff65df5dce4aa536c60c83b7f715', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2199271.5374 seconds') + interval '6231.4977 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1980815.3904 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', 'ef051216455fee488da78048bfd90151', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '1980815.3904 seconds') + interval '6231.5140 seconds', (NOW() - interval '1980815.3904 seconds') + interval '5349.5585 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2036181.0544 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '3fb9ff3c3931224981b8c242b7025754', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2036181.0544 seconds') + interval '363.8020 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2277125.5100 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '716e9a4ded1ab140a5e6cd2297a51b3c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2277125.5100 seconds') + interval '165.9933 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1926284.2318 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'cf360b569fe25f4e9b83f8188101dd28', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1926284.2318 seconds') + interval '356.4848 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2301572.7857 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '1f6b80624f1f904a87e6da740fb7a153', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2301572.7857 seconds') + interval '318.1838 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2326544.8613 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '378d101bd5a28340ab27af2f139a545f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2326544.8613 seconds') + interval '199.5911 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1968069.0835 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '615f45218f19fd4697fa061707993152', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1968069.0835 seconds') + interval '181.1309 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2248479.5806 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '7d59b54dd3e9a34f83f8050f77d83b53', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2248479.5806 seconds') + interval '173.1033 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2139370.6006 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'e1bd1a2f1599424885ef273fab138c5b', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2139370.6006 seconds') + interval '196.0367 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2227293.4528 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '670aae0469def34ea5bfcd647b294213', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2227293.4528 seconds') + interval '149.4021 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2295905.1518 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'a1b1e282cff9c6418874916b6a2adfbf', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2295905.1518 seconds') + interval '176.6613 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1974570.0469 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '1fc4d99fa4a5bd468f38c8bba9c55540', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1974570.0469 seconds') + interval '110.7688 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1952691.7585 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '217791a648e47e4180b4b1a55648f5a6', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1952691.7585 seconds') + interval '173.8681 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2155948.4831 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '498c9136d5f8e34899764e036b8d9c13', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '2155948.4831 seconds') + interval '262.4178 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2170815.7457 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '8f11f32a6d7c6e4fbdffaf3e1175ad79', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2170815.7457 seconds') + interval '262.4435 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2101114.5018 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '02faeb96c28ebb4db231503e10a3769a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2101114.5018 seconds') + interval '156.0344 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2021564.1606 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '91453a3c35c2d945b70f02703f660c43', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2021564.1606 seconds') + interval '152.2490 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1945385.8786 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'bd8e2d9ca0ff144d92690a11ee415626', 'ST00: Box H Sollstückzahl erreicht', false, '75', (NOW() - interval '1945385.8786 seconds') + interval '159.6100 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2066165.7102 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '45899b4c61a17145b13138748126056d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2066165.7102 seconds') + interval '125.2025 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2364982.9407 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', 'b192004fd390d24b8cc50d1d62cf1fd0', 'ST00: Box F Sollstückzahl erreicht', false, '75', (NOW() - interval '2364982.9407 seconds') + interval '159.1721 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2245021.2919 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '7f66f1f9005b944e9494854426995b1f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2245021.2919 seconds') + interval '155.8253 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2271467.8583 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', 'a40f3190cb1b06469207ddd13576bd34', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2271467.8583 seconds') + interval '271.2430 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2131747.2194 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '05aa6db207e29d4b986c9def4a4f6c24', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2131747.2194 seconds') + interval '380.8911 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2271997.8275 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '359d6872c740874989177c215d00e013', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2271997.8275 seconds') + interval '179.6107 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2287595.2766 seconds', '11', '04', '4PGD6405', 'DEMA1015', 'TU-106', '400000297528', '705-778-071', 'W-7057780201', '7b05c15ed57d4546a9da781c93f5214e', 'ST00: Warnung Zwei-Augen-Prinzip-Prüfung noch nicht bestätigt', false, '150', (NOW() - interval '2287595.2766 seconds') + interval '10117.5540 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2149231.2644 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', 'c575d06639240b4cbe681cef4e34fbb5', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2149231.2644 seconds') + interval '225.8506 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2334360.3519 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'a3a26729ab567041b1f96854ed754f47', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2334360.3519 seconds') + interval '203.0105 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '1996112.4382 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'b2912e496536c149828f7b007b4805f9', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '1996112.4382 seconds') + interval '142.5253 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2242106.4813 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '3e389281659b794ba3fad17ad96bbc56', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2242106.4813 seconds') + interval '199.6291 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2284840.7749 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '7d684815c5d7134fa9e36a2ca7551112', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2284840.7749 seconds') + interval '176.9499 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2068543.6245 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'bffbd8170fc4e24991718016adf49729', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2068543.6245 seconds') + interval '402.7028 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2347770.7534 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '231fc0392542cd488f4bd80d292d685e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2347770.7534 seconds') + interval '48.1646 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2411529.1821 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '0b7648111bd98a459d8be920d739507b', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2411529.1821 seconds') + interval '136.1700 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2320010.2554 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '94692054805a5d4d99e7362eae8445f7', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2320010.2554 seconds') + interval '211.3054 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2406496.0330 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'e98a0e250994ab4faf6f984f7fbbc665', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2406496.0330 seconds') + interval '272.9636 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2328386.8496 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'df5d8190d976b943b39aed5183b75a75', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2328386.8496 seconds') + interval '410.7719 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2007391.4288 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'd859ebf0e21c4940be170c229f654573', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2007391.4288 seconds') + interval '168.0900 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2349837.2241 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', 'f74a8e5d1baaf54ba5015f5f1348e83a', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2349837.2241 seconds') + interval '403.0096 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2070627.8267 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '94a319464e72204e9ef2c8ca59dbab36', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2070627.8267 seconds') + interval '992.1377 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2319082.6946 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '92d2d232187b8346bc755bffb0a6df96', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2319082.6946 seconds') + interval '15967.8343 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2123067.9910 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000301370', '606-430-505', 'W-7064300101', '92d2d232187b8346bc755bffb0a6df96', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2123067.9910 seconds') + interval '15967.8343 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2452464.4555 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '2f4e538ced880c449644f2c6c51b27b9', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', NULL, (NOW() - interval '2452464.4555 seconds') + interval '0.6892 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2024183.2134 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'ed3f72683deda14aa7888d107da3b276', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2024183.2134 seconds') + interval '865.9537 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2152314.1057 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '8498a924f3cb414b998c6500decf2919', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2152314.1057 seconds') + interval '813.5563 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2145890.2343 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '314e652c69c1024db302411551bbe271', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2145890.2343 seconds') + interval '282.1175 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2382147.0025 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '7d2c0384daea06499909df880e7b7288', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '2382147.0025 seconds') + interval '121.0158 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2388204.7313 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'e563bc7d799d45448d4bfd66078b6e2f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2388204.7313 seconds') + interval '134.6963 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2242977.2155 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', 'a5947353bb5c33478a185b3ed0c868ab', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2242977.2155 seconds') + interval '88.9558 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2053230.0951 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '47710f80121c8a45827a2735c1564b31', 'ST00: Auftragsende', false, '75', (NOW() - interval '2053230.0951 seconds') + interval '1369.0046 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2097368.1775 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', 'f9f7f120ef05144db69db7488c1e8cc0', 'ST00: Kritische Warnung Letztschussentnahme durchführen', false, '225', (NOW() - interval '2097368.1775 seconds') + interval '99.5300 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2296992.1351 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'a0933b1826b5064d9341d36c0816a9d6', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2296992.1351 seconds') + interval '198.4598 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2237791.2268 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'b1360f9fd783304596d3f149fb000af2', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2237791.2268 seconds') + interval '140.2184 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2113537.9616 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '8786783c9b4f714f9132ff0b63260576', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2113537.9616 seconds') + interval '94.5312 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2153682.4698 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '3cab75cb9a27ff4ba779917b88a3c890', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2153682.4698 seconds') + interval '148.3265 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2352249.5182 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '99245e2cf127594fabc93f659f659250', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2352249.5182 seconds') + interval '333.4413 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2151797.0361 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '0561a24c334e1547a518251917a3b548', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '2151797.0361 seconds') + interval '333.4447 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2272390.4644 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '1f86c79a22d8464789fe94ac3e2f3a53', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2272390.4644 seconds') + interval '123.4958 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2136245.7670 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '856aa148d9d3d74481d3a446bf2ebc13', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2136245.7670 seconds') + interval '115.7705 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2482835.6381 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '4771e07c2ad718428de14feebe702b3d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2482835.6381 seconds') + interval '162.0665 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2388865.1684 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '2057323944945b41bbaa2e69f242a945', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2388865.1684 seconds') + interval '146.7182 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2336338.9508 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'e516486d79c0cf40b23cf4cfeac48285', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2336338.9508 seconds') + interval '127.3458 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2352152.9779 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', 'fd6a42e2d2c77e4fa79b15792563d70f', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2352152.9779 seconds') + interval '2616.7152 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2112536.8905 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', '17c6f8fbd48ac145abdccae80c13a7c9', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2112536.8905 seconds') + interval '29947.5933 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2510506.6378 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', '5cba56018fd4dd45b0c9bbe9ac752d2b', 'ST01: Störung Kamera Teileerkennung Zeitüberschreitung', false, '300', (NOW() - interval '2510506.6378 seconds') + interval '29403.7839 seconds', (NOW() - interval '2510506.6378 seconds') + interval '10163.8204 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2278967.9472 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'abed0632c1526a419583b425975fd66f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2278967.9472 seconds') + interval '180.8181 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2154239.1456 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'bdb3b006b1476a4b9fefbe600399cd49', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2154239.1456 seconds') + interval '134.6173 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2482406.3059 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '67db66697b4abb48ab0f2d68ff13d92a', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2482406.3059 seconds') + interval '174.4589 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2289339.7813 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'bfca263c6b2e7047b532c172f1e00604', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2289339.7813 seconds') + interval '149.1927 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2455477.9934 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', 'b118235650e5bd4089c5fe4c7506cb84', 'ST00: Spritzgussmaschinenstopp Auftragsende', false, '75', (NOW() - interval '2455477.9934 seconds') + interval '121.1217 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2510719.5344 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '0023de649d2b8b4294bf26cf34266049', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2510719.5344 seconds') + interval '125.3684 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2387726.1332 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '1f858c6777b2cf4dbf604e139377126f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2387726.1332 seconds') + interval '178.4636 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2430583.0009 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '1175bf8629631442ac4bd47b30747ea1', 'ST00: Warnung Letztschussentnahme nach aktueller Teilekiste', false, '150', (NOW() - interval '2430583.0009 seconds') + interval '1420.6928 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2492625.4504 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', '4e0cdd0d4640e14c8bad4b36e6aff7ec', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2492625.4504 seconds') + interval '264.6410 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2444277.4987 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', '68bf6c04b7551a44856dfa4ec39584de', 'ST00: Auftragsende', false, '75', (NOW() - interval '2444277.4987 seconds') + interval '3198.7010 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2142261.1995 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', 'dae4a37e6004204f900c8634399cda00', 'ST00: Kritische Warnung Letztschussentnahme durchführen', false, '225', (NOW() - interval '2142261.1995 seconds') + interval '300.4912 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2193791.6495 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', '0e1535eaa6a05147b6162f659bcc1968', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2193791.6495 seconds') + interval '542.3171 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2249317.4702 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'ce3c70199e5c3546ad679319723f8563', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2249317.4702 seconds') + interval '421.3892 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2128669.6915 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '3713aaad819c8640b341eb8e24c52beb', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2128669.6915 seconds') + interval '466.0797 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2173945.3305 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '69e26458f5a4e343b9d48f5dad4f0b79', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2173945.3305 seconds') + interval '135.1605 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2390878.3009 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', '4b4469448dd08c42997d3e39afaeab51', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2390878.3009 seconds') + interval '144.0766 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2275282.1731 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '411eed2f79cf38438f2d30604f853750', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2275282.1731 seconds') + interval '197.0165 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2200078.9075 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '55c67010c911494d8bb41675c7eacb26', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2200078.9075 seconds') + interval '158.9708 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2159560.7093 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', '04d3c0d25d83f14b8066c2c177aded73', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2159560.7093 seconds') + interval '148.5907 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2320609.2126 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '45e69b226d63b14c9d9acd52d9ade250', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2320609.2126 seconds') + interval '796.3071 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2460908.1168 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', '4770a3336390044ea7f8fd0211cc160b', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '2460908.1168 seconds') + interval '796.3832 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2298591.8433 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '1e02d81bcc43bd41ae1edc77e3893671', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2298591.8433 seconds') + interval '176.4512 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2374552.1044 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'daff6efb86da614a8941e52c3ab61666', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2374552.1044 seconds') + interval '138.7277 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2418193.5470 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'edc6ca5ecdeb4f44a6fcc439851b86f3', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2418193.5470 seconds') + interval '100.3617 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2283313.8736 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '53ec200814298343b1276ba36d7c60bd', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2283313.8736 seconds') + interval '186.4535 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2505699.7636 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', 'e0e8ad1866d0264e8a0ed01937a0904c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2505699.7636 seconds') + interval '176.3224 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2408794.1505 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '9b784f6f8d4590438325a629d556e763', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2408794.1505 seconds') + interval '169.1297 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2559649.3430 seconds', '11', '04', '4LGD7417', 'DEMA1005', 'TU-096', '400000299538', '705-611-012', 'W-7056110301', '21e963d603cb0e41ad42b1a8e525869a', 'ST00: Box E Sollstückzahl erreicht', false, '75', (NOW() - interval '2559649.3430 seconds') + interval '148.4119 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2597317.3387 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'c6470889fbdf3749a2d113de58d7989c', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2597317.3387 seconds') + interval '138.3559 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2280034.0739 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', 'ff13799106d1604988de3ea0df7f068b', 'ST00: Warnung Letztschussentnahme nach aktueller Teilekiste', false, '150', (NOW() - interval '2280034.0739 seconds') + interval '1725.7898 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2351513.0087 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '5be1e149470c194a9f18b820ef805653', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2351513.0087 seconds') + interval '216.5540 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2546132.0752 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '4fa3a12e2fe7eb409bc7635f3f235765', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2546132.0752 seconds') + interval '144.3881 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2334285.6032 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', '45b16f41b53b71498ba5dd3b37f55149', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2334285.6032 seconds') + interval '59.5780 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2461976.5906 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'b620c4e091daf74bbba95f8ac79a8ae5', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2461976.5906 seconds') + interval '211.5091 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2528592.8200 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '6583943f1d20f24b8d142a5527eea103', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2528592.8200 seconds') + interval '172.1909 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2557610.2043 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', '6f5a1c2d03f48f4db81841704dded047', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2557610.2043 seconds') + interval '134.3485 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2502581.7059 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '37eeff277bd350419929161bdd7f912c', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2502581.7059 seconds') + interval '132.9168 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2620617.7559 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', 'e95575afb002ac49a1b25cc25967358f', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2620617.7559 seconds') + interval '132.1758 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2204244.0297 seconds', '11', '04', '4PGD6405', 'DEMA1012', 'TU-090', '400000305543', '772-718-502', 'W-7727180601', '0471dc7cd6345442b6cda0fa78f2b35c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2204244.0297 seconds') + interval '169.5066 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2299812.7694 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '26e820089878ab4fa8c1220c09ca857f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2299812.7694 seconds') + interval '154.7604 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2295057.7396 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '0ef11387a38b8546b0532b9b5701f392', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2295057.7396 seconds') + interval '130.3814 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2231418.1762 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'e12c6b1bd3ad694abdbdb31c0172d811', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2231418.1762 seconds') + interval '111.3878 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2415228.2233 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'b9b8365629d6ff4aaf78702ab1103e6c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2415228.2233 seconds') + interval '149.0855 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2353113.9979 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '6d69692a6b527e43a9004a5bfd2c1a5e', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2353113.9979 seconds') + interval '161.7916 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2664986.0452 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'b1bb321ff32f674bb559bb0d1bd06544', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2664986.0452 seconds') + interval '215.3223 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2438203.4351 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '35d6d3050121364a9433d464606a2261', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2438203.4351 seconds') + interval '144.4781 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2693649.2314 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', '718ce8c6c741944885ebe28da656534f', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2693649.2314 seconds') + interval '177.2951 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2540987.7800 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '7ae0e209aa197b4ca500e64018775b41', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '2540987.7800 seconds') + interval '179.2687 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2655224.4932 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '16e059c5db8aed4bb332ff8d4682bd97', 'ST00: Spritzgussmaschinenstopp Störung', false, '75', (NOW() - interval '2655224.4932 seconds') + interval '205.7227 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2225095.9308 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '68518c5780702e469e466d6df4c8699d', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2225095.9308 seconds') + interval '234.7444 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2405879.7461 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '89ba65d4a389794a9364b1286a865934', 'ST01: Störung Kamera zu kleine Teile erkannt', false, '300', (NOW() - interval '2405879.7461 seconds') + interval '224.8913 seconds', (NOW() - interval '2405879.7461 seconds') + interval '1.2919 seconds');
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2339260.2890 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', 'c4bd4e6b8ca8504c996850986e518a81', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2339260.2890 seconds') + interval '54.9874 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2264667.3072 seconds', '11', '04', '4PGD6405', 'DEMA1027', 'TU-079', '400000306267', '705-160-061', 'W-7051600702', 'd1047636562850498b29c11c95a4f321', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2264667.3072 seconds') + interval '107.1587 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2404900.6474 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', '6c93f2c97641e244908faa4ed35d19ef', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2404900.6474 seconds') + interval '142.4742 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2364868.4983 seconds', '11', '04', '4GGD5507', 'FERR0070', 'TU-080', '400000306264', '705-329-041', 'W-7053290301', '97ef311e39365347937033d0de265a17', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2364868.4983 seconds') + interval '150.3051 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2578301.9841 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', 'b13d804e5646e34c90563c67c5a2cb2f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2578301.9841 seconds') + interval '122.3207 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2309242.3916 seconds', '11', '04', '4PGD6407', 'DEMA1025', 'TU-112', '400000297937', '705-180-081', 'W-7051800302', 'af0d2624436b1247812cbf7a335e2543', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2309242.3916 seconds') + interval '151.5029 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2533165.6924 seconds', '11', '04', '4PGD6407', 'DEMA1001', 'TU-092', '400000299545', '705-330-012', 'W-7053300201', '435b608aa2d1d64a906f45b6f63d617d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2533165.6924 seconds') + interval '128.6515 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2438405.2791 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'b34f5b59bba5694d83bc8a5d97fc3623', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2438405.2791 seconds') + interval '127.5271 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2517969.9033 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '3fe2a452bdface4cbf7a636009abc95d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2517969.9033 seconds') + interval '136.8133 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2665984.7047 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', '09e79b4a49a91f429577396c37c81a61', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2665984.7047 seconds') + interval '138.7619 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2282491.3681 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '9e99abf59a3d6f4785dd61e065b4c895', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2282491.3681 seconds') + interval '116.3893 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2745656.0081 seconds', '11', '04', '4PGD6407', 'DEMA1019', 'TU-082', '400000301715', '705-375-001', 'W-7053750401', 'fdb81f214b9444489583976a5b87872c', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2745656.0081 seconds') + interval '196.4640 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2573374.7167 seconds', '11', '04', '4PGD6407', 'DEMA1031', 'TU-075', '400000308905', '772-759-502', 'W-7727590301', 'c9beae24d7b1774f9977273c3f88d640', 'ST01: Warnung Kamera im Einrichtungsmodus', false, '150', (NOW() - interval '2573374.7167 seconds') + interval '2.2109 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2442679.5325 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', '259689ce88c9bc45b2e77652ce3933d2', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2442679.5325 seconds') + interval '152.1043 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2416649.6881 seconds', '11', '04', '4PGD6405', 'DEMA1038', 'TU-102', '400000297532', '705-778-071', 'W-7057780302', '6d160434c4a5254aa070fcc04b6dbe39', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2416649.6881 seconds') + interval '182.8059 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2369139.2332 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'c580e84879911c45ab723c42557aec7a', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2369139.2332 seconds') + interval '321.6118 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2382603.4466 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '79531a908466d8419c7698e502e4a92e', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2382603.4466 seconds') + interval '397.7949 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2371057.6813 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', 'adb3fc4789cf2445bfcadb27854ec840', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2371057.6813 seconds') + interval '134.1137 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2565801.8458 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', '21bb3e09ed0dc04c9b5b897d59507a7c', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2565801.8458 seconds') + interval '154.5733 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2710096.6907 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', 'fbc84967f30ae44cb79b6732750c775d', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2710096.6907 seconds') + interval '116.1824 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2659443.3287 seconds', '11', '04', '4GGD5507', 'FERR0090', 'TU-085', '400000305561', '706-475-001', 'W-7064750101', 'bbacfa9a68e5184fb376678677737761', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2659443.3287 seconds') + interval '281.5045 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2716439.3127 seconds', '11', '04', '4PGD6405', 'DEMA1013', 'TU-094', '400000305550', '705-374-001', 'W-7053740401', '9df5ac653960b246b318e528c3f9fb50', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2716439.3127 seconds') + interval '286.6418 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2306450.7101 seconds', '11', '04', '4PGD6407', 'DEMA1032', 'TU-095', '400000297664', '706-324-003', 'W-7063240301', 'ee19234d5f92394999ffed1b214a283e', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2306450.7101 seconds') + interval '252.7079 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2349158.3805 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', '41d32596c9180945ac93df0f2be2c395', 'ST00: Hand / Stopp', false, '75', (NOW() - interval '2349158.3805 seconds') + interval '93.5751 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2318316.7200 seconds', '11', '04', '4PGD6405', 'DEMA1014', 'TU-110', '400000305554', '705-777-021', 'W-7057770303', '21eeb9f24f929e48bdea6249b6031b92', 'ST00: Warnung Maschine durch MES gestoppt', false, '150', (NOW() - interval '2318316.7200 seconds') + interval '93.6989 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2388675.0158 seconds', '11', '04', '4GGD5507', 'FERR0069', 'TU-083', '400000305539', '705-254-042', 'W-7052540301', '875d0daeab1dbf4394024d45cd99aa3f', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2388675.0158 seconds') + interval '111.1465 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2652747.2359 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '9b93eb4eef9e234b8b90383143c4ad20', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2652747.2359 seconds') + interval '131.0987 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2603231.0756 seconds', '11', '04', '4PGD6407', 'DEMA1008', 'TU-111', '400000299548', '705-361-035', 'W-7053611002', 'af129834078628438b6805479f3a6a7d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2603231.0756 seconds') + interval '164.6527 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2468101.1355 seconds', '11', '04', '4PGD6407', 'DEMA1022', 'TU-098', '400000297679', '705-362-084', 'W-7053620502', 'aa12c9602f97a84881a2ae16ab4aadbc', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2468101.1355 seconds') + interval '156.7522 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2585873.9410 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '9d067a6e033f604f88c1cd61c362d735', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2585873.9410 seconds') + interval '121.4492 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2753532.3564 seconds', '11', '04', '4PGD6407', 'DEMA1028', 'TU-088', '400000299555', '705-309-004', 'W-7053090602', '21bd437fd7f2964dad6fa659b041a75c', 'ST00: Box D Sollstückzahl erreicht', false, '75', (NOW() - interval '2753532.3564 seconds') + interval '195.0106 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2705945.1193 seconds', '11', '04', '4PGD6407', 'DEMA1029', 'TU-107', '400000299556', '705-309-004', 'W-7053090601', '6906362661b8bd4aa152093f5b9f4322', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2705945.1193 seconds') + interval '108.4160 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2484825.8739 seconds', '11', '04', '4PGD6407', 'DEMA1009', 'TU-099', '400000300870', '706-538-001', 'W-7065380101', 'c905f90c911e844289c3200ea91ce918', 'ST00: Box B Sollstückzahl erreicht', false, '75', (NOW() - interval '2484825.8739 seconds') + interval '190.3616 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2511730.3492 seconds', '11', '04', '4PGD6407', 'DEMA1026', 'TU-077', '400000302285', '705-309-004', 'W-7053090603', '0dcc1e2a5fa6c1418928403e21fe560d', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2511730.3492 seconds') + interval '191.0520 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2460772.2708 seconds', '11', '04', '4PGD6407', 'DEMA1020', 'TU-093', '400000297703', '705-361-033', 'W-7053610801', 'd5f62ef7c6fd44429e52b37729c1df11', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2460772.2708 seconds') + interval '120.0045 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2729404.0171 seconds', '11', '04', '4PGD6407', 'DEMA1002', 'TU-100', '400000299550', '706-491-001', 'W-7064910101', '39e0136ae588d346b398021191bfb005', 'ST00: Box C Sollstückzahl erreicht', false, '75', (NOW() - interval '2729404.0171 seconds') + interval '137.8607 seconds', NULL);
INSERT INTO public.usecase_alarms VALUES (NOW() - interval '2833125.6630 seconds', '11', '04', '4PGD6407', 'DEMA1004', 'TU-105', '400000301373', '705-337-023', 'W-7053370902', '44e3a95a15e09c4a8b9cb0085d424f8f', 'ST00: Box A Sollstückzahl erreicht', false, '75', (NOW() - interval '2833125.6630 seconds') + interval '140.0930 seconds', NULL);

-- *** INSERTING AVAILABILITY, PERFORMANCE, CPM_P4 & SCRAP ***
INSERT INTO public.usecase_availability VALUES (NOW() - interval '254.90 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '254.90 hours') + interval '8781 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '254.90 hours', '706-538-001', 7.08, '400000300870', 'W-7065380101', 23.86, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '254.90 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.68, 1, '20.0'
            FROM generate_series(1, 383) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '254.90 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 377, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '254.90 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '630.92 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'STANDBY', (NOW() - interval '630.92 hours') + interval '10515 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '630.92 hours', '705-180-081', 7.10, '400000297937', 'W-7051800302', 20.28, '11', '04', '4PGD6407', 'DEMA1025');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '464.15 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '464.15 hours') + interval '14237 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '464.15 hours', '705-309-004', 4.29, '400000299556', 'W-7053090601', 18.20, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '464.15 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.80, 1, '20.0'
            FROM generate_series(1, 674) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '464.15 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 664, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '464.15 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '162.83 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '162.83 hours') + interval '8965 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '162.83 hours', '705-309-004', 6.79, '400000299555', 'W-7053090602', 19.52, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '162.83 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.51, 1, '20.0'
            FROM generate_series(1, 388) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '162.83 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 385, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '162.83 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '718.22 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '718.22 hours') + interval '10950 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '718.22 hours', '606-430-505', 3.21, '400000301370', 'W-7064300101', 20.74, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '718.22 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                19.75, 1, '20.0'
            FROM generate_series(1, 467) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '718.22 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 460, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '718.22 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '677.47 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '677.47 hours') + interval '13751 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '677.47 hours', '705-362-084', 3.38, '400000297679', 'W-7053620502', 22.57, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '677.47 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                19.82, 1, '20.0'
            FROM generate_series(1, 640) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '677.47 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 631, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '677.47 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '573.28 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '573.28 hours') + interval '7689 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '573.28 hours', '706-491-001', 8.28, '400000299550', 'W-7064910101', 20.67, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '573.28 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                20.29, 1, '20.0'
            FROM generate_series(1, 350) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '573.28 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 349, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '573.28 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '335.13 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '335.13 hours') + interval '5764 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '335.13 hours', '705-309-004', 3.40, '400000302285', 'W-7053090603', 21.15, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '335.13 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                19.81, 1, '20.0'
            FROM generate_series(1, 266) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '335.13 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 262, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '335.13 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '391.28 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '391.28 hours') + interval '7683 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '391.28 hours', '705-361-033', 5.11, '400000297703', 'W-7053610801', 22.10, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '391.28 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                20.12, 1, '20.0'
            FROM generate_series(1, 336) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '391.28 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 335, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '391.28 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '261.04 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '261.04 hours') + interval '8299 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '261.04 hours', '705-361-035', 7.00, '400000299548', 'W-7053611002', 23.23, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '261.04 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.44, 1, '20.0'
            FROM generate_series(1, 393) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '261.04 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 389, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '261.04 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '140.24 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '140.24 hours') + interval '5911 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '140.24 hours', '705-309-004', 4.45, '400000299555', 'W-7053090602', 20.34, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '140.24 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.03, 1, '20.0'
            FROM generate_series(1, 265) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '140.24 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 264, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '140.24 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '502.84 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'STANDBY', (NOW() - interval '502.84 hours') + interval '9091 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '502.84 hours', '772-718-502', 3.58, '400000305543', 'W-7727180601', 23.97, '11', '04', '4PGD6405', 'DEMA1012');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '523.99 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '523.99 hours') + interval '12784 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '523.99 hours', '705-309-004', 6.70, '400000302285', 'W-7053090603', 19.65, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '523.99 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                19.80, 1, '20.0'
            FROM generate_series(1, 547) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '523.99 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 537, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '523.99 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '221.05 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'STANDBY', (NOW() - interval '221.05 hours') + interval '6118 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '221.05 hours', '705-329-041', 2.16, '400000306264', 'W-7053290301', 23.57, '11', '04', '4GGD5507', 'FERR0070');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '529.52 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '529.52 hours') + interval '6630 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '529.52 hours', '705-374-001', 2.02, '400000305550', 'W-7053740401', 23.55, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '529.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                21.84, 1, '20.0'
            FROM generate_series(1, 299) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '529.52 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 295, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '529.52 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '114.21 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '114.21 hours') + interval '11703 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '114.21 hours', '705-361-035', 5.24, '400000299548', 'W-7053611002', 18.38, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '114.21 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.67, 1, '20.0'
            FROM generate_series(1, 517) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '114.21 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 510, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '114.21 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '501.35 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '501.35 hours') + interval '4080 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '501.35 hours', '705-362-084', 6.06, '400000297679', 'W-7053620502', 21.04, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '501.35 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.43, 1, '20.0'
            FROM generate_series(1, 182) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '501.35 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 179, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '501.35 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '415.19 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '415.19 hours') + interval '12205 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '415.19 hours', '705-375-001', 3.86, '400000301715', 'W-7053750401', 18.21, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '415.19 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                19.57, 1, '20.0'
            FROM generate_series(1, 539) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '415.19 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 529, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '415.19 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '468.62 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '468.62 hours') + interval '13132 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '468.62 hours', '705-309-004', 8.73, '400000299556', 'W-7053090601', 22.32, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '468.62 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.38, 1, '20.0'
            FROM generate_series(1, 573) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '468.62 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 571, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '468.62 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '455.00 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '455.00 hours') + interval '11165 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '455.00 hours', '705-375-001', 4.96, '400000301715', 'W-7053750401', 18.47, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '406.64 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '406.64 hours') + interval '8179 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '406.64 hours', '705-254-042', 5.36, '400000305539', 'W-7052540301', 22.97, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '406.64 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.93, 1, '20.0'
            FROM generate_series(1, 361) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '406.64 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 357, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '406.64 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '105.65 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '105.65 hours') + interval '14398 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '105.65 hours', '705-309-004', 3.20, '400000299555', 'W-7053090602', 18.53, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '105.65 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.04, 1, '20.0'
            FROM generate_series(1, 641) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '105.65 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 630, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '105.65 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '30.61 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '30.61 hours') + interval '4570 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '30.61 hours', '705-361-033', 5.09, '400000297703', 'W-7053610801', 19.71, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '584.86 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '584.86 hours') + interval '9823 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '584.86 hours', '705-375-001', 3.53, '400000301715', 'W-7053750401', 23.03, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '584.86 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                19.61, 1, '20.0'
            FROM generate_series(1, 460) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '584.86 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 458, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '584.86 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '67.24 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'PRODUCTION', (NOW() - interval '67.24 hours') + interval '11070 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '67.24 hours', '705-337-023', 3.02, '400000297936', 'W-7053370901', 20.77, '11', '04', '4PGD6407', 'DEMA1004');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '67.24 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'RUN', 
                20.87, 1, '20.0'
            FROM generate_series(1, 503) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '67.24 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'GOOD_PART', 495, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '67.24 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '653.85 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'STANDBY', (NOW() - interval '653.85 hours') + interval '9412 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '653.85 hours', '705-374-001', 4.53, '400000305550', 'W-7053740401', 19.91, '11', '04', '4PGD6405', 'DEMA1013');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '594.56 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '594.56 hours') + interval '10364 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '594.56 hours', '705-778-071', 3.49, '400000297528', 'W-7057780201', 22.65, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '594.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.15, 1, '20.0'
            FROM generate_series(1, 484) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '594.56 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 480, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '594.56 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '301.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '301.87 hours') + interval '5474 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '301.87 hours', '705-309-004', 4.60, '400000299555', 'W-7053090602', 22.67, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '301.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.12, 1, '20.0'
            FROM generate_series(1, 258) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '301.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 256, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '301.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '404.22 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '404.22 hours') + interval '10643 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '404.22 hours', '705-361-033', 7.50, '400000297703', 'W-7053610801', 20.62, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '404.22 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                19.99, 1, '20.0'
            FROM generate_series(1, 489) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '404.22 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 483, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '404.22 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '202.94 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '202.94 hours') + interval '11094 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '202.94 hours', '706-475-001', 7.86, '400000305561', 'W-7064750101', 18.28, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '202.94 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                20.78, 1, '20.0'
            FROM generate_series(1, 504) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '202.94 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 498, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '202.94 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '556.27 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '556.27 hours') + interval '4643 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '556.27 hours', '705-361-035', 8.71, '400000299548', 'W-7053611002', 19.28, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '556.27 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.18, 1, '20.0'
            FROM generate_series(1, 212) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '556.27 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 210, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '556.27 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '61.08 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'PRODUCTION', (NOW() - interval '61.08 hours') + interval '10872 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '61.08 hours', '705-330-012', 7.72, '400000299545', 'W-7053300201', 19.91, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '61.08 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'RUN', 
                20.42, 1, '20.0'
            FROM generate_series(1, 506) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '61.08 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'GOOD_PART', 504, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '61.08 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '212.45 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '212.45 hours') + interval '4454 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '212.45 hours', '705-254-042', 8.49, '400000305539', 'W-7052540301', 21.16, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '74.04 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'W-7053370902', 'STANDBY', (NOW() - interval '74.04 hours') + interval '12313 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '74.04 hours', '705-337-023', 3.23, '400000301373', 'W-7053370902', 18.86, '11', '04', '4PGD6407', 'DEMA1004');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '207.16 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '207.16 hours') + interval '6624 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '207.16 hours', '705-309-004', 5.34, '400000299556', 'W-7053090601', 19.77, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '207.16 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.36, 1, '20.0'
            FROM generate_series(1, 309) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '207.16 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 306, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '207.16 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '98.54 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '98.54 hours') + interval '13364 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '98.54 hours', '705-160-061', 5.18, '400000306267', 'W-7051600702', 20.28, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '98.54 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                20.84, 1, '20.0'
            FROM generate_series(1, 574) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '98.54 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 572, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '98.54 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '52.59 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '52.59 hours') + interval '12882 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '52.59 hours', '705-361-033', 8.55, '400000297703', 'W-7053610801', 21.04, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '52.59 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                19.81, 1, '20.0'
            FROM generate_series(1, 559) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '52.59 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 557, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '52.59 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '411.14 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '411.14 hours') + interval '4856 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '411.14 hours', '606-430-505', 8.80, '400000301370', 'W-7064300101', 21.18, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '411.14 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.30, 1, '20.0'
            FROM generate_series(1, 213) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '411.14 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 210, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '411.14 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '631.45 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '631.45 hours') + interval '11651 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '631.45 hours', '705-309-004', 2.30, '400000299555', 'W-7053090602', 23.47, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '631.45 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.90, 1, '20.0'
            FROM generate_series(1, 542) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '631.45 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 535, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '631.45 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '51.41 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '51.41 hours') + interval '13435 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '51.41 hours', '705-329-041', 6.83, '400000306264', 'W-7053290301', 19.85, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '51.41 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.68, 1, '20.0'
            FROM generate_series(1, 597) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '51.41 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 589, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '51.41 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '351.01 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '351.01 hours') + interval '9602 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '351.01 hours', '705-361-033', 3.31, '400000297703', 'W-7053610801', 22.81, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '44.32 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '44.32 hours') + interval '12268 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '44.32 hours', '705-254-042', 2.93, '400000305539', 'W-7052540301', 20.09, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '44.32 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.05, 1, '20.0'
            FROM generate_series(1, 557) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '44.32 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 546, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '44.32 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '479.79 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '479.79 hours') + interval '11093 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '479.79 hours', '772-718-502', 8.87, '400000305543', 'W-7727180601', 20.97, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '479.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                20.90, 1, '20.0'
            FROM generate_series(1, 473) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '479.79 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 464, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '479.79 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '286.81 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '286.81 hours') + interval '11859 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '286.81 hours', '705-309-004', 6.89, '400000302285', 'W-7053090603', 20.05, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '286.81 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.03, 1, '20.0'
            FROM generate_series(1, 521) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '286.81 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 512, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '286.81 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '164.98 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'W-7057770303', 'PRODUCTION', (NOW() - interval '164.98 hours') + interval '7023 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '164.98 hours', '705-777-021', 8.71, '400000305554', 'W-7057770303', 18.18, '11', '04', '4PGD6405', 'DEMA1014');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '164.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'W-7057770303', 'RUN', 
                20.63, 1, '20.0'
            FROM generate_series(1, 302) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '164.98 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'GOOD_PART', 298, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '164.98 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '266.19 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '266.19 hours') + interval '8826 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '266.19 hours', '706-324-003', 8.63, '400000297664', 'W-7063240301', 23.47, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '266.19 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                19.92, 1, '20.0'
            FROM generate_series(1, 377) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '266.19 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 375, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '266.19 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '412.73 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '412.73 hours') + interval '8755 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '412.73 hours', '606-430-505', 3.62, '400000301370', 'W-7064300101', 19.62, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '412.73 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.44, 1, '20.0'
            FROM generate_series(1, 386) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '412.73 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 380, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '412.73 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '259.93 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'STANDBY', (NOW() - interval '259.93 hours') + interval '13171 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '259.93 hours', '705-180-081', 8.45, '400000297937', 'W-7051800302', 22.88, '11', '04', '4PGD6407', 'DEMA1025');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '568.39 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'STANDBY', (NOW() - interval '568.39 hours') + interval '3637 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '568.39 hours', '705-180-081', 8.98, '400000297937', 'W-7051800302', 20.65, '11', '04', '4PGD6407', 'DEMA1025');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '709.82 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '709.82 hours') + interval '7982 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '709.82 hours', '705-361-035', 4.51, '400000299548', 'W-7053611002', 23.00, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '709.82 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.71, 1, '20.0'
            FROM generate_series(1, 345) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '709.82 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 339, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '709.82 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '37.08 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '37.08 hours') + interval '10387 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '37.08 hours', '705-254-042', 8.62, '400000305539', 'W-7052540301', 22.49, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '37.08 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                21.49, 1, '20.0'
            FROM generate_series(1, 463) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '37.08 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 460, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '37.08 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '217.76 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '217.76 hours') + interval '3805 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '217.76 hours', '706-538-001', 3.65, '400000300870', 'W-7065380101', 20.47, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '217.76 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.84, 1, '20.0'
            FROM generate_series(1, 163) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '217.76 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 160, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '217.76 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '197.25 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '197.25 hours') + interval '13995 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '197.25 hours', '705-309-004', 7.66, '400000299555', 'W-7053090602', 18.92, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '197.25 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.88, 1, '20.0'
            FROM generate_series(1, 646) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '197.25 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 639, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '197.25 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '189.43 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '189.43 hours') + interval '7592 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '189.43 hours', '705-361-035', 4.30, '400000299548', 'W-7053611002', 19.68, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '189.43 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.79, 1, '20.0'
            FROM generate_series(1, 359) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '189.43 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 357, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '189.43 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '115.10 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '115.10 hours') + interval '12138 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '115.10 hours', '705-309-004', 5.09, '400000302285', 'W-7053090603', 19.79, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '115.10 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                20.62, 1, '20.0'
            FROM generate_series(1, 553) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '115.10 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 551, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '115.10 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '517.09 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'STANDBY', (NOW() - interval '517.09 hours') + interval '13821 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '517.09 hours', '705-778-071', 8.08, '400000297532', 'W-7057780302', 20.06, '11', '04', '4PGD6405', 'DEMA1038');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '475.26 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '475.26 hours') + interval '12141 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '475.26 hours', '705-329-041', 2.78, '400000306264', 'W-7053290301', 21.81, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '475.26 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.78, 1, '20.0'
            FROM generate_series(1, 527) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '475.26 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 517, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '475.26 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '417.02 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '417.02 hours') + interval '8121 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '417.02 hours', '705-254-042', 7.27, '400000305539', 'W-7052540301', 18.57, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '421.28 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '421.28 hours') + interval '6730 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '421.28 hours', '705-254-042', 3.33, '400000305539', 'W-7052540301', 20.06, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '497.62 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '497.62 hours') + interval '4090 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '497.62 hours', '705-361-035', 6.02, '400000299548', 'W-7053611002', 19.97, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '497.62 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.33, 1, '20.0'
            FROM generate_series(1, 183) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '497.62 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 182, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '497.62 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '61.21 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '61.21 hours') + interval '11322 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '61.21 hours', '705-375-001', 3.49, '400000301715', 'W-7053750401', 19.86, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '544.05 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'PRODUCTION', (NOW() - interval '544.05 hours') + interval '10990 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '544.05 hours', '705-330-012', 7.51, '400000299545', 'W-7053300201', 23.17, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '544.05 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'RUN', 
                21.56, 1, '20.0'
            FROM generate_series(1, 510) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '544.05 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'GOOD_PART', 500, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '544.05 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '207.36 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '207.36 hours') + interval '11778 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '207.36 hours', '705-309-004', 2.49, '400000299555', 'W-7053090602', 21.01, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '207.36 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.67, 1, '20.0'
            FROM generate_series(1, 538) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '207.36 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 527, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '207.36 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '456.20 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '456.20 hours') + interval '10510 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '456.20 hours', '705-309-004', 6.86, '400000302285', 'W-7053090603', 23.82, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '456.20 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                19.83, 1, '20.0'
            FROM generate_series(1, 447) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '456.20 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 442, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '456.20 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '469.20 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '469.20 hours') + interval '7190 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '469.20 hours', '705-254-042', 5.99, '400000305539', 'W-7052540301', 23.38, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '324.71 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '324.71 hours') + interval '7734 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '324.71 hours', '705-361-035', 7.65, '400000299548', 'W-7053611002', 23.88, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '570.95 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '570.95 hours') + interval '11728 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '570.95 hours', '705-611-012', 6.69, '400000299538', 'W-7056110301', 23.06, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '570.95 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                20.15, 1, '20.0'
            FROM generate_series(1, 504) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '570.95 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 503, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '570.95 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '154.49 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '154.49 hours') + interval '10168 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '154.49 hours', '705-361-035', 2.39, '400000299548', 'W-7053611002', 23.50, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '154.49 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.94, 1, '20.0'
            FROM generate_series(1, 433) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '154.49 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 427, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '154.49 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '382.28 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '382.28 hours') + interval '13504 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '382.28 hours', '705-180-081', 5.70, '400000297937', 'W-7051800302', 20.42, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '382.28 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.82, 1, '20.0'
            FROM generate_series(1, 635) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '382.28 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 623, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '382.28 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 12, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '688.17 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '688.17 hours') + interval '6708 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '688.17 hours', '705-180-081', 7.21, '400000297937', 'W-7051800302', 23.77, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '688.17 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                19.52, 1, '20.0'
            FROM generate_series(1, 309) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '688.17 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 306, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '688.17 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '523.39 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '523.39 hours') + interval '8242 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '523.39 hours', '705-778-071', 8.48, '400000297528', 'W-7057780201', 19.62, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '523.39 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                20.83, 1, '20.0'
            FROM generate_series(1, 380) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '523.39 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 372, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '523.39 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '486.13 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '486.13 hours') + interval '7532 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '486.13 hours', '705-309-004', 6.53, '400000302285', 'W-7053090603', 23.28, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '486.13 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                19.95, 1, '20.0'
            FROM generate_series(1, 351) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '486.13 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 346, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '486.13 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '178.37 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '178.37 hours') + interval '12363 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '178.37 hours', '705-361-035', 6.07, '400000299548', 'W-7053611002', 19.42, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '178.37 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.89, 1, '20.0'
            FROM generate_series(1, 578) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '178.37 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 575, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '178.37 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '152.62 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '152.62 hours') + interval '11275 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '152.62 hours', '705-375-001', 2.66, '400000301715', 'W-7053750401', 20.65, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '692.32 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '692.32 hours') + interval '4544 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '692.32 hours', '707-944-D11', 3.96, '900000134077', 'W-7079440101', 19.59, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '692.32 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                19.55, 1, '20.0'
            FROM generate_series(1, 193) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '692.32 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 189, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '692.32 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '503.00 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'W-7057770303', 'PRODUCTION', (NOW() - interval '503.00 hours') + interval '6903 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '503.00 hours', '705-777-021', 4.20, '400000305554', 'W-7057770303', 22.52, '11', '04', '4PGD6405', 'DEMA1014');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '503.00 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'W-7057770303', 'RUN', 
                19.91, 1, '20.0'
            FROM generate_series(1, 316) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '503.00 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'GOOD_PART', 315, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '503.00 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '547.02 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '547.02 hours') + interval '13953 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '547.02 hours', '705-375-001', 2.32, '400000301715', 'W-7053750401', 19.37, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '322.87 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '322.87 hours') + interval '4861 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '322.87 hours', '705-375-001', 5.40, '400000301715', 'W-7053750401', 23.51, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '322.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                20.64, 1, '20.0'
            FROM generate_series(1, 230) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.87 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 229, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.87 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '568.45 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '568.45 hours') + interval '8893 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '568.45 hours', '705-309-004', 5.17, '400000299556', 'W-7053090601', 18.24, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '568.45 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.95, 1, '20.0'
            FROM generate_series(1, 388) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '568.45 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 380, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '568.45 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '136.41 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'PRODUCTION', (NOW() - interval '136.41 hours') + interval '9559 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '136.41 hours', '772-759-502', 3.00, '400000308905', 'W-7727590301', 21.10, '11', '04', '4PGD6407', 'DEMA1031');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '136.41 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'RUN', 
                21.42, 1, '20.0'
            FROM generate_series(1, 436) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '136.41 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'GOOD_PART', 433, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '136.41 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '111.05 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '111.05 hours') + interval '5849 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '111.05 hours', '705-309-004', 3.98, '400000299555', 'W-7053090602', 18.76, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '111.05 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.87, 1, '20.0'
            FROM generate_series(1, 274) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '111.05 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 269, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '111.05 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '390.09 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '390.09 hours') + interval '12942 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '390.09 hours', '705-309-004', 3.47, '400000299555', 'W-7053090602', 20.03, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '390.09 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.73, 1, '20.0'
            FROM generate_series(1, 566) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '390.09 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 561, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '390.09 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '271.41 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '271.41 hours') + interval '11831 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '271.41 hours', '705-309-004', 4.61, '400000299555', 'W-7053090602', 21.53, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '271.41 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.93, 1, '20.0'
            FROM generate_series(1, 505) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '271.41 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 498, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '271.41 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '314.87 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '314.87 hours') + interval '11340 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '314.87 hours', '705-361-035', 3.76, '400000299548', 'W-7053611002', 21.85, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '314.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.39, 1, '20.0'
            FROM generate_series(1, 500) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '314.87 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 499, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '314.87 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '39.12 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '39.12 hours') + interval '5962 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '39.12 hours', '705-329-041', 6.94, '400000306264', 'W-7053290301', 21.18, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '39.12 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.43, 1, '20.0'
            FROM generate_series(1, 276) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '39.12 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 271, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '39.12 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '299.09 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '299.09 hours') + interval '14326 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '299.09 hours', '705-309-004', 7.19, '400000299555', 'W-7053090602', 18.44, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '299.09 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.71, 1, '20.0'
            FROM generate_series(1, 639) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '299.09 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 631, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '299.09 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '215.61 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '215.61 hours') + interval '4075 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '215.61 hours', '706-491-001', 4.99, '400000299550', 'W-7064910101', 22.72, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '215.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                20.82, 1, '20.0'
            FROM generate_series(1, 185) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '215.61 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 183, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '215.61 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '503.52 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '503.52 hours') + interval '11230 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '503.52 hours', '705-309-004', 2.96, '400000299555', 'W-7053090602', 20.99, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '503.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.43, 1, '20.0'
            FROM generate_series(1, 526) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '503.52 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 518, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '503.52 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '569.23 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '569.23 hours') + interval '12161 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '569.23 hours', '707-944-D11', 4.88, '900000134077', 'W-7079440101', 19.88, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '569.23 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                21.42, 1, '20.0'
            FROM generate_series(1, 518) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '569.23 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 517, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '569.23 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '658.42 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '658.42 hours') + interval '3993 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '658.42 hours', '705-254-042', 5.14, '400000305539', 'W-7052540301', 19.97, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '564.93 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '564.93 hours') + interval '5573 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '564.93 hours', '705-309-004', 5.63, '400000299556', 'W-7053090601', 20.82, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '627.41 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '627.41 hours') + interval '13035 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '627.41 hours', '705-361-035', 5.50, '400000299548', 'W-7053611002', 22.22, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '627.41 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.06, 1, '20.0'
            FROM generate_series(1, 576) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '627.41 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 568, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '627.41 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '402.80 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '402.80 hours') + interval '12727 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '402.80 hours', '705-329-041', 6.32, '400000306264', 'W-7053290301', 21.30, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '402.80 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                20.16, 1, '20.0'
            FROM generate_series(1, 601) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '402.80 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 598, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '402.80 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '397.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '397.87 hours') + interval '12309 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '397.87 hours', '705-309-004', 5.18, '400000299555', 'W-7053090602', 20.88, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '397.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.81, 1, '20.0'
            FROM generate_series(1, 527) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '397.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 518, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '397.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '503.79 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '503.79 hours') + interval '7155 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '503.79 hours', '705-180-081', 5.25, '400000297937', 'W-7051800302', 22.81, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '503.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                19.99, 1, '20.0'
            FROM generate_series(1, 313) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '503.79 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 311, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '503.79 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '476.91 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '476.91 hours') + interval '5362 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '476.91 hours', '706-475-001', 3.46, '400000305561', 'W-7064750101', 21.27, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '476.91 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                19.67, 1, '20.0'
            FROM generate_series(1, 231) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '476.91 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 229, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '476.91 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '398.12 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '398.12 hours') + interval '6850 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '398.12 hours', '705-309-004', 8.54, '400000299555', 'W-7053090602', 20.54, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '398.12 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.14, 1, '20.0'
            FROM generate_series(1, 302) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '398.12 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 299, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '398.12 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '204.61 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '204.61 hours') + interval '10909 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '204.61 hours', '705-778-071', 6.38, '400000297528', 'W-7057780201', 22.32, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '204.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.20, 1, '20.0'
            FROM generate_series(1, 487) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '204.61 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 478, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '204.61 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '640.84 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '640.84 hours') + interval '6274 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '640.84 hours', '705-778-071', 4.95, '400000297532', 'W-7057780302', 18.61, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '640.84 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                21.07, 1, '20.0'
            FROM generate_series(1, 294) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '640.84 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 292, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '640.84 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '460.56 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '460.56 hours') + interval '4962 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '460.56 hours', '705-180-081', 8.42, '400000297937', 'W-7051800302', 23.71, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '460.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.99, 1, '20.0'
            FROM generate_series(1, 233) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '460.56 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 228, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '460.56 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '563.69 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '563.69 hours') + interval '10129 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '563.69 hours', '606-430-505', 2.43, '400000301370', 'W-7064300101', 19.95, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '563.69 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.79, 1, '20.0'
            FROM generate_series(1, 455) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '563.69 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 449, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '563.69 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '351.04 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '351.04 hours') + interval '3604 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '351.04 hours', '705-309-004', 2.91, '400000299556', 'W-7053090601', 20.97, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '9.08 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '9.08 hours') + interval '8824 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '9.08 hours', '705-160-061', 5.87, '400000306267', 'W-7051600702', 18.78, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '9.08 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                20.74, 1, '20.0'
            FROM generate_series(1, 388) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '9.08 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 383, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '9.08 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '217.05 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '217.05 hours') + interval '6681 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '217.05 hours', '705-361-035', 2.42, '400000299548', 'W-7053611002', 20.94, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '217.05 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.65, 1, '20.0'
            FROM generate_series(1, 301) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '217.05 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 297, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '217.05 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '351.21 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '351.21 hours') + interval '13133 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '351.21 hours', '705-254-042', 5.16, '400000305539', 'W-7052540301', 18.59, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '506.57 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '506.57 hours') + interval '6800 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '506.57 hours', '705-361-035', 7.57, '400000299548', 'W-7053611002', 18.02, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '506.57 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                19.68, 1, '20.0'
            FROM generate_series(1, 290) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '506.57 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 289, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '506.57 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '402.25 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '402.25 hours') + interval '10431 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '402.25 hours', '705-309-004', 6.43, '400000299556', 'W-7053090601', 21.39, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '402.25 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.63, 1, '20.0'
            FROM generate_series(1, 486) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '402.25 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 477, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '402.25 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '154.04 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '154.04 hours') + interval '6952 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '154.04 hours', '705-375-001', 3.12, '400000301715', 'W-7053750401', 20.96, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '154.04 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                21.06, 1, '20.0'
            FROM generate_series(1, 298) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '154.04 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 297, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '154.04 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '73.09 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '73.09 hours') + interval '6496 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '73.09 hours', '705-611-012', 8.98, '400000299538', 'W-7056110301', 21.97, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '73.09 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                21.63, 1, '20.0'
            FROM generate_series(1, 299) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '73.09 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 294, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '73.09 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '550.98 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '550.98 hours') + interval '5418 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '550.98 hours', '705-362-084', 6.74, '400000297679', 'W-7053620502', 21.06, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '62.81 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'STANDBY', (NOW() - interval '62.81 hours') + interval '4098 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '62.81 hours', '705-778-071', 3.90, '400000297532', 'W-7057780302', 18.64, '11', '04', '4PGD6405', 'DEMA1038');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '404.11 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '404.11 hours') + interval '12503 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '404.11 hours', '706-538-001', 5.13, '400000300870', 'W-7065380101', 20.32, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '404.11 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                20.78, 1, '20.0'
            FROM generate_series(1, 579) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '404.11 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 573, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '404.11 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '310.62 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '310.62 hours') + interval '10504 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '310.62 hours', '707-944-D11', 2.34, '900000134077', 'W-7079440101', 22.60, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '310.62 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                19.58, 1, '20.0'
            FROM generate_series(1, 460) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '310.62 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 451, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '310.62 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '595.60 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '595.60 hours') + interval '8944 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '595.60 hours', '705-309-004', 7.78, '400000302285', 'W-7053090603', 22.01, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '503.88 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '503.88 hours') + interval '11372 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '503.88 hours', '705-254-042', 2.60, '400000305539', 'W-7052540301', 23.97, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '167.94 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '167.94 hours') + interval '9179 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '167.94 hours', '705-309-004', 8.11, '400000302285', 'W-7053090603', 18.08, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '48.29 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '48.29 hours') + interval '14270 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '48.29 hours', '705-309-004', 6.71, '400000302285', 'W-7053090603', 22.77, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '55.62 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '55.62 hours') + interval '3609 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '55.62 hours', '772-718-502', 3.95, '400000305543', 'W-7727180601', 22.69, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '55.62 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                19.64, 1, '20.0'
            FROM generate_series(1, 164) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '55.62 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 160, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '55.62 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '322.46 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'PRODUCTION', (NOW() - interval '322.46 hours') + interval '9583 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '322.46 hours', '705-330-012', 8.61, '400000299545', 'W-7053300201', 20.18, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '322.46 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'RUN', 
                20.84, 1, '20.0'
            FROM generate_series(1, 413) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.46 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'GOOD_PART', 411, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.46 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '207.38 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '207.38 hours') + interval '11893 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '207.38 hours', '706-475-001', 7.66, '400000305561', 'W-7064750101', 20.49, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '207.38 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                19.83, 1, '20.0'
            FROM generate_series(1, 518) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '207.38 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 514, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '207.38 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '570.55 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '570.55 hours') + interval '4515 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '570.55 hours', '705-361-035', 8.06, '400000299548', 'W-7053611002', 18.06, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '268.19 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '268.19 hours') + interval '12182 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '268.19 hours', '705-361-035', 3.23, '400000299548', 'W-7053611002', 20.18, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '268.19 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                19.97, 1, '20.0'
            FROM generate_series(1, 550) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '268.19 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 539, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '268.19 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '440.08 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'STANDBY', (NOW() - interval '440.08 hours') + interval '11445 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '440.08 hours', '606-430-505', 3.45, '400000301370', 'W-7064300101', 18.06, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '294.38 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '294.38 hours') + interval '6034 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '294.38 hours', '705-778-071', 6.65, '400000297528', 'W-7057780201', 23.27, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '294.38 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                20.94, 1, '20.0'
            FROM generate_series(1, 286) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '294.38 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 280, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '294.38 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '579.18 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '579.18 hours') + interval '7574 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '579.18 hours', '606-430-505', 7.02, '400000301370', 'W-7064300101', 18.92, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '579.18 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                19.57, 1, '20.0'
            FROM generate_series(1, 328) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '579.18 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 325, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '579.18 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '257.54 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '257.54 hours') + interval '14006 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '257.54 hours', '705-254-042', 6.06, '400000305539', 'W-7052540301', 23.92, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '123.52 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '123.52 hours') + interval '6798 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '123.52 hours', '706-491-001', 3.63, '400000299550', 'W-7064910101', 19.87, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '123.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                20.44, 1, '20.0'
            FROM generate_series(1, 294) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '123.52 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 290, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '123.52 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '440.13 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'STANDBY', (NOW() - interval '440.13 hours') + interval '4954 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '440.13 hours', '705-309-004', 7.52, '400000299555', 'W-7053090602', 23.93, '11', '04', '4PGD6407', 'DEMA1028');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '275.28 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'STANDBY', (NOW() - interval '275.28 hours') + interval '7317 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '275.28 hours', '606-430-505', 8.04, '400000301370', 'W-7064300101', 23.32, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '698.09 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '698.09 hours') + interval '10628 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '698.09 hours', '705-329-041', 3.67, '400000306264', 'W-7053290301', 22.46, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '698.09 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.03, 1, '20.0'
            FROM generate_series(1, 465) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '698.09 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 462, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '698.09 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '239.33 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'STANDBY', (NOW() - interval '239.33 hours') + interval '14375 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '239.33 hours', '706-538-001', 3.52, '400000300870', 'W-7065380101', 19.22, '11', '04', '4PGD6407', 'DEMA1009');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '600.89 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '600.89 hours') + interval '8664 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '600.89 hours', '705-361-035', 2.28, '400000299548', 'W-7053611002', 21.66, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '600.89 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.90, 1, '20.0'
            FROM generate_series(1, 378) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '600.89 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 370, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '600.89 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '546.71 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '546.71 hours') + interval '14238 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '546.71 hours', '705-254-042', 6.89, '400000305539', 'W-7052540301', 22.45, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '546.71 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                19.84, 1, '20.0'
            FROM generate_series(1, 614) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '546.71 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 612, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '546.71 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '711.61 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '711.61 hours') + interval '9010 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '711.61 hours', '705-309-004', 7.28, '400000299555', 'W-7053090602', 21.28, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '711.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.40, 1, '20.0'
            FROM generate_series(1, 420) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '711.61 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 417, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '711.61 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '586.89 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '586.89 hours') + interval '8888 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '586.89 hours', '705-309-004', 3.88, '400000299556', 'W-7053090601', 23.86, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '374.30 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '374.30 hours') + interval '5825 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '374.30 hours', '705-309-004', 7.33, '400000299556', 'W-7053090601', 19.38, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '450.59 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'STANDBY', (NOW() - interval '450.59 hours') + interval '4469 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '450.59 hours', '705-329-041', 5.97, '400000306264', 'W-7053290301', 19.59, '11', '04', '4GGD5507', 'FERR0070');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '531.50 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '531.50 hours') + interval '12551 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '531.50 hours', '705-309-004', 8.73, '400000299556', 'W-7053090601', 23.00, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '531.50 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.53, 1, '20.0'
            FROM generate_series(1, 559) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '531.50 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 555, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '531.50 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '278.62 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '278.62 hours') + interval '12726 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '278.62 hours', '705-309-004', 6.06, '400000302285', 'W-7053090603', 20.29, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '278.62 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.28, 1, '20.0'
            FROM generate_series(1, 598) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '278.62 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 590, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '278.62 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '520.06 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '520.06 hours') + interval '9408 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '520.06 hours', '705-361-033', 8.21, '400000297703', 'W-7053610801', 19.96, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '185.99 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'STANDBY', (NOW() - interval '185.99 hours') + interval '9721 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '185.99 hours', '706-538-001', 2.51, '400000300870', 'W-7065380101', 23.27, '11', '04', '4PGD6407', 'DEMA1009');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '48.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '48.67 hours') + interval '6920 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '48.67 hours', '705-309-004', 3.62, '400000299555', 'W-7053090602', 23.42, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '48.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.47, 1, '20.0'
            FROM generate_series(1, 322) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '48.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 316, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '48.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '249.46 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'STANDBY', (NOW() - interval '249.46 hours') + interval '4913 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '249.46 hours', '772-759-502', 5.61, '400000308905', 'W-7727590301', 19.25, '11', '04', '4PGD6407', 'DEMA1031');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '637.00 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '637.00 hours') + interval '4746 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '637.00 hours', '705-309-004', 3.04, '400000299556', 'W-7053090601', 19.48, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '637.00 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.10, 1, '20.0'
            FROM generate_series(1, 224) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '637.00 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 220, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '637.00 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '34.30 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '34.30 hours') + interval '13817 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '34.30 hours', '705-778-071', 4.63, '400000297528', 'W-7057780201', 19.09, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '34.30 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.35, 1, '20.0'
            FROM generate_series(1, 587) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '34.30 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 578, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '34.30 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '361.86 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '361.86 hours') + interval '7763 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '361.86 hours', '705-254-042', 8.76, '400000305539', 'W-7052540301', 23.78, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '361.86 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.95, 1, '20.0'
            FROM generate_series(1, 361) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '361.86 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 355, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '361.86 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '283.75 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '283.75 hours') + interval '13028 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '283.75 hours', '705-180-081', 5.26, '400000297937', 'W-7051800302', 22.57, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '283.75 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.75, 1, '20.0'
            FROM generate_series(1, 580) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '283.75 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 574, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '283.75 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '445.48 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'STANDBY', (NOW() - interval '445.48 hours') + interval '10321 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '445.48 hours', '606-430-505', 7.15, '400000301370', 'W-7064300101', 20.90, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '395.59 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '395.59 hours') + interval '9256 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '395.59 hours', '706-538-001', 8.04, '400000300870', 'W-7065380101', 18.09, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '395.59 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                20.39, 1, '20.0'
            FROM generate_series(1, 432) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '395.59 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 431, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '395.59 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '667.54 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '667.54 hours') + interval '10302 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '667.54 hours', '705-309-004', 4.83, '400000299556', 'W-7053090601', 20.96, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '667.54 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.36, 1, '20.0'
            FROM generate_series(1, 455) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '667.54 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 454, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '667.54 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '99.56 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '99.56 hours') + interval '4441 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '99.56 hours', '705-254-042', 7.61, '400000305539', 'W-7052540301', 23.41, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '99.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.39, 1, '20.0'
            FROM generate_series(1, 192) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '99.56 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 189, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '99.56 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '524.15 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '524.15 hours') + interval '10888 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '524.15 hours', '705-309-004', 5.23, '400000299556', 'W-7053090601', 23.03, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '668.36 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '668.36 hours') + interval '4232 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '668.36 hours', '705-362-084', 2.27, '400000297679', 'W-7053620502', 21.95, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '679.64 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '679.64 hours') + interval '13704 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '679.64 hours', '706-324-003', 7.70, '400000297664', 'W-7063240301', 23.78, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '679.64 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                20.79, 1, '20.0'
            FROM generate_series(1, 636) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '679.64 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 632, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '679.64 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '350.32 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '350.32 hours') + interval '3888 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '350.32 hours', '705-361-035', 6.88, '400000299548', 'W-7053611002', 22.49, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '350.32 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.79, 1, '20.0'
            FROM generate_series(1, 166) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '350.32 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 163, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '350.32 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '567.95 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '567.95 hours') + interval '9045 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '567.95 hours', '772-718-502', 7.88, '400000305543', 'W-7727180601', 20.92, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '567.95 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                20.45, 1, '20.0'
            FROM generate_series(1, 411) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '567.95 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 408, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '567.95 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '373.14 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '373.14 hours') + interval '6925 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '373.14 hours', '705-374-001', 2.97, '400000305550', 'W-7053740401', 23.60, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '373.14 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                21.80, 1, '20.0'
            FROM generate_series(1, 296) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '373.14 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 292, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '373.14 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '10.18 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '10.18 hours') + interval '13806 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '10.18 hours', '706-491-001', 6.01, '400000299550', 'W-7064910101', 20.39, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '10.18 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                21.39, 1, '20.0'
            FROM generate_series(1, 649) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '10.18 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 647, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '10.18 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '530.52 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '530.52 hours') + interval '8485 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '530.52 hours', '705-362-084', 4.89, '400000297679', 'W-7053620502', 23.27, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '530.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.59, 1, '20.0'
            FROM generate_series(1, 379) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '530.52 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 373, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '530.52 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '583.30 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '583.30 hours') + interval '4775 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '583.30 hours', '705-254-042', 2.87, '400000305539', 'W-7052540301', 18.81, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '68.51 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'STANDBY', (NOW() - interval '68.51 hours') + interval '10550 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '68.51 hours', '705-374-001', 4.72, '400000305550', 'W-7053740401', 18.62, '11', '04', '4PGD6405', 'DEMA1013');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '159.62 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '159.62 hours') + interval '10114 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '159.62 hours', '707-944-D11', 3.47, '900000134077', 'W-7079440101', 23.86, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '159.62 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                21.49, 1, '20.0'
            FROM generate_series(1, 431) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '159.62 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 422, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '159.62 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '95.03 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '95.03 hours') + interval '4426 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '95.03 hours', '705-309-004', 8.55, '400000299556', 'W-7053090601', 20.59, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '95.03 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.59, 1, '20.0'
            FROM generate_series(1, 196) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '95.03 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 193, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '95.03 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '94.68 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'STANDBY', (NOW() - interval '94.68 hours') + interval '4251 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '94.68 hours', '706-491-001', 6.91, '400000299550', 'W-7064910101', 18.59, '11', '04', '4PGD6407', 'DEMA1002');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '546.74 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '546.74 hours') + interval '7026 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '546.74 hours', '705-309-004', 8.65, '400000302285', 'W-7053090603', 19.32, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '546.74 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.97, 1, '20.0'
            FROM generate_series(1, 309) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '546.74 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 308, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '546.74 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '152.06 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '152.06 hours') + interval '3769 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '152.06 hours', '705-309-004', 4.79, '400000299556', 'W-7053090601', 19.48, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '228.80 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'STANDBY', (NOW() - interval '228.80 hours') + interval '12347 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '228.80 hours', '606-430-505', 2.95, '400000301370', 'W-7064300101', 20.27, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '202.87 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '202.87 hours') + interval '12649 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '202.87 hours', '705-361-033', 6.10, '400000297703', 'W-7053610801', 19.46, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '202.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                20.11, 1, '20.0'
            FROM generate_series(1, 595) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '202.87 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 583, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '202.87 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 12, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '618.80 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '618.80 hours') + interval '3948 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '618.80 hours', '705-309-004', 7.36, '400000302285', 'W-7053090603', 18.18, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '618.80 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                20.57, 1, '20.0'
            FROM generate_series(1, 187) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '618.80 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 185, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '618.80 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '72.31 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'PRODUCTION', (NOW() - interval '72.31 hours') + interval '9639 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '72.31 hours', '705-337-023', 8.98, '400000297936', 'W-7053370901', 21.77, '11', '04', '4PGD6407', 'DEMA1004');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '72.31 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'RUN', 
                19.87, 1, '20.0'
            FROM generate_series(1, 433) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '72.31 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'GOOD_PART', 428, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '72.31 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '149.00 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '149.00 hours') + interval '11921 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '149.00 hours', '705-778-071', 5.50, '400000297528', 'W-7057780201', 21.04, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '149.00 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                20.18, 1, '20.0'
            FROM generate_series(1, 545) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '149.00 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 544, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '149.00 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '657.97 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '657.97 hours') + interval '12306 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '657.97 hours', '705-361-035', 2.87, '400000299548', 'W-7053611002', 22.02, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '657.97 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.00, 1, '20.0'
            FROM generate_series(1, 565) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '657.97 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 558, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '657.97 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '448.71 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'STANDBY', (NOW() - interval '448.71 hours') + interval '13327 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '448.71 hours', '705-160-061', 5.74, '400000306267', 'W-7051600702', 19.14, '11', '04', '4PGD6405', 'DEMA1027');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '78.61 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '78.61 hours') + interval '5519 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '78.61 hours', '705-309-004', 6.12, '400000299556', 'W-7053090601', 20.68, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '78.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.28, 1, '20.0'
            FROM generate_series(1, 247) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '78.61 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 242, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '78.61 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '109.25 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '109.25 hours') + interval '11426 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '109.25 hours', '705-254-042', 2.67, '400000305539', 'W-7052540301', 20.88, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '109.25 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.87, 1, '20.0'
            FROM generate_series(1, 511) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '109.25 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 510, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '109.25 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '470.39 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '470.39 hours') + interval '9549 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '470.39 hours', '705-362-084', 8.22, '400000297679', 'W-7053620502', 21.12, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '470.39 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                19.72, 1, '20.0'
            FROM generate_series(1, 453) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '470.39 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 446, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '470.39 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '443.53 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '443.53 hours') + interval '6052 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '443.53 hours', '705-309-004', 8.00, '400000299555', 'W-7053090602', 23.18, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '443.53 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.06, 1, '20.0'
            FROM generate_series(1, 278) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '443.53 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 275, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '443.53 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '460.53 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '460.53 hours') + interval '14107 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '460.53 hours', '705-309-004', 6.15, '400000299556', 'W-7053090601', 23.67, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '460.53 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.03, 1, '20.0'
            FROM generate_series(1, 654) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '460.53 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 647, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '460.53 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '323.27 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '323.27 hours') + interval '5247 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '323.27 hours', '706-324-003', 4.74, '400000297664', 'W-7063240301', 21.69, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '323.27 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                19.77, 1, '20.0'
            FROM generate_series(1, 243) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '323.27 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 239, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '323.27 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '415.52 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '415.52 hours') + interval '4816 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '415.52 hours', '606-430-505', 5.78, '400000301370', 'W-7064300101', 21.57, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '415.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.98, 1, '20.0'
            FROM generate_series(1, 224) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '415.52 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 221, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '415.52 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '224.79 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'PRODUCTION', (NOW() - interval '224.79 hours') + interval '8284 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '224.79 hours', '705-337-023', 8.71, '400000297936', 'W-7053370901', 19.35, '11', '04', '4PGD6407', 'DEMA1004');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '224.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'RUN', 
                20.00, 1, '20.0'
            FROM generate_series(1, 381) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '224.79 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'GOOD_PART', 379, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '224.79 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '553.32 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'STANDBY', (NOW() - interval '553.32 hours') + interval '11333 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '553.32 hours', '705-309-004', 8.11, '400000299555', 'W-7053090602', 18.47, '11', '04', '4PGD6407', 'DEMA1028');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '696.35 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '696.35 hours') + interval '6833 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '696.35 hours', '606-430-505', 7.65, '400000301370', 'W-7064300101', 20.13, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '696.35 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.13, 1, '20.0'
            FROM generate_series(1, 312) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '696.35 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 306, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '696.35 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '333.63 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '333.63 hours') + interval '5228 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '333.63 hours', '706-324-003', 4.81, '400000297664', 'W-7063240301', 23.01, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '333.63 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                21.57, 1, '20.0'
            FROM generate_series(1, 241) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '333.63 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 237, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '333.63 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '135.25 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '135.25 hours') + interval '12346 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '135.25 hours', '705-778-071', 5.99, '400000297528', 'W-7057780201', 18.59, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '135.25 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.34, 1, '20.0'
            FROM generate_series(1, 542) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '135.25 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 532, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '135.25 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '447.39 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '447.39 hours') + interval '7258 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '447.39 hours', '705-361-035', 7.77, '400000299548', 'W-7053611002', 21.94, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '447.39 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.96, 1, '20.0'
            FROM generate_series(1, 316) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '447.39 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 314, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '447.39 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '645.13 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '645.13 hours') + interval '7331 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '645.13 hours', '705-309-004', 2.82, '400000299556', 'W-7053090601', 23.93, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '642.78 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '642.78 hours') + interval '4911 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '642.78 hours', '705-309-004', 2.72, '400000299556', 'W-7053090601', 20.02, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '642.78 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.44, 1, '20.0'
            FROM generate_series(1, 224) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.78 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 223, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.78 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '512.93 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '512.93 hours') + interval '13109 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '512.93 hours', '705-778-071', 6.80, '400000297528', 'W-7057780201', 21.87, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '512.93 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.39, 1, '20.0'
            FROM generate_series(1, 617) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '512.93 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 605, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '512.93 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 12, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '643.42 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '643.42 hours') + interval '13164 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '643.42 hours', '705-309-004', 6.29, '400000299556', 'W-7053090601', 20.59, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '643.42 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.01, 1, '20.0'
            FROM generate_series(1, 608) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '643.42 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 606, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '643.42 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '638.23 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '638.23 hours') + interval '11665 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '638.23 hours', '772-718-502', 7.53, '400000305543', 'W-7727180601', 18.15, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '638.23 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                20.47, 1, '20.0'
            FROM generate_series(1, 534) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '638.23 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 533, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '638.23 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '85.03 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '85.03 hours') + interval '6244 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '85.03 hours', '705-362-084', 6.18, '400000297679', 'W-7053620502', 23.06, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '85.03 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.44, 1, '20.0'
            FROM generate_series(1, 291) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '85.03 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 287, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '85.03 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '188.07 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '188.07 hours') + interval '13899 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '188.07 hours', '705-309-004', 6.16, '400000299556', 'W-7053090601', 20.31, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '188.07 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.99, 1, '20.0'
            FROM generate_series(1, 592) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '188.07 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 583, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '188.07 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '254.71 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '254.71 hours') + interval '8144 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '254.71 hours', '705-361-035', 3.94, '400000299548', 'W-7053611002', 19.65, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '297.61 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '297.61 hours') + interval '7345 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '297.61 hours', '705-361-033', 8.20, '400000297703', 'W-7053610801', 21.58, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '297.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                19.99, 1, '20.0'
            FROM generate_series(1, 343) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '297.61 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 338, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '297.61 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '101.00 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '101.00 hours') + interval '7475 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '101.00 hours', '705-361-035', 4.43, '400000299548', 'W-7053611002', 19.54, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '101.00 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                19.91, 1, '20.0'
            FROM generate_series(1, 339) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '101.00 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 337, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '101.00 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '48.25 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '48.25 hours') + interval '10494 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '48.25 hours', '705-778-071', 7.73, '400000297528', 'W-7057780201', 18.74, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '48.25 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.13, 1, '20.0'
            FROM generate_series(1, 472) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '48.25 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 465, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '48.25 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '15.42 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '15.42 hours') + interval '8120 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '15.42 hours', '606-430-505', 5.73, '400000301370', 'W-7064300101', 21.59, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '15.42 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.84, 1, '20.0'
            FROM generate_series(1, 379) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '15.42 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 376, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '15.42 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '696.49 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '696.49 hours') + interval '3774 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '696.49 hours', '705-362-084', 8.69, '400000297679', 'W-7053620502', 18.82, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '261.54 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'STANDBY', (NOW() - interval '261.54 hours') + interval '9424 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '261.54 hours', '705-329-041', 3.82, '400000306264', 'W-7053290301', 21.81, '11', '04', '4GGD5507', 'FERR0070');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '682.72 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '682.72 hours') + interval '11119 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '682.72 hours', '705-160-061', 3.15, '400000306267', 'W-7051600702', 20.04, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '682.72 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                21.77, 1, '20.0'
            FROM generate_series(1, 516) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '682.72 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 514, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '682.72 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '111.02 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '111.02 hours') + interval '7589 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '111.02 hours', '705-361-033', 8.80, '400000297703', 'W-7053610801', 21.65, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '111.02 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                20.31, 1, '20.0'
            FROM generate_series(1, 346) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '111.02 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 344, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '111.02 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '550.19 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '550.19 hours') + interval '3990 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '550.19 hours', '705-160-061', 7.50, '400000306267', 'W-7051600702', 19.03, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '550.19 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                19.67, 1, '20.0'
            FROM generate_series(1, 174) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '550.19 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 173, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '550.19 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '572.43 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '572.43 hours') + interval '6253 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '572.43 hours', '705-254-042', 8.90, '400000305539', 'W-7052540301', 20.24, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '572.43 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.65, 1, '20.0'
            FROM generate_series(1, 278) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '572.43 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 275, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '572.43 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '267.42 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '267.42 hours') + interval '10338 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '267.42 hours', '705-361-035', 5.92, '400000299548', 'W-7053611002', 18.15, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '267.42 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.18, 1, '20.0'
            FROM generate_series(1, 454) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '267.42 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 444, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '267.42 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '223.98 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '223.98 hours') + interval '7911 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '223.98 hours', '705-160-061', 6.79, '400000306267', 'W-7051600702', 18.82, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '223.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                20.29, 1, '20.0'
            FROM generate_series(1, 356) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '223.98 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 352, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '223.98 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '537.73 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '537.73 hours') + interval '7713 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '537.73 hours', '705-309-004', 3.26, '400000299556', 'W-7053090601', 18.37, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '537.73 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.81, 1, '20.0'
            FROM generate_series(1, 354) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '537.73 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 348, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '537.73 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '551.57 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '551.57 hours') + interval '9232 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '551.57 hours', '705-309-004', 2.84, '400000299555', 'W-7053090602', 19.15, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '551.57 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.95, 1, '20.0'
            FROM generate_series(1, 397) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '551.57 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 391, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '551.57 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '348.07 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'STANDBY', (NOW() - interval '348.07 hours') + interval '12494 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '348.07 hours', '705-160-061', 4.30, '400000306267', 'W-7051600702', 22.08, '11', '04', '4PGD6405', 'DEMA1027');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '167.83 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '167.83 hours') + interval '8674 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '167.83 hours', '705-309-004', 6.04, '400000302285', 'W-7053090603', 18.49, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '167.83 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.51, 1, '20.0'
            FROM generate_series(1, 393) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '167.83 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 387, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '167.83 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '420.00 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '420.00 hours') + interval '8607 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '420.00 hours', '707-944-D11', 8.44, '900000134077', 'W-7079440101', 19.49, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '420.00 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                20.65, 1, '20.0'
            FROM generate_series(1, 384) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '420.00 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 382, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '420.00 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '458.98 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '458.98 hours') + interval '14228 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '458.98 hours', '705-309-004', 2.73, '400000299555', 'W-7053090602', 19.18, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '458.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.37, 1, '20.0'
            FROM generate_series(1, 642) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '458.98 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 639, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '458.98 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '572.32 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '572.32 hours') + interval '10753 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '572.32 hours', '705-375-001', 6.26, '400000301715', 'W-7053750401', 18.29, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '572.32 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                21.42, 1, '20.0'
            FROM generate_series(1, 458) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '572.32 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 453, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '572.32 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '651.99 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '651.99 hours') + interval '7857 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '651.99 hours', '606-430-505', 4.75, '400000301370', 'W-7064300101', 21.67, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '651.99 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                19.54, 1, '20.0'
            FROM generate_series(1, 349) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '651.99 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 346, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '651.99 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '451.25 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '451.25 hours') + interval '9393 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '451.25 hours', '705-361-033', 2.34, '400000297703', 'W-7053610801', 21.66, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '451.25 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                20.84, 1, '20.0'
            FROM generate_series(1, 428) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '451.25 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 422, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '451.25 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '415.12 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '415.12 hours') + interval '14267 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '415.12 hours', '706-324-003', 6.61, '400000297664', 'W-7063240301', 20.66, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '415.12 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                20.74, 1, '20.0'
            FROM generate_series(1, 664) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '415.12 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 656, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '415.12 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '448.02 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'STANDBY', (NOW() - interval '448.02 hours') + interval '13360 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '448.02 hours', '706-538-001', 3.41, '400000300870', 'W-7065380101', 21.23, '11', '04', '4PGD6407', 'DEMA1009');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '86.66 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '86.66 hours') + interval '11836 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '86.66 hours', '705-254-042', 8.34, '400000305539', 'W-7052540301', 19.24, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '86.66 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                21.61, 1, '20.0'
            FROM generate_series(1, 540) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '86.66 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 537, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '86.66 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '247.68 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'W-7053370902', 'PRODUCTION', (NOW() - interval '247.68 hours') + interval '4812 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '247.68 hours', '705-337-023', 6.67, '400000301373', 'W-7053370902', 22.63, '11', '04', '4PGD6407', 'DEMA1004');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '247.68 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'W-7053370902', 'RUN', 
                21.91, 1, '20.0'
            FROM generate_series(1, 227) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '247.68 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'GOOD_PART', 222, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '247.68 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '131.42 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'STANDBY', (NOW() - interval '131.42 hours') + interval '13000 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '131.42 hours', '772-718-502', 6.59, '400000305543', 'W-7727180601', 22.71, '11', '04', '4PGD6405', 'DEMA1012');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '274.10 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '274.10 hours') + interval '7758 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '274.10 hours', '705-362-084', 6.71, '400000297679', 'W-7053620502', 22.61, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '43.67 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'PRODUCTION', (NOW() - interval '43.67 hours') + interval '10753 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '43.67 hours', '705-330-012', 7.42, '400000299545', 'W-7053300201', 19.39, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '43.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'RUN', 
                21.93, 1, '20.0'
            FROM generate_series(1, 490) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '43.67 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'GOOD_PART', 480, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '43.67 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '546.80 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '546.80 hours') + interval '12840 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '546.80 hours', '705-329-041', 2.76, '400000306264', 'W-7053290301', 21.74, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '546.80 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                20.88, 1, '20.0'
            FROM generate_series(1, 577) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '546.80 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 572, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '546.80 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '596.19 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '596.19 hours') + interval '14320 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '596.19 hours', '705-375-001', 3.83, '400000301715', 'W-7053750401', 23.15, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '417.78 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '417.78 hours') + interval '5273 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '417.78 hours', '705-309-004', 4.72, '400000302285', 'W-7053090603', 21.19, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '417.78 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                20.95, 1, '20.0'
            FROM generate_series(1, 241) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '417.78 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 239, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '417.78 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '702.23 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '702.23 hours') + interval '9865 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '702.23 hours', '705-309-004', 8.49, '400000299555', 'W-7053090602', 23.74, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '702.23 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.03, 1, '20.0'
            FROM generate_series(1, 444) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '702.23 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 438, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '702.23 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '43.62 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '43.62 hours') + interval '4613 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '43.62 hours', '705-361-033', 8.00, '400000297703', 'W-7053610801', 21.63, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '374.26 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '374.26 hours') + interval '10350 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '374.26 hours', '706-538-001', 8.34, '400000300870', 'W-7065380101', 20.67, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '374.26 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.05, 1, '20.0'
            FROM generate_series(1, 490) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '374.26 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 482, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '374.26 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '510.53 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'STANDBY', (NOW() - interval '510.53 hours') + interval '4373 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '510.53 hours', '706-475-001', 7.22, '400000305561', 'W-7064750101', 18.46, '11', '04', '4GGD5507', 'FERR0090');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '168.66 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '168.66 hours') + interval '10847 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '168.66 hours', '705-361-035', 4.47, '400000299548', 'W-7053611002', 21.81, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '168.66 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.62, 1, '20.0'
            FROM generate_series(1, 509) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '168.66 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 499, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '168.66 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '608.75 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '608.75 hours') + interval '5279 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '608.75 hours', '705-309-004', 3.49, '400000299556', 'W-7053090601', 23.60, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '608.75 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.73, 1, '20.0'
            FROM generate_series(1, 248) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '608.75 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 245, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '608.75 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '519.02 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'STANDBY', (NOW() - interval '519.02 hours') + interval '14166 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '519.02 hours', '705-778-071', 2.78, '400000297532', 'W-7057780302', 20.36, '11', '04', '4PGD6405', 'DEMA1038');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '135.47 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '135.47 hours') + interval '7676 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '135.47 hours', '705-180-081', 3.32, '400000297937', 'W-7051800302', 18.58, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '135.47 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                19.88, 1, '20.0'
            FROM generate_series(1, 345) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '135.47 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 343, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '135.47 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '268.30 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '268.30 hours') + interval '7783 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '268.30 hours', '705-362-084', 2.43, '400000297679', 'W-7053620502', 21.30, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '268.30 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.88, 1, '20.0'
            FROM generate_series(1, 356) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '268.30 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 349, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '268.30 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '149.02 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '149.02 hours') + interval '12052 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '149.02 hours', '705-362-084', 6.15, '400000297679', 'W-7053620502', 19.97, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '149.02 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.02, 1, '20.0'
            FROM generate_series(1, 569) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '149.02 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 560, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '149.02 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '376.79 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '376.79 hours') + interval '9389 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '376.79 hours', '705-309-004', 3.39, '400000299556', 'W-7053090601', 21.19, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '376.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.90, 1, '20.0'
            FROM generate_series(1, 409) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '376.79 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 408, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '376.79 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '477.95 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '477.95 hours') + interval '7797 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '477.95 hours', '705-362-084', 3.06, '400000297679', 'W-7053620502', 18.85, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '477.95 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.08, 1, '20.0'
            FROM generate_series(1, 345) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '477.95 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 340, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '477.95 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '322.04 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '322.04 hours') + interval '12009 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '322.04 hours', '772-718-502', 5.25, '400000305543', 'W-7727180601', 23.90, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '322.04 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                21.90, 1, '20.0'
            FROM generate_series(1, 554) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.04 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 544, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.04 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '395.60 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '395.60 hours') + interval '7612 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '395.60 hours', '706-324-003', 8.45, '400000297664', 'W-7063240301', 22.45, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '395.60 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                19.69, 1, '20.0'
            FROM generate_series(1, 344) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '395.60 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 340, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '395.60 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '623.11 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '623.11 hours') + interval '10015 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '623.11 hours', '606-430-505', 3.48, '400000301370', 'W-7064300101', 20.68, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '623.11 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.60, 1, '20.0'
            FROM generate_series(1, 453) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '623.11 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 446, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '623.11 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '565.65 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '565.65 hours') + interval '14351 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '565.65 hours', '705-254-042', 2.36, '400000305539', 'W-7052540301', 18.94, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '565.65 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                21.99, 1, '20.0'
            FROM generate_series(1, 678) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '565.65 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 670, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '565.65 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '649.81 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'STANDBY', (NOW() - interval '649.81 hours') + interval '5133 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '649.81 hours', '705-611-012', 4.47, '400000299538', 'W-7056110301', 20.63, '11', '04', '4LGD7417', 'DEMA1005');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '442.50 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '442.50 hours') + interval '12749 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '442.50 hours', '705-309-004', 2.69, '400000299555', 'W-7053090602', 21.89, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '442.50 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.64, 1, '20.0'
            FROM generate_series(1, 597) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '442.50 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 592, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '442.50 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '156.67 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '156.67 hours') + interval '10013 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '156.67 hours', '705-362-084', 4.11, '400000297679', 'W-7053620502', 19.54, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '156.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                19.76, 1, '20.0'
            FROM generate_series(1, 468) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '156.67 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 465, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '156.67 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '217.44 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '217.44 hours') + interval '13991 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '217.44 hours', '606-430-505', 7.30, '400000301370', 'W-7064300101', 21.92, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '217.44 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.93, 1, '20.0'
            FROM generate_series(1, 605) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '217.44 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 594, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '217.44 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '205.20 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '205.20 hours') + interval '7360 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '205.20 hours', '705-309-004', 6.43, '400000299556', 'W-7053090601', 22.82, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '205.20 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.24, 1, '20.0'
            FROM generate_series(1, 349) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '205.20 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 344, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '205.20 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '468.20 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '468.20 hours') + interval '3698 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '468.20 hours', '705-362-084', 7.56, '400000297679', 'W-7053620502', 21.97, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '468.20 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.69, 1, '20.0'
            FROM generate_series(1, 160) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '468.20 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 157, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '468.20 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '376.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '376.46 hours') + interval '4299 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '376.46 hours', '705-309-004', 3.91, '400000302285', 'W-7053090603', 22.00, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '376.46 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                20.63, 1, '20.0'
            FROM generate_series(1, 191) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '376.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 189, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '376.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '159.39 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'STANDBY', (NOW() - interval '159.39 hours') + interval '11117 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '159.39 hours', '705-309-004', 5.47, '400000299555', 'W-7053090602', 21.76, '11', '04', '4PGD6407', 'DEMA1028');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '472.95 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '472.95 hours') + interval '5435 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '472.95 hours', '705-254-042', 8.28, '400000305539', 'W-7052540301', 22.06, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '472.95 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                19.85, 1, '20.0'
            FROM generate_series(1, 252) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '472.95 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 247, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '472.95 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '282.90 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '282.90 hours') + interval '6253 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '282.90 hours', '705-361-035', 6.32, '400000299548', 'W-7053611002', 18.40, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '632.77 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '632.77 hours') + interval '3902 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '632.77 hours', '705-329-041', 6.61, '400000306264', 'W-7053290301', 20.03, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '632.77 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.51, 1, '20.0'
            FROM generate_series(1, 175) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '632.77 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 174, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '632.77 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '616.43 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '616.43 hours') + interval '6848 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '616.43 hours', '705-309-004', 3.71, '400000302285', 'W-7053090603', 22.57, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '616.43 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.52, 1, '20.0'
            FROM generate_series(1, 314) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '616.43 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 310, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '616.43 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '54.87 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '54.87 hours') + interval '6569 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '54.87 hours', '705-375-001', 8.85, '400000301715', 'W-7053750401', 19.05, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '54.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                20.68, 1, '20.0'
            FROM generate_series(1, 293) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '54.87 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 289, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '54.87 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '22.17 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '22.17 hours') + interval '6267 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '22.17 hours', '606-430-505', 2.58, '400000301370', 'W-7064300101', 18.18, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '22.17 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.01, 1, '20.0'
            FROM generate_series(1, 272) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '22.17 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 271, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '22.17 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '390.65 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '390.65 hours') + interval '4197 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '390.65 hours', '705-611-012', 6.87, '400000299538', 'W-7056110301', 20.02, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '390.65 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                21.87, 1, '20.0'
            FROM generate_series(1, 178) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '390.65 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 176, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '390.65 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '242.73 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'STANDBY', (NOW() - interval '242.73 hours') + interval '11787 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '242.73 hours', '705-374-001', 2.15, '400000305550', 'W-7053740401', 21.68, '11', '04', '4PGD6405', 'DEMA1013');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '462.93 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '462.93 hours') + interval '10061 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '462.93 hours', '606-430-505', 7.14, '400000301370', 'W-7064300101', 23.60, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '462.93 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.35, 1, '20.0'
            FROM generate_series(1, 453) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '462.93 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 450, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '462.93 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '118.36 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '118.36 hours') + interval '6316 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '118.36 hours', '707-944-D11', 5.77, '900000134077', 'W-7079440101', 21.58, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '118.36 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                20.51, 1, '20.0'
            FROM generate_series(1, 280) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '118.36 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 276, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '118.36 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '35.13 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '35.13 hours') + interval '7277 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '35.13 hours', '705-361-035', 6.88, '400000299548', 'W-7053611002', 19.93, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '35.13 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.88, 1, '20.0'
            FROM generate_series(1, 345) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '35.13 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 344, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '35.13 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '642.85 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '642.85 hours') + interval '4704 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '642.85 hours', '705-611-012', 3.78, '400000299538', 'W-7056110301', 18.13, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '642.85 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                21.36, 1, '20.0'
            FROM generate_series(1, 222) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.85 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 218, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.85 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '314.05 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '314.05 hours') + interval '13336 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '314.05 hours', '705-374-001', 4.36, '400000305550', 'W-7053740401', 22.53, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '314.05 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                21.44, 1, '20.0'
            FROM generate_series(1, 607) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '314.05 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 599, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '314.05 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '38.11 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '38.11 hours') + interval '13559 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '38.11 hours', '606-430-505', 3.17, '400000301370', 'W-7064300101', 19.56, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '38.11 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                19.71, 1, '20.0'
            FROM generate_series(1, 623) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '38.11 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 616, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '38.11 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '387.06 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '387.06 hours') + interval '14287 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '387.06 hours', '705-361-033', 5.41, '400000297703', 'W-7053610801', 23.98, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '387.06 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                20.19, 1, '20.0'
            FROM generate_series(1, 615) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '387.06 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 603, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '387.06 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 12, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '441.04 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'STANDBY', (NOW() - interval '441.04 hours') + interval '13431 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '441.04 hours', '705-329-041', 7.63, '400000306264', 'W-7053290301', 18.30, '11', '04', '4GGD5507', 'FERR0070');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '302.37 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '302.37 hours') + interval '6271 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '302.37 hours', '705-309-004', 7.19, '400000299556', 'W-7053090601', 23.50, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '116.11 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '116.11 hours') + interval '5980 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '116.11 hours', '705-361-035', 2.31, '400000299548', 'W-7053611002', 23.30, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '116.11 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.67, 1, '20.0'
            FROM generate_series(1, 264) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '116.11 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 261, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '116.11 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '422.93 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '422.93 hours') + interval '11876 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '422.93 hours', '705-611-012', 8.69, '400000299538', 'W-7056110301', 18.99, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '422.93 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                19.75, 1, '20.0'
            FROM generate_series(1, 515) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '422.93 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 505, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '422.93 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '309.78 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '309.78 hours') + interval '10583 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '309.78 hours', '705-361-035', 6.54, '400000299548', 'W-7053611002', 18.32, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '309.78 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.20, 1, '20.0'
            FROM generate_series(1, 478) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '309.78 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 473, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '309.78 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '117.17 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'STANDBY', (NOW() - interval '117.17 hours') + interval '9545 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '117.17 hours', '705-374-001', 6.82, '400000305550', 'W-7053740401', 18.85, '11', '04', '4PGD6405', 'DEMA1013');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '652.16 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '652.16 hours') + interval '4284 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '652.16 hours', '706-538-001', 4.08, '400000300870', 'W-7065380101', 18.13, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '652.16 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.59, 1, '20.0'
            FROM generate_series(1, 202) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '652.16 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 201, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '652.16 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '172.88 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'STANDBY', (NOW() - interval '172.88 hours') + interval '7566 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '172.88 hours', '707-944-D11', 6.36, '900000134077', 'W-7079440101', 20.48, '11', '04', '4LGD7405', 'DEMA1023');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '320.66 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '320.66 hours') + interval '7670 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '320.66 hours', '705-309-004', 4.68, '400000299556', 'W-7053090601', 20.66, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '320.66 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.51, 1, '20.0'
            FROM generate_series(1, 342) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '320.66 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 336, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '320.66 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '254.86 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '254.86 hours') + interval '6111 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '254.86 hours', '706-475-001', 7.27, '400000305561', 'W-7064750101', 19.91, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '254.86 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                20.01, 1, '20.0'
            FROM generate_series(1, 287) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '254.86 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 283, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '254.86 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '355.57 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '355.57 hours') + interval '6665 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '355.57 hours', '606-430-505', 8.51, '400000301370', 'W-7064300101', 19.30, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '355.57 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.76, 1, '20.0'
            FROM generate_series(1, 293) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '355.57 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 290, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '355.57 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '258.59 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '258.59 hours') + interval '6626 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '258.59 hours', '705-362-084', 5.03, '400000297679', 'W-7053620502', 23.90, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '258.59 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.29, 1, '20.0'
            FROM generate_series(1, 302) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '258.59 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 297, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '258.59 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '106.93 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'STANDBY', (NOW() - interval '106.93 hours') + interval '7533 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '106.93 hours', '705-337-023', 4.57, '400000297936', 'W-7053370901', 20.64, '11', '04', '4PGD6407', 'DEMA1004');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '490.31 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '490.31 hours') + interval '13575 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '490.31 hours', '705-309-004', 6.64, '400000299556', 'W-7053090601', 22.21, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '490.31 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.96, 1, '20.0'
            FROM generate_series(1, 607) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '490.31 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 602, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '490.31 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '264.91 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '264.91 hours') + interval '6867 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '264.91 hours', '772-718-502', 7.56, '400000305543', 'W-7727180601', 18.05, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '264.91 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                20.54, 1, '20.0'
            FROM generate_series(1, 324) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '264.91 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 318, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '264.91 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '109.44 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '109.44 hours') + interval '11165 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '109.44 hours', '705-361-035', 2.19, '400000299548', 'W-7053611002', 19.54, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '109.44 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                19.88, 1, '20.0'
            FROM generate_series(1, 482) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '109.44 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 480, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '109.44 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '201.67 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '201.67 hours') + interval '10967 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '201.67 hours', '705-362-084', 7.00, '400000297679', 'W-7053620502', 21.00, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '201.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                19.96, 1, '20.0'
            FROM generate_series(1, 508) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '201.67 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 507, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '201.67 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '64.52 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '64.52 hours') + interval '12040 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '64.52 hours', '705-160-061', 4.20, '400000306267', 'W-7051600702', 20.54, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '64.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                20.56, 1, '20.0'
            FROM generate_series(1, 558) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '64.52 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 552, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '64.52 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '696.55 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'W-7057770303', 'PRODUCTION', (NOW() - interval '696.55 hours') + interval '8291 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '696.55 hours', '705-777-021', 2.39, '400000305554', 'W-7057770303', 19.88, '11', '04', '4PGD6405', 'DEMA1014');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '696.55 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'W-7057770303', 'RUN', 
                20.41, 1, '20.0'
            FROM generate_series(1, 374) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '696.55 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'GOOD_PART', 368, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '696.55 hours', '11', '04', '4PGD6405', 'DEMA1014', '705-777-021', '400000305554', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '5.53 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '5.53 hours') + interval '11984 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '5.53 hours', '705-309-004', 5.51, '400000299556', 'W-7053090601', 20.90, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '154.56 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '154.56 hours') + interval '7848 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '154.56 hours', '606-430-505', 6.40, '400000301370', 'W-7064300101', 22.53, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '154.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.75, 1, '20.0'
            FROM generate_series(1, 338) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '154.56 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 334, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '154.56 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '310.74 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '310.74 hours') + interval '3814 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '310.74 hours', '705-611-012', 7.75, '400000299538', 'W-7056110301', 20.61, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '310.74 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                19.66, 1, '20.0'
            FROM generate_series(1, 170) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '310.74 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 166, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '310.74 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '4.16 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '4.16 hours') + interval '10664 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '4.16 hours', '705-180-081', 5.17, '400000297937', 'W-7051800302', 23.04, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '4.16 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.99, 1, '20.0'
            FROM generate_series(1, 497) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '4.16 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 494, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '4.16 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '691.61 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '691.61 hours') + interval '14390 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '691.61 hours', '705-309-004', 2.98, '400000299556', 'W-7053090601', 18.74, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '691.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.68, 1, '20.0'
            FROM generate_series(1, 637) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '691.61 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 625, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '691.61 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 12, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '690.30 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '690.30 hours') + interval '12701 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '690.30 hours', '705-361-033', 6.51, '400000297703', 'W-7053610801', 19.08, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '690.30 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                21.26, 1, '20.0'
            FROM generate_series(1, 545) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '690.30 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 539, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '690.30 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '630.52 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '630.52 hours') + interval '9816 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '630.52 hours', '705-374-001', 2.86, '400000305550', 'W-7053740401', 21.47, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '630.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                20.29, 1, '20.0'
            FROM generate_series(1, 440) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '630.52 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 431, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '630.52 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '500.36 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '500.36 hours') + interval '8545 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '500.36 hours', '705-254-042', 3.35, '400000305539', 'W-7052540301', 20.05, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '500.36 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                21.60, 1, '20.0'
            FROM generate_series(1, 369) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '500.36 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 362, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '500.36 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '63.41 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '63.41 hours') + interval '12402 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '63.41 hours', '705-309-004', 6.84, '400000299556', 'W-7053090601', 18.15, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '63.41 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.22, 1, '20.0'
            FROM generate_series(1, 588) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '63.41 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 585, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '63.41 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '69.19 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '69.19 hours') + interval '9554 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '69.19 hours', '706-475-001', 3.87, '400000305561', 'W-7064750101', 18.52, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '69.19 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                19.94, 1, '20.0'
            FROM generate_series(1, 425) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '69.19 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 421, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '69.19 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '72.44 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '72.44 hours') + interval '8563 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '72.44 hours', '705-309-004', 4.71, '400000299555', 'W-7053090602', 22.48, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '72.44 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.63, 1, '20.0'
            FROM generate_series(1, 372) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '72.44 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 365, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '72.44 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '240.07 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '240.07 hours') + interval '6499 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '240.07 hours', '706-475-001', 8.05, '400000305561', 'W-7064750101', 19.71, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '240.07 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                21.23, 1, '20.0'
            FROM generate_series(1, 293) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '240.07 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 289, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '240.07 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '57.87 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'PRODUCTION', (NOW() - interval '57.87 hours') + interval '13624 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '57.87 hours', '772-759-502', 6.72, '400000308905', 'W-7727590301', 19.46, '11', '04', '4PGD6407', 'DEMA1031');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '57.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'RUN', 
                21.90, 1, '20.0'
            FROM generate_series(1, 627) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '57.87 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'GOOD_PART', 624, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '57.87 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '111.37 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '111.37 hours') + interval '6800 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '111.37 hours', '705-329-041', 6.92, '400000306264', 'W-7053290301', 20.44, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '111.37 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.75, 1, '20.0'
            FROM generate_series(1, 310) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '111.37 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 307, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '111.37 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '658.87 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '658.87 hours') + interval '7689 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '658.87 hours', '705-309-004', 7.51, '400000299556', 'W-7053090601', 21.16, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '658.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.74, 1, '20.0'
            FROM generate_series(1, 351) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '658.87 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 348, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '658.87 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '127.52 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '127.52 hours') + interval '4254 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '127.52 hours', '705-254-042', 3.81, '400000305539', 'W-7052540301', 21.81, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '127.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                19.86, 1, '20.0'
            FROM generate_series(1, 190) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '127.52 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 189, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '127.52 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '96.77 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '96.77 hours') + interval '9472 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '96.77 hours', '706-538-001', 3.09, '400000300870', 'W-7065380101', 18.97, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '96.77 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.05, 1, '20.0'
            FROM generate_series(1, 431) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '96.77 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 425, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '96.77 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '245.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '245.46 hours') + interval '8279 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '245.46 hours', '705-309-004', 7.30, '400000302285', 'W-7053090603', 21.84, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '245.46 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.27, 1, '20.0'
            FROM generate_series(1, 360) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '245.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 356, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '245.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '577.98 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '577.98 hours') + interval '5511 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '577.98 hours', '705-362-084', 7.26, '400000297679', 'W-7053620502', 23.86, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '577.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.00, 1, '20.0'
            FROM generate_series(1, 252) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '577.98 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 248, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '577.98 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '370.49 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '370.49 hours') + interval '13924 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '370.49 hours', '705-329-041', 8.87, '400000306264', 'W-7053290301', 18.23, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '370.49 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                19.61, 1, '20.0'
            FROM generate_series(1, 613) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '370.49 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 609, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '370.49 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '109.43 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'STANDBY', (NOW() - interval '109.43 hours') + interval '9211 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '109.43 hours', '606-430-505', 8.52, '400000301370', 'W-7064300101', 23.58, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '47.55 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000297936', 'W-7053370901', 'STANDBY', (NOW() - interval '47.55 hours') + interval '10219 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '47.55 hours', '705-337-023', 3.92, '400000297936', 'W-7053370901', 18.89, '11', '04', '4PGD6407', 'DEMA1004');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '468.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '468.67 hours') + interval '7623 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '468.67 hours', '705-309-004', 5.03, '400000299555', 'W-7053090602', 21.58, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '468.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.04, 1, '20.0'
            FROM generate_series(1, 325) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '468.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 318, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '468.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '609.51 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '609.51 hours') + interval '5385 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '609.51 hours', '705-361-033', 7.73, '400000297703', 'W-7053610801', 22.63, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '336.55 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '336.55 hours') + interval '9864 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '336.55 hours', '706-475-001', 6.58, '400000305561', 'W-7064750101', 18.37, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '336.55 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                21.11, 1, '20.0'
            FROM generate_series(1, 431) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '336.55 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 425, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '336.55 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '533.60 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'STANDBY', (NOW() - interval '533.60 hours') + interval '11399 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '533.60 hours', '705-180-081', 4.82, '400000297937', 'W-7051800302', 19.30, '11', '04', '4PGD6407', 'DEMA1025');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '12.42 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '12.42 hours') + interval '12684 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '12.42 hours', '705-361-033', 2.82, '400000297703', 'W-7053610801', 19.68, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '12.42 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                20.51, 1, '20.0'
            FROM generate_series(1, 592) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '12.42 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 588, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '12.42 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '29.00 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '29.00 hours') + interval '12269 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '29.00 hours', '705-361-033', 8.03, '400000297703', 'W-7053610801', 23.84, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '206.77 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '206.77 hours') + interval '4801 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '206.77 hours', '705-361-035', 5.36, '400000299548', 'W-7053611002', 20.03, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '478.47 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '478.47 hours') + interval '7694 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '478.47 hours', '606-430-505', 3.70, '400000301370', 'W-7064300101', 21.88, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '478.47 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.51, 1, '20.0'
            FROM generate_series(1, 327) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '478.47 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 323, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '478.47 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '182.01 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '182.01 hours') + interval '7571 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '182.01 hours', '706-491-001', 8.01, '400000299550', 'W-7064910101', 22.29, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '182.01 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                20.98, 1, '20.0'
            FROM generate_series(1, 323) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '182.01 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 321, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '182.01 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '587.98 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '587.98 hours') + interval '5068 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '587.98 hours', '606-430-505', 8.85, '400000301370', 'W-7064300101', 21.09, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '587.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.94, 1, '20.0'
            FROM generate_series(1, 239) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '587.98 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 237, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '587.98 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '142.22 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'STANDBY', (NOW() - interval '142.22 hours') + interval '3655 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '142.22 hours', '706-475-001', 7.13, '400000305561', 'W-7064750101', 19.09, '11', '04', '4GGD5507', 'FERR0090');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '343.28 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '343.28 hours') + interval '5846 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '343.28 hours', '705-329-041', 3.90, '400000306264', 'W-7053290301', 18.28, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '343.28 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.08, 1, '20.0'
            FROM generate_series(1, 269) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '343.28 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 266, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '343.28 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '325.69 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '325.69 hours') + interval '5147 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '325.69 hours', '705-309-004', 3.23, '400000299556', 'W-7053090601', 20.63, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '570.96 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '570.96 hours') + interval '3602 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '570.96 hours', '705-309-004', 4.05, '400000302285', 'W-7053090603', 23.82, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '72.54 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'STANDBY', (NOW() - interval '72.54 hours') + interval '4014 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '72.54 hours', '705-160-061', 3.84, '400000306267', 'W-7051600702', 21.38, '11', '04', '4PGD6405', 'DEMA1027');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '359.97 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'STANDBY', (NOW() - interval '359.97 hours') + interval '8332 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '359.97 hours', '705-330-012', 7.21, '400000299545', 'W-7053300201', 23.32, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '81.56 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '81.56 hours') + interval '12923 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '81.56 hours', '705-309-004', 5.76, '400000299556', 'W-7053090601', 18.87, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '81.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.41, 1, '20.0'
            FROM generate_series(1, 582) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '81.56 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 581, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '81.56 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '188.55 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '188.55 hours') + interval '4695 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '188.55 hours', '707-944-D11', 6.18, '900000134077', 'W-7079440101', 21.11, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '188.55 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                20.38, 1, '20.0'
            FROM generate_series(1, 221) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '188.55 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 216, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '188.55 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '146.83 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '146.83 hours') + interval '11138 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '146.83 hours', '705-375-001', 4.86, '400000301715', 'W-7053750401', 23.03, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '548.90 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '548.90 hours') + interval '5150 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '548.90 hours', '705-309-004', 7.11, '400000299556', 'W-7053090601', 21.90, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '548.90 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.63, 1, '20.0'
            FROM generate_series(1, 232) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '548.90 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 230, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '548.90 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '615.55 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'STANDBY', (NOW() - interval '615.55 hours') + interval '7292 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '615.55 hours', '705-329-041', 5.32, '400000306264', 'W-7053290301', 20.68, '11', '04', '4GGD5507', 'FERR0070');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '218.56 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '218.56 hours') + interval '12458 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '218.56 hours', '705-180-081', 6.33, '400000297937', 'W-7051800302', 20.31, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '218.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.02, 1, '20.0'
            FROM generate_series(1, 551) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '218.56 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 540, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '218.56 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '92.57 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '92.57 hours') + interval '10372 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '92.57 hours', '705-329-041', 8.25, '400000306264', 'W-7053290301', 18.98, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '92.57 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.71, 1, '20.0'
            FROM generate_series(1, 459) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '92.57 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 454, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '92.57 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '584.67 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '584.67 hours') + interval '4715 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '584.67 hours', '705-361-035', 4.75, '400000299548', 'W-7053611002', 22.55, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '584.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                21.07, 1, '20.0'
            FROM generate_series(1, 220) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '584.67 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 217, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '584.67 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '444.65 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '444.65 hours') + interval '7764 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '444.65 hours', '705-160-061', 7.90, '400000306267', 'W-7051600702', 19.75, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '444.65 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                21.43, 1, '20.0'
            FROM generate_series(1, 334) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '444.65 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 328, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '444.65 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '476.94 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '476.94 hours') + interval '12305 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '476.94 hours', '705-309-004', 6.11, '400000302285', 'W-7053090603', 20.57, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '476.94 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                20.46, 1, '20.0'
            FROM generate_series(1, 539) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '476.94 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 528, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '476.94 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '508.08 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '508.08 hours') + interval '12742 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '508.08 hours', '706-538-001', 3.00, '400000300870', 'W-7065380101', 20.16, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '508.08 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.75, 1, '20.0'
            FROM generate_series(1, 544) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '508.08 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 534, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '508.08 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '162.82 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '162.82 hours') + interval '12533 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '162.82 hours', '705-254-042', 8.83, '400000305539', 'W-7052540301', 21.21, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '162.82 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.68, 1, '20.0'
            FROM generate_series(1, 550) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '162.82 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 543, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '162.82 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '444.19 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '444.19 hours') + interval '7628 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '444.19 hours', '705-254-042', 5.80, '400000305539', 'W-7052540301', 18.88, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '444.19 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.43, 1, '20.0'
            FROM generate_series(1, 341) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '444.19 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 338, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '444.19 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '187.88 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '187.88 hours') + interval '3951 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '187.88 hours', '606-430-505', 3.04, '400000301370', 'W-7064300101', 22.36, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '187.88 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.61, 1, '20.0'
            FROM generate_series(1, 175) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '187.88 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 173, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '187.88 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '40.97 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '40.97 hours') + interval '7973 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '40.97 hours', '705-361-035', 8.25, '400000299548', 'W-7053611002', 21.48, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '40.97 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                19.87, 1, '20.0'
            FROM generate_series(1, 350) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '40.97 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 343, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '40.97 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '0.79 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '0.79 hours') + interval '8887 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '0.79 hours', '606-430-505', 2.92, '400000301370', 'W-7064300101', 18.58, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '0.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.30, 1, '20.0'
            FROM generate_series(1, 402) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '0.79 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 394, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '0.79 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '585.59 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'STANDBY', (NOW() - interval '585.59 hours') + interval '7543 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '585.59 hours', '706-324-003', 7.33, '400000297664', 'W-7063240301', 21.83, '11', '04', '4PGD6407', 'DEMA1032');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '470.29 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '470.29 hours') + interval '14053 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '470.29 hours', '705-362-084', 2.98, '400000297679', 'W-7053620502', 20.14, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '552.98 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '552.98 hours') + interval '8980 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '552.98 hours', '705-309-004', 6.82, '400000302285', 'W-7053090603', 22.11, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '552.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.30, 1, '20.0'
            FROM generate_series(1, 384) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '552.98 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 382, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '552.98 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '618.10 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'STANDBY', (NOW() - interval '618.10 hours') + interval '4456 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '618.10 hours', '706-538-001', 8.64, '400000300870', 'W-7065380101', 22.69, '11', '04', '4PGD6407', 'DEMA1009');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '178.43 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '178.43 hours') + interval '3963 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '178.43 hours', '706-538-001', 7.17, '400000300870', 'W-7065380101', 18.67, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '178.43 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                20.39, 1, '20.0'
            FROM generate_series(1, 177) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '178.43 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 173, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '178.43 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '621.20 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '621.20 hours') + interval '14095 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '621.20 hours', '705-254-042', 7.36, '400000305539', 'W-7052540301', 19.91, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '621.20 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                21.32, 1, '20.0'
            FROM generate_series(1, 614) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '621.20 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 608, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '621.20 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '464.89 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '464.89 hours') + interval '8187 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '464.89 hours', '705-362-084', 7.17, '400000297679', 'W-7053620502', 22.66, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '397.37 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '397.37 hours') + interval '9661 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '397.37 hours', '705-361-035', 5.21, '400000299548', 'W-7053611002', 20.70, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '397.37 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.20, 1, '20.0'
            FROM generate_series(1, 417) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '397.37 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 416, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '397.37 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '199.61 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '199.61 hours') + interval '4885 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '199.61 hours', '705-611-012', 6.15, '400000299538', 'W-7056110301', 22.10, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '199.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                21.82, 1, '20.0'
            FROM generate_series(1, 230) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '199.61 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 227, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '199.61 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '327.88 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '327.88 hours') + interval '12447 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '327.88 hours', '606-430-505', 7.25, '400000301370', 'W-7064300101', 21.80, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '327.88 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.88, 1, '20.0'
            FROM generate_series(1, 572) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '327.88 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 566, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '327.88 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '227.43 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '227.43 hours') + interval '8557 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '227.43 hours', '705-329-041', 2.68, '400000306264', 'W-7053290301', 21.45, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '227.43 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                20.48, 1, '20.0'
            FROM generate_series(1, 395) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '227.43 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 394, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '227.43 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '267.59 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '267.59 hours') + interval '9623 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '267.59 hours', '705-361-033', 2.01, '400000297703', 'W-7053610801', 20.54, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '267.59 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                19.67, 1, '20.0'
            FROM generate_series(1, 420) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '267.59 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 411, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '267.59 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '644.17 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '644.17 hours') + interval '9036 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '644.17 hours', '706-538-001', 7.46, '400000300870', 'W-7065380101', 19.90, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '644.17 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.27, 1, '20.0'
            FROM generate_series(1, 401) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '644.17 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 399, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '644.17 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '667.65 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '667.65 hours') + interval '10741 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '667.65 hours', '705-309-004', 3.30, '400000299556', 'W-7053090601', 18.51, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '667.65 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                21.70, 1, '20.0'
            FROM generate_series(1, 460) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '667.65 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 457, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '667.65 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '57.58 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '57.58 hours') + interval '9613 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '57.58 hours', '705-375-001', 3.69, '400000301715', 'W-7053750401', 21.76, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '57.58 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                19.59, 1, '20.0'
            FROM generate_series(1, 416) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '57.58 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 415, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '57.58 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '502.17 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '502.17 hours') + interval '11112 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '502.17 hours', '705-361-033', 5.63, '400000297703', 'W-7053610801', 18.40, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '688.26 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '688.26 hours') + interval '6761 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '688.26 hours', '705-309-004', 8.06, '400000299555', 'W-7053090602', 18.44, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '688.26 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.22, 1, '20.0'
            FROM generate_series(1, 304) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '688.26 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 298, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '688.26 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '437.77 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'PRODUCTION', (NOW() - interval '437.77 hours') + interval '6935 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '437.77 hours', '705-361-033', 2.62, '400000297703', 'W-7053610801', 21.36, '11', '04', '4PGD6407', 'DEMA1020');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '437.77 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'RUN', 
                21.85, 1, '20.0'
            FROM generate_series(1, 308) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '437.77 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'GOOD_PART', 302, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '437.77 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '675.82 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '675.82 hours') + interval '6782 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '675.82 hours', '707-944-D11', 2.50, '900000134077', 'W-7079440101', 23.97, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '675.82 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                19.54, 1, '20.0'
            FROM generate_series(1, 296) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '675.82 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 294, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '675.82 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '0.36 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '0.36 hours') + interval '13105 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '0.36 hours', '705-254-042', 6.87, '400000305539', 'W-7052540301', 20.09, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '0.36 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.04, 1, '20.0'
            FROM generate_series(1, 574) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '0.36 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 573, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '0.36 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '442.94 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '442.94 hours') + interval '6030 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '442.94 hours', '705-254-042', 3.29, '400000305539', 'W-7052540301', 18.84, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '442.94 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.30, 1, '20.0'
            FROM generate_series(1, 283) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '442.94 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 282, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '442.94 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '440.01 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'STANDBY', (NOW() - interval '440.01 hours') + interval '3764 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '440.01 hours', '606-430-505', 3.84, '400000301370', 'W-7064300101', 18.41, '11', '04', '4PGD6407', 'DEMA1001');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '11.18 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '11.18 hours') + interval '4733 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '11.18 hours', '706-475-001', 8.77, '400000305561', 'W-7064750101', 18.46, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '11.18 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                21.05, 1, '20.0'
            FROM generate_series(1, 205) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '11.18 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 201, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '11.18 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '372.98 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '372.98 hours') + interval '10318 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '372.98 hours', '706-324-003', 5.48, '400000297664', 'W-7063240301', 23.74, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '372.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                20.22, 1, '20.0'
            FROM generate_series(1, 487) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '372.98 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 483, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '372.98 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '525.71 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '525.71 hours') + interval '4025 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '525.71 hours', '705-309-004', 2.43, '400000299555', 'W-7053090602', 21.51, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '525.71 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.31, 1, '20.0'
            FROM generate_series(1, 177) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '525.71 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 175, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '525.71 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '610.44 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '610.44 hours') + interval '7777 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '610.44 hours', '705-374-001', 4.39, '400000305550', 'W-7053740401', 22.28, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '610.44 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                21.19, 1, '20.0'
            FROM generate_series(1, 339) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '610.44 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 336, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '610.44 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '134.61 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '134.61 hours') + interval '13010 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '134.61 hours', '705-374-001', 2.18, '400000305550', 'W-7053740401', 20.06, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '134.61 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                19.62, 1, '20.0'
            FROM generate_series(1, 579) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '134.61 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 576, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '134.61 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '329.40 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '329.40 hours') + interval '10754 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '329.40 hours', '705-160-061', 8.91, '400000306267', 'W-7051600702', 22.64, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '329.40 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                19.58, 1, '20.0'
            FROM generate_series(1, 491) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '329.40 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 481, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '329.40 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '211.00 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '211.00 hours') + interval '9987 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '211.00 hours', '707-944-D11', 8.45, '900000134077', 'W-7079440101', 22.83, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '211.00 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                20.37, 1, '20.0'
            FROM generate_series(1, 445) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '211.00 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 439, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '211.00 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '311.02 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'PRODUCTION', (NOW() - interval '311.02 hours') + interval '5463 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '311.02 hours', '705-330-012', 2.63, '400000299545', 'W-7053300201', 19.44, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '311.02 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'RUN', 
                20.67, 1, '20.0'
            FROM generate_series(1, 238) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '311.02 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'GOOD_PART', 234, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '311.02 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '50.40 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '50.40 hours') + interval '9547 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '50.40 hours', '706-475-001', 4.67, '400000305561', 'W-7064750101', 20.12, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '50.40 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                20.04, 1, '20.0'
            FROM generate_series(1, 436) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '50.40 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 430, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '50.40 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '219.44 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '219.44 hours') + interval '13863 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '219.44 hours', '705-611-012', 2.50, '400000299538', 'W-7056110301', 23.76, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '219.44 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                19.85, 1, '20.0'
            FROM generate_series(1, 636) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '219.44 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 631, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '219.44 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '597.65 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'STANDBY', (NOW() - interval '597.65 hours') + interval '10538 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '597.65 hours', '705-160-061', 3.31, '400000306267', 'W-7051600702', 20.26, '11', '04', '4PGD6405', 'DEMA1027');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '140.84 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '140.84 hours') + interval '4261 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '140.84 hours', '705-309-004', 5.07, '400000299555', 'W-7053090602', 21.69, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '140.84 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.33, 1, '20.0'
            FROM generate_series(1, 183) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '140.84 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 182, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '140.84 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '185.31 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'PRODUCTION', (NOW() - interval '185.31 hours') + interval '13375 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '185.31 hours', '705-330-012', 7.98, '400000299545', 'W-7053300201', 20.11, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '185.31 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'W-7053300201', 'RUN', 
                20.40, 1, '20.0'
            FROM generate_series(1, 585) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '185.31 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'GOOD_PART', 578, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '185.31 hours', '11', '04', '4PGD6407', 'DEMA1001', '705-330-012', '400000299545', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '132.28 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '132.28 hours') + interval '14218 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '132.28 hours', '705-309-004', 8.50, '400000302285', 'W-7053090603', 19.17, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '108.56 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'STANDBY', (NOW() - interval '108.56 hours') + interval '10405 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '108.56 hours', '705-778-071', 2.67, '400000297532', 'W-7057780302', 21.29, '11', '04', '4PGD6405', 'DEMA1038');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '419.79 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '419.79 hours') + interval '5744 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '419.79 hours', '705-611-012', 4.60, '400000299538', 'W-7056110301', 21.45, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '419.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                20.93, 1, '20.0'
            FROM generate_series(1, 272) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '419.79 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 271, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '419.79 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '315.80 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '315.80 hours') + interval '9667 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '315.80 hours', '606-430-505', 4.38, '400000301370', 'W-7064300101', 21.88, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '315.80 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.29, 1, '20.0'
            FROM generate_series(1, 448) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '315.80 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 439, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '315.80 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '15.86 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '15.86 hours') + interval '13086 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '15.86 hours', '705-309-004', 5.90, '400000302285', 'W-7053090603', 23.21, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '327.12 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '327.12 hours') + interval '11501 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '327.12 hours', '705-309-004', 5.54, '400000299555', 'W-7053090602', 22.16, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '327.12 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.19, 1, '20.0'
            FROM generate_series(1, 498) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '327.12 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 491, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '327.12 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '339.64 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '339.64 hours') + interval '7152 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '339.64 hours', '705-361-035', 4.03, '400000299548', 'W-7053611002', 22.56, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '339.64 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                20.98, 1, '20.0'
            FROM generate_series(1, 325) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '339.64 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 318, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '339.64 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '669.36 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '669.36 hours') + interval '12051 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '669.36 hours', '707-944-D11', 3.67, '900000134077', 'W-7079440101', 21.46, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '669.36 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                21.65, 1, '20.0'
            FROM generate_series(1, 563) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '669.36 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 562, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '669.36 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '7.91 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '7.91 hours') + interval '9560 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '7.91 hours', '705-361-033', 5.15, '400000297703', 'W-7053610801', 21.40, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '625.04 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'PRODUCTION', (NOW() - interval '625.04 hours') + interval '10047 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '625.04 hours', '705-160-061', 7.40, '400000306267', 'W-7051600702', 21.84, '11', '04', '4PGD6405', 'DEMA1027');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '625.04 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'W-7051600702', 'RUN', 
                19.94, 1, '20.0'
            FROM generate_series(1, 469) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '625.04 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'GOOD_PART', 462, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '625.04 hours', '11', '04', '4PGD6405', 'DEMA1027', '705-160-061', '400000306267', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '586.33 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '586.33 hours') + interval '6800 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '586.33 hours', '705-362-084', 5.46, '400000297679', 'W-7053620502', 19.26, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '586.33 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.64, 1, '20.0'
            FROM generate_series(1, 322) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '586.33 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 321, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '586.33 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '574.34 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '574.34 hours') + interval '9313 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '574.34 hours', '705-309-004', 7.66, '400000299555', 'W-7053090602', 22.64, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '574.34 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.92, 1, '20.0'
            FROM generate_series(1, 413) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '574.34 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 411, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '574.34 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '7.98 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '7.98 hours') + interval '6560 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '7.98 hours', '705-361-035', 2.78, '400000299548', 'W-7053611002', 22.00, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '147.56 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'STANDBY', (NOW() - interval '147.56 hours') + interval '13389 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '147.56 hours', '705-309-004', 3.76, '400000299555', 'W-7053090602', 20.75, '11', '04', '4PGD6407', 'DEMA1028');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '76.15 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '76.15 hours') + interval '13874 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '76.15 hours', '705-374-001', 7.57, '400000305550', 'W-7053740401', 19.10, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '76.15 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                20.53, 1, '20.0'
            FROM generate_series(1, 653) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '76.15 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 645, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '76.15 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '465.01 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '465.01 hours') + interval '11159 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '465.01 hours', '706-538-001', 4.08, '400000300870', 'W-7065380101', 20.75, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '465.01 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.24, 1, '20.0'
            FROM generate_series(1, 479) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '465.01 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 472, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '465.01 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '250.31 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '250.31 hours') + interval '4897 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '250.31 hours', '705-362-084', 2.31, '400000297679', 'W-7053620502', 20.30, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '250.31 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.17, 1, '20.0'
            FROM generate_series(1, 218) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '250.31 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 216, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '250.31 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '642.16 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '642.16 hours') + interval '13367 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '642.16 hours', '705-180-081', 6.55, '400000297937', 'W-7051800302', 21.81, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '642.16 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.34, 1, '20.0'
            FROM generate_series(1, 581) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.16 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 579, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.16 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '38.99 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '38.99 hours') + interval '12968 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '38.99 hours', '705-309-004', 7.31, '400000299556', 'W-7053090601', 23.15, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '38.99 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.78, 1, '20.0'
            FROM generate_series(1, 567) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '38.99 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 565, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '38.99 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '56.39 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '56.39 hours') + interval '5730 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '56.39 hours', '706-475-001', 4.74, '400000305561', 'W-7064750101', 18.07, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '56.39 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                20.77, 1, '20.0'
            FROM generate_series(1, 266) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '56.39 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 265, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '56.39 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '614.74 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'STANDBY', (NOW() - interval '614.74 hours') + interval '9008 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '614.74 hours', '705-254-042', 7.09, '400000305539', 'W-7052540301', 19.38, '11', '04', '4GGD5507', 'FERR0069');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '558.77 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '558.77 hours') + interval '9237 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '558.77 hours', '772-718-502', 7.08, '400000305543', 'W-7727180601', 19.68, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '558.77 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                20.42, 1, '20.0'
            FROM generate_series(1, 437) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '558.77 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 436, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '558.77 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '404.46 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '404.46 hours') + interval '14223 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '404.46 hours', '705-309-004', 3.41, '400000299556', 'W-7053090601', 20.33, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '524.14 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '524.14 hours') + interval '12966 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '524.14 hours', '705-362-084', 3.79, '400000297679', 'W-7053620502', 20.79, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '524.14 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.17, 1, '20.0'
            FROM generate_series(1, 554) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '524.14 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 546, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '524.14 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '405.98 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '405.98 hours') + interval '8664 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '405.98 hours', '707-944-D11', 6.38, '900000134077', 'W-7079440101', 20.95, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '405.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                21.48, 1, '20.0'
            FROM generate_series(1, 376) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '405.98 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 371, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '405.98 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '718.24 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '718.24 hours') + interval '10055 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '718.24 hours', '706-491-001', 6.10, '400000299550', 'W-7064910101', 21.01, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '718.24 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                21.14, 1, '20.0'
            FROM generate_series(1, 430) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '718.24 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 422, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '718.24 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '454.37 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '454.37 hours') + interval '5391 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '454.37 hours', '705-374-001', 4.32, '400000305550', 'W-7053740401', 19.02, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '454.37 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                19.76, 1, '20.0'
            FROM generate_series(1, 231) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '454.37 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 227, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '454.37 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '20.88 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '20.88 hours') + interval '7912 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '20.88 hours', '707-944-D11', 3.01, '900000134077', 'W-7079440101', 21.59, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '20.88 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                20.03, 1, '20.0'
            FROM generate_series(1, 368) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '20.88 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 363, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '20.88 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '677.93 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '677.93 hours') + interval '8571 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '677.93 hours', '705-375-001', 8.44, '400000301715', 'W-7053750401', 23.55, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '677.93 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                20.24, 1, '20.0'
            FROM generate_series(1, 402) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '677.93 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 395, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '677.93 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '269.53 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '269.53 hours') + interval '5862 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '269.53 hours', '705-778-071', 2.34, '400000297532', 'W-7057780302', 19.90, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '269.53 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                21.52, 1, '20.0'
            FROM generate_series(1, 269) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '269.53 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 265, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '269.53 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '694.10 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'STANDBY', (NOW() - interval '694.10 hours') + interval '7991 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '694.10 hours', '705-375-001', 4.45, '400000301715', 'W-7053750401', 23.81, '11', '04', '4PGD6407', 'DEMA1019');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '516.94 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '516.94 hours') + interval '4882 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '516.94 hours', '772-718-502', 2.69, '400000305543', 'W-7727180601', 21.30, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '516.94 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                21.62, 1, '20.0'
            FROM generate_series(1, 214) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '516.94 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 211, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '516.94 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '298.28 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'STANDBY', (NOW() - interval '298.28 hours') + interval '13227 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '298.28 hours', '706-475-001', 4.58, '400000305561', 'W-7064750101', 19.12, '11', '04', '4GGD5507', 'FERR0090');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '408.55 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'STANDBY', (NOW() - interval '408.55 hours') + interval '11087 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '408.55 hours', '705-374-001', 4.65, '400000305550', 'W-7053740401', 23.37, '11', '04', '4PGD6405', 'DEMA1013');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '79.10 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '79.10 hours') + interval '5330 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '79.10 hours', '705-309-004', 3.75, '400000299556', 'W-7053090601', 20.52, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '79.10 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.66, 1, '20.0'
            FROM generate_series(1, 228) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '79.10 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 227, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '79.10 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '301.55 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'W-7053370902', 'PRODUCTION', (NOW() - interval '301.55 hours') + interval '8168 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '301.55 hours', '705-337-023', 6.41, '400000301373', 'W-7053370902', 21.54, '11', '04', '4PGD6407', 'DEMA1004');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '301.55 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'W-7053370902', 'RUN', 
                21.11, 1, '20.0'
            FROM generate_series(1, 359) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '301.55 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'GOOD_PART', 355, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '301.55 hours', '11', '04', '4PGD6407', 'DEMA1004', '705-337-023', '400000301373', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '603.39 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '603.39 hours') + interval '9201 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '603.39 hours', '705-329-041', 5.32, '400000306264', 'W-7053290301', 22.34, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '603.39 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                20.54, 1, '20.0'
            FROM generate_series(1, 429) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '603.39 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 425, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '603.39 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '169.04 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '169.04 hours') + interval '5812 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '169.04 hours', '705-778-071', 2.41, '400000297528', 'W-7057780201', 23.62, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '169.04 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.61, 1, '20.0'
            FROM generate_series(1, 267) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '169.04 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 261, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '169.04 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '206.20 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '206.20 hours') + interval '14038 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '206.20 hours', '707-944-D11', 6.04, '900000134077', 'W-7079440101', 21.85, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '206.20 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                19.84, 1, '20.0'
            FROM generate_series(1, 623) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '206.20 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 618, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '206.20 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '276.33 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '276.33 hours') + interval '11919 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '276.33 hours', '705-309-004', 4.72, '400000299555', 'W-7053090602', 19.99, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '276.33 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.14, 1, '20.0'
            FROM generate_series(1, 524) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '276.33 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 518, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '276.33 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '683.09 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '683.09 hours') + interval '12051 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '683.09 hours', '705-309-004', 6.92, '400000302285', 'W-7053090603', 23.88, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '134.56 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '134.56 hours') + interval '12116 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '134.56 hours', '606-430-505', 2.80, '400000301370', 'W-7064300101', 18.79, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '134.56 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.92, 1, '20.0'
            FROM generate_series(1, 535) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '134.56 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 525, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '134.56 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 10, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '307.18 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '307.18 hours') + interval '4409 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '307.18 hours', '706-538-001', 5.21, '400000300870', 'W-7065380101', 23.10, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '307.18 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.51, 1, '20.0'
            FROM generate_series(1, 193) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '307.18 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 189, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '307.18 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '247.97 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '247.97 hours') + interval '8394 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '247.97 hours', '705-375-001', 3.94, '400000301715', 'W-7053750401', 22.41, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '247.97 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                19.85, 1, '20.0'
            FROM generate_series(1, 361) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '247.97 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 354, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '247.97 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '5.81 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '5.81 hours') + interval '12491 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '5.81 hours', '706-538-001', 6.88, '400000300870', 'W-7065380101', 23.95, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '5.81 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                21.78, 1, '20.0'
            FROM generate_series(1, 549) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '5.81 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 543, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '5.81 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '271.87 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '271.87 hours') + interval '12112 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '271.87 hours', '606-430-505', 7.12, '400000301370', 'W-7064300101', 22.19, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '271.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                19.58, 1, '20.0'
            FROM generate_series(1, 518) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '271.87 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 513, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '271.87 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '343.88 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '343.88 hours') + interval '9621 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '343.88 hours', '705-309-004', 7.72, '400000299556', 'W-7053090601', 19.06, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '390.70 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '390.70 hours') + interval '6827 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '390.70 hours', '706-538-001', 6.57, '400000300870', 'W-7065380101', 20.70, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '390.70 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                19.66, 1, '20.0'
            FROM generate_series(1, 308) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '390.70 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 303, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '390.70 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '599.95 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '599.95 hours') + interval '13949 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '599.95 hours', '705-309-004', 2.07, '400000299556', 'W-7053090601', 23.44, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '5.87 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '5.87 hours') + interval '5923 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '5.87 hours', '705-362-084', 7.46, '400000297679', 'W-7053620502', 23.49, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '39.34 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '39.34 hours') + interval '4209 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '39.34 hours', '705-309-004', 8.20, '400000302285', 'W-7053090603', 19.78, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '39.34 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.69, 1, '20.0'
            FROM generate_series(1, 181) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '39.34 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 177, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '39.34 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '464.47 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'STANDBY', (NOW() - interval '464.47 hours') + interval '10309 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '464.47 hours', '705-180-081', 4.99, '400000297937', 'W-7051800302', 23.11, '11', '04', '4PGD6407', 'DEMA1025');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '194.57 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '194.57 hours') + interval '5858 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '194.57 hours', '705-778-071', 4.77, '400000297532', 'W-7057780302', 20.26, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '194.57 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                20.01, 1, '20.0'
            FROM generate_series(1, 252) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '194.57 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 248, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '194.57 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '175.87 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '175.87 hours') + interval '13806 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '175.87 hours', '705-309-004', 6.47, '400000299556', 'W-7053090601', 22.36, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '455.92 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '455.92 hours') + interval '9037 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '455.92 hours', '606-430-505', 3.29, '400000301370', 'W-7064300101', 19.39, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '455.92 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.23, 1, '20.0'
            FROM generate_series(1, 404) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '455.92 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 403, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '455.92 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '718.64 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '718.64 hours') + interval '8120 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '718.64 hours', '606-430-505', 5.22, '400000301370', 'W-7064300101', 18.61, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '718.64 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                19.71, 1, '20.0'
            FROM generate_series(1, 348) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '718.64 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 342, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '718.64 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '368.85 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '368.85 hours') + interval '8785 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '368.85 hours', '705-329-041', 7.83, '400000306264', 'W-7053290301', 22.21, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '368.85 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.94, 1, '20.0'
            FROM generate_series(1, 377) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '368.85 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 373, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '368.85 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '572.98 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '572.98 hours') + interval '9781 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '572.98 hours', '706-475-001', 2.85, '400000305561', 'W-7064750101', 23.27, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '572.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                21.54, 1, '20.0'
            FROM generate_series(1, 453) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '572.98 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 448, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '572.98 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '105.81 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '105.81 hours') + interval '10116 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '105.81 hours', '705-611-012', 4.51, '400000299538', 'W-7056110301', 19.06, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '105.81 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                20.06, 1, '20.0'
            FROM generate_series(1, 467) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '105.81 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 464, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '105.81 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '62.93 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '62.93 hours') + interval '13963 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '62.93 hours', '705-309-004', 5.58, '400000299556', 'W-7053090601', 18.65, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '613.53 hours', '11', '04', '4PGD6407', 'DEMA1020', '705-361-033', '400000297703', 'W-7053610801', 'STANDBY', (NOW() - interval '613.53 hours') + interval '13319 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '613.53 hours', '705-361-033', 6.09, '400000297703', 'W-7053610801', 19.64, '11', '04', '4PGD6407', 'DEMA1020');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '433.77 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '433.77 hours') + interval '11204 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '433.77 hours', '705-309-004', 4.88, '400000299556', 'W-7053090601', 21.03, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '2.69 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '2.69 hours') + interval '6363 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '2.69 hours', '705-611-012', 3.80, '400000299538', 'W-7056110301', 23.00, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '2.69 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                21.80, 1, '20.0'
            FROM generate_series(1, 277) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '2.69 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 272, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '2.69 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '597.13 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'STANDBY', (NOW() - interval '597.13 hours') + interval '11517 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '597.13 hours', '705-362-084', 6.93, '400000297679', 'W-7053620502', 22.91, '11', '04', '4PGD6407', 'DEMA1022');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '566.81 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'PRODUCTION', (NOW() - interval '566.81 hours') + interval '5235 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '566.81 hours', '707-944-D11', 6.19, '900000134077', 'W-7079440101', 22.19, '11', '04', '4LGD7405', 'DEMA1023');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '566.81 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'RUN', 
                20.79, 1, '20.0'
            FROM generate_series(1, 233) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '566.81 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'GOOD_PART', 229, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '566.81 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '315.07 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '315.07 hours') + interval '12851 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '315.07 hours', '705-309-004', 7.08, '400000299555', 'W-7053090602', 19.36, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '315.07 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.93, 1, '20.0'
            FROM generate_series(1, 607) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '315.07 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 598, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '315.07 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '283.72 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '283.72 hours') + interval '5145 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '283.72 hours', '706-475-001', 5.04, '400000305561', 'W-7064750101', 21.07, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '283.72 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                21.10, 1, '20.0'
            FROM generate_series(1, 240) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '283.72 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 236, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '283.72 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '596.17 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'PRODUCTION', (NOW() - interval '596.17 hours') + interval '13664 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '596.17 hours', '705-361-035', 8.81, '400000299548', 'W-7053611002', 23.41, '11', '04', '4PGD6407', 'DEMA1008');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '596.17 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'RUN', 
                19.77, 1, '20.0'
            FROM generate_series(1, 594) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '596.17 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'GOOD_PART', 582, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '596.17 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'SCRAP_PART', 12, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '717.43 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '717.43 hours') + interval '5473 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '717.43 hours', '705-309-004', 4.06, '400000299555', 'W-7053090602', 19.85, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '717.43 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.24, 1, '20.0'
            FROM generate_series(1, 245) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '717.43 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 241, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '717.43 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '238.46 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '238.46 hours') + interval '13157 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '238.46 hours', '705-309-004', 8.51, '400000299555', 'W-7053090602', 21.35, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '238.46 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.95, 1, '20.0'
            FROM generate_series(1, 572) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '238.46 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 570, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '238.46 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '374.96 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'PRODUCTION', (NOW() - interval '374.96 hours') + interval '9617 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '374.96 hours', '705-180-081', 6.96, '400000297937', 'W-7051800302', 21.03, '11', '04', '4PGD6407', 'DEMA1025');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '374.96 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'RUN', 
                20.33, 1, '20.0'
            FROM generate_series(1, 417) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '374.96 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'GOOD_PART', 414, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '374.96 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '293.98 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '293.98 hours') + interval '9464 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '293.98 hours', '706-538-001', 4.98, '400000300870', 'W-7065380101', 19.85, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '293.98 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                19.54, 1, '20.0'
            FROM generate_series(1, 405) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '293.98 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 403, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '293.98 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '46.85 hours', '11', '04', '4PGD6407', 'DEMA1025', '705-180-081', '400000297937', 'W-7051800302', 'STANDBY', (NOW() - interval '46.85 hours') + interval '10683 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '46.85 hours', '705-180-081', 6.14, '400000297937', 'W-7051800302', 21.33, '11', '04', '4PGD6407', 'DEMA1025');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '527.06 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '527.06 hours') + interval '8220 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '527.06 hours', '705-362-084', 2.43, '400000297679', 'W-7053620502', 22.77, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '527.06 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                19.87, 1, '20.0'
            FROM generate_series(1, 354) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '527.06 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 349, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '527.06 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '323.04 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '323.04 hours') + interval '13131 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '323.04 hours', '705-309-004', 5.00, '400000302285', 'W-7053090603', 18.84, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '323.04 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                20.46, 1, '20.0'
            FROM generate_series(1, 615) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '323.04 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 608, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '323.04 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '607.34 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '607.34 hours') + interval '7035 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '607.34 hours', '705-611-012', 3.24, '400000299538', 'W-7056110301', 18.63, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '607.34 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                21.88, 1, '20.0'
            FROM generate_series(1, 331) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '607.34 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 327, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '607.34 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '173.39 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '173.39 hours') + interval '6038 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '173.39 hours', '705-329-041', 6.79, '400000306264', 'W-7053290301', 22.96, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '173.39 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                19.98, 1, '20.0'
            FROM generate_series(1, 264) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '173.39 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 262, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '173.39 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '642.77 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '642.77 hours') + interval '5094 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '642.77 hours', '606-430-505', 7.19, '400000301370', 'W-7064300101', 20.62, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '642.77 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.47, 1, '20.0'
            FROM generate_series(1, 234) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.77 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 233, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '642.77 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '75.71 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '75.71 hours') + interval '10236 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '75.71 hours', '705-778-071', 4.27, '400000297528', 'W-7057780201', 21.40, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '75.71 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                20.72, 1, '20.0'
            FROM generate_series(1, 485) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '75.71 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 482, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '75.71 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '567.58 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '567.58 hours') + interval '13613 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '567.58 hours', '705-329-041', 2.69, '400000306264', 'W-7053290301', 20.54, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '567.58 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                21.24, 1, '20.0'
            FROM generate_series(1, 611) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '567.58 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 605, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '567.58 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '304.21 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'STANDBY', (NOW() - interval '304.21 hours') + interval '13601 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '304.21 hours', '707-944-D11', 5.38, '900000134077', 'W-7079440101', 19.68, '11', '04', '4LGD7405', 'DEMA1023');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '50.46 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'STANDBY', (NOW() - interval '50.46 hours') + interval '3611 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '50.46 hours', '705-309-004', 2.82, '400000302285', 'W-7053090603', 23.31, '11', '04', '4PGD6407', 'DEMA1026');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '292.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '292.87 hours') + interval '13893 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '292.87 hours', '705-309-004', 6.41, '400000299555', 'W-7053090602', 21.52, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '292.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                20.49, 1, '20.0'
            FROM generate_series(1, 624) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '292.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 617, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '292.87 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '501.03 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '501.03 hours') + interval '11195 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '501.03 hours', '606-430-505', 5.05, '400000301370', 'W-7064300101', 19.68, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '501.03 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                20.06, 1, '20.0'
            FROM generate_series(1, 477) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '501.03 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 471, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '501.03 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '646.75 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '646.75 hours') + interval '11089 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '646.75 hours', '705-778-071', 4.95, '400000297532', 'W-7057780302', 20.41, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '646.75 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                20.48, 1, '20.0'
            FROM generate_series(1, 477) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '646.75 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 470, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '646.75 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '387.89 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'STANDBY', (NOW() - interval '387.89 hours') + interval '4112 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '387.89 hours', '772-759-502', 8.49, '400000308905', 'W-7727590301', 19.64, '11', '04', '4PGD6407', 'DEMA1031');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '544.10 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'PRODUCTION', (NOW() - interval '544.10 hours') + interval '4144 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '544.10 hours', '706-491-001', 4.46, '400000299550', 'W-7064910101', 18.76, '11', '04', '4PGD6407', 'DEMA1002');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '544.10 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'W-7064910101', 'RUN', 
                20.06, 1, '20.0'
            FROM generate_series(1, 193) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '544.10 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'GOOD_PART', 191, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '544.10 hours', '11', '04', '4PGD6407', 'DEMA1002', '706-491-001', '400000299550', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '488.92 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'PRODUCTION', (NOW() - interval '488.92 hours') + interval '13000 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '488.92 hours', '606-430-505', 8.52, '400000301370', 'W-7064300101', 18.81, '11', '04', '4PGD6407', 'DEMA1001');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '488.92 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'W-7064300101', 'RUN', 
                21.96, 1, '20.0'
            FROM generate_series(1, 553) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '488.92 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'GOOD_PART', 544, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '488.92 hours', '11', '04', '4PGD6407', 'DEMA1001', '606-430-505', '400000301370', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '504.99 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '504.99 hours') + interval '11497 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '504.99 hours', '705-254-042', 2.81, '400000305539', 'W-7052540301', 18.16, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '504.99 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.86, 1, '20.0'
            FROM generate_series(1, 540) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '504.99 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 533, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '504.99 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '616.80 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '616.80 hours') + interval '11313 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '616.80 hours', '705-254-042', 8.47, '400000305539', 'W-7052540301', 23.26, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '616.80 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                21.98, 1, '20.0'
            FROM generate_series(1, 491) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '616.80 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 482, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '616.80 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '248.50 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'STANDBY', (NOW() - interval '248.50 hours') + interval '7320 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '248.50 hours', '705-309-004', 7.18, '400000299555', 'W-7053090602', 20.37, '11', '04', '4PGD6407', 'DEMA1028');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '46.16 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '46.16 hours') + interval '7071 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '46.16 hours', '705-309-004', 4.41, '400000299556', 'W-7053090601', 19.37, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '46.16 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.77, 1, '20.0'
            FROM generate_series(1, 320) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '46.16 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 319, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '46.16 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '109.73 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'PRODUCTION', (NOW() - interval '109.73 hours') + interval '4982 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '109.73 hours', '705-778-071', 4.54, '400000297528', 'W-7057780201', 20.49, '11', '04', '4PGD6405', 'DEMA1015');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '109.73 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'RUN', 
                21.49, 1, '20.0'
            FROM generate_series(1, 211) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '109.73 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'GOOD_PART', 208, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '109.73 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '123.05 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'STANDBY', (NOW() - interval '123.05 hours') + interval '5939 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '123.05 hours', '706-538-001', 7.19, '400000300870', 'W-7065380101', 18.58, '11', '04', '4PGD6407', 'DEMA1009');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '524.74 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'STANDBY', (NOW() - interval '524.74 hours') + interval '12040 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '524.74 hours', '706-538-001', 5.31, '400000300870', 'W-7065380101', 20.95, '11', '04', '4PGD6407', 'DEMA1009');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '4.33 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '4.33 hours') + interval '6497 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '4.33 hours', '705-362-084', 5.93, '400000297679', 'W-7053620502', 21.12, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '4.33 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.20, 1, '20.0'
            FROM generate_series(1, 289) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '4.33 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 284, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '4.33 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '309.11 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '309.11 hours') + interval '4032 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '309.11 hours', '705-778-071', 3.65, '400000297532', 'W-7057780302', 21.80, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '309.11 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                20.72, 1, '20.0'
            FROM generate_series(1, 178) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '309.11 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 177, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '309.11 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '53.90 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'PRODUCTION', (NOW() - interval '53.90 hours') + interval '9376 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '53.90 hours', '705-374-001', 5.05, '400000305550', 'W-7053740401', 21.80, '11', '04', '4PGD6405', 'DEMA1013');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '53.90 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'RUN', 
                21.07, 1, '20.0'
            FROM generate_series(1, 431) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '53.90 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'GOOD_PART', 429, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '53.90 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '395.20 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'PRODUCTION', (NOW() - interval '395.20 hours') + interval '11676 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '395.20 hours', '706-538-001', 2.17, '400000300870', 'W-7065380101', 18.00, '11', '04', '4PGD6407', 'DEMA1009');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '395.20 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'W-7065380101', 'RUN', 
                20.96, 1, '20.0'
            FROM generate_series(1, 499) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '395.20 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'GOOD_PART', 491, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '395.20 hours', '11', '04', '4PGD6407', 'DEMA1009', '706-538-001', '400000300870', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '91.76 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'PRODUCTION', (NOW() - interval '91.76 hours') + interval '3831 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '91.76 hours', '772-759-502', 5.11, '400000308905', 'W-7727590301', 18.68, '11', '04', '4PGD6407', 'DEMA1031');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '91.76 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'W-7727590301', 'RUN', 
                20.88, 1, '20.0'
            FROM generate_series(1, 163) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '91.76 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'GOOD_PART', 160, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '91.76 hours', '11', '04', '4PGD6407', 'DEMA1031', '772-759-502', '400000308905', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '191.63 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '191.63 hours') + interval '11005 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '191.63 hours', '705-778-071', 8.26, '400000297532', 'W-7057780302', 23.79, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '191.63 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                21.20, 1, '20.0'
            FROM generate_series(1, 513) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '191.63 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 509, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '191.63 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '288.99 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '288.99 hours') + interval '10162 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '288.99 hours', '705-309-004', 8.19, '400000299556', 'W-7053090601', 23.48, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '288.99 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                20.69, 1, '20.0'
            FROM generate_series(1, 468) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '288.99 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 463, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '288.99 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '2.12 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '2.12 hours') + interval '5615 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '2.12 hours', '705-254-042', 6.29, '400000305539', 'W-7052540301', 19.76, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '2.12 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.61, 1, '20.0'
            FROM generate_series(1, 255) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '2.12 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 251, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '2.12 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '138.52 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '138.52 hours') + interval '7055 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '138.52 hours', '706-475-001', 7.35, '400000305561', 'W-7064750101', 20.76, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '138.52 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                21.59, 1, '20.0'
            FROM generate_series(1, 326) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '138.52 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 319, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '138.52 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '58.97 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'PRODUCTION', (NOW() - interval '58.97 hours') + interval '14213 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '58.97 hours', '706-475-001', 6.58, '400000305561', 'W-7064750101', 23.92, '11', '04', '4GGD5507', 'FERR0090');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '58.97 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'W-7064750101', 'RUN', 
                19.83, 1, '20.0'
            FROM generate_series(1, 611) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '58.97 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'GOOD_PART', 600, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '58.97 hours', '11', '04', '4GGD5507', 'FERR0090', '706-475-001', '400000305561', 'SCRAP_PART', 11, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '322.94 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '322.94 hours') + interval '8588 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '322.94 hours', '705-362-084', 7.57, '400000297679', 'W-7053620502', 22.49, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '322.94 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                19.75, 1, '20.0'
            FROM generate_series(1, 380) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.94 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 378, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '322.94 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '366.31 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'PRODUCTION', (NOW() - interval '366.31 hours') + interval '10510 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '366.31 hours', '705-778-071', 2.36, '400000297532', 'W-7057780302', 19.23, '11', '04', '4PGD6405', 'DEMA1038');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '366.31 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'W-7057780302', 'RUN', 
                20.37, 1, '20.0'
            FROM generate_series(1, 481) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '366.31 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'GOOD_PART', 472, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '366.31 hours', '11', '04', '4PGD6405', 'DEMA1038', '705-778-071', '400000297532', 'SCRAP_PART', 9, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '462.06 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '462.06 hours') + interval '10197 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '462.06 hours', '705-362-084', 5.90, '400000297679', 'W-7053620502', 18.34, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '462.06 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                20.96, 1, '20.0'
            FROM generate_series(1, 482) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '462.06 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 476, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '462.06 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '507.53 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '507.53 hours') + interval '5785 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '507.53 hours', '705-309-004', 2.32, '400000299555', 'W-7053090602', 22.06, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '507.53 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.73, 1, '20.0'
            FROM generate_series(1, 252) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '507.53 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 249, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '507.53 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '719.21 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'PRODUCTION', (NOW() - interval '719.21 hours') + interval '7932 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '719.21 hours', '772-718-502', 7.04, '400000305543', 'W-7727180601', 18.75, '11', '04', '4PGD6405', 'DEMA1012');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '719.21 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'W-7727180601', 'RUN', 
                21.73, 1, '20.0'
            FROM generate_series(1, 365) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '719.21 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'GOOD_PART', 362, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '719.21 hours', '11', '04', '4PGD6405', 'DEMA1012', '772-718-502', '400000305543', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '287.68 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'PRODUCTION', (NOW() - interval '287.68 hours') + interval '9615 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '287.68 hours', '705-254-042', 8.32, '400000305539', 'W-7052540301', 22.18, '11', '04', '4GGD5507', 'FERR0069');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '287.68 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'W-7052540301', 'RUN', 
                20.35, 1, '20.0'
            FROM generate_series(1, 452) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '287.68 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'GOOD_PART', 446, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '287.68 hours', '11', '04', '4GGD5507', 'FERR0069', '705-254-042', '400000305539', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '616.77 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'PRODUCTION', (NOW() - interval '616.77 hours') + interval '4351 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '616.77 hours', '705-309-004', 2.44, '400000302285', 'W-7053090603', 22.40, '11', '04', '4PGD6407', 'DEMA1026');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '616.77 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'W-7053090603', 'RUN', 
                21.36, 1, '20.0'
            FROM generate_series(1, 201) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '616.77 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'GOOD_PART', 198, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '616.77 hours', '11', '04', '4PGD6407', 'DEMA1026', '705-309-004', '400000302285', 'SCRAP_PART', 3, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '242.57 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '242.57 hours') + interval '8258 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '242.57 hours', '705-309-004', 8.08, '400000299555', 'W-7053090602', 18.75, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '242.57 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.60, 1, '20.0'
            FROM generate_series(1, 388) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '242.57 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 381, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '242.57 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 7, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '408.36 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'PRODUCTION', (NOW() - interval '408.36 hours') + interval '10030 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '408.36 hours', '705-611-012', 2.45, '400000299538', 'W-7056110301', 21.94, '11', '04', '4LGD7417', 'DEMA1005');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '408.36 hours') + (interval '20 seconds' * id),
                '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'W-7056110301', 'RUN', 
                20.22, 1, '20.0'
            FROM generate_series(1, 472) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '408.36 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'GOOD_PART', 471, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '408.36 hours', '11', '04', '4LGD7417', 'DEMA1005', '705-611-012', '400000299538', 'SCRAP_PART', 1, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '659.09 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'PRODUCTION', (NOW() - interval '659.09 hours') + interval '7159 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '659.09 hours', '706-324-003', 3.81, '400000297664', 'W-7063240301', 23.84, '11', '04', '4PGD6407', 'DEMA1032');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '659.09 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'RUN', 
                20.36, 1, '20.0'
            FROM generate_series(1, 319) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '659.09 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'GOOD_PART', 314, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '659.09 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'SCRAP_PART', 5, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '117.12 hours', '11', '04', '4LGD7405', 'DEMA1023', '707-944-D11', '900000134077', 'W-7079440101', 'STANDBY', (NOW() - interval '117.12 hours') + interval '13397 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '117.12 hours', '707-944-D11', 8.86, '900000134077', 'W-7079440101', 19.58, '11', '04', '4LGD7405', 'DEMA1023');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '124.53 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'PRODUCTION', (NOW() - interval '124.53 hours') + interval '12214 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '124.53 hours', '705-375-001', 8.34, '400000301715', 'W-7053750401', 18.97, '11', '04', '4PGD6407', 'DEMA1019');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '124.53 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'W-7053750401', 'RUN', 
                21.80, 1, '20.0'
            FROM generate_series(1, 578) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '124.53 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'GOOD_PART', 572, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '124.53 hours', '11', '04', '4PGD6407', 'DEMA1019', '705-375-001', '400000301715', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '328.05 hours', '11', '04', '4PGD6407', 'DEMA1008', '705-361-035', '400000299548', 'W-7053611002', 'STANDBY', (NOW() - interval '328.05 hours') + interval '4227 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '328.05 hours', '705-361-035', 6.51, '400000299548', 'W-7053611002', 19.52, '11', '04', '4PGD6407', 'DEMA1008');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '602.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '602.67 hours') + interval '13934 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '602.67 hours', '705-309-004', 8.08, '400000299555', 'W-7053090602', 21.68, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '602.67 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                21.22, 1, '20.0'
            FROM generate_series(1, 660) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '602.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 654, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '602.67 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '324.76 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'PRODUCTION', (NOW() - interval '324.76 hours') + interval '8719 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '324.76 hours', '705-309-004', 7.58, '400000299556', 'W-7053090601', 20.12, '11', '04', '4PGD6407', 'DEMA1029');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '324.76 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'RUN', 
                19.73, 1, '20.0'
            FROM generate_series(1, 383) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '324.76 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'GOOD_PART', 377, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '324.76 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'SCRAP_PART', 6, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '170.70 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'PRODUCTION', (NOW() - interval '170.70 hours') + interval '5925 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '170.70 hours', '705-309-004', 8.45, '400000299555', 'W-7053090602', 21.26, '11', '04', '4PGD6407', 'DEMA1028');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '170.70 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'W-7053090602', 'RUN', 
                19.63, 1, '20.0'
            FROM generate_series(1, 256) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '170.70 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'GOOD_PART', 254, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '170.70 hours', '11', '04', '4PGD6407', 'DEMA1028', '705-309-004', '400000299555', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '225.95 hours', '11', '04', '4PGD6407', 'DEMA1029', '705-309-004', '400000299556', 'W-7053090601', 'STANDBY', (NOW() - interval '225.95 hours') + interval '5733 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '225.95 hours', '705-309-004', 8.61, '400000299556', 'W-7053090601', 22.49, '11', '04', '4PGD6407', 'DEMA1029');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '456.54 hours', '11', '04', '4PGD6407', 'DEMA1032', '706-324-003', '400000297664', 'W-7063240301', 'STANDBY', (NOW() - interval '456.54 hours') + interval '5070 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '456.54 hours', '706-324-003', 8.99, '400000297664', 'W-7063240301', 23.75, '11', '04', '4PGD6407', 'DEMA1032');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '186.87 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'PRODUCTION', (NOW() - interval '186.87 hours') + interval '11482 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '186.87 hours', '705-329-041', 5.38, '400000306264', 'W-7053290301', 18.23, '11', '04', '4GGD5507', 'FERR0070');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '186.87 hours') + (interval '20 seconds' * id),
                '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'W-7053290301', 'RUN', 
                20.04, 1, '20.0'
            FROM generate_series(1, 493) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '186.87 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'GOOD_PART', 491, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '186.87 hours', '11', '04', '4GGD5507', 'FERR0070', '705-329-041', '400000306264', 'SCRAP_PART', 2, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '7.70 hours', '11', '04', '4PGD6405', 'DEMA1013', '705-374-001', '400000305550', 'W-7053740401', 'STANDBY', (NOW() - interval '7.70 hours') + interval '7066 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '7.70 hours', '705-374-001', 6.71, '400000305550', 'W-7053740401', 20.10, '11', '04', '4PGD6405', 'DEMA1013');
INSERT INTO public.usecase_availability VALUES (NOW() - interval '656.07 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '656.07 hours') + interval '8951 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '656.07 hours', '705-362-084', 3.34, '400000297679', 'W-7053620502', 23.55, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '656.07 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.42, 1, '20.0'
            FROM generate_series(1, 393) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '656.07 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 385, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '656.07 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 8, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '569.79 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'PRODUCTION', (NOW() - interval '569.79 hours') + interval '6043 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '569.79 hours', '705-362-084', 6.33, '400000297679', 'W-7053620502', 22.62, '11', '04', '4PGD6407', 'DEMA1022');

            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                (NOW() - interval '569.79 hours') + (interval '20 seconds' * id),
                '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'W-7053620502', 'RUN', 
                21.87, 1, '20.0'
            FROM generate_series(1, 265) as id;
            INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '569.79 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'GOOD_PART', 261, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_scraprate VALUES (NOW() - interval '569.79 hours', '11', '04', '4PGD6407', 'DEMA1022', '705-362-084', '400000297679', 'SCRAP_PART', 4, 'PRODUCTION', DEFAULT);
INSERT INTO public.usecase_availability VALUES (NOW() - interval '637.02 hours', '11', '04', '4PGD6405', 'DEMA1015', '705-778-071', '400000297528', 'W-7057780201', 'STANDBY', (NOW() - interval '637.02 hours') + interval '4653 seconds');
INSERT INTO public.usecase_cpm_p4 VALUES (NOW() - interval '637.02 hours', '705-778-071', 3.95, '400000297528', 'W-7057780201', 19.68, '11', '04', '4PGD6405', 'DEMA1015');

-- *** REFRESH CONTINUOUS AGGREGATES ***
CALL refresh_continuous_aggregate('public."1h_aggregated_availability"', NULL, NULL);
CALL refresh_continuous_aggregate('public."1h_aggregated_performance"', NULL, NULL);
CALL refresh_continuous_aggregate('public."1h_aggregated_quality"', NULL, NULL);
