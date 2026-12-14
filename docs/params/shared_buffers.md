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

### Adjust the OS Hugepages whenever shared_buffers is changed
Hugepages are reserved at the OS level (`vm.nr_hugepages`) with a fixed count. They are not resized automatically when `shared_buffers` changes. So, **every time `shared_buffers` is increased, the number of Hugepages at the OS level must also be increased** to accommodate the new size. Otherwise:
* With `huge_pages = on`, **PostgreSQL will fail to start** after the restart, with an error like:
  ```
  FATAL:  could not map anonymous shared memory: Cannot allocate memory
  HINT:  This error usually means that PostgreSQL's request for a shared memory segment exceeded available memory, swap space, or huge pages.
  ```
* With `huge_pages = try` (the default), PostgreSQL **silently falls back to regular 4kB pages**. The database starts and runs, but without any of the benefits of Hugepages. Worse, the Hugepages reserved earlier stay unused, and that memory is not available to anyone else. This often goes unnoticed until memory-related trouble starts.

This is why we recommend `huge_pages = on`: a failed startup is easy to notice and fix, while a silent fallback is not.

The reverse also matters: when `shared_buffers` is reduced, reduce the Hugepages as well. Otherwise the excess reserved memory is wasted.

### Steps to change shared_buffers safely
1. Find the number of Hugepages needed for the new `shared_buffers` (PostgreSQL 15 and above). Run this with the new value in the configuration, while the server is **stopped**:
   ```
   postgres -D $PGDATA -C shared_memory_size_in_huge_pages
   ```
   On older versions, calculate it manually: total shared memory (slightly more than `shared_buffers`) divided by the Hugepage size (`Hugepagesize` in `/proc/meminfo`, usually 2MB). Keep a small margin.
2. Update the Hugepage count at the OS level and make it persistent, for example in `/etc/sysctl.conf` or a file under `/etc/sysctl.d/`:
   ```
   vm.nr_hugepages = 8500
   ```
   and apply it with `sysctl -p`. Hugepages need contiguous free memory, so allocating them on a running server with fragmented memory may succeed only partially. Allocating them at boot time is most reliable.
3. Verify that the OS actually reserved the requested pages:
   ```
   grep -i huge /proc/meminfo
   ```
   `HugePages_Total` should match the requested value.
4. Restart PostgreSQL and verify that Hugepages are in use. On PostgreSQL 17 and above:
   ```
   SHOW huge_pages_status;
   ```
   It should show `on`. On older versions, check that `HugePages_Free` in `/proc/meminfo` dropped after the startup (`HugePages_Rsvd` also counts pages reserved but not yet touched).

## Recommendation
Start with 25% of the RAM on a dedicated database server. For example, for a server with 64GB RAM:
```
ALTER SYSTEM SET shared_buffers = '16GB';
```
Before restarting PostgreSQL, adjust the OS Hugepages to fit the new `shared_buffers`, as explained above.  
Do not size `shared_buffers` in isolation. `work_mem`, `max_connections` and `maintenance_work_mem` together decide how much memory is left. Please refer [work_mem](work_mem.md) and [max_connections](max_connections.md).

## Additional References
1. [PostgreSQL Documentation : shared_buffers](https://www.postgresql.org/docs/current/runtime-config-resource.html#GUC-SHARED-BUFFERS)
2. [Why Linux HugePages are Super Important for Database Servers: A Case with PostgreSQL](https://www.percona.com/blog/why-linux-hugepages-are-super-important-for-database-servers-a-case-with-postgresql/)
