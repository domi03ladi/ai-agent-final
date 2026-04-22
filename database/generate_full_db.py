import csv
import os
import time
import random
import json
from datetime import datetime, timedelta
import redis
from redis.commands.search.field import TagField, NumericField, TextField
from redis.commands.search.index_definition import IndexDefinition, IndexType
from redis.exceptions import ResponseError

input_csv = 'usecase_alarms_data.csv'
output_dir = os.getenv('OUTPUT_DIR', 'postgres')
output_sql = os.path.join(output_dir, '01_init_full_database.sql')
# Redis config
redis_host = os.getenv('REDIS_HOST', 'redis-db')
redis_port = int(os.getenv('REDIS_PORT', 6379))

days_to_simulate = 30
availability_blocks = 500

# SQL Header
sql_header = """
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
"""


# Helper functions
def parse_iso_date(date_str):
    if not date_str or date_str.strip() == "": return None
    clean = date_str.replace('"', '').strip().split('+')[0]
    try:
        return datetime.strptime(clean, '%Y-%m-%d %H:%M:%S.%f')
    except ValueError:
        try:
            return datetime.strptime(clean, '%Y-%m-%d %H:%M:%S')
        except ValueError:
            return None


def q(val):
    if val is None: return "NULL"
    val_str = str(val).replace("'", "''").strip()
    return f"'{val_str}'"


# Definition of operation master data
op_definitions = {
    "0010": {"desc": "Materialbereitstellung", "group": "Logistics", "setup": 30, "cycle": 60.0},
    "0020": {"desc": "Vormontage Komponenten", "group": "Assembly", "setup": 45, "cycle": 30.0},
    "0030": {"desc": "Endmontage", "group": "Assembly", "setup": 45, "cycle": 45.0},
    "0100": {"desc": "Spritzguss Fertigung", "group": "Molding", "setup": 60, "cycle": 20.0},
    "0110": {"desc": "Entgraten & Polieren", "group": "Finishing", "setup": 10, "cycle": 5.0},
    "0200": {"desc": "Qualitätsprüfung", "group": "QA", "setup": 5, "cycle": 15.0},
    "0300": {"desc": "Verpacken & Labeling", "group": "Packaging", "setup": 15, "cycle": 10.0}
}

# --- main programme
print(f"--- START: Datengenerierung ---")

# 1. Importing CSV Files and learning about master data
alarm_rows = []
master_data_pool = []
unique_tools = {}
unique_orders = {}

os.makedirs(os.path.dirname(output_sql), exist_ok=True)

with open(input_csv, newline='', encoding='utf-8') as csvfile:
    # Delimiter Sniffing
    sample = csvfile.read(1024)
    csvfile.seek(0)
    try:
        dialect = csv.Sniffer().sniff(sample)
        delim = dialect.delimiter
    except:
        delim = ','

    reader = csv.reader(csvfile, delimiter=delim)
    header = next(reader, None)

    if not header: exit("Empty CSV")
    h_map = {h.replace('"', '').strip(): i for i, h in enumerate(header)}
    if 'timestamp' not in h_map: h_map['timestamp'] = 0

    for row_data in reader:
        if not row_data: continue


        def get(col):
            idx = h_map.get(col)
            if idx is not None and idx < len(row_data):
                return row_data[idx].replace('"', '').strip()
            return ""


        ts_orig = parse_iso_date(get('timestamp'))
        if not ts_orig: continue

        data_packet = {
            'plant': get('plant'), 'segment': get('segment'),
            'productionline': get('productionline'), 'workcell': get('workcell'),
            'resource': get('resource'), 'productionorder': get('productionorder'),
            'article': get('article'), 'tool': get('tool'),
            'event_id': get('event_id'), 'message': get('message'),
            'severity': get('severity'),
            'active': 'true' if 'true' in get('active_state').lower() else 'false'
        }

        # Check that all required fields have been filled in and that the item is not "0"
        is_clean = (
                data_packet['workcell'] != "" and
                data_packet['article'] != "" and
                data_packet['article'] != "0" and
                data_packet['tool'] != "" and
                data_packet['productionorder'] != ""
        )

        # Skip the entire record if it is incomplete
        if not is_clean:
            continue
        # ------------------------------------

        # Save alarms
        ts_end_orig = parse_iso_date(get('time_end'))
        dur = (ts_end_orig - ts_orig).total_seconds() if ts_end_orig else 0
        ts_ack_orig = parse_iso_date(get('time_ack'))
        ack = (ts_ack_orig - ts_orig).total_seconds() if ts_ack_orig else 0
        alarm_rows.append({'orig_ts': ts_orig, 'duration': dur, 'ack_sec': ack, 'vals': data_packet})

        # Collect master data
        if data_packet['workcell']:
            master_data_pool.append(data_packet)

            if data_packet['tool']:
                unique_tools[data_packet['tool']] = {
                    'location': data_packet['workcell'],
                    'article': data_packet['article']
                }

            po_id = data_packet['productionorder']
            if po_id:
                if po_id not in unique_orders:
                    unique_orders[po_id] = {
                        'article': data_packet['article'],
                        'workcell': data_packet['workcell'],
                        'first_seen': ts_orig
                    }
                else:
                    if ts_orig < unique_orders[po_id]['first_seen']:
                        unique_orders[po_id]['first_seen'] = ts_orig

alarm_rows.sort(key=lambda x: x['orig_ts'], reverse=True)
print(f"CSV loaded: {len(alarm_rows)} alarms, {len(unique_tools)} tools, {len(unique_orders)} ProductionOrders.")

# write to sql file
print("Generate SQL...")
with open(output_sql, 'w', encoding='utf-8') as f:
    f.write(sql_header)
    f.write("\n-- *** INSERTING ALARMS ***\n")

    total_sec = days_to_simulate * 24 * 3600
    step = total_sec / len(alarm_rows)

    for i, item in enumerate(alarm_rows):
        jitter = random.uniform(0.9, 1.1)
        ts_sql = f"NOW() - interval '{(i * step * jitter):.4f} seconds'"
        v = item['vals']
        t_end = f"({ts_sql}) + interval '{item['duration']:.4f} seconds'" if item['duration'] > 0 else "NULL"
        t_ack = f"({ts_sql}) + interval '{item['ack_sec']:.4f} seconds'" if item['ack_sec'] > 0 else "NULL"

        vals = [ts_sql, q(v['plant']), q(v['segment']), q(v['productionline']), q(v['workcell']),
                q(v['resource']), q(v['productionorder']), q(v['article']), q(v['tool']),
                q(v['event_id']), q(v['message']), v['active'], q(v['severity']), t_end, t_ack]
        f.write(f"INSERT INTO public.usecase_alarms VALUES ({', '.join(vals)});\n")

    f.write("\n-- *** INSERTING AVAILABILITY, PERFORMANCE, CPM_P4 & SCRAP ***\n")

    # Intelligent batch generation for realistic OEE figures
    for i in range(availability_blocks):
        md = random.choice(master_data_pool)

        # A production block lasts between 1 and 4 hours
        uptime_seconds = random.randint(3600, 14400)
        ts_sql = f"NOW() - interval '{random.uniform(0.1, days_to_simulate * 24):.2f} hours'"
        status = random.choice(['PRODUCTION', 'PRODUCTION', 'PRODUCTION', 'STANDBY'])  # Höhere Chance für PRODUCTION

        # Write Availability
        f.write(
            f"INSERT INTO public.usecase_availability VALUES ({ts_sql}, {q(md['plant'])}, {q(md['segment'])}, {q(md['productionline'])}, {q(md['workcell'])}, {q(md['article'])}, {q(md['productionorder'])}, {q(md['tool'])}, {q(status)}, ({ts_sql}) + interval '{uptime_seconds} seconds');\n")

        # Write CPM P4
        f.write(
            f"INSERT INTO public.usecase_cpm_p4 VALUES ({ts_sql}, {q(md['article'])}, {random.uniform(2, 9):.2f}, {q(md['productionorder'])}, {q(md['tool'])}, {random.uniform(18, 24):.2f}, {q(md['plant'])}, {q(md['segment'])}, {q(md['productionline'])}, {q(md['workcell'])});\n")

        # If status == PRODUCTION, then generate loads of parts (performance) & scrap rate!
        if status == 'PRODUCTION':
            performance_efficiency = random.uniform(0.85, 0.95)
            cycles_to_generate = int((uptime_seconds / 20.0) * performance_efficiency)

            f.write(f"""
            INSERT INTO public.usecase_performance ("timestamp", plant, segment, productionline, workcell, article, productionorder, tool, status, cycletime, cavity, targetcycletime)
            SELECT 
                ({ts_sql}) + (interval '20 seconds' * id),
                {q(md['plant'])}, {q(md['segment'])}, {q(md['productionline'])}, {q(md['workcell'])}, {q(md['article'])}, {q(md['productionorder'])}, {q(md['tool'])}, 'RUN', 
                {random.uniform(19.5, 22.0):.2f}, 1, '20.0'
            FROM generate_series(1, {cycles_to_generate}) as id;
            """)

            good_parts = int(cycles_to_generate * random.uniform(0.98, 1.0))
            scrap_parts = cycles_to_generate - good_parts

            f.write(
                f"INSERT INTO public.usecase_scraprate VALUES ({ts_sql}, {q(md['plant'])}, {q(md['segment'])}, {q(md['productionline'])}, {q(md['workcell'])}, {q(md['article'])}, {q(md['productionorder'])}, 'GOOD_PART', {good_parts}, 'PRODUCTION', DEFAULT);\n")
            if scrap_parts > 0:
                f.write(
                    f"INSERT INTO public.usecase_scraprate VALUES ({ts_sql}, {q(md['plant'])}, {q(md['segment'])}, {q(md['productionline'])}, {q(md['workcell'])}, {q(md['article'])}, {q(md['productionorder'])}, 'SCRAP_PART', {scrap_parts}, 'PRODUCTION', DEFAULT);\n")

    f.write("\n-- *** REFRESH CONTINUOUS AGGREGATES ***\n")
    f.write("CALL refresh_continuous_aggregate('public.\"1h_aggregated_availability\"', NULL, NULL);\n")
    f.write("CALL refresh_continuous_aggregate('public.\"1h_aggregated_performance\"', NULL, NULL);\n")
    f.write("CALL refresh_continuous_aggregate('public.\"1h_aggregated_quality\"', NULL, NULL);\n")

print(f"SQL done: {output_sql}")

# fill redis
print(f"Connecting to Redis ({redis_host}:{redis_port})...")
r = None
for attempt in range(10):
    try:
        r = redis.Redis(host=redis_host, port=redis_port, decode_responses=True)
        if r.ping():
            print("Connected to redis!")
            break
    except redis.ConnectionError:
        print(f"Redis waited... ({attempt + 1}/10)")
        time.sleep(2)

if r:
    print("Create RediSearch Indizes...")

    # 1. Tools Index
    try:
        r.ft("idx:tools").info()
    except ResponseError:
        r.ft("idx:tools").create_index(
            (TagField("location"),
             TagField("status"),
             TagField("currentArticle"),
             NumericField("goodParts", sortable=True),
             NumericField("badParts", sortable=True),
             NumericField("cycleActualCount", sortable=True)
             ),
            definition=IndexDefinition(prefix=["tool:"], index_type=IndexType.HASH)
        )

    # 2. Orders Index
    try:
        r.ft("idx:orders").info()
    except ResponseError:
        r.ft("idx:orders").create_index(
            (TagField("status"),
             TagField("article"),
             NumericField("priority", sortable=True),
             NumericField("amount", sortable=True),
             NumericField("countOfOperations", sortable=True)
             ),
            definition=IndexDefinition(prefix=["productionOrder:"], index_type=IndexType.HASH)
        )

    # 3. Operations Index
    try:
        r.ft("idx:ops").info()
    except ResponseError:
        r.ft("idx:ops").create_index(
            (TagField("status"),
             TagField("workcellId"),
             NumericField("remainingAmount", sortable=True),
             NumericField("badParts", sortable=True),
             NumericField("cycleTime", sortable=True),
             NumericField("goodParts", sortable=True),
             NumericField("quantityInQueue", sortable=True)
             ),
            definition=IndexDefinition(prefix=["operation:"], index_type=IndexType.HASH)
        )

    # 4. Workcells Index
    try:
        r.ft("idx:workcells").info()
    except ResponseError:
        r.ft("idx:workcells").create_index(
            (TagField("workcell")),
            definition=IndexDefinition(prefix=["workcell:"], index_type=IndexType.HASH)
        )

    print("Filling Redis with Tools, Orders and Operations...")
    pipe = r.pipeline()

    # TOOLS
    for tool_id, info in unique_tools.items():
        key = f"tool:{tool_id}"
        good = random.randint(10000, 500000)
        mapping = {
            'location': info['location'],
            'status': random.choice(['Running', 'Running', 'Stopped', 'Idle', 'Interruption']),
            'goodParts': good,
            'badParts': int(good * random.uniform(0.001, 0.05)),
            'cycleActualCount': good + int(good * random.uniform(0.001, 0.05)),
            'toolStatus': 'In Use',
            'currentArticle': info['article']
        }
        pipe.hset(key, mapping=mapping)

    # Production Orders, Operations
    for order_id, info in unique_orders.items():
        key = f"productionOrder:{order_id}"

        start_days_ago = random.randint(1, 30)
        types = ['default'] * 85 + ['rework'] * 10 + ['prototype'] * 3 + ['sample'] * 2
        order_type = random.choice(types)
        status_options = ['Running', 'Running', 'Released', 'Completed', 'Closed']
        status = random.choice(status_options)

        start_date = (datetime.now() - timedelta(days=start_days_ago)).strftime('%Y-%m-%d %H:%M:%S')
        end_date = "null"
        if status in ['Completed', 'Closed']:
            end_date = (datetime.now() - timedelta(days=random.randint(0, start_days_ago - 1))).strftime(
                '%Y-%m-%d %H:%M:%S')

        if order_type == 'default':
            amount = random.choice([1000, 5000, 10000, 50000])
            prio = random.randint(20, 50)
        elif order_type in ['prototype', 'sample']:
            amount = random.choice([10, 50, 100])
            prio = random.randint(50, 80)
        elif order_type == 'rework':
            amount = random.randint(50, 500)
            prio = random.randint(80, 99)

        operation_flows = [
            ["0100"],
            ["0100", "0200"],
            ["0100", "0110", "0200"],
            ["0010", "0020", "0030"]
        ]
        ops_list = random.choice(operation_flows)

        current_active_idx = -1

        if status in ['Completed', 'Closed']:
            last_op = ops_list[-1]
            current_active_idx = len(ops_list)
        elif status == 'Released':
            last_op = ops_list[0]
            current_active_idx = -1
        else:
            last_op = random.choice(ops_list)
            current_active_idx = ops_list.index(last_op)

        mapping = {
            'id': order_id,
            'plannedStartDate': start_date,
            'plannedEndDate': end_date if end_date != "null" else "",
            'priority': prio,
            'article': info['article'],
            'amount': amount,
            'unit': 'PCE',
            'countOfOperations': len(ops_list),
            'status': status,
            'operations': json.dumps(ops_list),
            'lastOperation': last_op,
            'batch': '',
            'orderType': order_type
        }

        clean_mapping = {k: str(v) for k, v in mapping.items() if v is not None}
        pipe.hset(key, mapping=clean_mapping)

        for idx, step_id in enumerate(ops_list):
            op_key = f"operation:{order_id}-{step_id}"
            meta = op_definitions.get(step_id, {"desc": "Production", "group": "General", "setup": 0, "cycle": 20.0})

            op_status = 'Pending'
            op_good = 0
            op_bad = 0
            op_remaining = amount
            op_q_queue = 0

            if idx < current_active_idx:
                op_status = 'Finished'
                op_good = amount
                op_remaining = 0
            elif idx == current_active_idx:
                op_status = 'Running'
                op_good = int(amount * random.uniform(0.1, 0.9))
                op_bad = int(op_good * 0.01)
                op_remaining = amount - op_good
            else:
                op_status = 'Pending'
                op_q_queue = amount

            assignments_json = json.dumps([{
                "employeeIds": [],
                "workcellId": info['workcell']
            }])

            op_mapping = {
                'step': step_id,
                'description': meta['desc'],
                'workcellGroup': meta['group'],
                'cycleTime': str(meta['cycle']),
                'setupTime': str(meta['setup']),
                'status': op_status,
                'goodParts': str(op_good),
                'badParts': str(op_bad),
                'lastOperation': 'true' if step_id == ops_list[-1] else 'false',
                'traceabilityLevel': -1,
                'remainingAmount': str(op_remaining),
                'quantityInQueue': str(op_q_queue),
                'articleAssemblyType': 'Manufactured',
                'assignments': assignments_json,
                'workcellId': info['workcell']
            }

            pipe.hset(op_key, mapping=op_mapping)

    # Workcells
    active_workcells = {md['workcell'] for md in master_data_pool if md['workcell']}

    for wc_id in active_workcells:
        wc_key = f"workcell:{wc_id}"
        machine_name = wc_id.replace("ARBU0", "ARBURG-")

        current_tool = next((t for t, info in unique_tools.items() if info['location'] == wc_id), "W-UNKNOWN")
        current_order = next((o for o, info in unique_orders.items() if info['workcell'] == wc_id), "PO-UNKNOWN")

        arburg_data = {
            f"{machine_name}:badParts": str(random.randint(0, 50)),
            f"{machine_name}:cycleCounter": str(random.randint(600000, 900000)),
            f"{machine_name}:cycleTime": str(random.uniform(19.0, 24.0)),
            f"{machine_name}:goodParts": str(random.randint(500, 2000)),
            f"{machine_name}:machineStatus": "1",
            f"{machine_name}:machine_programName": "8101000101-003",
            f"{machine_name}:tool": current_tool
        }

        mes_data = {
            "MES:workCellStatus": "Enabled",
            "MES:productionOrderQuantity": "700",
            "MES:error": "None",
            "MES:goodParts": str(random.randint(500, 2000))
        }

        final_mapping = {
            "workcell": wc_id,
            "source": f"Redis HGETALL {wc_key}",
            "timestamp": datetime.now().strftime('%Y-%m-%d'),
            "GENERAL:machineType": "arburg_os",
            "internal:prevOperation": current_order
        }

        for k, v in arburg_data.items(): final_mapping[k] = v
        for k, v in mes_data.items(): final_mapping[k] = v

        pipe.hset(wc_key, mapping=final_mapping)

    pipe.execute()
else:
    print("Error: Redis Connection failed!")