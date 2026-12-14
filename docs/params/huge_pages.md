# huge_pages - Use Linux hugepages

### Warning: Critical Impact of Not Using Hugepages
Failure to implement Hugepages is a primary cause of stability and reliability issues in PostgreSQL database systems. Memory-related problems and out-of-memory (OOM) terminations are frequently reported in systems that do not utilize Hugepages. Additionally, connection issues and inconsistent execution times are also prevalent.
Without Hugepages, memory management and accounting become significantly more complex, leading to increased risk of system instability and performance degradation. The use of Hugepages is essential for optimal memory management and is a critical OS-level tuning requirement for handling database workloads. 
Failure to implement this feature may result in severe performance issues - occational drop in performance, stalls, connection failures and system instability.  

Detailed discussion of the importance of hugepages is beyond the scope of this summary info. Following blog post is highly recommend for further reading :
**[Why Linux HugePages are Super Important for Database Servers: A Case with PostgreSQL](https://www.percona.com/blog/why-linux-hugepages-are-super-important-for-database-servers-a-case-with-postgresql/)**

## Warning about Missleading Benchmarks
Synthentic benchmarks often consideres only speed, without considering other stability / reliablity aspect of the database system on the long run. Many of the synthetic benchmarks may not be able to demonstrate any considerable speed difference after enabling Hugepages.

# Suggessions
1. Disable THP (Trasperent huge pages), preferably on the bootloader level of Linux
2. Eanable regular HugePages (2MB Size) with sufficient number of huge pages. Please refer the above blog post for details of the calculations.
3. Change the parameter `huge_pages` to `on` at PostgreSQL Instance to make sure that PostgreSQL will allocate sufficient huge pages on startup. It is good to prevent PostgreSQL startup with wrong settings, rather than a startup with wrong settings and troubles later.

# Calculating the number of Hugepages required
Hugepages are reserved at the OS level with a fixed count (`vm.nr_hugepages`). That count must be large enough for the entire shared memory of PostgreSQL. Shared memory is mainly `shared_buffers`, plus internal structures whose size depends on other parameters like `max_connections`, `max_locks_per_transaction`, `max_wal_senders` and the extensions in `shared_preload_libraries`.  
If the count is too small, PostgreSQL either fails to start (`huge_pages = on`) or silently falls back to regular pages (`huge_pages = try`). If the count is too big, the excess memory is wasted because nothing else can use it.

First, find the Hugepage size on the system. It is usually 2MB:
```
$ grep ^Hugepagesize /proc/meminfo
Hugepagesize:       2048 kB
```

## Method 1 : Ask PostgreSQL (PostgreSQL 15 and above) - Recommended
PostgreSQL can calculate the exact number of Hugepages it needs from its configuration. This includes all the internal structures and the preloaded extensions.  
Run the following with the final configuration in place, while the **server is stopped**:
```
$ postgres -D $PGDATA -C shared_memory_size_in_huge_pages
3170
```
On a running server, the same value can be checked with:
```
SHOW shared_memory_size_in_huge_pages;
```
Note that the value shown on a running server is for the current settings. If any of the related parameters are changed, recalculate.

## Method 2 : Measure a running instance (all versions)
This is the traditional method, useful for PostgreSQL 14 and older.
1. Start PostgreSQL without Hugepages (`huge_pages = off` or `try`), with the final settings for `shared_buffers` and other parameters.
2. Find the PID of the postmaster. It is the first line of the `postmaster.pid` file:
   ```
   $ head -1 $PGDATA/postmaster.pid
   4170
   ```
3. Check the peak virtual memory used by the postmaster:
   ```
   $ grep ^VmPeak /proc/4170/status
   VmPeak:  6490428 kB
   ```
4. Divide it by the Hugepage size and round up:
   ```
   6490428 / 2048 = 3169.15  =>  3170 Hugepages
   ```
`VmPeak` covers the whole process memory, not just the shared memory, so it gives a slightly bigger number, which is on the safe side. For a more precise measure of only the shared memory segment, the `pmap` command can be used, as described in the [PostgreSQL documentation](https://www.postgresql.org/docs/current/kernel-resources.html#LINUX-HUGE-PAGES).

## Method 3 : Rule of thumb (not recommended)
"`shared_buffers` plus a few percent" is a common rough estimate. It breaks easily when parameters like `max_connections` or `max_locks_per_transaction` are increased, because they also add to the shared memory. Use it only for initial planning, and confirm with one of the above methods.

## Reserving the Hugepages
Reserve the calculated number of Hugepages:
```
$ sudo sysctl -w vm.nr_hugepages=3170
```
Make it persistent across reboots:
```
$ echo "vm.nr_hugepages = 3170" | sudo tee -a /etc/sysctl.conf
```
Verify that the OS could actually reserve the requested number:
```
$ grep ^HugePages_Total /proc/meminfo
HugePages_Total:    3170
```
Hugepages need contiguous free memory. On a running server with fragmented memory, the OS may reserve fewer pages than requested. Reserving them at boot time is the most reliable.

Then set `huge_pages = on` and restart PostgreSQL. On PostgreSQL 17 and above, confirm that the Hugepages are in use:
```
SHOW huge_pages_status;
```

## Recalculate whenever the settings change
The number of Hugepages needed changes whenever `shared_buffers` or other shared memory related parameters (`max_connections`, `max_locks_per_transaction`, `max_wal_senders`, `shared_preload_libraries` etc.) change. It can also change between major versions of PostgreSQL. Recalculate and adjust `vm.nr_hugepages` **before** restarting PostgreSQL with the new settings. See also [shared_buffers](shared_buffers.md).

## Reference
[Pre-Calculating HugePages for PostgreSQL](https://www.percona.com/blog/pre-calculating-hugepages-for-postgresql/) - This also covers calculating Hugepages before the instance exists, for example for Kubernetes deployments.
