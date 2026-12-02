# Invalid Indexes

An invalid index is an index whose `pg_index.indisvalid` flag is `false`. The planner will never use it for a query. But depending on the state of the index, PostgreSQL may still update it on every `INSERT`/`UPDATE` and may still enforce its uniqueness.

An invalid index is **not** a corrupted index. Corruption (for example, from storage or hardware faults, or a glibc collation change) does not change `indisvalid`. A corrupted index still shows as valid. Use the `amcheck` extension to detect corruption. An invalid index is a left-over from a DDL operation that did not complete.

## Query to find invalid index details from pg_gather data

Following SQL statement can be used against the database where the pg_gather data is imported. The `Probable cause` column is based on the index name, schema and type, as explained above.

```sql
SELECT ns.nsname AS "Schema", ci.relname AS "Index", ct.relname AS "Table",
       pg_size_pretty(i.size) AS "Size", i.indisunique AS "UK?",
       CASE
         WHEN ci.relkind = 'I' THEN 'Partitioned index: '
              || (SELECT count(*) FROM pg_get_inherits pi WHERE pi.inhparent = i.indexrelid) || ' of '
              || (SELECT count(*) FROM pg_get_inherits pt WHERE pt.inhparent = i.indrelid) || ' partitions attached'
         WHEN ns.nsname = 'pg_toast' THEN 'TOAST index leftover of failed REINDEX CONCURRENTLY'
         WHEN ci.relname ~ '_ccnew[0-9]*$' THEN 'Failed REINDEX CONCURRENTLY (new copy)'
         WHEN ci.relname ~ '_ccold[0-9]*$' THEN 'Failed REINDEX CONCURRENTLY (old copy)'
         ELSE 'Failed CREATE INDEX CONCURRENTLY or DROP INDEX CONCURRENTLY'
       END AS "Probable cause"
FROM pg_get_index i
JOIN pg_get_class ci ON i.indexrelid = ci.reloid
JOIN pg_get_class ct ON i.indrelid = ct.reloid
LEFT JOIN pg_get_ns ns ON ci.relnamespace = ns.nsoid
WHERE NOT i.indisvalid
ORDER BY i.size DESC;
```

For a partitioned index, "attached" counts all attached partition indexes, including any that are invalid themselves.

## Query to find invalid indexes in the current database

Run this on the source database. It shows all three state flags and the index definition, which is useful for recreating the index.

```sql
SELECT n.nspname AS schema, ind.relname AS index, tab.relname AS table,
       ind.relkind, i.indisunique, i.indisvalid, i.indisready, i.indislive,
       pg_size_pretty(pg_relation_size(i.indexrelid)) AS size,
       pg_get_indexdef(i.indexrelid) AS definition
FROM pg_index i
JOIN pg_class ind ON i.indexrelid = ind.oid
JOIN pg_class tab ON i.indrelid = tab.oid
JOIN pg_namespace n ON ind.relnamespace = n.oid
WHERE NOT (i.indisvalid AND i.indisready AND i.indislive);
```

Run it in every database of the instance. Invalid indexes are per database.


## Why invalid indexes matter

* **No benefit to queries.** The planner ignores the index, so queries that were expected to use it fall back to other plans (often a sequential scan).
* **Cost on every write.** If the index is also `indisready = true`, every `INSERT` and every non-HOT `UPDATE` still writes to it. This adds IO and WAL, and gives autovacuum more work, for no benefit.
* **Unique indexes still enforce uniqueness.** An invalid unique index that is `indisready = true` still raises `duplicate key value violates unique constraint` errors. Applications can get errors from an index that "does not work".
* **Missing from backups and upgrades.** `pg_dump` skips invalid indexes (except partitioned indexes). A logical backup, a dump/restore migration, or `pg_upgrade` will silently leave out the index.
* **Skipped by maintenance.** `REINDEX TABLE CONCURRENTLY`, `REINDEX SCHEMA CONCURRENTLY` and `REINDEX DATABASE CONCURRENTLY` skip invalid indexes with a warning (`cannot reindex invalid index "..." concurrently, skipping` in PG 16 and older, `skipping reindex of invalid index "..."` in newer versions).
* **Wasted space.** A partly built index can still be large on disk.

## The index state flags

Three flags in `pg_index` describe the state of an index:

| Flag | Meaning when `true` |
|---|---|
| `indisvalid` | The index is complete. The planner can use it for queries. |
| `indisready` | The index is ready for inserts. Writes to the table also update this index. |
| `indislive`  | The index is not being dropped. It is `false` only during the last stage of `DROP INDEX CONCURRENTLY`. |

A healthy index has all three set to `true`. The combination tells you how far the failed operation got:

| `indisvalid` | `indisready` | `indislive` | Meaning |
|---|---|---|---|
| f | f | t | Catalog entry exists but the build did not finish. Not maintained by writes. Overhead is the catalog entry and any disk space. |
| f | t | t | Index is built and maintained on every write, but was never validated (or was being dropped). Has write overhead and enforces uniqueness. |
| f | f | f | Interrupted `DROP INDEX CONCURRENTLY` in its last stage. |

**Note:** pg_gather collects only `indisvalid`. To see `indisready` and `indislive`, run the [live database query](#query-to-find-invalid-indexes-in-the-current-database) on the source database.

## Scenarios that leave an invalid index

A plain `CREATE INDEX`, `REINDEX` or `DROP INDEX` runs inside one transaction. If it fails, everything rolls back and nothing is left behind. Invalid indexes come from the **concurrent** variants, which run in several transactions, and from **partitioned** indexes.

### 1. `CREATE INDEX CONCURRENTLY` failed or was cancelled

`CREATE INDEX CONCURRENTLY` (CIC) works in three phases. Each phase commits separately:

1. Insert the catalog entry (`indisvalid = false`, `indisready = false`) and commit.
2. Wait for existing transactions, build the index, then set `indisready = true` and commit.
3. Wait again, validate the index (add rows that were missed during the build), wait for old snapshots, then set `indisvalid = true`.

If anything stops the command after phase 1, the index stays in the catalog as invalid. Common causes:

* **Duplicate values** while building a `UNIQUE` index: `ERROR: could not create unique index "..." DETAIL: Key (...)=(...) is duplicated.`
* **Cancel or timeout:** `statement_timeout`, `lock_timeout`, `pg_cancel_backend()`, Ctrl+C in psql, a client disconnect.
* **Session killed:** `pg_terminate_backend()`, server crash or restart, failover.
* **Errors while building:** deadlock, out of disk space, `maintenance_work_mem`/memory errors, an expression or function in the index that raises an error for some row.
* **Long-running transactions:** CIC waits in phase 2 and phase 3 for older transactions to finish. If a long transaction (or an `idle in transaction` session) holds an old snapshot, CIC waits a long time and is often cancelled by a timeout or by the operator. A cancel in the last wait leaves an index that is `indisready = true`: maintained on every write, enforcing uniqueness, but never used.

**How to identify:** The index has a normal name (the name given in the `CREATE INDEX` command), it is on a regular table, and `indisvalid = false`. Check the PostgreSQL log at the time of creation for the error. A size of `0 bytes` (or very small) means it failed early in phase 2. A size close to a normal index means it failed late.

**Corrective action:**

1. Find and fix the reason for the failure. For duplicate values in a unique index, find them first:
   ```sql
   SELECT col1, col2, count(*) FROM tab GROUP BY col1, col2 HAVING count(*) > 1;
   ```
   For waits, find and end long-running or `idle in transaction` sessions (see [XID horizon](xidhorizon.md)).
2. Drop the invalid index and create it again:
   ```sql
   DROP INDEX CONCURRENTLY schema.index_name;
   CREATE INDEX CONCURRENTLY index_name ON schema.table (...);
   ```
   Or rebuild it in place (PostgreSQL 12 and later):
   ```sql
   REINDEX INDEX CONCURRENTLY schema.index_name;
   ```
3. If the index is not needed anymore, just drop it with `DROP INDEX CONCURRENTLY`.

Do not leave an invalid index in place hoping it will "become valid". It never will, by itself.

### 2. `REINDEX CONCURRENTLY` failed or was cancelled

`REINDEX ... CONCURRENTLY` (PostgreSQL 12 and later) builds a new copy of each index next to the old one, swaps them, and then drops the old copy. The new copy gets the suffix `_ccnew`, and after the swap the old copy gets the suffix `_ccold`. If the same name is already taken, a number is added (`_ccnew1`, `_ccold2`, ...). The same causes as in scenario 1 can stop it.

**How to identify:** The invalid index name ends with `_ccnew`, `_ccnewN`, `_ccold` or `_ccoldN`.

* `..._ccnew` : the command failed **before** the swap. The original index is still valid and still in use. The `_ccnew` index is the half-built copy.
* `..._ccold` : the command failed **after** the swap. The index with the original name is the new, valid copy. The `_ccold` index is the old copy that was not dropped.

**Corrective action:**

```sql
DROP INDEX CONCURRENTLY schema.index_name_ccnew;  -- or ..._ccold
```

Then, for a `_ccnew` leftover, run `REINDEX INDEX CONCURRENTLY` again on the original index after fixing the cause of the failure. A `_ccold` leftover needs no more work after the drop.

### 3. `REINDEX CONCURRENTLY` left an invalid index on a TOAST table

This is a special case of scenario 2. The `_ccnew`/`_ccold` copy belongs to the TOAST table of a user table, and lives in the `pg_toast` schema.

**How to identify:** The schema of the invalid index is `pg_toast`. The index name looks like `pg_toast_<oid>_index_ccnew`.

PostgreSQL does not allow rebuilding an invalid TOAST index: `ERROR: cannot reindex invalid index on TOAST table`. This is because a rebuilt copy could not be dropped anymore.

**Corrective action:** Drop it (as superuser or the table owner):

```sql
DROP INDEX CONCURRENTLY pg_toast.pg_toast_12345_index_ccnew;
```

### 4. `DROP INDEX CONCURRENTLY` failed or was cancelled

`DROP INDEX CONCURRENTLY` also works in phases. It first marks the index invalid (`indisvalid = false`) and commits. Then it marks it not ready and not live (`indisready = false`, `indislive = false`) and commits. Finally it removes the index. If it is cancelled or the session is killed between these steps, the index stays in the catalog as invalid.

**How to identify:** Same as scenario 1 (normal index name, regular table). The difference is in the history: a `DROP INDEX CONCURRENTLY` was run on it (check the log). `indislive = false` confirms it was in the last stage of a drop. An index that was valid and in use earlier and became invalid later is almost always from this scenario.

**Corrective action:** Run the drop again:

```sql
DROP INDEX CONCURRENTLY schema.index_name;
```

### 5. Index on a partitioned table is not attached to all partitions

An index on a partitioned table (`relkind = 'I'`) has no storage itself. It is valid only when **every** partition has a matching valid index attached to it. It is invalid when:

* It was created with `CREATE INDEX ... ON ONLY parent_table (...)`, and not all partition indexes have been attached yet. This is the normal method to build a partitioned index without long locks: create the parent index `ON ONLY`, build the partition indexes with `CREATE INDEX CONCURRENTLY`, and attach them one by one. If the process is not finished, the parent index stays invalid.
* One of the attached partition indexes is itself invalid (for example, a failed CIC on that partition, scenario 1). With multiple levels of partitioning, an invalid index at any lower level makes the parents invalid too.
* `pg_dump` output was restored only partly. `pg_dump` creates partitioned indexes with `ON ONLY` and attaches the partition indexes later. If the restore stops in the middle, the parent index stays invalid.

A plain `CREATE INDEX` on a partitioned table (without `ON ONLY`) creates and attaches the indexes on all partitions, so the parent is valid. `CREATE INDEX CONCURRENTLY` is not supported on partitioned tables.

**How to identify:** The invalid index is on a partitioned table, the `Probable cause` column of the pg_gather query below shows `Partitioned index`. The size is always `0 bytes`. Compare the number of attached partition indexes with the number of partitions.

On the live database, list the partitions that have no index attached:

```sql
SELECT p.inhrelid::regclass AS partition_without_index
FROM pg_inherits p
WHERE p.inhparent = 'schema.parent_table'::regclass
  AND NOT EXISTS (SELECT 1 FROM pg_inherits ii
                  JOIN pg_index i ON i.indexrelid = ii.inhrelid
                  WHERE ii.inhparent = 'schema.parent_index'::regclass
                    AND i.indrelid = p.inhrelid);
```

**Corrective action:** For each partition that is missing the index, create it and attach it. The parent becomes valid automatically when the last partition index is attached:

```sql
CREATE INDEX CONCURRENTLY partition1_col_idx ON schema.partition1 (col);
ALTER INDEX schema.parent_index ATTACH PARTITION schema.partition1_col_idx;
```

If an attached partition index is itself invalid, fix it first as in scenario 1 (`REINDEX INDEX CONCURRENTLY` on the partition index), and then check the parent again.

`REINDEX` does not fix the parent index, it has no storage. If the partitioned index is not needed, drop it with plain `DROP INDEX` (this takes an `ACCESS EXCLUSIVE` lock on the table and all partitions). `DROP INDEX CONCURRENTLY` is not supported for partitioned indexes.

## Summary

| Scenario | How to recognise | Corrective action |
|---|---|---|
| Failed `CREATE INDEX CONCURRENTLY` | Normal name, regular table | Fix the cause, then `DROP INDEX CONCURRENTLY` + `CREATE INDEX CONCURRENTLY`, or `REINDEX INDEX CONCURRENTLY` |
| Failed `REINDEX CONCURRENTLY` | Name ends with `_ccnew` / `_ccold` | `DROP INDEX CONCURRENTLY` the leftover. Re-run the reindex for `_ccnew` |
| Failed `REINDEX CONCURRENTLY` on TOAST | Schema `pg_toast`, `_ccnew` / `_ccold` name | `DROP INDEX CONCURRENTLY` (cannot be reindexed) |
| Interrupted `DROP INDEX CONCURRENTLY` | Normal name, was valid earlier, `indislive = false` | Run `DROP INDEX CONCURRENTLY` again |
| Partitioned index not complete | Partitioned table, size 0, not all partitions attached | Create the missing partition indexes and `ALTER INDEX ... ATTACH PARTITION` |

## General advice

* Always check the result of every `CREATE INDEX CONCURRENTLY`, `REINDEX CONCURRENTLY` and `DROP INDEX CONCURRENTLY` in scripts and migration tools. A failed concurrent command leaves an object behind, unlike a normal DDL failure.
* Do not run concurrent index commands with a short `statement_timeout`. Set `SET statement_timeout = 0;` in the session before running them.
* Check for long-running and `idle in transaction` sessions before starting a concurrent index build.
* Concurrent index commands cannot run inside a transaction block (`BEGIN ... COMMIT`).
* Before a logical backup, a dump/restore migration or a major version upgrade, fix or drop the invalid indexes, so that you know what the target will contain.
* An invalid index on a primary is also invalid on all physical standbys. Fix it on the primary.

