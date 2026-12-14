# shared_buffers
`shared_buffers` is PostgreSQL's own cache for data pages. Every table and index page that a session reads or modifies must first be loaded into `shared_buffers`. It is allocated once, as shared memory, when the instance starts. So changing this parameter **requires a restart** of PostgreSQL.

The default value is 128MB (16384 pages of 8kB), which is too small for any production system.

## How pg_gather evaluates it
pg_gather displays the value as a number of 8kB pages. Hover over the value to see it in a human-readable size.  
The report expects `shared_buffers` to be **approximately 25% of the available RAM** and flags a value that falls outside about 20% to 30%. The available RAM is taken from the memory value entered in the report. If shared_buffers is not the default, the report estimates the RAM as 4 times shared_buffers.  
Please enter the actual RAM of the host in the report to get a correct evaluation.

## Why not a much bigger or much smaller value?
PostgreSQL relies on **both** its `shared_buffers` and the operating system's page cache. A page that is not found in `shared_buffers` is often served from the OS page cache without any physical I/O.  
* **Too small**: Frequently used pages are evicted and read again. Sessions (backends) are forced to clean dirty pages themselves before they can reuse a buffer. This shows up as more I/O, `BufferIO` / `DataFileRead` wait events and poor response times.
* **Too big**: Less memory is left for the OS page cache, `work_mem`, `maintenance_work_mem` and connection memory. The same page may be cached twice (double buffering). The risk of memory pressure and out-of-memory (OOM) kills also goes up. Checkpoints have more dirty pages to flush.

25% is a safe starting point for a dedicated database server. Systems where the active data set fits in memory can benefit from going up to 40%, but only after verifying that sufficient memory is left for everything else.

## Signs of insufficient shared_buffers in the report
1. Low **Cache hit ratio** of the databases. On an OLTP system, a hit ratio below 99% needs attention.
2. In the **BGWriter & Checkpointer** section, a high percentage of buffers cleaned by backends instead of the bgwriter and checkpointer. The report raises a "High memory pressure" finding when backends clean more than 30% of the dirty buffers.
3. A high number of evictions per day in the I/O statistics (PostgreSQL 16 and above).
4. `BufferIO` and `DataFileRead` waits among the top wait events. Please refer [wait events](../waitevents.md).

## Use Hugepages
`shared_buffers` is one large shared memory area. With regular 4kB pages, the page tables needed to map it into every PostgreSQL process consume a lot of memory and CPU. This is a major cause of instability on servers with large `shared_buffers`.  
Always use [huge_pages](huge_pages.md) along with a large `shared_buffers`.

## Recommendation
Start with 25% of the RAM on a dedicated database server. For example, for a server with 64GB RAM:
```
ALTER SYSTEM SET shared_buffers = '16GB';
```
Then restart PostgreSQL, and configure huge pages so the whole `shared_buffers` fits in them.  
Do not size `shared_buffers` in isolation. `work_mem`, `max_connections` and `maintenance_work_mem` together decide how much memory is left. Please refer [work_mem](work_mem.md) and [max_connections](max_connections.md).

## Additional References
1. [PostgreSQL Documentation : shared_buffers](https://www.postgresql.org/docs/current/runtime-config-resource.html#GUC-SHARED-BUFFERS)
2. [Why Linux HugePages are Super Important for Database Servers: A Case with PostgreSQL](https://www.percona.com/blog/why-linux-hugepages-are-super-important-for-database-servers-a-case-with-postgresql/)
