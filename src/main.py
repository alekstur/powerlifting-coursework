import csv
import hashlib
import json
import os
from datetime import datetime
from pathlib import Path
import psycopg
from psycopg import sql
from psycopg.types.json import Jsonb

ROOT = Path(__file__).resolve().parents[1]


def copy_csv(connection, path, table, columns):
    names = sql.SQL(', ').join(sql.Identifier(name) for name in columns)
    options = sql.SQL(', FORCE_NOT_NULL *') if table == 'load_buffer' else sql.SQL('')
    query = sql.SQL('COPY {} ({}) FROM STDIN WITH (FORMAT CSV, HEADER MATCH{})').format(sql.Identifier(table), names, options)
    with path.open('rb') as file, connection.cursor() as cursor:
        with cursor.copy(query) as copy:
            while True:
                block = file.read(1024 * 1024)
                if not block:
                    break
                copy.write(block)


def load():
    directory = ROOT / 'reports/prepared'
    prepared = json.loads((directory / 'manifest.json').read_text(encoding='utf-8'))
    passport = json.loads((ROOT / 'reports/snapshot/manifest.json').read_text(encoding='utf-8'))
    source = Path('/data/source') / passport['file_name']
    assert prepared['source_sha256'] == passport['sha256']
    assert prepared['record_count'] == passport['record_count']
    files = [(source, passport['sha256'])]
    files += [(directory / (name + '.csv'), info['sha256']) for name, info in prepared['files'].items()]
    for path, checksum in files:
        with path.open('rb') as file:
            assert hashlib.file_digest(file, 'sha256').hexdigest() == checksum, f'Изменился {path.name}'
    archive, structure = (ROOT / 'sql/schema.sql').read_text(encoding='utf-8').split('-- load: core')
    structure, marts = structure.split('-- load: marts')
    with psycopg.connect(connect_timeout=15) as connection:
        connection.execute(archive)
        snapshot = connection.execute('SELECT snapshot_id FROM staging.snapshots WHERE sha256=%s', (passport['sha256'],)).fetchone()
        if snapshot is None:
            with source.open(encoding='utf-8', newline='') as file:
                fields = next(csv.reader(file))
            names = sql.SQL(', ').join(sql.Identifier(name) for name in fields)
            definitions = sql.SQL(', ').join(sql.SQL('{} text').format(sql.Identifier(name)) for name in fields)
            connection.execute(sql.SQL('CREATE TEMP TABLE load_buffer (source_row_number bigint GENERATED ALWAYS AS IDENTITY, {}) ON COMMIT DROP').format(definitions))
            copy_csv(connection, source, 'load_buffer', fields)
            count = connection.execute('SELECT count(*) FROM load_buffer').fetchone()[0]
            assert count == passport['record_count']
            snapshot = connection.execute('INSERT INTO staging.snapshots (sha256,file_name,size_bytes,record_count,manifest) VALUES (%s,%s,%s,%s,%s) RETURNING snapshot_id',
                (passport['sha256'], source.name, source.stat().st_size, count, Jsonb(passport))).fetchone()
            connection.execute(sql.SQL('INSERT INTO staging.raw_results (snapshot_id,source_row_number,{}) SELECT %s,source_row_number,{} FROM load_buffer').format(names, names), snapshot)
        assert connection.execute('SELECT count(*) FROM staging.raw_results WHERE snapshot_id=%s', snapshot).fetchone()[0] == passport['record_count']
        connection.execute(structure)
        connection.execute('SET LOCAL search_path TO core,public')
        for name, info in prepared['files'].items():
            connection.execute(sql.SQL('ALTER TABLE {} ALTER COLUMN snapshot_id SET DEFAULT {}').format(sql.Identifier(name), sql.Literal(snapshot[0])))
            copy_csv(connection, directory / (name + '.csv'), name, info['columns'])
            count = connection.execute(sql.SQL('SELECT count(*) FROM {}').format(sql.Identifier(name))).fetchone()[0]
            assert count == info['rows'], f'Неполная загрузка {name}'
            print(name, count)
        connection.execute(marts)
        assert connection.execute('SELECT count(*) FROM core.performances').fetchone()[0] == prepared['performance_count']
        assert connection.execute('SELECT sum(source_entry_count) FROM core.performances').fetchone()[0] == prepared['record_count']
        if connection.execute("SELECT 1 FROM pg_roles WHERE rolname='superset_reader'").fetchone():
            connection.execute('GRANT USAGE ON SCHEMA mart TO superset_reader')
            connection.execute('GRANT SELECT ON ALL TABLES IN SCHEMA mart TO superset_reader')
    print('Загрузка завершена.')


def research():
    output = ROOT / 'reports/research' / datetime.now().strftime('%Y%m%d-%H%M%S')
    output.mkdir(parents=True)
    text = (ROOT / 'sql/research.sql').read_text(encoding='utf-8')
    with psycopg.connect(connect_timeout=15) as connection:
        connection.execute('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ')
        for section in text.split('-- study: ')[1:]:
            name, query = section.split('\n', 1)
            cursor = connection.execute(query)
            with (output / (name + '.csv')).open('w', encoding='utf-8-sig', newline='') as file:
                writer = csv.writer(file)
                writer.writerow([column.name for column in cursor.description])
                writer.writerows(cursor)
            print(name)
    print(output)


# Подключение Superset
def setup_superset_database():
    with psycopg.connect(connect_timeout=15, autocommit=True) as conn:
        for role, key in [('superset_meta', 'SUPERSET_META_PASSWORD'), ('superset_reader', 'SUPERSET_READER_PASSWORD')]:
            password = os.environ.get(key)
            if not password:
                raise RuntimeError(f'Missing {key}')
            exists = conn.execute('select 1 from pg_roles where rolname=%s', (role,)).fetchone()
            command = 'ALTER ROLE' if exists else 'CREATE ROLE'
            conn.execute(sql.SQL(command + ' {} LOGIN PASSWORD {} NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION').format(
                sql.Identifier(role), sql.Literal(password)))
        if not conn.execute("select 1 from pg_database where datname='superset_meta'").fetchone():
            conn.execute('CREATE DATABASE superset_meta OWNER superset_meta')
        conn.execute('GRANT CONNECT ON DATABASE powerlifting TO superset_reader')
        conn.execute('GRANT USAGE ON SCHEMA mart TO superset_reader')
        conn.execute('GRANT SELECT ON ALL TABLES IN SCHEMA mart TO superset_reader')
        conn.execute('ALTER DEFAULT PRIVILEGES IN SCHEMA mart GRANT SELECT ON TABLES TO superset_reader')
        conn.execute("ALTER ROLE superset_reader SET default_transaction_read_only = on")
        conn.execute("ALTER ROLE superset_reader SET statement_timeout = '180s'")
    print('Подключение Superset настроено.')


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(description='Данные курсовой: загрузка, подготовка и исследования')
    parser.add_argument('command', choices=['load', 'research', 'superset-db'])
    command = parser.parse_args().command
    if command == 'load':
        load()
    elif command == 'research':
        research()
    else:
        setup_superset_database()
