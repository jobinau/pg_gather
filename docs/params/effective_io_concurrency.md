# effective_io_concurrency - Number of concurrent I/O requests a session can issue
This parameter tells PostgreSQL how many I/O requests a single session can keep "in flight" at the same time, expecting the storage to serve them in parallel.  
Instead of reading one data block, waiting for it, and then asking for the next one, PostgreSQL can tell the storage in advance which blocks it is going to need (prefetching). The storage can then fetch them concurrently, and the session finds them ready when it needs them.

Modern storage (SSD/NVMe, SAN, Cloud block storage) is designed to serve many requests in parallel. A single request at a time leaves most of that capacity unused.

## Where it is used

| PostgreSQL Version | Operations using `effective_io_concurrency` |
|---|---|
| 10 to 12 | Bitmap Heap Scans. Value was interpreted as "number of disks (spindles)" and converted internally using a formula |
| 13 to 16 | Bitmap Heap Scans. Value is the number of blocks to prefetch, directly. (`maintenance_io_concurrency` is introduced for maintenance operations) |
| 17 | Bitmap Heap Scans, plus sequential scans which use the new "read stream" mechanism. Also see `io_combine_limit` |
| 18 and above | Bitmap Heap Scans and sequential scans, using the new asynchronous I/O subsystem (`io_method`) |

## Default value
* Up to PostgreSQL 17 : `1`. That is suitable only for a single magnetic disk.
* PostgreSQL 18 : `16`. Still conservative for most of the modern storage.

Allowed values are 0 to 1000. A value of `0` disables prefetching.  
Up to PostgreSQL 17, prefetching depends on the `posix_fadvise()` system call. On platforms which lack it (like macOS and Windows), only `0` is allowed.

# Implications on Database performance
* Queries doing Bitmap Heap Scans (common when multiple indexes are combined, or when an index scan retrieves a large number of rows) are affected the most. With a low value, these scans wait for one block after another. The time is spent on I/O latency rather than on actual work.
* The impact is bigger when the storage latency is high, like SAN and Cloud block storage. The higher the latency, the more requests needs to be in flight to keep the storage busy.
* The data which is already in `shared_buffers` or OS page cache is not affected. So the benefit is visible only for the workloads which reads from the storage.
* Very high values are generally harmless for a single session. But on storage with a fixed IOPS limit (Cloud block storage), a single query can consume the entire IOPS budget and slow down other sessions.

# Suggessions
The pg_gather report suggests a value based on the "Storage" type selected in the report.

| Storage type | Suggested value | Notes |
|---|---|---|
| Local SSD / NVMe | 200 or above | Including cloud instance local NVMe (AWS instance store, Azure Lsv3, GCP Local SSD) |
| SAN with many disks and caches | 300 | High latency and high parallelism |
| Cloud block storage (AWS EBS gp3, Azure Premium SSD, GCP Persistent Disk) | 200 | Network latency is high, but throughput is capped by provisioned IOPS. See below |
| High IOPS Cloud block storage (AWS io2 Block Express, Azure Ultra Disk, GCP Hyperdisk Extreme) | 200 to 300 | |
| Magnetic disk / RAID | Number of disks (spindles) in the RAID. For example 2 to 4 | A single disk cannot serve requests in parallel |

## Cloud block storage
Cloud block storage behaves similar to SAN, because it is network attached. Each read takes around 0.5ms to 2ms, compared to around 0.1ms for a local NVMe. So prefetching is very beneficial.  
However, unlike a SAN, the throughput is capped by the provisioned IOPS and bandwidth. Some volume types (like AWS gp2) also have burst credits, which can be exhausted.  
A rough estimate of the useful number of concurrent requests for the entire server is :
```
provisioned IOPS x average read latency (in seconds)
for example: 16000 IOPS x 0.001s = 16 concurrent requests
```
Going beyond this won't bring further gains. So a value around 200 is a good starting point, slightly more conservative than SAN.

## Setting at the tablespace level
If tablespaces are on different types of storage, the value can be set for each tablespace
```
ALTER TABLESPACE fast_ssd SET (effective_io_concurrency = 200);
ALTER TABLESPACE archive_hdd SET (effective_io_concurrency = 2);
```
The value can also be changed for a session or transaction using `SET effective_io_concurrency = ...`

## Related parameters
Maintenance operations (VACUUM, CREATE INDEX, ANALYZE) don't use `effective_io_concurrency`.
* `maintenance_io_concurrency` : Same purpose, but for maintenance operations like VACUUM, CREATE INDEX and ANALYZE. Default is 10 up to PostgreSQL 17, and 16 on PostgreSQL 18. On Cloud block storage, keep it lower than `effective_io_concurrency` because the maintenance work also consumes the IOPS budget.
* `io_method` (PostgreSQL 18 and above) : The method used for asynchronous I/O. `worker` (default), `io_uring` (Linux only) or `sync`.
* `io_combine_limit` (PostgreSQL 17 and above) : Maximum size of a single combined read request.
* `random_page_cost` : Tells the planner the cost of random access. Should be tuned along with this parameter for the same storage type. See [random_page_cost](random_page_cost.md)

# How to check the storage latency
With [track_io_timing](track_io_timing.md) enabled, PostgreSQL 16 and above can tell the average read latency from `pg_stat_io`
```
SELECT backend_type, object, context, reads, read_time,
  round((read_time / NULLIF(reads,0))::numeric, 3) AS avg_read_ms
FROM pg_stat_io WHERE reads > 0 ORDER BY reads DESC;
```
Average latency below 0.2ms generally indicates a local SSD/NVMe. Values around 0.5ms to 2ms are typical for SAN and Cloud block storage. Higher values indicate magnetic disks or an overloaded storage.

# How to test
Prefetching makes a difference only when the data is not in memory. So the tests need to be performed with a cold cache (restart PostgreSQL and drop the OS cache, on a test system), and the same query should be compared with different values
```
--Prepare a table with randomly distributed data
CREATE TABLE t AS SELECT g AS id, (random()*100000)::int AS a, repeat('x',200) AS filler FROM generate_series(1,10000000) g;
CREATE INDEX ON t(a); VACUUM ANALYZE t;

--After restart and dropping the OS cache
SET effective_io_concurrency = 1;
EXPLAIN (ANALYZE, BUFFERS) SELECT count(filler) FROM t WHERE a BETWEEN 1000 AND 3000;

--Repeat after restart and dropping the OS cache
SET effective_io_concurrency = 200;
EXPLAIN (ANALYZE, BUFFERS) SELECT count(filler) FROM t WHERE a BETWEEN 1000 AND 3000;
```
Make sure that the plan has a "Bitmap Heap Scan" node and compare the execution time.

## Additional References
1. [PostgreSQL Documentation : effective_io_concurrency](https://www.postgresql.org/docs/current/runtime-config-resource.html#GUC-EFFECTIVE-IO-CONCURRENCY)
2. [PostgreSQL Documentation : Asynchronous I/O (io_method)](https://www.postgresql.org/docs/current/runtime-config-resource.html#GUC-IO-METHOD)
