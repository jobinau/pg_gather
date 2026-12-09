\set QUIET 1
\echo <!DOCTYPE html>
\echo <html><meta charset="utf-8" />
\echo <style>
\echo #finditem,#paramtune,table {box-shadow: 0px 20px 30px -10px grey; margin: 2em; caption {font:large bold; text-align:left; white-space: nowrap; span {font: italic bold 1.7em Georgia, serif}}}
\echo table, th, td { border: 1px solid #6FAEBF; border-spacing: 0; padding: 4px;position: relative; } 
\echo th {background-color: #d2f5ff;cursor: pointer; position:sticky; top:1em; border-color: #4F8E9F;z-index: 1}
\echo tr:nth-child(even) {background-color: #eef8ff} 
\echo c { display: block }
\echo c:hover,li:hover { background-color: #DFD; text-shadow: #800 0.5px 0 0.5px; }
\echo a:hover,tr:hover { background-color: #EBFFDA}
\echo ol { width: fit-content;}
\echo .warn { font-weight:bold; background-color: #FBA }
\echo .high { border: 5px solid red;font-weight:bold}
\echo .lime { font-weight:bold;background-color: #FFD}
\echo .lineblk {float: left; margin:2em }
\echo .thidden tr { td:nth-child(2),th:nth-child(2) {display: none} td:first-child {color:blue}}
\echo .bar {display:inline-block; border: 7px outset brown; border-width:7px 0; margin:0 5px;box-shadow: 2px 2px grey;}  /* bar for graph */
\echo #bottommenu { position: fixed; right: 0px; bottom: 0px; padding: 5px; border : 2px solid #AFAFFF; border-radius: 5px; z-index: 3}
\echo #cur { font: 5em arial; position: absolute; color:brown; animation: vanish 2s ease forwards; z-index: 3 }  /*sort indicator*/
\echo #dtls,#finditem,#paramtune,#menu { font-weight:initial;line-height:1.5em;position:absolute;background-color:#FAFFEA;border: 2px solid blue; border-radius: 5px; padding: 1em;box-shadow: 0px 20px 30px -10px grey; z-index: 2}
\echo #dtls { left:100%; top: 4%; width: max-content; max-width: 60vw; color: black; z-index: 4}
\echo #IndInfo tr.partidx td:first-child { font-style: italic }
\echo #IndInfo td[data-part]::after { content: attr(data-tog) "[" attr(data-part) "]"; display: block; font-size: 0.85em; color: #555; font-weight: normal }  /* Marker is CSS generated : stays out of innerText, so sorting, copy and pop-ups are not affected. Own line : does not widen the column */
\echo #IndInfo tr.idxparent td:first-child { cursor: pointer }  /* Partitioned index with partition indexes grouped under it : click to expand/collapse */
\echo #IndInfo tr.idxchild td:not(.warn):not(.lime) { background-color: #f4f4f4 }  /* Partition index rows; keep the warn/lime highlights visible */
\echo @keyframes vanish { from { opacity: 1;} to {opacity: 0;} }
\echo summary {  padding: 1rem; font: bold 1.2em arial;  cursor: pointer } 
\echo footer { text-align: center; padding: 3px; background-color:#d2f2ff}
\echo .bar-chart { display: flex; justify-content: space-between; align-items: flex-end; height: 300px; padding-bottom: 5px; gap: 10px; }
\echo .bar-group { display: flex; flex-direction: column; align-items: center; justify-content: flex-end; height: 100%; flex: 1; position: relative;}
\echo .vbar { width: 80%; max-width: 100px; background-color: #3b82f6; border-radius: 4px 4px 0 0; position: relative;}
\echo .vbar span { display: block;  position: absolute; top: -20px; left: 50%; transform: translateX(-50%);}
\echo </style>
\H
\pset footer off 
SET max_parallel_workers_per_gather = 0;
SELECT sum(read_bytes) IS NOT NULL AS pg18 FROM pg_get_io \gset
SELECT min(min) AS reset_ts FROM 
(SELECT min(stats_reset) FROM pg_get_io
UNION
SELECT stats_reset FROM pg_stat_archiver
UNION
SELECT stats_reset FROM pg_get_wal
UNION
SELECT stats_reset FROM pg_get_bgwriter) a \gset
SELECT NOT EXISTS (SELECT 1 FROM public.pg_tab_bloat) AS should_insert \gset
\if :should_insert
WITH const AS (
  SELECT (SELECT setting::numeric FROM public.pg_get_confs WHERE name = 'block_size') AS bs
)
INSERT INTO public.pg_tab_bloat (table_oid, est_pages)
SELECT relid,
       (ceil(reltuples / (size_per_block/tpl_size)) + toastpages)::bigint AS est_pages
FROM (
  SELECT
    relid, reltuples, toastpages, bs,
    bs - 24 AS size_per_block,
    (4 + tpl_hdr_size + tpl_data_size + 16
      - CASE WHEN tpl_hdr_size % 8 = 0 THEN 8 ELSE tpl_hdr_size % 8 END
      - CASE WHEN ceil(tpl_data_size)::int % 8 = 0 THEN 8 ELSE ceil(tpl_data_size)::int % 8 END
    ) AS tpl_size
  FROM (
    SELECT
      b.relid,
      r.n_live_tup AS reltuples,
      coalesce(tr.blks, 0) AS toastpages,
      const.bs,
      23 + CASE WHEN b.any_null THEN (7 + b.attcount) / 8 ELSE 0 END AS tpl_hdr_size,
      b.tpl_data_size
    FROM pg_get_relstats b
    JOIN public.pg_get_class c   ON c.reloid = b.relid
    JOIN public.pg_get_rel r     ON r.relid = c.reloid AND r.n_live_tup > 0
    LEFT JOIN public.pg_get_toast t ON t.relid = c.reloid
    LEFT JOIN public.pg_get_rel tr  ON tr.relid = t.toastid
    CROSS JOIN const
    WHERE c.relkind IN ('r', 'm')
      AND r.blks >= 0
  ) s
) s2;
\endif

\echo <h1>
\echo   <svg width="10em" viewBox="0 0 140 80">
\echo     <path fill="none" stroke="#000000" stroke-linecap="round" stroke-width="2"  d="m 21.2,46.7 c 1,2 0.67,4 -0.3,5.1 c -1.1,1 -2,1.5 -4,1 c -10,-3 -4,-25 -4 -25 c 0.6,-10 8,-9 8 -9 s 7,-4.5 11,0.2 c 1.2,1.4 1.7,3.3 1.7,5.17 c -0.1,3 3,7 -2,10 c-2,2 -1,5 -8,5.5 m -2 -12 c 0,0 -1,1 -0.2,0.2 m -4 12 c 0,0 0,10 -12,11"/>
\echo     <text x="30" y="50" style="font:25px arial">gGather</text>
\echo     <text x="60" y="62" style="fill:red; font:15px arial">Report</text>
\echo    </svg>
\echo    <b id="busy" class="warn"> Loading... </b>
\echo </h1>
\pset tableattr 'id="tblgather" class="lineblk"'
SELECT (SELECT count(*) > 1 FROM pg_srvr WHERE connstr ilike 'You%') AS conlines \gset
\if :conlines
  \echo "There is serious problem with the data. Please make sure that all tables are dropped and recreated as part of importing data (gather_schema.sql) and there was no error"
  "SOMETHING WENT WRONG WHILE IMPORTING THE DATA. PLEASE MAKE SURE THAT ALL TABLES ARE DROPPED AND RECREATED AS PART OF IMPORTING";
  \q
\endif
\set tzone `echo "$PG_GATHER_TIMEZONE"`
SELECT * FROM 
(WITH conf AS (SELECT CASE WHEN :'tzone' = '' THEN (SELECT setting FROM pg_get_confs WHERE name='log_timezone') ELSE :'tzone' END AS setting),
 tz AS ( SELECT set_config('timezone',COALESCE(name,'UTC'),false) AS val FROM conf LEFT JOIN pg_timezone_names  ON pg_timezone_names.name = conf.setting),
 connstrs AS ( SELECT ROW_NUMBER() OVER () AS row_num, COUNT(*) OVER () AS total_rows, REPLACE(connstr, '|', ': ') AS connstr  FROM pg_srvr)
SELECT  UNNEST(ARRAY ['Collected At','Collected By','Server build', 'Last Startup','In recovery?','Client','Server','Last Reload','Latest xid','Oldest xid ref','Current LSN','Time Line','WAL file','System','PG Bin Dir.']) AS pg_gather,
        UNNEST(ARRAY [CONCAT(collect_ts::text,' (',TZ.val,')'),usr,ver, pg_start_ts::text ||' ('|| collect_ts-pg_start_ts || ')',recovery::text,client::text,server::text,reload_ts::text || ' ('|| collect_ts-reload_ts || ')',
        pg_snapshot_xmax(snapshot)::text,pg_snapshot_xmin(snapshot)::text,current_wal::text,timeline::text || ' (Hex:' ||  upper(to_hex(timeline)) || ')',  lpad(upper(to_hex(timeline)),8,'0')||substring(pg_walfile_name(current_wal) from 9 for 16),
        'ID: ' || systemid || ' Since: ' || to_timestamp ( systemid >> 32 ) || ' ('|| collect_ts-to_timestamp ( systemid >> 32 ) || ')',bindir]) AS "Report"
FROM pg_gather LEFT JOIN tz ON TRUE 
UNION ALL
(SELECT 'Client conn.' as col1 , STRING_AGG(connstr, ', ') AS col2
FROM (
  SELECT connstr, NTILE((total_rows/6)::int) OVER (ORDER BY row_num) AS group_number
  FROM connstrs
  WHERE  row_num < total_rows AND total_rows > 3
) AS grouped_data GROUP BY group_number ORDER BY group_number)
UNION ALL
SELECT 'Client conn.' as col1 , connstr AS col2 FROM connstrs WHERE row_num < total_rows AND total_rows <= 3
UNION ALL
SELECT 'Client build' as col1, connstr AS col2 FROM connstrs WHERE row_num = total_rows AND total_rows > 2
) a WHERE "Report" IS NOT NULL ORDER BY 1;
\pset tableattr 'id="dbs" class="thidden"'
\C ''
WITH cts AS (SELECT COALESCE(collect_ts,(SELECT max(state_change) FROM pg_get_activity)) AS c_ts FROM pg_gather)
SELECT datname "DB Name",concat(tup_inserted/days,',',tup_updated/days,',',tup_deleted/days,',',to_char(COALESCE(pg_get_db.stats_reset,:'reset_ts'),'YYYY-MM-DD HH24-MI-SS'),',',datid,',',mxidage,',',encod,',',colat,',',locprovider)
,xact_commit/days "Avg.Commits",xact_rollback/days "Avg.Rollbacks",(tup_inserted+tup_updated+tup_deleted)/days "Avg.DMLs", CASE WHEN blks_fetch > 0 THEN blks_hit*100/blks_fetch ELSE NULL END  "Cache hit ratio"
,temp_files/days "Avg.Temp Files",temp_bytes/days "Avg.Temp Bytes",db_size "DB size",age "Age"
FROM pg_get_db
LEFT JOIN LATERAL (SELECT GREATEST((EXTRACT(epoch FROM(c_ts-COALESCE(pg_get_db.stats_reset, :'reset_ts')))/86400)::bigint,1) as days FROM cts) AS lat1 ON TRUE;
\pset tableattr off

\echo <div id="paramrecs">
\echo <details style="clear: left; border: 2px solid #b3aeae; border-radius: 5px; padding: 1em;margin: 2em;">
\echo   <summary style="font: italic bold 2em Georgia">Parameter Recommendations</summary>
\echo   <fieldset style="border: 2px solid blue; border-radius: 5px; padding: 1em; width: fit-content;">
\echo   <legend>Inputs</legend>
\echo   <label for="cpus">CPUs:
\echo   <input type="number" id="cpus" name="cpus" value="4">
\echo   </label>
\echo   <label for="mem" style="padding-left: 3em;">Memory(GB):
\echo   <input type="number" id="mem" name="mem" value="8">
\echo  </label>
\echo  <label for="strg" style="padding-left: 3em;"> Storage:
\echo   <select id="strg" name="strg">
\echo     <option value="ssd">SSD/NVMe</option>
\echo     <option value="san">SAN</option>
\echo     <option value="mag">Magnetic</option>
\echo    </select>
\echo  </label>
\echo  <label for="wrkld" style="padding-left: 3em;"> Work load:
\echo   <select id="wrkld" name="wrkld">
\echo     <option value="oltp">OLTP</option>
\echo     <option value="olap">OLAP/DSS</option>
\echo     <option value="mixed">Mixed</option>
\echo    </select>
\echo  </label>
\echo  <label for="flsys" style="padding-left: 3em;"> Filesystem:
\echo   <select id="flsys" name="flsys">
\echo     <option value="rglr">Regular (like: ext4/xfs)</option>
\echo     <option value="cow">COW (like: zfs/btrfs)</option>
\echo    </select>
\echo  </label>
\echo  <p>☛ Please provide the CPU and memory available on the host machine. Choose the most suitable options from the list to receive specific recommendations. If you are unsure, seek expert guidance.</p>
\echo </fieldset>
\echo   <div id="paramtune" style="padding:2em;position:relative;width: fit-content;">
\echo    <h3 style="font: italic 1.2em Georgia, serif;text-decoration: underline; margin: 0 0 0.5em;">Recommendations:</h3>
\echo   <ol>
\echo   </ol>
\echo   <p>* Collecting pg_gather data during right utilization levels is important to tune the system for the specific workload</p>
\echo </div>
\echo   <button type="button" onclick="getreccomendation()" title="Calculate / Recalculate Parameters">&#128257; Calculate</button>
\echo   <button type="button" onclick="copyashtml()" title="Copy as html tags">Copy as HTML tags</button>
\echo   <button type="button" onclick="copyrichhtml()" title="Copy as Rich HTML">Copy as Rich HTML</button>
\echo </details>
\echo </div>
\echo <h2 id="topics">Sections</h2>
\echo <ol>
\echo <li><a href="#tabInfo">Tables</a></li>
\echo <li><a href="#tabPart">Partitioned Tables</a></li>
\echo <li><a href="#IndInfo">Indexes</a></li>
\echo <li><a href="#params">Parameters / Settings</a></li>
\echo <li><a href="#tblextn">Extensions</a></li>
\echo <li><a href="#tblhba">Security-HBA rules</a>
\echo <li><a href="#tblcs">Connection & Users</a></li>
\echo <li><a href="#tblDBTime">Database Time</a></li>
\echo <li><a href="#tblsess">Session Details</a></li>
\echo <li><a href="#tblstmnt">Top Statements</a></li>
\echo <li><a href="#tblreplstat">Replications</a></li>
\echo <li><a href="#tblchkpnt" >BGWriter & Checkpointer</a></li>
\echo <li><a href="#finditem">Findings</a></li>
\echo </ol>
\echo <div id="bottommenu">
\echo  <a href="#topics" title="Sections">☰ Section Index (Alt+I)</a>
\echo  <div id="menu" style="display:none; position: relative">
\echo   <ol>
\echo     <li><a href="#tblgather">Head Info</a></li>
\echo     <li><a href="#paramrecs">Parameter Recommendations</a></li>
\echo     <li><a href="#tabInfo">Tables</a></li>
\echo     <li><a href="#tabPart">Partitioned Tables</a></li>
\echo     <li><a href="#IndInfo">Indexes</a></li>
\echo     <li><a href="#params">Parameters / Settings</a></li>
\echo     <li><a href="#tblextn">Extensions</a></li>
\echo     <li><a href="#tblhba">Security-HBA rules</a>
\echo     <li><a href="#tblcs">Connection & Users</a></li>
\echo     <li><a href="#tblDBTime">Database Time</a></li>
\echo     <li><a href="#tblsess">Session Details</a></li>
\echo     <li><a href="#tblstmnt">Top Statements</a></li>
\echo     <li><a href="#tblreplstat">Replications</a></li>
\echo     <li><a href="#tblchkpnt" >BGWriter & Checkpointer</a></li>
\echo     <li><a href="#tbliostat">IO Statistics</a></li>
\echo     <li><a href="#finditem">Findings</a></li>
\echo   </ol>
\echo  </div>
\echo </div>
\echo <div id="sections" style="display:none">
\pset footer on
\pset tableattr 'id="tabInfo" class="thidden"'
SELECT c.relname || CASE WHEN inh.inhrelid IS NOT NULL THEN ' (part)' WHEN c.relkind != 'r' THEN ' ('||c.relkind||')' ELSE '' END "Name" ,
concat(r.relid,',',r.n_tup_ins,',',r.n_tup_upd,',',r.n_tup_del,',',r.n_tup_hot_upd,',',isum.totind,',',isum.ind0scan,',',isum.pk,',',isum.uk,',',inhp.relname,',',inhp.relkind,',',c.relfilenode,',',c.relam,',',c.reltablespace,',',array_to_string(c.reloptions,';'),',',lks.pidlist,',',rs.attcount,',',ROUND(rs.tpl_data_size ::numeric,1)),
r.relnamespace "NS", CASE WHEN (r.blks + coalesce(rt.blks, 0)) > tb.est_pages THEN (r.blks + coalesce(rt.blks, 0) - tb.est_pages)*100/(r.blks + coalesce(rt.blks, 0)) ELSE NULL END "Bloat%",
r.n_live_tup "Live",r.n_dead_tup "Dead", CASE WHEN r.n_live_tup <> 0 THEN  ROUND((r.n_dead_tup::real/r.n_live_tup::real)::numeric,1) END "D/L",
r.rel_size "Rel size",r.tot_tab_size "Tot.Tab size",r.tab_ind_size "Tab+Ind size",r.rel_age "Rel. Age",to_char(r.last_vac,'YYYY-MM-DD HH24:MI:SS') "Last vacuum",to_char(r.last_anlyze,'YYYY-MM-DD HH24:MI:SS') "Last analyze",r.vac_nos "Vaccs",
ct.relname "Toast name",rt.tab_ind_size "Toast + Ind" ,rt.rel_age "Toast Age",GREATEST(r.rel_age,rt.rel_age) "Max age",
c.blocks_fetched "Fetch",c.blocks_hit*100/nullif(c.blocks_fetched,0) "C.Hit%",to_char(r.lastuse,'YYYY-MM-DD HH24:MI:SS') "Last Use"
FROM pg_get_rel r
JOIN pg_get_class c ON r.relid = c.reloid AND c.relkind NOT IN ('t','p')
LEFT JOIN pg_get_toast t ON r.relid = t.relid
LEFT JOIN pg_get_class ct ON t.toastid = ct.reloid
LEFT JOIN pg_get_rel rt ON rt.relid = t.toastid
LEFT JOIN pg_tab_bloat tb ON r.relid = tb.table_oid
LEFT JOIN pg_get_inherits inh ON r.relid = inh.inhrelid
LEFT JOIN pg_get_class inhp ON inh.inhparent = inhp.reloid
LEFT JOIN (SELECT count(indexrelid) totind,count(indexrelid)FILTER( WHERE numscans=0 ) ind0scan, count(indexrelid) FILTER (WHERE indisprimary) pk,  
   count(indexrelid) FILTER (WHERE indisunique) uk, indrelid FROM pg_get_index GROUP BY indrelid ) AS isum ON isum.indrelid = r.relid
LEFT JOIN (SELECT relation,string_agg(DISTINCT pid::text, '; ') AS pidlist FROM pg_get_locks WHERE relation IS NOT NULL
  GROUP BY relation) AS lks ON lks.relation = r.relid
LEFT JOIN pg_get_relstats rs ON rs.relid = r.relid
ORDER BY r.tab_ind_size DESC LIMIT 10000;

\pset tableattr 'id="tabPart" class="thidden"'
WITH ptables AS ( 
    -- Added p.reloid to easily track parent tables across joins
    SELECT p.relname, p.relkind, p.reloid, p.relnamespace, i.inhparent, i.inhrelid
    FROM pg_get_class p 
    LEFT JOIN pg_get_inherits i ON i.inhparent = p.reloid
    WHERE p.relkind IN ('p', 'r')
),
family_locks AS (
    -- Tracks distinct locks matching either the parent OID or child OIDs
    SELECT 
        p.reloid,
        string_agg(DISTINCT l.pid::text, '; ') AS pidlist
    FROM ptables p
    JOIN pg_get_locks l ON (l.relation = p.reloid OR l.relation = p.inhrelid)
    GROUP BY p.reloid
)
SELECT  
    COALESCE(n.nsname || '.', '') || p.relname "Partitioned Table", --Schema qualified, same name can exist in many schemas
    CASE p.relkind 
        WHEN 'p' THEN 
            CONCAT(
                any_value(p.reloid), ',',
                any_value(c.relname) FILTER (WHERE dpart = 't'), ',',
                any_value(r.n_live_tup) FILTER (WHERE dpart='t'), ',',
                any_value(fl.pidlist)
            )
        ELSE 
            CONCAT(any_value(p.reloid),',,,', any_value(fl.pidlist))
    END "Default Partition Name, Count",
    CASE p.relkind 
        WHEN 'p' THEN 'Native-Declarative' 
        ELSE 'Inheritance' 
    END "Partitioning Type",  
    COUNT(r.relid) "Partitions", 
    SUM(r.tot_tab_size) "tot_tab_size", 
    SUM(r.tab_ind_size) "tab_ind_size",
    ROUND(MAX(c.blocks_fetched) / SUM(NULLIF(c.blocks_fetched, 0)) * 100, 1) "Fetch Prune %"
FROM ptables p 
LEFT JOIN pg_get_rel r ON p.inhrelid = r.relid
LEFT JOIN pg_get_class c ON p.inhrelid = c.reloid
LEFT JOIN family_locks fl ON fl.reloid = p.reloid
LEFT JOIN pg_get_ns n ON n.nsoid = p.relnamespace
WHERE p.relkind = 'p' OR (p.relkind = 'r' AND p.inhrelid IS NOT NULL) --Eliminates standalone unpartitioned tables
GROUP BY p.reloid, p.relname, p.relkind, n.nsname; --Group by OID : partitioned tables with the same name in different schemas must not be merged

\pset tableattr 'id="IndInfo" class="thidden"'
--Partitioned indexes (relkind 'I') hold no data, so their own size and scans are 0. desc_size gives each of them the totals
--of all the leaf indexes below it (recursive, for multi-level partitioning). The row shows these totals, and is placed by its
--total size, near its data, not at the bottom. Every partitioned index row is kept; the LIMIT applies only to the regular indexes.
WITH RECURSIVE dsc AS (
  SELECT h.inhparent AS top, h.inhrelid AS idx FROM pg_get_inherits h JOIN pg_get_class c ON c.reloid = h.inhparent AND c.relkind = 'I'
  UNION ALL
  SELECT d.top, h.inhrelid FROM dsc d JOIN pg_get_inherits h ON h.inhparent = d.idx
), desc_size AS (SELECT d.top, sum(i.size) total, sum(i.numscans) scans, sum(c.blocks_fetched) fetched, sum(c.blocks_hit) hit, max(i.lastuse) lastuse,
     count(*) leaves, count(*) FILTER (WHERE i.numscans = 0) unused
   FROM dsc d JOIN pg_get_index i ON i.indexrelid = d.idx JOIN pg_get_class c ON c.reloid = d.idx AND c.relkind = 'i' GROUP BY d.top)
SELECT "Index", "concat", "Schema", "Table", "Type", "Cols", "UK?", "PK?", "Scans", size, "Ind/Tab%", "Fetch", "C.Hit%", "Last Use" FROM (
SELECT  ci.relname as "Index", concat(i.indexrelid,',',ci.reltablespace,',',indisvalid,',',array_to_string(ci.reloptions,';'),
       ',',ci.relkind,',',pinh.inhparent,',',CASE WHEN ci.relkind = 'I' THEN COALESCE(kids.cnt,0) END,',',CASE WHEN ci.relkind = 'I' THEN COALESCE(parts.cnt,0) END,
       ',',CASE WHEN ci.relkind = 'I' THEN COALESCE(ds.leaves,0) END,',',ds.unused) AS "concat",
       n.nsname "Schema", ct.relname AS "Table", am.amname as "Type",
       i.indnatts "Cols",
       indisunique as "UK?", indisprimary as "PK?",
       CASE WHEN ci.relkind = 'I' THEN COALESCE(ds.scans,0) ELSE numscans END as "Scans", --Partitioned index : totals of its partition indexes
       CASE WHEN ci.relkind = 'I' THEN COALESCE(ds.total,0) ELSE size END as size,
       ROUND(sum(i.size) OVER (PARTITION BY i.indrelid) * 100.0 / nullif(r.rel_size,0)) "Ind/Tab%",
       CASE WHEN ci.relkind = 'I' THEN ds.fetched ELSE ci.blocks_fetched END "Fetch",
       CASE WHEN ci.relkind = 'I' THEN floor(ds.hit*100/nullif(ds.fetched,0)) ELSE ci.blocks_hit*100/nullif(ci.blocks_fetched,0) END "C.Hit%",
       to_char(CASE WHEN ci.relkind = 'I' THEN ds.lastuse ELSE i.lastuse END,'YYYY-MM-DD HH24:MI:SS') "Last Use",
       ci.relkind = 'I' AS ispart, COALESCE(ds.total, i.size) AS sortsize,
       row_number() OVER (PARTITION BY ci.relkind = 'I' ORDER BY i.size DESC) AS rn
FROM pg_get_index i
JOIN pg_get_class ct on i.indrelid = ct.reloid and ct.relkind != 't'
JOIN pg_get_class ci ON i.indexrelid = ci.reloid
LEFT JOIN pg_get_ns n ON n.nsoid = ci.relnamespace
LEFT JOIN pg_get_am am ON am.amoid = ci.relam
LEFT JOIN pg_get_rel r ON r.relid = i.indrelid
LEFT JOIN pg_get_inherits pinh ON pinh.inhrelid = i.indexrelid  --Parent index, if this index is attached to a partitioned index
LEFT JOIN (SELECT inhparent, count(*) cnt FROM pg_get_inherits GROUP BY inhparent) kids ON kids.inhparent = i.indexrelid AND ci.relkind = 'I' --Attached child indexes
LEFT JOIN (SELECT inhparent, count(*) cnt FROM pg_get_inherits GROUP BY inhparent) parts ON parts.inhparent = i.indrelid AND ci.relkind = 'I' --Partitions of the table
LEFT JOIN desc_size ds ON ds.top = i.indexrelid AND ci.relkind = 'I'
) ind WHERE ispart OR rn <= 10000
ORDER BY sortsize DESC, ispart DESC;  --On a tie, a partitioned index comes before its child

\pset tableattr 'id="params"'
WITH dset AS (
SELECT string_agg(setting,chr(10)) setting,a.name FROM
(SELECT btrim(CASE WHEN rolname IS NULL THEN '' ELSE 'User: '|| rolname ||' , ' END || CASE WHEN datname IS NULL THEN '' ELSE 'DB: '|| datname END ,' ,') || ' ==> ' ||setting AS setting
,split_part(setting,'=',1) AS name
FROM pg_get_db_role_confs drc
LEFT JOIN LATERAL unnest(config) AS setting ON TRUE
LEFT JOIN pg_get_db db ON drc.db = db.datid
LEFT JOIN pg_get_roles rol ON rol.oid = drc.setrole
ORDER BY 1,2 NULLS LAST
) AS a GROUP BY 2 ),
fset AS (SELECT coalesce(s.name,f.name) AS name
,s.setting,s.unit,s.source
,string_agg(f.sourcefile ||' - '|| f.setting || CASE WHEN f.applied = true THEN ' (applicable)' ELSE '' END ,chr(10)) FILTER (WHERE s.source != f.sourcefile OR s.source IS NULL ) AS loc
FROM pg_get_confs s FULL OUTER JOIN pg_get_file_confs f ON lower(s.name) = lower(f.name)
GROUP BY 1,2,3,4 ORDER BY 1)
SELECT fset.name "Name",fset.setting "Setting",fset.unit "Unit",fset.source "Current Source",
CASE WHEN dset.setting IS NULL THEN '' ELSE dset.setting ||chr(10) END || CASE WHEN fset.loc IS NULL THEN '' ELSE fset.loc END AS "Other Locations & Values"
FROM fset LEFT JOIN dset ON fset.name = dset.name;

\pset footer off
\pset tableattr 'id="tblextn"'
SELECT ext.oid,extname "Extension",rolname "Owner",nsname "Schema", extrelocatable "Relocatable?",extversion "Version" 
FROM pg_get_extension ext LEFT JOIN pg_get_roles ON extowner=pg_get_roles.oid
LEFT JOIN pg_get_ns ON extnamespace = nsoid;

\pset tableattr 'id="tblhba"'
WITH rule_data AS ( SELECT seq, typ, db, usr, addr, s.prefix AS cidr_mask, mask,
    CASE WHEN addr IN ('all','samehost','samenet') OR (mask IS NULL AND addr IS NOT NULL) THEN 'IPv4,IPv6' ELSE 'IPv' || family(addr::inet) 
    END AS "IP",  method, err, CASE  WHEN addr IN ('all','samehost','samenet') OR (mask IS NULL AND addr IS NOT NULL) THEN NULL ELSE set_masklen(addr::inet, s.prefix) END AS network_block
FROM pg_get_hba_rules
LEFT JOIN LATERAL (
    SELECT i AS prefix  FROM generate_series(0, 128) AS i 
    WHERE addr NOT IN ('all','samehost','samenet') AND mask IS NOT NULL AND netmask(set_masklen(addr::inet, i)) = mask::inet LIMIT 1 ) s ON TRUE )
SELECT
  v.seq AS "Line", v.typ AS "Type", v.db AS "Database", v.usr AS "User", v.addr AS "Address", v.cidr_mask AS "CIDR Mask",
  v.mask AS "DDN/Binary Mask",  v."IP" AS "IP Ver.", v.method AS "Auth Method", v.err AS "Error", v.network_block AS "Network Block",
  ( SELECT string_agg(s.seq::text, ',')  FROM rule_data s
    WHERE s.seq < v.seq
      AND ( (v.typ = s.typ) OR (v.typ = 'hostssl' AND s.typ = 'host') OR (v.typ = 'hostnossl' AND s.typ = 'host'))
      AND ( v.typ = 'local' OR (v.network_block IS NOT NULL AND s.network_block IS NOT NULL AND s.network_block >>= v.network_block) OR s.addr = 'all' )
      AND ( ('replication' = ANY(v.db) AND 'replication' = ANY(s.db) AND v.db <@ s.db) OR (NOT ('replication' = ANY(v.db)) AND (s.db = '{all}' OR v.db <@ s.db)))
      AND (s.usr = '{all}' OR v.usr <@ s.usr) ) AS "Shadowed By",
  CASE v."IP" WHEN 'IPv4' THEN (2::numeric ^ (32 - masklen(network_block)))::numeric(38,0)
  WHEN 'IPv6' THEN trunc(2::numeric ^ (128 - masklen(network_block))) ELSE NULL END
  AS "No. of IPs"
FROM rule_data v
ORDER BY v.seq;

\pset tableattr 'id="tblshmem"'
SELECT name,allocated_size FROM pg_get_shmem ORDER BY 2 DESC;

\pset tableattr 'id="tblcs" class="lineblk thidden"'
WITH db_role AS (SELECT 
pg_get_activity.datid,rolname,count(*) FILTER (WHERE state='active') as active,
count(*) FILTER (WHERE state='idle in transaction') as idle_in_transaction,
count(*) FILTER (WHERE state='idle') as idle,
count(*) as totalcons,
count (*) FILTER (WHERE ssl = true) as sslcons,
count (*) FILTER (WHERE ssl = false) as nonsslcons
FROM pg_get_activity 
  LEFT JOIN pg_get_roles on usesysid=pg_get_roles.oid
  LEFT JOIN pg_get_db on pg_get_activity.datid = pg_get_db.datid
GROUP BY 1,2
ORDER BY 1,2),
db AS (SELECT datid,sum(active) "Active",sum(idle_in_transaction) "IdleInTrans",sum(idle) "Idle",sum(totalcons) "Total",sum(sslcons) "SSL",sum(nonsslcons) "NonSSL"
FROM db_role GROUP BY 1)
SELECT pg_get_db.datname "Database",
(SELECT json_agg(ROW(rolname,active,idle_in_transaction,idle,totalcons,sslcons,nonsslcons)) FROM db_role WHERE db_role.datid = pg_get_db.datid),
"Active","IdleInTrans","Idle","Total","SSL","NonSSL"
FROM pg_get_db LEFT JOIN db ON pg_get_db.datid = db.datid;

\pset tableattr 'id="tblusr" class="thidden"'
WITH rol_db AS (SELECT 
rolname,datname,count(*) FILTER (WHERE state='active') as active,
count(*) FILTER (WHERE state='idle in transaction') as idle_in_transaction,
count(*) FILTER (WHERE state='idle') as idle,
count(*) as totalcons,
count (*) FILTER (WHERE ssl = true) as sslcons,
count (*) FILTER (WHERE ssl = false) as nonsslcons
FROM pg_get_activity 
  join pg_get_roles on usesysid=pg_get_roles.oid
  join pg_get_db on pg_get_activity.datid = pg_get_db.datid
GROUP BY 1,2
ORDER BY 1,2),
rol AS (SELECT rolname,sum(active) "Active",sum(idle_in_transaction) "IdleInTrans",sum(idle) "Idle",sum(totalcons) "Total",sum(sslcons) "SSL",sum(nonsslcons) "NonSSL"
FROM rol_db GROUP BY 1)
SELECT pg_get_roles.rolname "User",
(SELECT json_agg(ROW(datname,active,idle_in_transaction,idle,totalcons,sslcons,nonsslcons)) FROM rol_db WHERE rol_db.rolname = pg_get_roles.rolname),
rolsuper "Super?",rolreplication "Repl?", CASE WHEN rolconnlimit > -1 THEN rolconnlimit ELSE NULL END  "Limit", 
CASE enc_method WHEN 'm' THEN 'MD5' WHEN 'S' THEN 'SCRAM' END "Enc",
"Active","IdleInTrans","Idle","Total","SSL","NonSSL"
FROM pg_get_roles LEFT JOIN rol ON pg_get_roles.rolname = rol.rolname;

\pset tableattr 'id="tblDBTime" name="waits" style="clear: left" class="thidden"'
\C 'WaitEvents'
SELECT COALESCE(wait_event,'CPU') "Event", NULL, count(*)::text "Event Count" FROM pg_pid_wait
WHERE wait_event IS NULL OR wait_event NOT IN ('ArchiverMain','AutoVacuumMain','BgWriterHibernate','BgWriterMain','CheckpointerMain','LogicalApplyMain','LogicalLauncherMain','RecoveryWalStream','SysLoggerMain','WalReceiverMain','WalSenderMain',
'WalWriterMain','CheckpointWriteDelay','PgSleep','VacuumDelay','IoWorkerMain','AutovacuumMain','BgwriterHibernate','BgwriterMain')
GROUP BY 1 ORDER BY count(*) DESC;

\pset tableattr 'id="tblsess" class="thidden"' 
\C 'Sessions'
SELECT * FROM (
    WITH w AS (SELECT pid, string_agg( wait_event ||': '|| cnt*100::float/2000 ||'%',', ') waits, sum(cnt) pidwcnt, max(max) itr_max, min(min) itr_min FROM
    (SELECT pid,COALESCE(wait_event,'CPU') wait_event,count(*) cnt, max(itr),min(itr) FROM pg_pid_wait GROUP BY 1,2 ORDER BY cnt DESC) pw GROUP BY 1),
  g AS (SELECT max(ts) ts,max(mx_xid) mx_xid FROM
  (SELECT MAX(state_change) as ts,MAX(GREATEST(backend_xid::text::bigint,backend_xmin::text::bigint)) mx_xid FROM pg_get_activity
    UNION
   SELECT NULL, pg_snapshot_xmax(snapshot)::xid::text::bigint mx_xid FROM pg_gather) a),
  wrk AS (select leader_pid, count(*) from pg_get_activity where leader_pid is not null group by 1),
  itr AS (SELECT max(itr_max) gitr_max FROM w)
  SELECT a.pid,to_jsonb(ROW(d.datname,application_name,client_hostname,sslversion,wrk.count)), a.state,r.rolname "User"
  , CASE WHEN a.leader_pid IS NULL THEN host(client_addr) ELSE 'Worker of ' || a.leader_pid END "client"
  , CASE query WHEN '' THEN '**'||backend_type||' process**' ELSE query END "Last statement"
  , g.ts - backend_start "Connection Since", g.ts - xact_start "Transaction Since", g.mx_xid - backend_xmin::text::bigint "xmin age",
   g.ts - query_start "Statement since",g.ts - state_change "State since", w.waits ||
   CASE WHEN (itr_max - itr_min)::float/itr.gitr_max*2000 - pidwcnt > 0 THEN
    ', Net/Delay*: ' || round(((itr_max - itr_min)::float/itr.gitr_max*2000 - pidwcnt)::numeric*100/2000,2) || '%'
   ELSE '' END waits
  FROM pg_get_activity a 
   LEFT JOIN w ON a.pid = w.pid
   LEFT JOIN itr ON true
   LEFT JOIN g ON true
   LEFT JOIN wrk ON wrk.leader_pid = a.pid
   LEFT JOIN pg_get_roles r ON a.usesysid = r.oid
   LEFT JOIN pg_get_db d on a.datid = d.datid
  ORDER BY "xmin age" DESC NULLS LAST) AS sess
WHERE waits IS NOT NULL OR state != 'idle';

\pset tableattr 'id="tblstmnt"'
\C 'Top Statements'
 SELECT DENSE_RANK() OVER (ORDER BY ranksum) "Rank", "Statement",time_pct "DB.time%", calls "Execs",round((total_time/calls)::numeric,2) "Avg.ExecTime","Avg.Reads","C.Hit%"
,"Avg.Dirty","Avg.Write","Avg.Temp(r)","Avg.Temp(w)" FROM
(select query "Statement",total_time
,round((100*total_time/sum(total_time) OVER ())::numeric,2) AS time_pct, DENSE_RANK() OVER (ORDER BY total_time DESC) AS tottrank,calls
,round((total_time/calls)::numeric,2), DENSE_RANK() OVER (ORDER BY round((total_time/calls)::numeric,2) DESC) as avgtrank
,DENSE_RANK() OVER (ORDER BY total_time DESC)+DENSE_RANK() OVER (ORDER BY round((total_time/calls)::numeric,2) DESC) ranksum
,shared_blks_read/calls "Avg.Reads",
shared_blks_dirtied/calls "Avg.Dirty",
shared_blks_written/calls "Avg.Write",
temp_blks_read/calls "Avg.Temp(r)",
temp_blks_written/calls "Avg.Temp(w)"
,100 * shared_blks_hit / nullif((shared_blks_read + shared_blks_hit),0) as "C.Hit%"
from pg_get_statements) AS stmnts
WHERE tottrank < 15 OR avgtrank < 15 ;

\pset tableattr 'id="tblreplstat"'
WITH M AS (SELECT GREATEST((SELECT(current_wal) FROM pg_gather),(SELECT MAX(sent_lsn) FROM pg_replication_stat))),
g AS (SELECT max(mx_xid) mx_xid FROM
(SELECT MAX(GREATEST(backend_xid::text::bigint,backend_xmin::text::bigint)) mx_xid FROM pg_get_activity
  UNION
 SELECT pg_snapshot_xmax(snapshot)::xid::text::bigint mx_xid FROM pg_gather) a)
SELECT usename AS "Replication User",client_addr AS "Replica Address",pid,state,
 pg_wal_lsn_diff(M.greatest, sent_lsn) "Transmission Lag (Bytes)",pg_wal_lsn_diff(sent_lsn,write_lsn) "Replica Write lag(Bytes)",
 pg_wal_lsn_diff(write_lsn,flush_lsn) "Replica Flush lag(Bytes)",pg_wal_lsn_diff(write_lsn,replay_lsn) "Replay at Replica lag(Bytes)",
 slot_name "Slot",plugin,slot_type "Type",datname "DB name",temporary,active,GREATEST(g.mx_xid-old_xmin::text::bigint,0) as "xmin age",
 GREATEST(g.mx_xid-catalog_xmin::text::bigint,0) as "catalog xmin age", GREATEST(pg_wal_lsn_diff(M.greatest,restart_lsn),0) as "Restart LSN lag(Bytes)",
 GREATEST(pg_wal_lsn_diff(M.greatest,confirmed_flush_lsn),0) as "Confirmed LSN lag(Bytes)"
FROM pg_replication_stat JOIN M ON TRUE
  FULL OUTER JOIN pg_get_slots s ON pid = active_pid
  LEFT JOIN g ON TRUE
  LEFT JOIN pg_get_db ON s.datoid = datid;

\pset tableattr 'id="tblchkpnt"'
SELECT round(checkpoints_req*100/tot_cp,1) "Forced Checkpoint %" ,
round(min_since_reset/tot_cp,2) "avg mins between CP",
round(checkpoint_write_time::numeric/(tot_cp*1000),4) "Avg CP write time (s)",
round(checkpoint_sync_time::numeric/(tot_cp*1000),4)  "Avg CP sync time (s)",
round(total_buffers::numeric*8192/(1024*1024),2) "Tot MB Written",
round((buffers_checkpoint::numeric/tot_cp)*8192/(1024*1024),4) "MB per CP",
round(buffers_checkpoint::numeric*8192/(min_since_reset*60*1024*1024),4) "Checkpoint MBps",
round(buffers_clean::numeric*8192/(min_since_reset*60*1024*1024),4) "Bgwriter MBps",
round(bg.buffers_backend::numeric*8192/(min_since_reset*60*1024*1024),4) "Backend MBps",
round(total_buffers::numeric*8192/(min_since_reset*60*1024*1024),4) "Total MBps",
round(buffers_alloc::numeric/total_buffers,3)  "New buffers ratio",
round(100.0*buffers_checkpoint/total_buffers,1)  "Clean by checkpoints (%)",
round(100.0*buffers_clean/total_buffers,1)   "Clean by bgwriter (%)",
round(100.0*bg.buffers_backend/total_buffers,1)  "Clean by backends (%)",
round(100.0*maxwritten_clean/(min_since_reset*60000 / delay.setting::numeric),2)   "Bgwriter halts (%) per runs",
coalesce(round(100.0*maxwritten_clean/(nullif(buffers_clean,0)/ lru.setting::numeric),2),0)  "Bgwriter halt (%) due to LRU hit",
round(min_since_reset/(60*24),1) "Reset days"
FROM pg_get_bgwriter
CROSS JOIN 
(WITH client AS (SELECT sum(evictions) buffers_backend FROM pg_get_io WHERE btype='c')  
SELECT 
    NULLIF(round(extract('epoch' from (select collect_ts from pg_gather) - stats_reset)/60)::numeric,0) min_since_reset,
    GREATEST(buffers_checkpoint + buffers_clean + COALESCE(client.buffers_backend,pg_get_bgwriter.buffers_backend),1) total_buffers,
    NULLIF(checkpoints_timed+checkpoints_req,0) tot_cp,
    COALESCE(client.buffers_backend,pg_get_bgwriter.buffers_backend) buffers_backend
FROM pg_get_bgwriter,client) AS bg
LEFT JOIN pg_get_confs delay ON delay.name = 'bgwriter_delay'
LEFT JOIN pg_get_confs lru ON lru.name = 'bgwriter_lru_maxpages';

\pset tableattr 'id="tbliostat"'
\if :pg18
WITH cts AS ( SELECT COALESCE(collect_ts, (SELECT max(state_change) FROM pg_stat_activity)) AS c_ts  FROM pg_gather),
rst AS ( SELECT max(stats_reset) AS max_reset FROM pg_get_io),
d AS (SELECT cts.c_ts, rst.max_reset,cts.c_ts - rst.max_reset, EXTRACT(EPOCH FROM (cts.c_ts - COALESCE(rst.max_reset,:'reset_ts')))/86400 AS dys FROM cts, rst),
blk AS (SELECT COALESCE((SELECT setting::INT FROM pg_get_confs WHERE name = 'block_size'),8192) AS blksize)
SELECT
CASE btype WHEN 'a' THEN 'Autovacuum' WHEN 'C' THEN 'Client Backend' WHEN 'G' THEN 'BG writer' WHEN 'b' THEN 'Background Parallel workers' WHEN 'c' THEN 'Client Backends' WHEN 'i' THEN 'I/O Worker'
  WHEN 'k' THEN 'Checkpointer' WHEN 'w' THEN 'WAL Sender' WHEN 'W' THEN 'WAL Writer' WHEN 'r' THEN 'WAL Receiver' WHEN 'l' THEN 'Slot Sync' ELSE btype END As "Backend",
(sum(reads)/any_value(d.dys))::bigint "Reads/day",(sum(read_bytes)/any_value(d.dys))::bigint "Read Bytes/day",(sum(writes)/any_value(d.dys))::bigint "Writes/day",(sum(write_bytes)/any_value(d.dys))::bigint "Write Bytes/day",(sum(writebacks)*any_value(blksize)/any_value(d.dys))::bigint "Writebacks/day",(sum(extends)/any_value(d.dys))::bigint "Extends/day",(sum(extend_bytes)/any_value(d.dys))::bigint "Extend Bytes/day",
(sum(hits)/any_value(d.dys))::bigint "Hits/day",(sum(evictions)/any_value(d.dys))::bigint "Evictions/day", (sum(reuses)/any_value(d.dys))::bigint "Reuse/day", (sum(fsyncs)/any_value(d.dys))::bigint "FSyncs/day"
FROM pg_get_io,d,blk
-- WHERE reads > 0 OR writes > 0  OR writebacks > 0 or extends > 0 OR hits > 0 OR evictions > 0 OR reuses > 0 OR fsyncs > 0
GROUP BY 1;
\else
WITH cts AS ( SELECT COALESCE(collect_ts, (SELECT max(state_change) FROM pg_stat_activity)) AS c_ts  FROM pg_gather),
rst AS ( SELECT max(stats_reset) AS max_reset FROM pg_get_io),
d AS (SELECT cts.c_ts, rst.max_reset,cts.c_ts - rst.max_reset, EXTRACT(EPOCH FROM (cts.c_ts - COALESCE(rst.max_reset,:'reset_ts')))/86400 AS dys FROM cts, rst),
blk AS (SELECT COALESCE((SELECT setting::INT FROM pg_get_confs WHERE name = 'block_size'),8192) AS blksize)
SELECT 
CASE btype WHEN 'a' THEN 'Autovacuum' WHEN 'C' THEN 'Client Backend' WHEN 'G' THEN 'BG writer' WHEN 'b' THEN 'background Parallel workers' WHEN 'c' THEN 'Client Backends' 
  WHEN 'k' THEN 'Checkpointer' WHEN 'w' THEN 'WALSender' ELSE btype END As "Backend",
(sum(reads)*any_value(blksize)/any_value(d.dys))::bigint "Read bytes/day",(sum(writes)*any_value(blksize)/any_value(d.dys))::bigint "Write bytes/day",(sum(writebacks)*any_value(blksize)/any_value(d.dys))::bigint "Writeback bytes/day", (sum(extends)*any_value(blksize)/any_value(d.dys))::bigint "Extend bytes/day",
(sum(hits)*any_value(blksize)/any_value(d.dys))::bigint "Avg. Cache Hit bytes/day",(sum(evictions)*any_value(blksize)/any_value(d.dys))::bigint "Evictions bytes/day", (sum(reuses)/any_value(d.dys))::bigint "Avg. Reuse", (sum(fsyncs)/any_value(d.dys))::bigint "Avg. FSyncs"
FROM pg_get_io, blk, d 
WHERE reads > 0 OR writes > 0  OR writebacks > 0 or extends > 0 OR hits > 0 OR evictions > 0 OR reuses > 0 OR fsyncs > 0
GROUP BY 1;
\endif

\echo <ol id="finditem" style="padding:2em;position:relative">
\echo <h3 style="font: italic bold 2em Georgia, serif;text-decoration: underline; margin: 0 0 0.5em;">Findings:</h3>
\echo </ol>
\echo </div> <!--End of "sections"-->
\echo <footer>End of <a href="https://github.com/jobinau/pg_gather">pgGather</a> Report</footer>
\echo <script>

\pset format unaligned
\pset tuples_only on
SELECT 'obj='||to_jsonb(r)::text FROM
(SELECT 
  (select recovery from pg_gather) AS clsr,
  (SELECT to_jsonb(ROW(count(*),COUNT(*) FILTER (WHERE last_vac IS NULL), COUNT(*) FILTER (WHERE b.table_oid IS NULL AND r.n_live_tup != 0 ),COUNT(*) FILTER (WHERE last_anlyze IS NULL),
  COUNT(*) FILTER (WHERE r.n_tup_upd >= 1000 AND r.rel_size >= 8388608 AND r.n_live_tup > 0 AND r.n_tup_upd >= 0.2*r.n_live_tup --FILLFACTOR candidates
    AND COALESCE(r.n_tup_newpage_upd, r.n_tup_upd - r.n_tup_hot_upd)::numeric/(r.n_tup_ins+r.n_tup_upd) > 0.1
    AND COALESCE(substring(array_to_string(c.reloptions,',') from 'fillfactor=(\d+)')::int, 100) > 70)))
  FROM pg_get_rel r JOIN pg_get_class c ON r.relid = c.reloid AND c.relkind NOT IN ('t','p')
LEFT JOIN pg_tab_bloat b ON c.reloid = b.table_oid) AS tabs,
  (SELECT to_jsonb(ROW(COUNT(*),COUNT(*) FILTER (WHERE CONN < interval '15 minutes' ) )) FROM 
    (WITH g AS (SELECT MAX(state_change) as ts FROM pg_get_activity)
    SELECT pid,g.ts - backend_start CONN
    FROM pg_get_activity
    LEFT JOIN g ON true
    WHERE EXISTS (SELECT pid FROM pg_pid_wait WHERE pid=pg_get_activity.pid)
    AND backend_type='client backend') cn) AS cn,
  (SELECT to_jsonb(ROW(count(*) FILTER (WHERE relkind='p'), count(*) FILTER (WHERE relkind='r' AND relpersistence='u'), max(reloid))) from pg_get_class) as clas,
  (SELECT to_jsonb(ROW(count(*) FILTER (WHERE state='active' AND state IS NOT NULL), 
  count(*) FILTER (WHERE state='idle in transaction'), count(*) FILTER (WHERE state='idle'),
  count(*) FILTER (WHERE state IS NULL), count(*) FILTER (WHERE leader_pid IS NOT NULL) ,
  count(*),   count(distinct backend_type)))
  FROM pg_get_activity) as sess,
  (WITH curdb AS ( SELECT COALESCE(
   (SELECT trim(both '"' from substring(connstr from '"[^"]+"')) FROM pg_srvr  WHERE connstr LIKE '%to database%' LIMIT 1),
   (SELECT trim(split_part(connstr, '|', 2)) FROM pg_srvr  WHERE connstr LIKE 'Database|%'  LIMIT 1),
  'template1') curdb ),
  cts AS (SELECT COALESCE((SELECT COALESCE(collect_ts,(SELECT max(state_change) FROM pg_get_activity)) FROM pg_gather),current_timestamp) AS c_ts)
  SELECT to_jsonb(ROW(curdb,COALESCE(pg_get_db.stats_reset,:'reset_ts'),c_ts,days))
  FROM  curdb LEFT JOIN pg_get_db ON pg_get_db.datname=curdb.curdb
  LEFT JOIN LATERAL (SELECT GREATEST((EXTRACT(epoch FROM(c_ts- COALESCE(pg_get_db.stats_reset,:'reset_ts')))/86400)::bigint,1) as days FROM cts) AS lat1 ON TRUE
  LEFT JOIN cts ON true) as dbts,
  (WITH maxmxid AS (SELECT max(mxidage) FROM pg_get_db),
  topdbmx AS (SELECT array_agg(datname),maxmxid.max FROM pg_get_db JOIN maxmxid ON pg_get_db.mxidage=maxmxid.max AND pg_get_db.mxidage > 1000 GROUP BY 2)
  SELECT to_jsonb(ROW(array_agg,max)) FROM topdbmx) AS mxiddbs,
  (SELECT jsonb_build_object('libcs',count(locprovider) FILTER (WHERE locprovider = 'c')) from pg_get_db) AS glibc,
  (SELECT json_agg(pg_get_ns) FROM  pg_get_ns) AS ns,
  (SELECT json_agg(pg_get_tablespace) FROM pg_get_tablespace) AS tbsp,
  (SELECT json_agg(pg_get_am) FROM pg_get_am) AS am,
  (SELECT to_jsonb((extract (EPOCH FROM (collect_ts - last_archived_time)), pg_wal_lsn_diff( current_wal,
  (coalesce(nullif(CASE WHEN length(last_archived_wal) < 24 THEN '' ELSE ltrim(substring(last_archived_wal, 9, 8), '0') END, ''), '0') || '/' || substring(last_archived_wal, 23, 2) || '000001'        ) :: pg_lsn )
  , last_archived_wal, last_archived_time::text || ' (' || CASE WHEN EXTRACT(EPOCH FROM(collect_ts - last_archived_time)) < 0 THEN 'Right Now'::text ELSE (collect_ts - last_archived_time)::text END  || ')'))
  FROM  pg_gather,  pg_archiver_stat) AS arcfail,
  (SELECT to_jsonb(ROW(max(setting) FILTER (WHERE name = 'archive_library'), max(setting) FILTER (WHERE name = 'cluster_name'),count(*) FILTER (WHERE source = 'command line'),any_value(setting) FILTER (WHERE name = 'block_size'),
  json_agg(row(name ,setting)) FILTER
   (WHERE name in ('block_size','max_identifier_length','max_function_args','max_index_keys','segment_size','wal_block_size') AND 
   (name,setting) NOT IN (('block_size','8192'),('max_identifier_length','63'),('max_function_args','100'),('max_index_keys','32'),('segment_size','131072'),('wal_block_size','8192'))
   OR (name = 'wal_segment_size' AND unit ='8kB' AND setting != '2048') OR (name = 'wal_segment_size' AND unit ='B' AND setting != '16777216')),
   count(*) FILTER (WHERE source IS NOT NULL)
  )) FROM pg_get_confs ) AS params,
  (SELECT json_agg(row(error,  name,  setting, sourcefile)) FROM pg_get_file_confs WHERE error IS NOT NULL) AS errparams,
  (WITH g AS (SELECT collect_ts,pg_start_ts,reload_ts,to_timestamp ( systemid >> 32 ) init_ts from pg_gather),
    r AS (SELECT LEAST(min(last_vac),min(last_anlyze)) known_ts FROM pg_get_rel)
  SELECT CASE WHEN (g.init_ts IS NULL OR g.reload_ts - g.init_ts > '80 minutes'::interval) AND ( r.known_ts > g.reload_ts OR r.known_ts IS NULL) AND g.collect_ts - g.reload_ts < '10 days'::interval 
  THEN g.reload_ts END crash_ts FROM g,r) crash,
  (WITH blockers AS (select array_agg(victim_pid) OVER () victim,blocking_pids blocker from pg_get_pidblock),
   ublokers as (SELECT unnest(blocker) AS blkr FROM blockers)
   SELECT json_agg(blkr) FROM ublokers
   WHERE NOT EXISTS (SELECT 1 FROM blockers WHERE ublokers.blkr = ANY(victim))) blkrs,
  (select json_agg((victim_pid,blocking_pids)) from pg_get_pidblock) victims,
  (SELECT  to_jsonb(( EXTRACT(epoch FROM (end_ts - collect_ts)),  pg_wal_lsn_diff(end_lsn, current_wal) * 60 * 60 / EXTRACT( epoch FROM (end_ts - collect_ts) ),
  wal_bytes/(extract (EPOCH FROM  (collect_ts - stats_reset))/3600)))
  FROM pg_gather JOIN pg_gather_end ON true
   LEFT JOIN pg_get_wal ON true) sumry,
  (SELECT json_agg((relname,maint_work_mem_gb)) FROM (SELECT relname,n_live_tup*0.2*6 maint_work_mem_gb 
   FROM pg_get_rel JOIN pg_get_class ON n_live_tup > 894784853 AND pg_get_rel.relid = pg_get_class.reloid 
   ORDER BY 2 DESC LIMIT 3) AS wmemuse) wmemuse,
   (WITH w AS (SELECT pid,count(*) cnt, max(itr) itr_max,min(itr) itr_min FROM pg_pid_wait group by 1),
   g AS (SELECT max(itr_max) gmax_itr FROM w)
  SELECT to_jsonb(ROW(SUM(((itr_max - itr_min)::float/gmax_itr)*2000 - cnt),max(gmax_itr),count(pid))) FROM w,g
   WHERE ((itr_max - itr_min)::float/gmax_itr)*2000 - cnt > 0) netdlay,
   (SELECT to_jsonb(ROW(count(*) FILTER (WHERE indisvalid=false AND ci.relkind IS DISTINCT FROM 'I') --Invalid indexes (partitioned indexes are counted separately below)
   ,count(*) FILTER (WHERE numscans=0 AND tst.toastid IS NULL AND ci.relkind IS DISTINCT FROM 'I') --Unused Indexes of user tables. A partitioned index is never scanned itself, so it is not counted
   ,count(*) FILTER (WHERE numscans=0 AND tst.toastid > 16384) --Unused TOAST index of user tables
   ,count(*) FILTER (WHERE tst.toastid IS NULL AND ci.relkind IS DISTINCT FROM 'I') --TOTAL User/Regular indexes
   ,count(*) FILTER (WHERE tst.toastid > 16384) --TOTAL Toast Indexes
   ,sum(size) FILTER (WHERE numscans=0)
   ,count(*) FILTER (WHERE indisvalid=false AND ci.relkind = 'I') --Invalid partitioned indexes : some partitions have no attached index
   ,count(*) FILTER (WHERE numscans=0 AND tst.toastid IS NULL AND ci.relkind IS DISTINCT FROM 'I' AND pinh.inhrelid IS NOT NULL))) --Unused indexes attached to a partitioned index. Cannot be dropped individually
    FROM pg_get_index i
    JOIN pg_get_class ct ON i.indrelid = ct.reloid
    LEFT JOIN pg_get_class ci ON ci.reloid = i.indexrelid
    LEFT JOIN pg_get_inherits pinh ON pinh.inhrelid = i.indexrelid
    LEFT JOIN pg_get_toast tst ON ct.reloid = tst.toastid) induse,
    (WITH pkuk AS (SELECT indrelid,bool_or(indisprimary) pk,bool_or(indisunique) uk FROM pg_get_index GROUP BY indrelid)
    SELECT to_jsonb(ROW(COUNT(*) FILTER (WHERE pkuk.pk IS NULL OR NOT pkuk.pk), COUNT(*) FILTER (WHERE pkuk.uk IS NULL OR NOT pkuk.uk)))
    FROM pg_get_class c LEFT JOIN pkuk ON pkuk.indrelid = c.reloid WHERE c.relkind IN ('r')) nokey,
   (SELECT to_jsonb(ROW(sum(tab_ind_size) FILTER (WHERE relid < 16384),sum(tab_ind_size),count(*))) FROM pg_get_rel) meta,
   (WITH param AS ( SELECT MAX(setting) FILTER (WHERE name = 'max_connections')::INT AS max_connections,
      MAX(setting) FILTER (WHERE name = 'max_locks_per_transaction')::INT AS max_locks_per_transaction,
      MAX(setting) FILTER (WHERE name = 'server_version_num')::INT AS server_version_num 
    FROM pg_settings  WHERE name IN ('max_connections', 'max_locks_per_transaction')),
    fastpath AS (SELECT CASE WHEN server_version_num >= 180000 THEN max_locks_per_transaction ELSE 16 END AS fastpath_locks FROM param),
    pidlocks AS (SELECT pid, COUNT(*) AS lock_count, count(*) FILTER (WHERE relation IS NOT NULL) AS obj_locks FROM pg_get_locks GROUP BY pid)
    SELECT jsonb_build_object('max_possible_locks', MAX(param.max_connections*param.max_locks_per_transaction) , 'total_locks', sum(lock_count), 
        'object_locks', sum(obj_locks), 'pids_holding_locks', count(*), 'max_locks_by_a_pid', max(lock_count), 'fastpath_locks_per_pid', MAX(fastpath.fastpath_locks))
    FROM pidlocks, param,fastpath) locks
) r;

\echo ver="33";
\echo docurl="https://jobinau.github.io/pg_gather/";
\echo meta={"pgvers":["15.20","16.16","17.12","18.7","19.0"],"commonExtn":["plpgsql","pg_stat_statements","pg_repack"],"riskyExtn":["citus","tds_fdw","pglogical"]};
\echo let eventMaps;
\echo let colorMaps = new Map([["Activity","#00EE00"],["BufferPin","#8B0000"],["Client","#999999"],["CPU","#00CC00"],["Extension","#6B4226"],["IO","#0000CC"],["IPC","#FF9900"],["LWLock","#8B0000"],["Lock","#FF0000"],["Timeout","#FF00FF"]]);
\echo mgrver="";
\echo datadir="";
\echo autovacuum_freeze_max_age = 0;
\echo let strfind = "";
\echo totdb=0;
\echo totCPU=4; 
\echo totMem=8; 
\echo wrkld="";
\echo let trnsTimout=900;
\echo flsys= "";
\echo let blokers = []
\echo let blkvictims = []
\echo let params = []
\echo const canvas=document.createElement("canvas");
\echo const canvascontext=canvas.getContext("2d");
\echo async function fetchJsonWithTimeout(url, timeout) {
\echo     const controller = new AbortController();
\echo     const timeoutId = setTimeout(() => controller.abort(), timeout);
\echo     try {
\echo         const response = await fetch(url + "?_=" + new Date().getDate(), { signal: controller.signal });
\echo         clearTimeout(timeoutId);
\echo         if (!response.ok)  throw new Error("HTTP error! status:" + response.status );
\echo         else return await response.json();
\echo     } catch (error) {
\echo         clearTimeout(timeoutId);
\echo         if (error.name === "AbortError")  throw new Error("Request timed out");
\echo         else throw error;
\echo     }
\echo }
\echo async function fetchWithTimeout(url, timeout) {
\echo     const controller = new AbortController();
\echo     const timeoutId = setTimeout(() => controller.abort(), timeout);
\echo     try {
\echo         const response = await fetch(url + "?_=" + new Date().getDate(), { signal: controller.signal });
\echo         clearTimeout(timeoutId);
\echo         if (!response.ok)  throw new Error("HTTP error! status:" + response.status );
\echo         else return await response;
\echo     } catch (error) {
\echo         clearTimeout(timeoutId);
\echo         if (error.name === "AbortError")  throw new Error("Request timed out");
\echo         else throw error;
\echo     }
\echo }
\echo function afterRenderingComplete(callback) { requestAnimationFrame(() => {  requestAnimationFrame(callback);  }); }
\echo async function doAllChecks(){
\echo   await fetchJsonWithTimeout(docurl + "meta.json",2000).then(data => { meta = data; })
\echo   .catch(error => { console.error("Error fetching JSON:", error); });
\echo   try {eventMaps = new Map(await fetchJsonWithTimeout(docurl + "waitevents.json", 5000));}
\echo   catch (error) { console.error("Error fetching wait events JSON:", error); eventMaps = new Map(); }
\echo   console.log("Starting all checks");
\echo   afterRenderingComplete(() => {  console.log("This runs after the current rendering is complete."); 
\echo   document.getElementById("sections").style="display:table";
\echo   document.getElementById("busy").style="display:none";
\echo   });
\echo   checkgather();
\echo   checkpars();
\echo   checkdbs();
\echo   checkconns();
\echo   checkusers();
\echo   checkdbtime();
\echo   checksess();
\echo   checkiostat();
\echo   checkreplstat();
\echo   checktabs();
\echo   checktabPart();
\echo   checkindex();
\echo   checkextn();
\echo   try {checkhba();}
\echo   catch (error) { console.error("Error checking HBA (checkhba()):", error); }
\echo   checkshmem();
\echo   checkstmnts();
\echo   checkchkpntbgwrtr();
\echo   checkfindings();
\echo   console.log("All checks completed");
\echo }
\echo document.addEventListener("DOMContentLoaded", () => {
\echo if (obj.victims !== null){
\echo obj.victims.forEach(function(victim){
\echo   blkvictims.push(victim.f1);
\echo });
\echo obj.victims.forEach(function(victim){
\echo   victim.f2.forEach(function(blker){
\echo     if (blkvictims.indexOf(blker) == -1 && blokers.indexOf(blker) == -1) blokers.push(blker);
\echo   });
\echo });
\echo }
\echo doAllChecks();
\echo });
\echo function setTitles(tr,tiltes){
\echo   for(i=0;i<tiltes.length;i++) tr.cells[i].title=tiltes[i];
\echo }
\echo function checkgather(){
\echo   const trs=document.getElementById("tblgather").rows
\echo   let days,xmax=0;
\echo   for (let i = 0; i < trs.length; i++) {
\echo     val = trs[i].cells[1];
\echo     switch(trs[i].cells[0].innerText){
\echo       case "pg_gather" :
\echo         val.innerText = val.innerText + "-v" + ver;
\echo         break;
\echo       case "Collected By" :
\echo         if (val.innerText.slice(-2) < ver || val.innerText.slice(-2) < meta.ver ) { val.classList.add("warn"); val.title = "Data is collected using old/obsolete version of gather.sql file. Please use v" + ver; 
\echo         strfind += "<li><b>Old/obsolete version (v"+ val.innerText.slice(-2) + ") of pg_gather script (gather.sql) is used for data collection</b>. Please use the latest relase <b>(v" + meta.ver + ")</b> <a href='"+ docurl +"versionpolicy.html'>Details</a></li>";
\echo         }
\echo         break;
\echo       case "In recovery?" :
\echo         if(val.innerText == "true") {val.classList.add("lime"); val.title="Data collected at standby"; obj.primary = false;}
\echo         else obj.primary = true; 
\echo         break;
\echo       case "System" :  
\echo         let startIndex = val.innerText.indexOf("(") + 1;
\echo         days = parseInt(val.innerText.substring(startIndex,val.innerText.indexOf(" days", startIndex)));
\echo         break;
\echo       case "PG Bin Dir." :
\echo         {const pattern = new RegExp("(\\/usr\\/lib\\/postgresql\\/\\d+|\\/usr\\/pgsql-\\d+\\/)");
\echo         if(!pattern.test(val.innerText) ) {
\echo           val.classList.add("warn"); val.title = "Unusual PostgreSQL binary directory : " + val.innerText + ". Could be due to source build or portable binaries.";
\echo           strfind += "<li><b>Unusual PostgreSQL binary directory : " + val.innerText + "</b>. Could be due to custom build or portable binaries. Understand the <a href='"+ docurl +"pgbinary.html'>risk involved</a></li>";
\echo         }
\echo         }
\echo         break;
\echo       case "Latest xid" :
\echo         xmax = parseInt(val.innerText);
\echo         break;
\echo       case "Oldest xid ref" :
\echo         let diff=xmax - parseInt(val.innerText);
\echo         val.innerText += " (" + (diff).toString() + " xids old)";
\echo         if (diff > 10000) {val.classList.add("warn"); val.title = "The oldest transaction is " + diff + " xids old, as per xid horizon"; 
\echo           strfind += "<li>The oldest transaction is <b>" + diff + " xids old</b>. This can have serious concequnces. Refer <a href='"+ docurl +"xidhorizon.html'>Details</a></li>";
\echo         }
\echo         break;
\echo       case "Time Line" :
\echo         let Failover = parseInt(val.innerText.substring(0,val.innerText.indexOf(" (")))-1;
\echo         if (days > 30 && Failover > 5){
\echo           let MTBF = days/Failover;
\echo           if (MTBF < 180){
\echo             val.classList.add("warn"); val.title = "Poor MTBF / Availability number. There were " + Failover + " failovers in " + days + " days." ;
\echo             strfind += "<li><b>Poor MTBF / Availability number: "+ Math.round(MTBF) +" days!</b>. There were " + Failover + " failovers in " + days + " days</li>";
\echo           }
\echo         }
\echo     }
\echo   }
\echo }
\echo function checkfindings(){
\echo  let tmpstr = "";
\echo  if (obj.sess.f7 < 4){ 
\echo   strfind += "<li><b>The pg_gather data is collected by a user who don't have necessary privilege OR Content of the output file (out.txt) is copy-pasted destroying the TSV format</b><br/><b>1.</b>Please run the gather.sql as a privileged user (superuser, rds_superuser etc.) or some account with pg_monitor privilege and <b>2.</b> Please provide the output file as it is without copy-pasting</li>"
\echo   document.getElementById("tblDBTime").title="Waitevents data will be growsly incorrect because the pg_gather data is collected by a user who don't have proper privilege OR content of output file is copy-pasted. Please refer the Findings section";
\echo   document.getElementById("tblDBTime").caption.innerHTML += "<br/>" + document.getElementById("tblDBTime").title
\echo   document.getElementById("tblDBTime").classList.add("high");
\echo  }
\echo  if (obj.sess.f2 > 0) strfind += "<li><b>Found " + obj.sess.f2 + " session(s) in idle-in-transaction state</b>. This can cause poor concurrency. Details in <a href=#tblsess>Sessions</a> section. Consider improving the application code and design</li>";
\echo  if (obj.cn.f1 > 0){
\echo     strfind +="<li><b>" + obj.cn.f2 + " / " + obj.cn.f1 + " connections </b> in use are new. "
\echo     if (obj.cn.f2 > 9 || obj.cn.f2/obj.cn.f1 > 0.7 ){
\echo       strfind+="Please consider this for improving connection pooling"
\echo     } 
\echo     strfind += "</li>";
\echo  }
\echo  if (obj.induse.f1 > 0 ) strfind += "<li><b>"+ obj.induse.f1 +" Invalid Index(es)</b> found. Recreate or drop them. Refer <a href='"+ docurl +"InvalidIndexes.html'>Details</a></li>";
\echo  if (obj.induse.f7 > 0 ) strfind += "<li><b>"+ obj.induse.f7 +" Invalid partitioned index(es)</b> found. Some partitions have no attached index. Attach the missing partition indexes, do not drop them. Refer <a href='"+ docurl +"InvalidIndexes.html'>Details</a></li>";
\echo  if (obj.induse.f2 > 0 ) strfind += "<li><b>"+ obj.induse.f2 +" regular user indexes and " + obj.induse.f3 + " Toast Indexes are unused,</b> " + (obj.induse.f8 > 0 ? "(" + obj.induse.f8 + " of them belong to partitioned indexes and cannot be dropped individually) " : "") + "out of " + obj.induse.f4 + " user indexes and " + obj.induse.f5 + " Toast Indexes . Currently the unused indexes needs <b>additional "+ bytesToSize(obj.induse.f6) +" to cache</b>. <a href='"+ docurl +"unusedIndexes.html'>Details</a></li>";
\echo  if (obj.mxiddbs !== null) strfind += "<li> Multi Transaction ID age : <b>" + obj.mxiddbs.f2 + "</b> for databases  <b>" + obj.mxiddbs.f1 + "</b> <a href='"+ docurl +"mxid.html'>Details</a></li>"
\echo  if (obj.clas.f1 > 0) strfind += "<li><b>"+ obj.clas.f1 +" Natively partitioned tables</b> found. Tables section could contain partitions</li>";
\echo  if (obj.clas.f2 > 0) strfind += "<li><b>"+ obj.clas.f2 +" Unlogged tables found.</b> These tables and associated indexes are ephemeral. <a href='"+ docurl +"unloggedtables.html'>Details</a></li>";
\echo  if (obj.params.f3 > 10) strfind += "<li> Patroni/HA PG cluster :<b>" + obj.params.f2 + "</b></li>"
\echo  if (obj.params.f5 != null && obj.params.f5.length > 0) strfind += "<li><b>Non-standard compile/Initialization time parameters detected : " + obj.params.f5.map(function(item) { return item.f1 + ": " + item.f2;}).join(", ") + "</b>. Custom Compilation is prone to bugs, and problems which are difficult to find</li>";
\echo  if (obj.params.f6 == null || obj.params.f6 ==0 ) strfind += "<li><b>No Parameter values found. The data collection could be partial or corrupt Parameter file(s).</b></li>";
\echo  if (obj.errparams !== null && obj.errparams.length > 0) {
\echo    strfind += "<li> <b>Parameter file errors detected :<ul>";
\echo    obj.errparams.forEach(function(t,idx){ strfind += "<li>" + t.f1 + " : " + t.f2 + " = "+ t.f3 +" in file " + t.f4 +"</li>" });
\echo    strfind += "</ul></b></li>";
\echo  }
\echo  if (obj.crash !== null) strfind += "<li>Detected a <b>suspected crash / unclean shutdown around : " + obj.crash + ".</b> Please check the PostgreSQL logs</li>"
\echo  if (obj.nokey.f1 > 0) strfind += "<li><b>"+ obj.nokey.f1 +" Tables without Primary Key</b> and <b>"+ obj.nokey.f2 +" Tables without neither Primary key nor Unique keys</b> found. Please refer <a href='"+ docurl +"pkuk.html'>Details</a></li>";
\echo  if (obj.netdlay.f1 > 10) {
\echo    if (obj.netdlay.f1 / obj.netdlay.f2 * 100 > 20 ){ strfind += "<li> There are <b>"+ obj.netdlay.f3 +" Sessions with considerable Net/Delays</b>"
\echo    tmpstr = "Total <a href='"+ docurl +"NetDelay.html'>Net/Delay<a>"
\echo    if (obj.netdlay.f1 / obj.netdlay.f2 > 1){
\echo       tmpstr += " is <b>" + (obj.netdlay.f1 / obj.netdlay.f2).toFixed(1) + "Times ! </b> of overall server activity. which is huge"
\echo    }else if(obj.netdlay.f1 / obj.netdlay.f2 > 0.1){
\echo     tmpstr += " is equivalent to <b>" + (obj.netdlay.f1 * 100 / obj.netdlay.f2).toFixed(2) + "% </b> of server activity"
\echo    }
\echo    if (tmpstr.length > 100 ){
\echo     strfind += "<li>" + tmpstr + "</li>"
\echo     document.getElementById("tblDBTime").tFoot.children[0].children[0].innerHTML += "<br/>" + tmpstr
\echo    }
\echo   }
\echo  }
\echo  for (let item of params) { 
\echo     if (typeof item.warn != "undefined"){
\echo      strfind += "<li>" + item.warn +"</li>";
\echo     }
\echo   }
\echo  if(obj.clsr){
\echo   strfind += "<li>PostgreSQL is in Standby mode or in Recovery</li>";
\echo  }else{
\echo    if ( obj.tabs.f2 > 0 ) strfind += "<li> <b>No vacuum info for " + obj.tabs.f2 + "</b> tables/objects </li>";
\echo    if (obj.arcfail != null) {
\echo    if (obj.arcfail.f1 == null) strfind += "<li>No working WAL archiving and backup detected. PITR may not be possible</li>";
\echo    if (obj.arcfail.f1 > 300) strfind += "<li>No WAL archiving happened in last "+ Math.round(obj.arcfail.f1/60) +" minutes. <b>Archiving could be failing</b>; please check PG logs</li>";
\echo    if (obj.arcfail.f2 && obj.arcfail.f2 > 0) strfind += "<li>WAL archiving is <b>lagging by "+ bytesToSize(obj.arcfail.f2,1024)  +"</b>. Last archived WAL is : <b>"+ obj.arcfail.f3 +"</b> at "+ obj.arcfail.f4 +".<a href='"+ docurl +"walarchive.html'> Details<a></li>";
\echo   }
\echo   if (obj.wmemuse !== null && obj.wmemuse.length > 0){ strfind += "<li> Biggest <code>maintenance_work_mem</code> consumers are :<b>"; obj.wmemuse.forEach(function(t,idx){ strfind += (idx+1)+". "+t.f1 + " (" + bytesToSize(t.f2) + ")    " }); strfind += "</b></li>"; }
\echo   if (obj.victims !== null && obj.victims.length > 0) strfind += "<li><b>" + obj.victims.length + " session(s) blocked.</b></li>"
\echo   if (obj.sumry !== null){ strfind += "<li>Data collection took <b>" + obj.sumry.f1 + " seconds. </b>";
\echo      if ( obj.sumry.f1 < 23 ) strfind += "System response is good</li>";
\echo      else if ( obj.sumry.f1 < 28 ) strfind += "System response is below average</li>";
\echo      else strfind += "System response appears to be poor</li>";
\echo      strfind += "<li>Current WAL generation rate is <b>" + bytesToSize(obj.sumry.f2) + " / hour</b>"; 
\echo      if (obj.sumry.f3 !== null ) strfind += ", Long term average WAL generation rate is <b>" + bytesToSize(obj.sumry.f3) + "/hour</b></li>"; 
\echo      else strfind += "</li>" }
\echo   if ( obj.clas.f3 > 50000 ) strfind += "<li>Currently <b>OID of pg_class stands at " + Number(obj.clas.f3).toLocaleString("en-US") + "</b>. indicating the usage of temporary tables / High DDL activity </li>";
\echo   if (obj.meta.f1 > 15728640){
\echo     strfind += "<li>" + "The catalog metadata is :<b>" + bytesToSize(obj.meta.f1) + " For " + obj.meta.f3 + " objects. </b><a href='"+ docurl +"catalogbloat.html'> Details<a></li>"
\echo   }
\echo   if (obj.tbsp !== null && obj.tbsp.length > 0){
\echo     const result=obj.tbsp.map(function(item) { return item.tsname + ": " + item.location;}).join(", ");
\echo     strfind += "<li>Found additional <b>" + obj.tbsp.length + " tablespaces ("+ result +")</b> . <a href='"+ docurl +"tablespace.html'> Details<a></li>"
\echo   }
\echo  } 
\echo  if ( obj.tabs.f3 > 0 ) strfind += "<li> <b>No statistics available for " + obj.tabs.f3 + " tables/objects</b>, query planning can go wrong. <a href='"+ docurl +"missingstats.html'>Learn Details</a></li>";
\echo  if ( obj.tabs.f1 > 10000) strfind += "<li> There are <b>" + obj.tabs.f1 + " tables/objects</b> in the database. Only the biggest 10000 will be displayed in the <a href=#tabInfo >Tables</a> section. Avoid too many tables/objects in single database. <a href='"+ docurl +"table_object.html'>Learn Details</a></li>";
\echo  if (obj.ns !== null){
\echo    let tempNScnt = obj.ns.filter(n => n.nsname.indexOf("pg_temp") > -1).length + obj.ns.filter(n => n.nsname.indexOf("pg_toast_temp") > -1).length ;
\echo    strfind += "<li><b>" + (obj.ns.length - tempNScnt).toString()  + " Regular schema(s) and " + tempNScnt + " temporary schema(s)</b> in this database. <a href='"+ docurl +"schema.html'> Details<a></li>";
\echo   }
\echo  const sharedBuffers = params.find(p => p.param === "shared_buffers"); 
\echo  const hugePages = params.find(p => p.param === "huge_pages");
\echo  if ( sharedBuffers?.val > 2097152 && hugePages?.val !=  "on" ){
\echo     strfind += "<li><b>IMPORTANT : Enabling and enforcing huge_pages is essential for stability and reliability</b>. Especially when the system has shared_buffers of <b>"+ bytesToSize(sharedBuffers.val*8192) +"</b>.</b><a href='"+ docurl +"params/huge_pages.html'>Details<a></li>"
\echo  }
\echo  if (obj.locks.total_locks > 200 && obj.locks.max_possible_locks > 200) {
\echo   const highAlert = (obj.locks.total_locks * 10 > obj.locks.max_possible_locks) ? "<b>Which is high</b>" : ""; 
\echo   strfind += "<li>There are a total of <b>"+ obj.locks.total_locks +" locks</b> currently held by sessions "+ highAlert +". The system can support up to <b>" + obj.locks.max_possible_locks + "</b> locks. However it is important to know the nuances of its <a href='"+ docurl +"locks.html'>Details<a></li>";
\echo   }
\echo  if (mgrver > 18 && obj.locks.max_locks_by_a_pid > 64) strfind += "<li>There is a session holding <b>"+ obj.locks.max_locks_by_a_pid +" locks</b>. This is more than the default average of 64 locks per session. check <a href='"+ docurl +"params/max_locks_per_transaction.html'>max_locks_per_transaction</a></li>";
\echo  else if (mgrver <= 18 && obj.locks.max_locks_by_a_pid > 16) strfind += "<li>There is a session holding <b>"+ obj.locks.max_locks_by_a_pid +" locks</b>. This is more than the default average of 16 locks per session in PG version " + mgrver + ". Please consider upgrading to PG 18+ and check <a href='"+ docurl +"params/max_locks_per_transaction.html'>max_locks_per_transaction</a></li>";
\echo  if (obj.tabs.bloatTabNum > 0) strfind += "<li>Found <b>"+ obj.tabs.bloatTabNum +" bloated tables</b> in this database. This could affect performance. <a href='"+ docurl +"bloat.html'>Details</a></li>";
\echo  if (obj.tabs.f5 > 0) strfind += "<li>Found <b>"+ obj.tabs.f5 +" tables which could benefit from a lower FILLFACTOR</b> due to frequent updates which are not HOT. <a href='"+ docurl +"fillfactor.html'>Details</a></li>";
\echo  if (obj.glibc.libcs > 0) strfind += "<li>Detected <a href=#dbs><b>"+ obj.glibc.libcs +"  databases with glibc as default collation provider</b></a>. This could have considerable overhead <a href='"+ docurl +"glibc.html'>Details</a></li>";
\echo   document.getElementById("finditem").innerHTML += strfind;
\echo }
\echo function checkconns(){
\echo   tab=document.getElementById("tblcs");
\echo   tab.caption.innerHTML="<span>DB Connections</span>";
\echo   const trs=tab.rows
\echo   let nonssl=0;
\echo   for (var i=1;i<trs.length;i++){
\echo     tr=trs[i];
\echo     if (tr.cells[7].innerText > 0) nonssl += parseInt(tr.cells[7].innerText);
\echo     if (tr.cells[5].innerText > 20 && tr.cells[7].innerText/tr.cells[5].innerText > 0.5 ){
\echo       tr.cells[7].classList.add("warn");
\echo       tr.cells[7].title="Large precentage of unencrypted connections"
\echo     }
\echo   }
\echo   if (nonssl > 10) strfind += "<li>Number of unencrypted connections : <b>"+ nonssl +"</b></li>"
\echo   el=document.createElement("tfoot"); 
\echo   el.innerHTML = "<th colspan='7'>Active: "+ obj.sess.f1 +", Idle-in-transaction: " + obj.sess.f2 + ", Idle: " + obj.sess.f3 + ", Background: " + obj.sess.f4 + ", Workers: " + obj.sess.f5 + ", Total: " + obj.sess.f6 + "</th>";
\echo   tab.appendChild(el);
\echo }
\echo ["cpus","mem","strg","wrkld","flsys"].forEach(function(t) {document.getElementById(t).addEventListener("change", (event) => { getreccomendation(); })});
\echo function getreccomendation(){
\echo   totMem = document.getElementById("mem").value;
\echo   totCPU = document.getElementById("cpus").value;
\echo   wrkld = document.getElementById("wrkld").value;
\echo   flsys = document.getElementById("flsys").value;
\echo   trnsTimout = (wrkld === "oltp") ? 900 :
\echo             (wrkld === "olap") ? 18000 :
\echo             (wrkld === "mixed") ? 3600 : 900;
\echo   checkpars();
\echo   let reccomandations = document.getElementById("paramtune").children[1];
\echo   let reccos = "";
\echo   for (let item of params) {
\echo     if (typeof item.suggest != "undefined"){
\echo      reccos += "<li>" + item.param + " = " + item.suggest + "&emsp;<a href='"+ docurl +"params/" + item.param +".html'>#Explanation</a></li>"
\echo     }
\echo   }
\echo   reccomandations.innerHTML = reccos;
\echo }
\echo function flash(msg){
\echo   var el=document.createElement("div");
\echo   el.setAttribute("id", "cur");
\echo   el.setAttribute("style", "position: fixed;top: 50%;left: 50%;transform: translate(-50%, -50%);");
\echo   el.textContent = msg;
\echo   document.body.appendChild(el);
\echo   setTimeout(() => { el.remove();},2000);
\echo }
\echo function copyashtml(){
\echo   let elem = document.getElementById("paramtune");
\echo   let paramtune = elem.cloneNode(true);
\echo   paramtune.style="font-weight:initial;line-height:1.5em;background-color:#FAFFEA;border: 2px solid blue; border-radius: 5px; padding: 1em;box-shadow: 0px 20px 30px -10px grey";
\echo   navigator.clipboard.writeText(paramtune.outerHTML);
\echo   flash("Parameter recommendations are copied to clipboard as HTML code");
\echo }
\echo function copyrichhtml(){
\echo   let elem = document.getElementById("paramtune")
\echo   let paramtune = elem.cloneNode(true);
\echo   paramtune.style="font-weight:initial;line-height:1.5em;background-color:#FAFFEA;border: 2px solid blue; border-radius: 5px; padding: 1em;box-shadow: 0px 20px 30px -10px grey";
\echo   const clipboardItem = new ClipboardItem({	"text/plain": new Blob([paramtune.innerText],	{ type: "text/plain" }),
\echo               "text/html": new Blob([paramtune.outerHTML],{ type: "text/html" })});
\echo   navigator.clipboard.write([clipboardItem]);
\echo   flash("Parameter recommendations are copied to clipboard as HTML Rich object");
\echo }
\echo function bytesToSize(bytes,divisor = 1000) {
\echo   const sizes = ["B","KB","MB","GB","TB"];
\echo   if (bytes == 0) return "0B";
\echo   const i = parseInt(Math.floor(Math.log(bytes) / Math.log(divisor)), 10);
\echo   if (i === 0) return bytes + sizes[i];
\echo   return (bytes / (divisor ** i)).toFixed(1) + sizes[i]; 
\echo }
\echo function formatNumber(n) {
\echo   const ranges = [ {divisor: 1e9, suffix: " Billion"}, {divisor: 1e6, suffix: " Million"}, {divisor: 1e3, suffix: " Thousand"} ];
\echo   const range = ranges.find(r => n >= r.divisor);
\echo   return range ? (n/range.divisor).toFixed(1) + range.suffix : n.toString();
\echo };
\echo function setheadtip(th,tips){
\echo   for (i in tips) th.cells[i].title = tips[i];
\echo }
\echo function updateJson(jsonString, key, value) {
\echo   const jsonObject = JSON.parse(jsonString);
\echo   jsonObject[key] = value;
\echo   return JSON.stringify(jsonObject);
\echo }
\echo function DurationtoSeconds(duration){
\echo     let days=0,dayIdx
\echo     dayIdx=duration.indexOf("day")
\echo     if(dayIdx>0){
\echo       days=parseInt(duration.substring(0,dayIdx))
\echo       if(duration[dayIdx+4] == "s") dayIdx=dayIdx+5
\echo       else dayIdx=dayIdx+4
\echo       duration=duration.substring(dayIdx)
\echo     }
\echo     const [hours, minutes, seconds] = duration.split(":");
\echo     return days * 24 * 60 * 60 +(hours) * 60 * 60 + Number(minutes) * 60 + Number(seconds);
\echo };
\echo var paramDespatch = {
\echo   archive_mode : function(rowref){
\echo     val=rowref.cells[1];
\echo     if(obj.primary  == true && val.innerHTML == "off"){ val.classList.add("warn"); val.title="Primary server without WAL archiving configured. No PITR possible"}
\echo   },
\echo   archive_command : function(rowref) {
\echo     val=rowref.cells[1];
\echo     if (obj.params !== null && obj.params.f1 !== null && obj.params.f1.length > 0) { val.classList.add("warn"); val.title="archive_command won't be in-effect, because archive_library : " + obj.arclib + " is specified"  }
\echo     else if (val.innerText.includes("barman")){ strfind += "<li><b>Use of Barman is detected</b>. Please be aware of the possible risks, if <code>rsync</code> is used as backup_method. <a href='"+ docurl +"barman.html'> Details<a></li>"; }
\echo     else if (val.innerText.includes("cp ") || val.innerText.includes("rsync ")) { val.classList.add("warn"); strfind +="<li><b>Use of 'cp'/'rsync' command is detected in archive_commnad</b>, which is highly discouraged. Please use reliable backup tools for WAL archiving.<a href='"+ docurl +"cp.html'> Details<a></li></li>" }
\echo     else if (val.innerText.length < 5) {val.classList.add("warn"); val.title="A valid archive_command is expected for WAL archiving, unless archive library is used" ; }
\echo   },
\echo   autovacuum : function(rowref) {
\echo     val=rowref.cells[1];
\echo     if(val.innerText != "on") { 
\echo       val.classList.add("warn"); val.title="Autovacuum must be on" ;
\echo       let param = params.find(p => p.param === "autovacuum");
\echo       param["warn"] = "<b>Autovacuum is disabled</b>. This prevents essential maintenance, and can cause bloat and performance issues. Please enable autovacuum. <a href='"+ docurl +"params/autovacuum.html'>Details</a>";
\echo       param["suggest"] = "on";
\echo     }
\echo   },
\echo   autovacuum_vacuum_cost_delay: function(rowref) {
\echo     val=rowref.cells[1];
\echo     if(val.innerText > 20 || val.innerText == 0) { val.classList.add("warn"); val.title="Better to specify this with a value between 2 and 20 milliseconds" ;
\echo       let param = params.find(p => p.param === "autovacuum_vacuum_cost_delay");
\echo       param["suggest"] = "2";
\echo     }
\echo   },
\echo   autovacuum_max_workers : function(rowref) {
\echo     val=rowref.cells[1];
\echo     if(val.innerText > 3) { val.classList.add("warn"); val.title="High number of workers causes each workers to run slower because of the cost limit" ;
\echo       let param = params.find(p => p.param === "autovacuum_max_workers");
\echo       param["suggest"] = "3";
\echo     }
\echo   },
\echo   autovacuum_vacuum_cost_limit: function(rowref){
\echo     val=rowref.cells[1];
\echo     if(val.innerText > 800 || val.innerText == -1 ) { val.classList.add("warn"); val.title="Better to specify this with a value less than 800" }
\echo   },
\echo   autovacuum_freeze_max_age: function(rowref){
\echo     val=rowref.cells[1];
\echo     autovacuum_freeze_max_age = Number(val.innerText); 
\echo     if (autovacuum_freeze_max_age > 800000000) val.classList.add("warn");
\echo   },
\echo   bgwriter_lru_maxpages: function(rowref){
\echo     let param = params.find(p => p.param === "bgwriter_lru_maxpages");
\echo     if (typeof param["suggest"] != "undefined"){
\echo       val = val=rowref.cells[1];
\echo       val.classList.add("warn"); 
\echo       val.title="bgwriter_lru_maxpages is too low. Increase this to :" + param["suggest"];
\echo     }
\echo   },
\echo   checkpoint_completion_target: function(rowref){
\echo     val=rowref.cells[1];
\echo     if(val.innerText < 0.7) { val.classList.add("warn"); val.title="Low checkpoint_completion_target can cause I/O spikes during checkpoints" ;
\echo       let param = params.find(p => p.param === "checkpoint_completion_target");
\echo       param["suggest"] = "0.9";
\echo     }
\echo   },
\echo   checkpoint_timeout: function(rowref){
\echo     val=rowref.cells[1];
\echo     if(val.innerText < 1200) { val.classList.add("warn"); val.title="Too small gap between checkpoints"
\echo       let param = params.find(p => p.param === "checkpoint_timeout");
\echo       param["suggest"] = "1800";
\echo     }
\echo   },
\echo   client_connection_check_interval :function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "client_connection_check_interval");
\echo     param["suggest"] = "'" + trnsTimout/60 + "s'";
\echo     if(val.innerText == 0) { val.classList.add("warn"); val.title="It is highly recommended to set this to a value between 10 and 60 seconds to detect dead connections and prevent connection pool exhaustion" ;}
\echo   },
\echo   data_checksums: function(rowref){
\echo     val=rowref.cells[1];
\echo     if(val.innerText == "off") { val.classList.add("warn"); val.title="Data checksums are not enabled. This is highly recommended for data integrity" ;
\echo       let param = params.find(p => p.param === "data_checksums");
\echo       param["suggest"] = "on";
\echo     }
\echo   },
\echo   data_directory: function(rowref){
\echo     datadir=val.innerText;
\echo   },
\echo   deadlock_timeout: function(rowref){ val=rowref.cells[1]; val.classList.add("lime"); },
\echo   default_toast_compression: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "default_toast_compression");
\echo     if (val.innerText != "lz4") { val.classList.add("warn"); val.title="Better to use lz4 for TOAST compression";
\echo       param["suggest"] = "lz4";
\echo      }
\echo   },
\echo   effective_cache_size: function(rowref){ val=rowref.cells[1]; val.classList.add("lime"); val.title=bytesToSize(val.innerText*8192,1024); }, 
\echo   huge_pages: function(rowref){ 
\echo     val=rowref.cells[1]; 
\echo     if (val.innerText != "on" ) {
\echo       val.classList.add("warn");
\echo       val.title="Please configure TLBHugePages and set huge_pages=on. This is essential for stability and reliability";
\echo       let param = params.find(p => p.param === "huge_pages");
\echo       param["suggest"] = "on";
\echo     } else val.classList.add("lime"); 
\echo   },
\echo   huge_page_size: function(rowref){ val=rowref.cells[1]; val.classList.add("lime"); },
\echo   huge_pages_status: function(rowref){ val=rowref.cells[1]; if (val.innerText == "off") { val.classList.add("warn"); val.title="Huge pages are not used"; } 
\echo    else val.classList.add("lime"); },
\echo   hot_standby_feedback: function(rowref){ val=rowref.cells[1]; val.classList.add("lime"); },
\echo   idle_session_timeout:function(rowref){ 
\echo     val=rowref.cells[1]; 
\echo     if (val.innerText > 0) { val.classList.add("warn"); val.title="It is dangerous to use idle_session_timeout. Avoid using this"; 
\echo       let param = params.find(p => p.param === "idle_session_timeout");
\echo       param["suggest"] = "0";
\echo     }
\echo   },
\echo   idle_in_transaction_session_timeout: function(rowref){ 
\echo     val=rowref.cells[1]; 
\echo     if (val.innerText == 0){ val.classList.add("warn"); val.title="Highly suggestable to use atleast 5min to prevent application misbehaviour" }
\echo     let param = params.find(p => p.param === "idle_in_transaction_session_timeout");
\echo     param["suggest"] = "'5min'";
\echo   },
\echo   jit: function(rowref){ val=rowref.cells[1]; if (val.innerText=="on") { 
\echo     val.classList.add("warn");
\echo     val.title="Avoid JIT globally (Disable), Use only at smaller scope" 
\echo     let param = params.find(p => p.param === "jit");
\echo     param["suggest"] = "off";
\echo   }},
\echo   log_hostname: function(rowref){
\echo     val=rowref.cells[1];
\echo     if (val.innerText == "on"){
\echo     let param = params.find(p => p.param === "log_hostname");
\echo     val.classList.add("warn"); val.title="Unless you are particular about logging the hostnames, better to turn this off to avoid DNS lookup overhead";
\echo     param["suggest"] = "off";
\echo     }},
\echo   log_temp_files: function(rowref){
\echo     val = val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "log_temp_files");
\echo     if (typeof param["suggest"] != "undefined"){
\echo       val.classList.add("warn"); 
\echo       val.title="Heavy temporary file generation is detected. Consider setting log_temp_files=" + param["suggest"] ;
\echo     } else if ((param["val"] > -1)){
\echo       val.classList.add("lime");
\echo       val.title="log_temp_files is already set. Analyze PostgreSQL log for problematic SQLs. Adjust parameter value if required";
\echo     }
\echo   },
\echo   log_truncate_on_rotation: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "log_truncate_on_rotation");
\echo     if (val.innerText == "off")  param["suggest"] = "on";
\echo   },
\echo   log_lock_waits: function(rowref){
\echo     val=rowref.cells[1]; let param = params.find(p => p.param === "log_lock_waits");
\echo     if(val.innerText == "off") param["suggest"] = "on";
\echo   },
\echo   lock_timeout: function(rowref){
\echo     val=rowref.cells[1]; let param = params.find(p => p.param === "lock_timeout");
\echo     if(val.innerText == "0") param["suggest"] = "'1min'";
\echo   },
\echo   maintenance_work_mem: function(rowref){ val=rowref.cells[1]; val.classList.add("lime"); val.title=bytesToSize(val.innerText*1024,1024); },
\echo   max_connections: function(rowref){
\echo     val=rowref.cells[1];
\echo     val.title="Avoid value exceeding 10x of the CPUs"
\echo     let conns = params.find(p => p.param === "max_connections");
\echo     if( totCPU > 0 ){
\echo       if(val.innerText > 10 * totCPU) { 
\echo         val.classList.add("warn"); val.title="If there is only " + totCPU + " CPUs, max_connections above " + 10*totCPU + " Is not recommendable for performance and stability";
\echo         conns["suggest"] = 10 * totCPU;
\echo       }else { val.classList.remove("warn"); val.classList.add("lime");
\echo         conns["suggest"] = 10 * totCPU;
\echo       }
\echo     } else if (val.innerText > 500) val.classList.add("warn")
\echo       else val.classList.add("lime")
\echo   },
\echo   max_locks_per_transaction: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "max_locks_per_transaction");
\echo     if (obj.locks.max_locks_by_a_pid > 512 && val.innerText < 1024) { val.classList.add("warn"); val.title="max_locks_per_transaction is low for the current workload. Consider increasing it to at least 1024"; param["suggest"] = "1024"; }
\echo     else if (obj.locks.max_locks_by_a_pid > 256 && val.innerText < 512) { val.classList.add("warn"); val.title="max_locks_per_transaction is low for the current workload. Consider increasing it to at least 512"; param["suggest"] = "512"; }
\echo     else if (obj.locks.max_locks_by_a_pid > 128 && val.innerText < 256) { val.classList.add("warn"); val.title="max_locks_per_transaction is low for the current workload. Consider increasing it to at least 256"; param["suggest"] = "256"; }
\echo     else if (obj.locks.max_locks_by_a_pid > 64 && val.innerText < 128) { val.classList.add("warn"); val.title="max_locks_per_transaction is low for the current workload. Consider increasing it to at least 128"; param["suggest"] = "128"; }
\echo     else { val.classList.remove("warn"); val.classList.add("lime"); delete param["suggest"]; }
\echo   },
\echo   max_standby_archive_delay: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "max_standby_archive_delay");
\echo     if (val.innerText > 300000){  val.classList.add("lime"); param["suggest"] = "30000"; val.title="max_standby_archive_delay is too high. could result in replication deylay";}
\echo     else if (val.innerText < 30000){ val.classList.add("warn"); param["suggest"] = "30000"; val.title="max_standby_archive_delay is low. could result in query cancellation";}
\echo   },
\echo   max_standby_streaming_delay: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "max_standby_streaming_delay");
\echo     if (val.innerText > 300000){ param["suggest"] = "30000"; val.classList.add("lime"); val.title="max_standby_streaming_delay is too high. could result in replication deylay";}
\echo     else if (val.innerText < 30000){ val.classList.add("warn"); param["suggest"] = "30000"; val.title="max_standby_streaming_delay is low. could result in query cancellation";}
\echo   },
\echo   max_wal_size: function(rowref){
\echo     val=rowref.cells[1];
\echo     val.title=bytesToSize(val.innerText*1024*1024,1024);
\echo     let param = params.find(p => p.param === "max_wal_size");
\echo     if ( obj.sumry != null){
\echo     let maxwal = obj.sumry.f2  > obj.sumry.f3  ? obj.sumry.f2  : obj.sumry.f3;
\echo     if(val.innerText < maxwal/1048576) { val.classList.add("warn"); val.title += ",Too low compared to WAL generation rate" 
\echo       param["suggest"] = "'"+ Math.ceil( maxwal/ 1073741824  / 10) * 10 + "GB'" ; 
\echo     }
\echo     }
\echo     if(val.innerText < 8192) { val.classList.add("warn"); val.title += ",Too low for production use" 
\echo       param["suggest"] = "8192";
\echo     }
\echo     else val.classList.add("lime");
\echo   },
\echo   min_wal_size: function(rowref){
\echo     val=rowref.cells[1];
\echo     val.title=bytesToSize(val.innerText*1024*1024,1024);
\echo     let param = params.find(p => p.param === "min_wal_size");
\echo     if ( obj.sumry != null){
\echo     let maxwal = obj.sumry.f2  > obj.sumry.f3  ? obj.sumry.f2  : obj.sumry.f3;
\echo     if(val.innerText < maxwal/1048576) { val.classList.add("warn"); val.title += ",Too low compared to WAL generation rate" 
\echo       param["suggest"] = "'"+ Math.ceil( maxwal/ 1073741824  / 10) * 10 / 2 + "GB'" ; 
\echo     }
\echo     }
\echo     if(val.innerText < 2048) { val.classList.add("warn"); val.title += ",Too low for production use" 
\echo       param["suggest"] = "'2GB'";
\echo     }
\echo     else val.classList.add("lime");
\echo   },
\echo   parallel_leader_participation: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "parallel_leader_participation");
\echo     if (wrkld == "oltp" && val.innerText == "off") param["suggest"] = "on";
\echo     else if (wrkld == "olap" && val.innerText == "on") param["suggest"] = "off" ;
\echo     else delete param["suggest"];
\echo   },
\echo   random_page_cost: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "random_page_cost");
\echo     let strg = document.getElementById("strg").value;
\echo   if ( strg == "ssd" ){
\echo     if (val.innerText > 1.2){param["suggest"] = "1.1";   val.classList.add("warn");}
\echo     else val.classList.add("lime");
\echo   } else if ( strg == "san" ){
\echo     if (val.innerText > 1.5){ param["suggest"] = "1.5";   val.classList.add("warn");}
\echo     else val.classList.add("lime");
\echo   } else { param["suggest"] = "4"; val.classList.add("lime")}; 
\echo   },
\echo   wal_keep_size: function(rowref){
\echo     val=rowref.cells[1];
\echo     val.title=bytesToSize(val.innerText*1024*1024,1024);
\echo     val.classList.add("lime");
\echo   },
\echo   seq_page_cost: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "seq_page_cost");
\echo     if (val.innerText != 1){ 
\echo       param["suggest"] = "1"; val.classList.add("warn"); val.title="Avoid changing seq_page_cost value to anything other than 1, unless there is an unavoidable reason"; 
\echo       param["warn"] = "seq_page_cost is specified as <b>" + val.innerText + "</b>. " + val.title; 
\echo     }
\echo   },
\echo   server_version: function(rowref){
\echo     val=rowref.cells[1];
\echo     let setval = val.innerText.split(" ")[0]; mgrver=setval.split(".")[0];
\echo     let sver_ver = params.find(p => p.param === "server_version");
\echo     if ( mgrver < Math.trunc(meta.pgvers[0])){
\echo       val.classList.add("warn"); val.title="PostgreSQL Version is outdated (EOL) and not supported";
\echo       sver_ver["warn"] = "<b>Obsolete (End-of-Life) and Unsupported Version: PostgreSQL " + setval + ". IMPORTANT: Security vulnerabilities and bugs in obsolete versions won't be fixed.</b> <a href=https://why-upgrade.depesz.com/show?from="+setval+"&to="+ meta.pgvers.pop() + ">Understand the risk</a> ";
\echo     } else {
\echo       meta.pgvers.forEach(function(t){
\echo         if (Math.trunc(setval) == Math.trunc(t)){
\echo           if (t.split(".")[1] - setval.split(".")[1] > 0 ) { val.classList.add("warn"); val.title = t.split(".")[1] - setval.split(".")[1] + " Pending minor version udpate(s)."; 
\echo            sver_ver["warn"] = "PostgreSQL <b>Version"+ val.innerText +"." + "</b>";
\echo            if (val.title.length > 0) sver_ver["warn"] += " <b>IMPORTANT: " + val.title + " Database is out of all major compliances and under <a href=https://why-upgrade.depesz.com/show?from="+setval+"&to="+t+">high risk</b></a>";
\echo           }
\echo         }
\echo       })  
\echo     }
\echo     if(val.classList.length < 1) val.classList.add("lime"); 
\echo   },
\echo   shared_buffers: function(rowref){
\echo     val=rowref.cells[1];
\echo     val.classList.add("lime"); val.title=bytesToSize(val.innerText*8192,1024);
\echo     let param = params.find(p => p.param === "shared_buffers");
\echo     if (val.innerText > 16384 && totMem == 8 ) {
\echo       totMem = Math.ceil(val.innerText * 8 * 4 / 1048576); 
\echo     } else if (val.innerText == 16384){ 
\echo       param["suggest"] = "'"+ totMem*0.25 + "'";
\echo     }
\echo     if(parseFloat(document.getElementById("mem").value) != totMem ){
\echo       document.getElementById("mem").value = totMem;
\echo       document.getElementById("cpus").value = Math.ceil(totMem/4);
\echo       console.log("Memory is updated to " + totMem + "GB and CPU to " + Math.ceil(totMem/4));
\echo     }
\echo     if( totMem > 0 && ( totMem < val.innerText*8*0.2/1048576 || totMem > val.innerText*8*0.3/1048576 ))
\echo       { 
\echo       val.classList.add("warn"); val.title="Approx. 25% of available memory is recommended, current value of " + bytesToSize(val.innerText*8192,1024) + " appears to be off"; 
\echo       param["suggest"]= "'"+ totMem*0.25 + "GB'";
\echo       }
\echo   },
\echo   shared_preload_libraries: function(rowref){
\echo     val=rowref.cells[1];
\echo     if (val.innerText.length > 0 ){
\echo       const elements = val.innerText.split(",");
\echo       if (elements.length > 2) { val.classList.add("warn"); val.title="Too many extension libraries loaded. It could affect the performance" }
\echo       if (elements.includes("repmgr")) strfind += "<li><b>Use of repmgr is found.</b> Please consider a more reliable HA framework <a href='"+ docurl +"ha.html'>Details</a></li>" 
\echo     }
\echo   },
\echo   statement_timeout : function(rowref){
\echo     val=rowref.cells[1];
\echo     if( val.innerText == 0 ){
\echo       let tmout = params.find(p => p.param === "statement_timeout");
\echo       tmout["suggest"] = "'" + Math.round(trnsTimout / 2) + "s'";
\echo       val.classList.add("warn"); val.title="It is important to set a value globally to avoid long running sessions and associated problems. Please see the the parameter recommendation section"
\echo     }
\echo   },
\echo   synchronous_commit: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "synchronous_commit");
\echo     let syncStnby = params.find(p => p.param === "synchronous_standby_names")
\echo     if (val.innerText == "on" && syncStnby !== undefined && syncStnby.val.trim().length > 0){
\echo       val.classList.remove("lime");
\echo       val.classList.add("warn"); 
\echo       val.title="synchronous_standby_names is set with synchronous_commit=on, resulting globally synchronous mode. This can cause session hangs, temporary stalls and poor performance. Allow specific sessions or transaction to opt-in for synchronous commit";
\echo       param["suggest"] = "local";
\echo     } else val.classList.add("lime");
\echo    },
\echo   synchronous_standby_names: function(rowref){
\echo     val=rowref.cells[1];
\echo     let syncCommit = params.find(p => p.param === "synchronous_commit") 
\echo     if (val.innerText.trim().length > 0 && syncCommit.val == "on"){ val.classList.add("warn"); val.title="Synchronous Standby can cause session hangs, and poor performance"; 
\echo       let param = params.find(p => p.param === "synchronous_standby_names");
\echo       param["warn"] = "<b>synchronous_standby_names</b> is set and <b>synchronous_commit=on</b>, resulting globally synchronous mode. This can cause session hangs, temporary stalls and poor performance.<br/> Consider using asynchronous replication only if its unavoidable and with a limited scope. <a href='"+ docurl +"params/synchronous_standby_names.html'> Details<a>";
\echo       evalParam("synchronous_commit"); 
\echo     }
\echo   },
\echo   track_io_timing: function(rowref){
\echo     val=rowref.cells[1];
\echo     if (val.innerText == "off"){
\echo       val.classList.add("warn"); val.title="There is no good reason for track_io_timing to be off on any modern hardware. It is recommended to be on";
\echo       let param = params.find(p => p.param === "track_io_timing");
\echo       param["suggest"] = "on";
\echo     }
\echo   },
\echo   transaction_timeout: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "transaction_timeout");
\echo     param["suggest"] = "'" + trnsTimout + "s'";
\echo     if(val.innerText == 0) { val.classList.add("warn"); val.title="Avoid disabling transaction_timeout to prevent hangs, sometimes cascaded hangs";}
\echo   },
\echo   wal_compression: function(rowref){
\echo     val=rowref.cells[1]; val.classList.add("lime");
\echo     if(totCPU > 3){
\echo       if (val.innerText == "off") { val.classList.add("warn"); val.title="Consider enabling wal_compression for better performance" 
\echo         let param = params.find(p => p.param === "wal_compression");
\echo         param["suggest"] = "'on'";
\echo         if (mgrver >= 15) {
\echo           param["warn"] = "<b>wal_compression is '"+ val.innerText+"' on PostgreSQL "+ mgrver +".</b> 'lz4' or 'zstd' is recommended, if available. <a href='"+ docurl +"params/wal_compression.html'> Details<a>"
\echo           param["suggest"] = "'lz4'";
\echo         }
\echo       }
\echo     }
\echo   },
\echo   wal_init_zero: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "wal_init_zero");
\echo     if (flsys == "cow" && val.innerText == "on") { 
\echo       val.classList.add("warn"); val.title="wal_init_zero is not recommended for Copy-on-Write filesystems (like ZFS, BTRFS, etc).";
\echo       param["suggest"] = "off";
\echo     } else if (flsys == "rglr" && val.innerText == "off") { 
\echo       val.classList.add("warn"); val.title="wal_init_zero is recommended for regular filesystems (like ext4, xfs, etc).";
\echo       param["suggest"] = "on";
\echo     } else {
\echo       val.classList.remove("warn");
\echo       delete param["suggest"]
\echo     }
\echo   },
\echo   wal_recycle: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "wal_recycle");
\echo     if (flsys == "cow" && val.innerText == "on") { 
\echo       val.classList.add("warn"); val.title="wal_recycle is not recommended for Copy-on-Write filesystems (like ZFS, BTRFS, etc).";
\echo       param["suggest"] = "off";
\echo     } else if (flsys == "rglr" && val.innerText == "off") { 
\echo       val.classList.add("warn"); val.title="wal_recycle is recommended for regular filesystems (like ext4, xfs, etc).";
\echo       param["suggest"] = "on";
\echo     } else {
\echo       val.classList.remove("warn");
\echo       delete param["suggest"]
\echo     }
\echo   },
\echo   wal_sync_method: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "wal_sync_method");
\echo     if (val.innerText != "fdatasync" && val.innerText != "open_datasync"){ 
\echo         val.classList.add("warn"); val.title="'fdatasync' is recommended for wal_sync_method, unless there is a specific reason to use others";
\echo         param["suggest"] = "fdatasync";
\echo     } else val.classList.add("lime");
\echo   },
\echo   work_mem: function(rowref){
\echo     val=rowref.cells[1];
\echo     val.title=bytesToSize(val.innerText*1024,1024) ;
\echo     if(val.innerText > 98304){ val.classList.add("warn"); val.title += ", Avoid global settings above 64MB to avoid memory related issues"  }
\echo     else val.classList.add("lime");
\echo     let conns = params.find(p => p.param === "max_connections");
\echo     let wmem = params.find(p => p.param === "work_mem");
\echo     if ( totMem > 0.2 && conns.val > 1){
\echo       wmem["suggest"] = "'" + Math.min(parseInt(totMem*1024/(5*parseInt(conns.val)) + 4 ),64) + "MB'";
\echo     }
\echo   },
\echo   wal_sender_timeout: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "wal_sender_timeout");
\echo     if(val.innerText == 0) { val.classList.add("warn"); val.title="Avoid disabling wal_sender_timeout to prevent hangs, sometimes cascaded hangs";
\echo       param["suggest"] = "'1min'";
\echo     }
\echo   },
\echo   zero_damaged_pages: function(rowref){
\echo     val=rowref.cells[1];
\echo     let param = params.find(p => p.param === "zero_damaged_pages");
\echo     if(val.innerText == "on") { val.classList.add("warn"); val.title="zero_damaged_pages should be off to avoid data corruption going unnoticed";
\echo       param["suggest"] = "off";
\echo       param["warn"] = "<b>zero_damaged_pages is 'on'</b>. This setting can lead to silent data loss by replacing corrupted pages with zeroed pages. It is strongly recommended to set this parameter to 'off' to ensure data integrity.";
\echo     }
\echo     }, 
\echo   default : function(rowref) {} 
\echo };
\echo var evalParam = function(param,rowref = null) {
\echo   if (rowref != null && rowref.id == "") rowref.id=param;  
\echo   else rowref = document.getElementById(param); 
\echo   if (rowref == null) return;
\echo   if (paramDespatch.hasOwnProperty(param)){ 
\echo     let paramJson = {}; paramJson["param"] = param; paramJson["val"] = rowref.cells[1].innerText;
\echo     params.push(paramJson);   
\echo     paramDespatch[param](rowref);  
\echo    }
\echo }
\echo function checkpars(){
\echo   tab=document.getElementById("params")
\echo   tab.caption.innerHTML="<span>Parameters</span>"
\echo   trs=tab.rows
\echo   if (document.getElementById("params").rows.length > 1)
\echo     for(var i=1;i<trs.length;i++)  evalParam(trs[i].cells[0].innerText,trs[i]); 
\echo   else { strfind += "<li><b>PARTIAL DATA COLLECTION. MAKE SURE TO RUN gather.sql SCRIPT USING AN ACCOUNT WITH THE REQUIRED PERMISSIONS AND WAIT FOR COMPLETION</b></li>"; return 1; }
\echo  }
\echo function aged(cell){
\echo  if(cell.innerHTML > autovacuum_freeze_max_age && cell.innerHTML > 200000000 ){ cell.classList.add("warn"); cell.title =  Number(cell.innerText).toLocaleString("en-US"); }
\echo }
\echo function checktabs(){
\echo   const startTime =new Date().getTime();
\echo   tab=document.getElementById("tabInfo")
\echo   tab.caption.innerHTML="<span>Tables</span> in '" + obj.dbts.f1 + "' DB. <a href="+ docurl +"tableinfo.html>🗎</a>"; 
\echo   const trs=tab.rows
\echo   const len=trs.length;
\echo   const days = obj.dbts.f4;
\echo   let bloatTabTot = 0;
\echo   let bloatTotSize = 0;
\echo   let TotAllTabSize=0;
\echo   let TotTabIndSize=0;
\echo   let amid = obj.am.find(el => el.amname === "tde_heap")?.amoid ?? null;
\echo   setheadtip(trs[0],["Table Name and its OID","","Namespace / Schema OID","Bloat in Percentage","No. Live Rows/Tuples","No. Dead Rows/Tuples","Dead/Live ratio","Table (main fork) size in bytes",
\echo   "Total Table size (All forks + TOAST) in bytes","Total Table size + Associated Indexes size in bytes","Age of main relation","","","Number of Vacuums per day","","Size of TOAST and its index",
\echo    "Age of TOAST","Age of Table & TOAST","Number of Blocks Read/Fetched","Cache hit while reading","Time of last usage"]);
\echo   [10,16,17].forEach(function(num){trs[0].cells[num].title+=". (Age of unfrozen tuple. Indication of the need for VACUUM FREEZE). Current autovacuum_freeze_max_age=" + autovacuum_freeze_max_age.toLocaleString("en-US")})
\echo   for(var i=1;i<len;i++){
\echo     tr=trs[i]; let TotTab=tr.cells[8]; TotTabSize=Number(TotTab.innerHTML); TabInd=tr.cells[9]; TabIndSize=(TabInd.innerHTML);
\echo     if(TotTabSize > 5000000000 ) { TotTab.classList.add("lime"); TotTab.title = bytesToSize(TotTabSize) + "\nBig Table, Consider Partitioning, Archive+Purge"; 
\echo     } else TotTab.title=bytesToSize(TotTabSize);
\echo     if( TabIndSize > 2*TotTabSize && TotTabSize > 2000000 ){ TabInd.classList.add("warn"); TabInd.title="Indexes of : " + bytesToSize(TabIndSize-TotTabSize) + " is " + ((TabIndSize-TotTabSize)/TotTabSize).toFixed(2) + "x of Table " + bytesToSize(TotTabSize) + "\n Total : " + bytesToSize(TabIndSize)
\echo     } else TabInd.title=bytesToSize(TabIndSize); 
\echo     TotAllTabSize += Number(TotTabSize);
\echo     if (TabIndSize > 10000000000) TabInd.classList.add("lime");
\echo     TotTabIndSize += Number(TabIndSize);
\echo     let o=tr.cells[1].textContent.split(",");
\echo     if (o[12] == amid) { tr.cells[0].textContent += " 🔐" }
\echo     if (tr.cells[3].textContent >0 && TabIndSize > 0) { bloatTotSize += TabIndSize * (tr.cells[3].textContent / 100) }
\echo     if (tr.cells[3].textContent > 20 && TabIndSize > 5242880) { tr.cells[3].classList.add("warn"); bloatTabTot++; }
\echo     if (tr.cells[13].textContent / days > 12){ tr.cells[13].classList.add("warn");  tr.cells[13].title="Too frequent vacuum runs : " + Math.round(tr.cells[13].textContent / days) + "/day"; }
\echo     if (tr.cells[15].textContent > 10000) { 
\echo       tr.cells[15].title=bytesToSize(Number(tr.cells[15].textContent)); 
\echo       if (tr.cells[15].textContent > 10737418240) tr.cells[15].classList.add("warn")
\echo       else tr.cells[15].classList.add("lime")
\echo     }
\echo     aged(tr.cells[10]);
\echo     aged(tr.cells[16]);
\echo     aged(tr.cells[17]);
\echo     if (tr.cells[18].textContent / days > 262144 ){ 
\echo       tr.cells[18].classList.add("lime"); 
\echo       tr.cells[18].title="High Utilization : " + bytesToSize(Math.round(tr.cells[18].textContent * 8192 / days)) + "/day"; 
\echo       if(tr.cells[19].textContent < 40 ){ tr.cells[19].classList.add("warn"); tr.cells[19].title="Poor cache hit ratio, Results in high DiskReads"; }
\echo       else if (tr.cells[19].textContent < 70) tr.cells[19].classList.add("lime");
\echo      }
\echo   }
\echo   var el=document.createElement("tfoot");
\echo   el.innerHTML = "<th colspan=6> Total Bloat Estimate = "+ bytesToSize(bloatTotSize) +" </th><th></th><th>Totals ➔</th><th>"+ bytesToSize(TotAllTabSize) +"</th><th>"+ bytesToSize(TotTabIndSize) +" </th><th colspan=11></th>";
\echo   tab.appendChild(el);
\echo const endTime = new Date().getTime();
\echo obj.tabs.bloatTabNum = bloatTabTot;
\echo console.log("time taken for checktabs :" + (endTime - startTime));
\echo }
\echo function checktabPart(){
\echo   const tab=document.getElementById("tabPart");
\echo   tab.caption.innerHTML="<span>Partitioned Tables</span> in '" + obj.dbts.f1 + "' DB";
\echo   if (tab.rows.length < 2){ tab.tBodies[0].innerHTML="No Partitioned tables found."; return;}
\echo   const trs=tab.rows
\echo   setheadtip(trs[0],["Partitioned Table Name","","Type of Partitioning (Declerative vs Inheritance)","No. of Partitions","Total Table Size","Total Index Size","Precentate of fetches coming from a single partition (bigger the better)"]);
\echo   const len=trs.length;
\echo   if (len > 4) strfind += "<li><b>"+ (len-1).toString() +" Partitioned Tables found.</b> Please check the partitioning strategy and its effectiveness. <a href='"+ docurl +"partition.html'>Details</a></li>"
\echo   for(var i=1;i<len;i++){
\echo     tr=trs[i];
\echo     if (tr.cells[3].innerText > 16 ) { tr.cells[3].classList.add("lime"); tr.cells[3].title = "Ensure proper partition pruning in SQL statements"; 
\echo     } else if (tr.cells[3].innerText == 0 ) { tr.cells[3].classList.add("warn"); tr.cells[3].title = "No Partitions found"; }
\echo     if (tr.cells[4].innerText/tr.cells[3].innerText > 5368709120) { tr.cells[4].classList.add("warn"); tr.cells[4].title = "Average per partition size is :" + bytesToSize(tr.cells[4].innerText/tr.cells[3].innerText) ; }
\echo   }
\echo }
\echo function checkdbs(){
\echo   const trs=document.getElementById("dbs").rows
\echo   const len=trs.length;
\echo   let aborts=[]; 
\echo   let strtmp=""; 
\echo   setTitles(trs[0],["Database Name","","Avg. No. of commits per day","Avg. No. of Aborts/Rollbacks per day","Avg. DML Operations per day","Cache Hit Ratio (%)","Avg. No. Temp files generated per day","Avg Temp File Size in bytes per day","Database size in bytes","Age of unfrozen tuples in database"]);
\echo   for(var i=1;i<len;i++){
\echo     tr=trs[i];
\echo     if(obj.dbts !== null && tr.cells[0].innerHTML == obj.dbts.f1){ 
\echo       tr.cells[0].classList.add("lime");
\echo       if (obj?.meta?.f2 != null && obj.meta.f2 < tr.cells[8].innerText){
\echo          strfind += "<li><b>Total size of all objects in database is : " + bytesToSize(obj.meta.f2) + ". However, the database occupies " + bytesToSize(tr.cells[8].innerText) + "</b>. This possibly indicates orphaned objects. <a href='"+ docurl +"orphanfiles.html'> Details<a></li>"
\echo           tr.cells[8].classList.add("high"); tr.cells[8].title="Database size mismatch. Size of all objects is " + bytesToSize(obj.meta.f2) + ", but database size is " + bytesToSize(tr.cells[8].innerText) ;
\echo          }
\echo     }
\echo     if(tr.cells[3].innerHTML > 4000){ tr.cells[3].classList.add("warn"); tr.cells[3].title = "High number of transaction aborts/rollbacks. Please inspect PostgreSQL logs"; 
\echo      aborts.push(tr.cells[0].innerHTML)
\echo      }
\echo     [7,8].forEach(function(num) {  if (tr.cells[num].innerText > 1048576) { if(tr.cells[num].classList.length < 1) tr.cells[num].classList.add("lime"); } });
\echo     if(tr.cells[7].innerHTML > 50000000000) {  
\echo       tr.cells[7].classList.remove("lime"); tr.cells[7].classList.add("warn"); 
\echo       let str = " temp file generation per day!. This can cause I/O performance issues. " 
\echo       let param = params.find(p => p.param === "log_temp_files");
\echo       if ( param && param["val"] == -1 ) { 
\echo         param["suggest"] = "'100MB'"; 
\echo         str += "Consider setting log_temp_files=" + param["suggest"] + " to collect the problematic SQL statements to PostgreSQL logs";
\echo       }else{
\echo         str += "log_temp_files is already enabled. Analyze the PostgreSQL logs to check the problematic SQL statements";
\echo       }
\echo       evalParam("log_temp_files");
\echo       if (strtmp != "") strtmp+= ","
\echo       strtmp +=  bytesToSize(tr.cells[7].innerText) +"/day on "+tr.cells[0].innerHTML; 
\echo       tr.cells[7].title += str;
\echo     }
\echo     totdb=totdb+Number(tr.cells[8].innerText);
\echo     aged(tr.cells[9]);
\echo   }
\echo   if (aborts.length >0) 
\echo    strfind += "<li>High number of transaction aborts/rollbacks in databases : <b>" + aborts.toString() + "</b>, please inspect PostgreSQL logs for more details</li>" ; 
\echo   if (strtmp != "") strfind += "<li>High temp file generation : <b>" + strtmp + "</b></li>"; 
\echo   var el=document.createElement("tfoot");
\echo   el.innerHTML = "<th colspan='9'>**Averages are Per Day. Total size of "+ (document.getElementById("dbs").tBodies[0].rows.length - 1) +" DBs : "+ bytesToSize(totdb) +"</th>";
\echo   dbs=document.getElementById("dbs");
\echo   dbs.appendChild(el);
\echo }
\echo function checkextn(){
\echo   const tab=document.getElementById("tblextn");
\echo   tab.caption.innerHTML="<span>Extensions</span> in '" + obj.dbts.f1 + "' DB" 
\echo   const trs=tab.rows
\echo   const len=trs.length;
\echo   let riskyExtn=[];
\echo   if (len > 4) strfind += "<li><b>"+ (len-1).toString() +" Additional Extensions found.</b> Extensions can cause considerable overhead and performance degradataion. <a href='"+ docurl +"extensions.html'>Details</a></li>"
\echo   for(var i=1;i<len;i++){
\echo     tr=trs[i];
\echo     if (meta.riskyExtn.includes(tr.cells[1].innerHTML)){ tr.cells[1].classList.add("warn"); tr.cells[1].title = "Risky to use in mission critical systems without support aggrement. Crashes are reported" ; }
\echo     else if (!meta.commonExtn.includes(tr.cells[1].innerHTML)) tr.cells[1].classList.add("lime");
\echo   }
\echo }
\echo function checkusers(){
\echo   tab=document.getElementById("tblusr");
\echo   tab.caption.innerHTML="<span>Users/Roles</span>  and connections"
\echo   const trs=tab.rows
\echo   let supr=0;
\echo   for (var i=1;i<trs.length;i++){
\echo     tr=trs[i];
\echo     if(tr.cells[2].innerText == "t"){
\echo       tr.cells[2].classList.add("lime");
\echo       tr.cells[2].title =  "Super User"
\echo       supr++;
\echo     }
\echo     if(tr.cells[5].innerText == "MD5"){
\echo       tr.cells[5].classList.add("warn");
\echo       tr.cells[5].title="Consider switching to SCRAM for better security whever possible"
\echo     }
\echo   }
\echo   if (supr > 2 ) strfind += "<li>There are <b>" + supr + " Super user accounts</b>, consider this from the security standpoint</li>"
\echo }
\echo function checkhba(){
\echo   tab=document.getElementById("tblhba");
\echo   tab.caption.innerHTML="<span>HBA rules</span> analysis for security"
\echo   const trs=tab.rows
\echo   let shadowed=0,errs=0;
\echo   for (var i=1;i<trs.length;i++){
\echo     tr=trs[i];
\echo     if (!["::1","127.0.0.1","","samehost"].includes(tr.cells[4].innerText.trim()) && tr.cells[8].innerText.trim() != "reject" ){
\echo       if(tr.cells[7].innerText == "IPv4"){
\echo         if(tr.cells[5].innerText < 24){ 
\echo           tr.cells[5].classList.add("warn");
\echo           tr.cells[5].title="Avoid keeping the subnet mask wide open"
\echo         } else if(tr.cells[5].innerText < 32) tr.cells[5].classList.add("lime")
\echo         if(tr.cells[8].innerText == "md5"){
\echo           tr.cells[8].classList.add("warn");
\echo           tr.cells[8].title="Consider switching to SCRAM (scram-sha-256) for better security whever possible"
\echo         }else if(tr.cells[8].innerText == "trust"){
\echo           tr.cells[8].classList.add("warn");
\echo           tr.cells[8].title="Avoid blindly trusting connection from outside"
\echo         }
\echo       }
\echo       if(tr.cells[4].innerText == "all"){
\echo           tr.cells[4].classList.add("warn");
\echo           tr.cells[4].title="Avoid allowing connetions from all addresses"
\echo       } else tr.cells[4].classList.add("lime")
\echo     }
\echo     if (tr.cells[9].innerText.trim() != ""){
\echo       tr.cells[9].classList.add("high");
\echo       tr.title="Error in this rule. " + tr.cells[9].innerText.trim();
\echo       errs++;
\echo     }
\echo     if(tr.cells[11].innerText.trim() != ""){
\echo       tr.cells[11].classList.add("warn");
\echo       tr.cells[0].classList.add("high");
\echo       tr.title="This rule is in shadow of the previous rule(s) and will never be used"
\echo       shadowed++;
\echo     }
\echo     if(tr.cells[12].innerText.trim() > 256){
\echo       tr.cells[12].classList.add("warn");
\echo       tr.title="This rule is applicable to more than 256 addresses, which is not recommended for security reasons"
\echo       shadowed++;
\echo     }
\echo   }
\echo   if (shadowed > 0) strfind += "<li><b>" + shadowed + " shadowed HBA rules detected</b>, which will never be used. Please review the rules for pg_hba carfully and remove the shadowed ones. Refer <a href=#tblhba>HBA rules</a> section</li>";
\echo   if (errs > 0) strfind += "<li><b>" + errs + " erroneous HBA rules detected</b>, please review the rules for pg_hba carfully and fix the errors. Refer <a href=#tblhba>HBA rules</a> section</li>";
\echo }
\echo function checkshmem(){
\echo   tab=document.getElementById("tblshmem");
\echo   tab.caption.innerHTML="<span>Top Shared Memory</span>"
\echo   console.log("Shared Memory Allocations : " + (tab.rows.length - 1));
\echo }
\echo const getCellValue = (tr, idx) => tr.children[idx].innerText || tr.children[idx].textContent;
\echo const comparer = (idx, asc) => (a, b) => ((v1, v2) =>   v1 !== "" && v2 !== "" && !isNaN(v1) && !isNaN(v2) ? v1 - v2 : v1.toString().localeCompare(v2))(getCellValue(asc ? a : b, idx), getCellValue(asc ? b : a, idx));
\echo document.querySelectorAll("th").forEach(th => th.addEventListener("click", (() => {
\echo   const table = th.closest("table");
\echo   th.style.cursor = "progress";
\echo   var el=document.createElement("div");
\echo   el.setAttribute("id", "cur");
\echo   if (this.asc) el.textContent = "⬆";
\echo   else el.textContent = "⬇";
\echo   th.appendChild(el);
\echo   setTimeout(() => { el.remove();},1000);
\echo   setTimeout(function (){
\echo   Array.from(table.querySelectorAll("tr:nth-child(n+2)")).sort(comparer(Array.from(th.parentNode.children).indexOf(th), this.asc = !this.asc)).forEach(tr => table.appendChild(tr) );
\echo   setTimeout(function(){th.style.cursor = "pointer";},10);
\echo   },50);
\echo })));
\echo function dbsdtls(e){
\echo   let td = e.target;
\echo   if (e.target.matches("tr td:first-child")){
\echo   th = e.target.parentNode;  
\echo   let o=th.cells[1].innerText.split(",");
\echo   let str= th.cells[0].classList.contains("lime")?" (pg_gather connected)<br/>":"" 
\echo   return "<b>" + th.cells[0].innerText + "</b>" + str + 
\echo    "<c> Inserts per day : " + o[0] + "</c><c>Updates per day : " + o[1] + "</c><c>Deletes per day : " 
\echo    + o[2] + "</c><c>Stats Reset : " + o[3] + "</c><c>DB oid(dbid) :" + o[4] + "</c><c>Multi Txn Id Age :" + o[5] + "</c>" 
\echo    + "<c>Encoding : " + o[6] + "</c><c>Collation : " + o[7] + " - " + (o[8] ? { c: "Glibc", i: "ICU Lib", b: "Built-In" }[o[8]] : "") + "</c>";
\echo   }else{
\echo if (td.tagName == "TH") return "";
\echo let thIndex = td.cellIndex;
\echo let thVal = td.innerText;
\echo if ([2, 3, 4, 6, 9].includes(thIndex)) return formatNumber(thVal);
\echo else if ([7,8].includes(thIndex)) return bytesToSize(thVal) + "<br>" + td.title.replaceAll(". ", ".<br>");
\echo else return "";
\echo }
\echo }
\echo function tabInfodtls(e){
\echo   let td = e.target;
\echo   let tr = td.parentNode;
\echo   if (e.target.matches("tr td:first-child")){
\echo   let o=tr.cells[1].innerText.split(",");
\echo   let vac=tr.cells[13].innerText; 
\echo   let ns=obj.ns.find(el => el.nsoid === JSON.parse(tr.cells[2].innerText).toString());
\echo   let str=""
\echo   if (o[10] == "r") str += "<c>Inheritance Partition of : " + o[9] + "</c>";
\echo   if (o[10] == "p") str += "<c>Native Partition of : " + o[9] + "</c>";
\echo   if (o[5] !== null) str += "<c>Total Indexes: " + o[5] + "</c>";
\echo   if (o[6] !== null) str += "<c>Unused Indexes: " + o[6] + "</c>";
\echo   str += (o[7] > 0) ? "<c>Primary key: Exists</c>" : "<c>No Primary key</c>"; 
\echo   if (o[8]-o[7] > 0) str += "<c>Unique keys (than PK): " + (o[8]-o[7]) + "</c>";
\echo   let days=(obj.dbts.f4 < 1) ? 1 : obj.dbts.f4;
\echo   if (vac > 0) str +="<c>Vacuums / day : " + Number(vac/days).toFixed(1) + "</c>";
\echo   str += "<c>Inserts / day : " + Math.round(o[1]/days) + "</c>";
\echo   str += "<c>Updates / day : " + Math.round(o[2]/days) + "</c>";
\echo   str += "<c>Deletes / day : " + Math.round(o[3]/days) + "</c>";
\echo   str += "<c>HOT.updates / day : " + Math.round(o[4]/days) + "</c>";
\echo   str += "<c>Rel.filename : " + o[11] + "</c>";
\echo   let am = obj.am.find(el => el.amoid === o[12]);
\echo   str += "<c>Access Method : " + (am ? am.amname : "Default (heap)") + "</c>";
\echo   if (o[13] < 16384) str += "<c>Tablespace : pg_default </c>"; 
\echo   else{
\echo     let tbsp = obj.tbsp.find(el => el.tsoid === JSON.parse(o[13]).toString()); 
\echo     str += "<c>Tablespace : " + o[13] + " (" + tbsp.tsname + " : " + tbsp.location + ")</c>"; 
\echo   }
\echo   if (typeof o[14] === "string" && o[14].length > 0 ) {
\echo     let settings = o[14].split(";").filter(x => x.trim()).join(", <br>&nbsp;&nbsp;");
\echo     str += "<c>Current Settings :<br>" + settings + "</c>";
\echo   }
\echo   if (typeof o[15] === "string" && o[15].length > 0 ) str += "<c>"+ o[15].split(";").filter(x => x.trim()).length +" Pids : " + o[15] + "</c>";
\echo   if (o[16] && o[16].length > 0) str += "<c>Columns : " + o[16] + "</c>";
\echo   if (o[17] && o[17].trim().length > 0) str += "<c> Tuple datasize : " + o[17] + " bytes</c>";
\echo   if(o[2] > 0 || vac/days > 50){
\echo     str += "<br><b><u>RECOMMENDATIONS : </u></b>"
\echo   if (o[2] > 0) str += "<c>FILLFACTOR :" + Math.round(100 - 20*o[2]/(o[2]+o[1])+ 20*o[2]*o[4]/((o[2]+o[1])*o[2])) + "</c>"
\echo   if (vac/days > 50) { 
\echo     let threshold = Math.round((Math.round(o[2]/days) + Math.round(o[3]/days))/48); 
\echo     if (threshold < 500) threshold = 500;
\echo     str += "<c>AUTOVACUUM : autovacuum_vacuum_threshold = "+ threshold +", autovacuum_analyze_threshold = " + threshold + "</c>"
\echo   }}
\echo   return "<b>" + tr.cells[0].innerText + "</b><c>OID : " + o[0] + "</c><c>Schema : " + ns.nsname + "</c>" + str;
\echo }else{
\echo if (td.tagName == "TH") return "";
\echo let thIndex = td.cellIndex;
\echo let thVal = td.innerText;
\echo if ([7, 8, 9, 15].includes(thIndex)) return bytesToSize(thVal);
\echo else if ([4, 10, 16, 17].includes(thIndex)) return formatNumber(thVal);
\echo else return "";
\echo }
\echo }
\echo function tabPartdtls(e) {
\echo   const td = e.target, tr = td.closest("tr");
\echo   if (!tr) return "";
\echo   if (td.matches("tr td:first-child")) {
\echo     const [poid, defPart, defCnt, pids] = tr.cells[1].innerText.split(",");
\echo     const defRows = Number(defCnt);  // 3rd field is the n_live_tup of the default partition, 2nd is its name
\echo     return [
\echo       poid && ("<c>Parent OID: " + poid + "</c>"),
\echo       defPart ? ("<c>Default Partition : " + defPart + "</c>") : (Number(tr.cells[3].innerText) > 0 ? "<c class=lime>No Default Partition Found</c>" : ""),
\echo       defRows > 1 && ("<c class=warn>" + defRows + " rows/tuples in the default partition</c>"),
\echo       pids?.trim() && ("<c>" + pids.split(";").filter(x => x.trim()).length + " Pids : " + pids + "</c>")
\echo     ].filter(Boolean).join("");
\echo   }
\echo   return td.tagName !== "TH" && [4, 5].includes(td.cellIndex) ? bytesToSize(td.innerText) + (td.title ? "<br>" + td.title : "") : "";
\echo }
\echo function nPartIdx(n){ return n + " partition index" + (n == 1 ? "" : "es"); }
\echo function IndInfodtls(e){
\echo   let td = e.target;
\echo   let tr = td.parentNode;
\echo   if (e.target.matches("tr td:first-child")){
\echo   let o=tr.cells[1].innerText.split(",");
\echo   let days=(obj.dbts.f4 < 1) ? 1 : obj.dbts.f4;
\echo   let scans=Number(tr.cells[8].innerText);
\echo   let size=Number(tr.cells[9].innerText);
\echo   let fetch=Number(tr.cells[11].innerText);
\echo   let pk=(tr.cells[7].innerText == "t"); let uk=(tr.cells[6].innerText == "t");
\echo   let isPart=(o[4] == "I");
\echo   let parent="";
\echo   if (o[5]) { let pr=[...tr.closest("table").rows].find(r => r.rowIndex > 0 && r.cells[1].innerText.split(",")[0] == o[5]); parent = pr ? pr.cells[0].innerText : "OID " + o[5]; }
\echo   let str="<c>Schema : " + tr.cells[2].innerText + "</c><c>Table : " + tr.cells[3].innerText + "</c>";
\echo   str += "<c>Access Method : " + (tr.cells[4].innerText.trim() || "Unknown") + "</c>";
\echo   str += "<c>Columns : " + tr.cells[5].innerText + "</c>";
\echo   str += pk ? "<c>Constraint : Primary Key</c>" : uk ? "<c>Constraint : Unique</c>" : "<c>Constraint : None (Non-unique)</c>";
\echo   if (isPart) str += (o[7] == 0) ? "<c>Partitioned index : the table has no partitions yet</c>" : "<c>Partitioned index : " + o[6] + " of " + o[7] + " partitions have an attached index</c>";
\echo   if (parent) str += "<c>Partition index of : " + parent + "</c>";
\echo   if (o[2] == "f") str += isPart ? "<c class=high>INVALID partitioned index. Some partitions have no attached index</c>" : "<c class=high>INVALID index. Not usable by the planner, but still maintained on every write</c>";
\echo   let leaves=Number(o[8]), unusedLeaves=Number(o[9]);
\echo   if (isPart && !(leaves > 0)) str += "<c>Size, Scans, Last Use : none. No partition index is attached yet</c>";
\echo   else {
\echo   str += "<c>Size : " + bytesToSize(size) + (isPart ? " (total of its " + nPartIdx(leaves) + ")" : "") + "</c>";
\echo   if (!isPart && tr.cells[10].innerText.trim().length > 0) str += "<c>All indexes of this table : " + tr.cells[10].innerText + "% of the table size</c>";
\echo   str += "<c>Scans : " + formatNumber(scans) + " (" + Math.round(scans/days) + " / day)" + (isPart && unusedLeaves > 0 ? (unusedLeaves == leaves ? (leaves == 1 ? ". Unused on its only partition index" : ". Unused on all of its " + nPartIdx(leaves)) : ". Unused on " + unusedLeaves + " of its " + nPartIdx(leaves)) : "") + "</c>";
\echo   if (fetch > 0) {
\echo     str += "<c>Blocks Fetched : " + formatNumber(fetch) + " (" + bytesToSize(fetch*8192) + ")</c>";
\echo     if (scans > 0 && fetch/scans >= 1) str += "<c>Blocks per Scan : " + Math.round(fetch/scans) + "</c>";
\echo   }
\echo   str += (tr.cells[13].innerText.trim().length > 0) ? "<c>Last Use" + (isPart ? " (latest of its partition indexes)" : "") + " : " + tr.cells[13].innerText + "</c>" : "<c>Last Use : Not recorded (never scanned since stats reset, or source is PG&lt;16)</c>";
\echo   }
\echo   str += "<c>Rel.OID : " + o[0] + "</c>";
\echo   if (o[1] == 1664) str += "<c>Tablespace : pg_global </c>";
\echo   else if (o[1] < 16384) str += "<c>Tablespace : pg_default </c>";
\echo   else{
\echo     let tbsp = obj.tbsp.find(el => el.tsoid === JSON.parse(o[1]).toString());
\echo     str += "<c>Tablespace : " + o[1] + (tbsp ? " (" + tbsp.tsname + " : " + tbsp.location + ")" : "") + "</c>";
\echo   }
\echo   if (typeof o[3] === "string" && o[3].length > 0 ) {
\echo     let settings = o[3].split(";").filter(x => x.trim()).join(", <br>&nbsp;&nbsp;");
\echo     str += "<c>Current Settings :<br>&nbsp;&nbsp;" + settings + "</c>";
\echo   }
\echo   let rec="";
\echo   if (isPart) {
\echo     if (o[2] != "f" && leaves > 0 && scans == 0 && !pk && !uk) {
\echo       rec += "<c>" + (leaves == 1 ? "Unused on its only partition index" : "Unused on all of its " + nPartIdx(leaves)) + ". DROP INDEX " + tr.cells[0].innerText + " removes it from every partition and reclaims " + bytesToSize(size) +
\echo              ". DROP INDEX CONCURRENTLY is not supported for a partitioned index, and a plain DROP INDEX takes an ACCESS EXCLUSIVE lock on the table and its partitions : plan a quiet period</c>";
\echo       if (days < 7) rec += "<c>Caution : statistics cover only " + days + " day(s). Confirm over a longer window before dropping</c>";
\echo     } else if (o[2] != "f" && leaves > 0 && scans == 0) rec += "<c>Unused on all partitions, but backs a " + (pk ? "PRIMARY KEY" : "UNIQUE") + " constraint. Drop the constraint, not the index, if it is really not needed</c>";
\echo     if (o[2] == "f") rec += "<c>Do NOT drop and recreate. For each partition without an attached index, create (or find) a matching index on that partition and run<br>&nbsp;&nbsp;ALTER INDEX " + tr.cells[0].innerText + " ATTACH PARTITION &lt;partition_index&gt;;<br>The partitioned index becomes valid automatically once every partition has one attached</c>";
\echo   } else {
\echo   if (o[2] == "f") rec += parent ? "<c>Attached to partitioned index " + parent + ", so it cannot be dropped on its own. Rebuild it with REINDEX INDEX</c>"
\echo                                  : "<c>DROP and recreate this index. Generally a leftover of a failed CREATE INDEX CONCURRENTLY / REINDEX CONCURRENTLY</c>";
\echo   if (scans == 0 && !pk && !uk && parent) rec += "<c>Unused on this partition. It is attached to partitioned index " + parent + ", so it cannot be dropped on its own. Judge the partitioned index as a whole : other partitions may be using it</c>";
\echo   else if (scans == 0 && !pk && !uk) {
\echo     rec += "<c>Unused index. DROP INDEX CONCURRENTLY reclaims " + bytesToSize(size) + " and removes its maintenance cost from every INSERT/UPDATE/DELETE</c>";
\echo     if (days < 7) rec += "<c>Caution : statistics cover only " + days + " day(s). Confirm over a longer window before dropping</c>";
\echo   } else if (scans == 0) rec += "<c>Unused, but backs a " + (pk ? "PRIMARY KEY" : "UNIQUE") + " constraint. Drop the constraint, not the index, if it is really not needed</c>";
\echo   }
\echo   if (scans > 0 && fetch > 262144 && fetch/scans > 50) rec += "<c>Expensive index : " + Math.round(fetch/scans) + " blocks fetched per scan. Check selectivity and bloat</c>";
\echo   if (rec.length > 0) str += "<br><b><u>RECOMMENDATIONS : </u></b>" + rec;
\echo   return "<b>" + tr.cells[0].innerText + "</b>" + str;
\echo }else{
\echo if (td.tagName == "TH") return "";
\echo let thIndex = td.cellIndex;
\echo let thVal = td.innerText;
\echo if (thIndex == 9) return bytesToSize(thVal);
\echo else if ([8,11].includes(thIndex)) return formatNumber(Number(thVal)) + (td.title ? "<br>" + td.title : "");
\echo else if ([10,12].includes(thIndex) && td.title) return td.title;
\echo else return "";
\echo }
\echo }
\echo function tblsessdtls(e){
\echo   if (e.target.matches("tr td:first-child")){
\echo   th = e.target.parentNode;  
\echo   let o=JSON.parse(th.cells[1].innerText); let str="";
\echo   if (o.f1 !== null) str += "Database :" + o.f1 + "<br/>";
\echo   if (o.f2 !== null && o.f2.length > 1 ) str += "Application :" + o.f2 + "<br/>";
\echo   if (o.f3 !== null) str += "Client Host :" + o.f3 + "<br/>";
\echo   if (o.f4 != null) str += "Communication :" + o.f4 + "<br/>";
\echo   if (o.f5 != null) str += "Workers :" + o.f5 + "<br/>";
\echo   if (typeof o.f6 != "undefined") str += "<div class=warn>" + o.f6 + "<div>"; 
\echo   if (str.length < 1) str+="Independent/Background process";
\echo   return str;
\echo   }
\echo }
\echo function tblusrdtls(e){  
\echo  if (e.target.matches("tr td:first-child")){  
\echo   let td = e.target;
\echo   let tr = td.parentNode;
\echo   if (tr.cells[1].innerText.length > 2){
\echo     let o=JSON.parse(tr.cells[1].innerText); let str="<b><u>Connections per DB by user '"+tr.cells[0].innerText+"'</u></b><br>";
\echo     for(i=0;i<o.length;i++){
\echo       str += (i+1).toString() + ". Database:" + o[i].f1 + " Active:" + o[i].f2 + ", IdleInTrans:" + o[i].f3  + ", Idle:" + o[i].f4 +  " <br>";
\echo     }
\echo     return str
\echo   } else return "No connections"
\echo }}
\echo function tblcsdtls(e){  
\echo if (e.target.matches("tr td:first-child")){
\echo let td = e.target;
\echo let tr = td.parentNode;
\echo if(tr.cells[1].innerText.length > 2){
\echo   let o=JSON.parse(tr.cells[1].innerText); let str="<b><u>User connections to DB \'"+ tr.cells[0].innerText +"'</u></b><br>";
\echo   for(i=0;i<o.length;i++){
\echo     str += (i+1).toString() + ". User:" + o[i].f1 + " Active:" + o[i].f2 + ", IdleInTrans:" + o[i].f3  + ", Idle:" + o[i].f4 +  " <br>";
\echo   }
\echo   return str
\echo } else return "No connections"
\echo }}
\echo let hoverTimer;
\echo async function tblDBTimedtls(e) {
\echo   if (e.target.matches("tr td:first-child")) {
\echo     const td = e.target;
\echo     clearTimeout(hoverTimer);
\echo     hoverTimer = setTimeout(async () => {
\echo       if (!td.matches(":hover")) return;
\echo       try {
\echo         const response = await fetchWithTimeout(docurl + "events/" + td.innerText.toUpperCase() + ".html", 5000);
\echo         const htmlString = await response.text();
\echo         if (td.matches(":hover")) {
\echo           const popupContent = htmlString + "<h4><a href=" + docurl + "events/" + td.innerText.toUpperCase() + ">🔗</a><h4>";
\echo           td.appendChild(genPopup(popupContent));
\echo         }
\echo       } catch (error) {
\echo         console.error("Error fetching wait events", error);
\echo       }
\echo     }, 500); 
\echo     td.addEventListener("mouseleave", () => clearTimeout(hoverTimer), { once: true });
\echo   }
\echo }
\echo function tbliostatdtls(e){
\echo   let td = e.target;
\echo   let columnIndex = td.cellIndex;
\echo   if (td.matches("tr th")) return td.title;
\echo   if (mgrver < 18){
\echo     if ([1,2,3,4,5,6].includes(columnIndex) && td.innerText > 0) return bytesToSize(td.innerText) + " per day";
\echo     else if ([7,8].includes(columnIndex) && td.innerText > 0) return formatNumber(td.innerText) + " times per day";
\echo     else return "";
\echo   }else{
\echo     if ([2,4,5,7].includes(columnIndex) && td.innerText > 0){ let retval = ""
\echo       retval = bytesToSize(td.innerText) + " per day" 
\echo       if (td.previousElementSibling.innerText >0 && columnIndex != 5 ) retval += " (Avg. " + bytesToSize(Math.round(td.innerText/td.previousElementSibling.innerText)) + " per I/O)"
\echo       return retval;
\echo     }
\echo     else if ([1,3,6,8,9,10,11].includes(columnIndex) && td.innerText > 0) return formatNumber(td.innerText) + " times per day";
\echo     else return "";
\echo   }
\echo }
\echo function tblshmemdtls(e){
\echo   let td = e.target;
\echo   let columnIndex = td.cellIndex;
\echo   if (td.matches("tr th")) return td.title;
\echo   if (td.innerText > 0) return bytesToSize(td.innerText) + " allocated";
\echo   else return "";
\echo }
\echo function genPopup(str){
\echo       var el = document.createElement("div");
\echo       el.setAttribute("id", "dtls");
\echo       el.setAttribute("align", "left");
\echo       el.style.cssText += "left: 100%; top: 80%; margin-left: -4px;";
\echo       /*if (td.align != "left") {
\echo         el.style.cssText += "left: 100%; top: 80%";
\echo       } else {
\echo         computedStyle=window.getComputedStyle(td);
\echo         canvascontext.font = computedStyle.fontStyle + " " + computedStyle.fontWeight + " " + computedStyle.fontSize + " " + computedStyle.fontFamily;
\echo         el.style.left=canvascontext.measureText(td.textContent).width+8+"px";
\echo       }*/
\echo       el.addEventListener("mouseleave", (event) => {
\echo       if (!el.parentNode.contains(event.relatedTarget)) el.remove();
\echo       })
\echo       el.innerHTML= str;
\echo       return el;
\echo }
\echo document.querySelectorAll(".thidden, #tbliostat, #tblshmem").forEach(table => {
\echo   table.addEventListener("mouseenter", (e) => {
\echo     let str = ""
\echo     const td = e.target;
\echo     if (td.innerText.trim().length < 1 ) return;
\echo     if (typeof window[e.currentTarget.id + "dtls"] === "function") {
\echo      str = window[e.currentTarget.id + "dtls"](e);  
\echo     } 
\echo     if ( str && typeof(str) == "string" ) {
\echo       td.appendChild(genPopup(str)); 
\echo     }
\echo   }, true);
\echo   table.addEventListener("dblclick", function(event) {
\echo     if (event.target.matches("tr td:first-child")) {
\echo       navigator.clipboard.writeText(event.target.children[0].innerText);
\echo       flash("Details copied to clipboard");
\echo     }
\echo   });
\echo   table.addEventListener("mouseleave", (e) => {
\echo         if (e.target.matches("tr td,tr th") && e.target.children[0]?.id === "dtls") 
\echo            e.target.children[0]?.remove();
\echo   }, true);
\echo });
\echo let elem=document.getElementById("bottommenu")
\echo elem.onmouseover = function() { document.getElementById("menu").style.display = "block"; }
\echo elem.onclick = function() { document.getElementById("menu").style.display = "none"; }
\echo elem.onmouseout = function() { document.getElementById("menu").style.display = "none"; }
\echo document.querySelectorAll("#tblsess tr td:nth-child(6) , #tblstmnt tr td:nth-child(2)").forEach(td => td.addEventListener("dblclick", (() => {
\echo   if (td.title){
\echo   navigator.clipboard.writeText(td.title).then(() => {  
\echo     flash("SQL text is copied to clipboard");
\echo    });
\echo }
\echo })));
\echo function checkindex(){
\echo tab=document.getElementById("IndInfo")
\echo tab.caption.innerHTML="<span>Indexes</span> in '" + obj.dbts.f1 + "' DB" 
\echo trs=tab.rows;
\echo for (let tr of trs) {
\echo   if (tr.rowIndex === 0) continue;
\echo   let hc=tr.cells[1].innerText.split(",");
\echo   if (hc[4] == "I") {
\echo     tr.classList.add("partidx");
\echo     tr.cells[0].dataset.part = (hc[7] == 0) ? "partitioned : table has no partitions" : "partitioned : " + hc[6] + " of " + hc[7] + " attached";
\echo     tr.cells[0].title = (hc[7] == 0) ? "Partitioned index. The table has no partitions yet" : "Partitioned index. Holds no data itself; the data is in the indexes of its partitions (" + hc[6] + " of " + hc[7] + " attached)";
\echo     if (hc[2] == "f") { tr.cells[0].classList.add("high"); tr.cells[0].title = "INVALID partitioned index : only " + hc[6] + " of " + hc[7] + " partitions have an attached index.\nAttach the missing partition indexes. Do not drop it"; }
\echo     else if (Number(hc[6]) < Number(hc[7])) tr.cells[0].title += "\nValid, but not every partition has an attached index (partitions that are foreign tables cannot have one)";
\echo     let leaves=Number(hc[8]), unused=Number(hc[9]);
\echo     if (leaves > 0) {
\echo       if (unused == leaves) { tr.cells[8].classList.add("warn"); tr.cells[8].title = (leaves == 1 ? "Unused on its only partition index" : "Unused on all " + nPartIdx(leaves)); }
\echo       else tr.cells[8].title = "Total scans of its " + nPartIdx(leaves) + (unused > 0 ? ". Unused on " + unused + " of them" : "");
\echo     }
\echo   } else {
\echo     if (hc[2] == "f") { tr.cells[0].classList.add("high"); tr.cells[0].title="INVALID Index. Not usable by the planner, but still maintained on every write"; }
\echo     if(tr.cells[8].innerText == 0) {tr.cells[8].classList.add("warn"); tr.cells[8].title="Unused Index"}
\echo   }
\echo   tr.cells[9].title=bytesToSize(Number(tr.cells[9].innerText));
\echo   if (hc[4] == "I" && hc[8] > 0) tr.cells[9].title += " : total of its " + nPartIdx(Number(hc[8]));
\echo   if(tr.cells[9].innerText > 2000000000) tr.cells[9].classList.add("lime");
\echo   if (tr.cells[10].innerText > 100) { tr.cells[10].classList.add("warn"); tr.cells[10].title="Indexes of this table occupy more space than the table itself. Review whether every index is required"; }
\echo   else if (tr.cells[10].innerText > 50) { tr.cells[10].classList.add("lime"); tr.cells[10].title="Indexes of this table occupy " + tr.cells[10].innerText + "% of the table size"; }
\echo   if(tr.cells[11].innerText > 262144 && tr.cells[11].innerText/tr.cells[8].innerText > 50 ) {
\echo     if (tr.cells[8].innerText > 0 ){
\echo      tr.cells[11].title="Each Index scan had to fetch " + Math.round(tr.cells[11].innerText/tr.cells[8].innerText) + " pages on average. Expensive Index";
\echo     }else tr.cells[11].title="Unused indexes. But causing fetches without any benefit"; 
\echo     tr.cells[11].classList.add("warn");
\echo     if (tr.cells[12].innerText < 50 ){tr.cells[12].classList.add("warn");tr.cells[12].title="Poor Cache Hit";}
\echo     else if (tr.cells[12].innerText < 80 ) {tr.cells[12].classList.add("lime");tr.cells[12].title="Indexes with less cache hit can cause considerable I/O"; }
\echo   }
\echo }
\echo rollupPartitionedIndexes(tab);
\echo }
\echo function rollupPartitionedIndexes(tab){
\echo   const rows = Array.from(tab.rows).filter(tr => tr.rowIndex > 0);
\echo   const byOid = {}, kids = {};
\echo   rows.forEach(tr => { tr.dataset.oid = tr.cells[1].innerText.split(",")[0]; byOid[tr.dataset.oid] = tr; });
\echo   rows.forEach(tr => { const p = tr.cells[1].innerText.split(",")[5]; if (p && byOid[p]) { tr.dataset.parent = p; (kids[p] = kids[p] || []).push(tr); } });
\echo   const parents = Object.keys(kids);
\echo   if (parents.length == 0) return; 
\echo   const paint = (tr, open) => { tr.dataset.open = open ? "1" : ""; tr.cells[0].dataset.tog = (open ? "\u25BC " : "\u25B6 "); };
\echo   const showKids = (p, visible) => kids[p].forEach(tr => { tr.style.display = visible ? "" : "none"; if (kids[tr.dataset.oid]) showKids(tr.dataset.oid, visible && tr.dataset.open == "1"); });
\echo   const place = (p) => { let ref = byOid[p]; kids[p].forEach(tr => { ref.after(tr); ref = kids[tr.dataset.oid] ? place(tr.dataset.oid) : tr; }); return ref; };
\echo   const depth = tr => { let d = 0; while (tr.dataset.parent) { d++; tr = byOid[tr.dataset.parent]; } return d; };
\echo   const regroup = () => {
\echo     Object.keys(kids).forEach(p => kids[p] = Array.from(tab.rows).filter(tr => tr.dataset.parent === p));
\echo     parents.filter(p => !byOid[p].dataset.parent).forEach(place); 
\echo   };
\echo   let children = 0;
\echo   parents.forEach(p => {
\echo     const tr = byOid[p];
\echo     tr.classList.add("idxparent");
\echo     paint(tr, false);
\echo     tr.cells[0].title += "\nClick to show / hide its " + nPartIdx(kids[p].length);
\echo     tr.cells[0].addEventListener("click", e => {
\echo       if (e.target !== e.currentTarget) return; 
\echo       const open = tr.dataset.open != "1";
\echo       paint(tr, open);
\echo       showKids(p, open);
\echo     });
\echo     kids[p].forEach(c => { c.classList.add("idxchild"); c.style.display = "none"; c.cells[0].style.paddingLeft = (0.3 + 1.5 * depth(c)) + "em"; children++; });
\echo   });
\echo   regroup();
\echo   const obs = new MutationObserver(() => { obs.disconnect(); regroup(); obs.takeRecords(); obs.observe(tab, {childList: true}); });
\echo   obs.observe(tab, {childList: true});
\echo   tab.caption.innerHTML += " &mdash; " + nPartIdx(children) + " grouped under " + parents.length + " partitioned index" + (parents.length == 1 ? "" : "es") + ". Click a \u25B6 index name to expand";
\echo }
\echo function checkdbtime(){
\echo tab=document.getElementById("tblDBTime")
\echo tab.caption.innerHTML="<span>DB Server Time</span> - Wait-events, CPU time and Delays (<a href="+docurl+"waitevents.html>Reference</a>)"
\echo trs=tab.rows;
\echo let counters = {"Activity": 0,"BufferPin": 0,"Client": 0,"CPU": 0,"Extension": 0,"IO": 0,"IPC": 0,"LWLock": 0,"Lock": 0,"Timeout": 0,"Other": 0}; 
\echo let tempstr=""
\echo let newElement;
\echo if (trs.length > 1){ 
\echo   maxevnt=Number(trs[1].cells[2].innerText);
\echo   for (let tr of trs) {
\echo    if (tr.rowIndex === 0) continue;
\echo    evnts=tr.cells[2];
\echo    switch (tr.cells[0].innerText.toUpperCase()) {
\echo     case "LOCKMANAGER":
\echo       strfind += "<li>Lock Manager wait events are detected, which is a sign of high lock contention due locks exceeding fast-path locks. Inreasing max_locks_per_transaction in PG18+ could help</li>";
\echo       break;
\echo     default:
\echo       evnts.title = "Unknown event type: " + tr.cells[0].innerText;
\echo       break;
\echo   } 
\echo    const eventType = eventMaps.get(tr.cells[0].innerText.toUpperCase());
\echo    if (eventType in counters) {
\echo      counters[eventType] += Number(evnts.innerText);
\echo    } else {
\echo      counters["Other"] += Number(evnts.innerText);
\echo      console.warn("Unknown event type for:", tr.cells[0].innerText);
\echo    } 
\echo    if (evnts.innerText*1500/maxevnt > 1){ 
\echo     const newBar = document.createElement("div"); 
\echo     newBar.className = "bar";  
\echo     newBar.style.width = (evnts.innerText * 1500 / maxevnt).toFixed(1) + "px"; 
\echo     newBar.style.borderColor = colorMaps.get(eventMaps.get(tr.cells[0].innerText.toUpperCase()));
\echo     evnts.appendChild(newBar);
\echo   }
\echo    if (tr.cells[0].innerText == "CPU" && evnts.innerText > 100)   tempstr = "CPU usage is equivalent to " + (evnts.innerText*1.2/2000).toFixed(1) + " CPU cores (approx). "
\echo   }
\echo   const totalEvents = Object.values(counters).reduce((sum, count) => sum + count, 0);  
\echo   /*** BEGIN : Footer section creation ***/
\echo   tf=document.createElement("tfoot");
\echo   tf.innerHTML = "<tr><th colspan='2'>"+ tempstr +" </th></tr>";
\echo   th=tf.children[0].children[0];
\echo   th.innerHTML += "<div style=max-width:800px;margin:auto;background-color:white><h3>Wait-Event Catagory Chart</h3><div class=bar-chart></div></div>";
\echo   let chartDiv=th.children[0].children[1];
\echo   /**** Create vertical bars for each wait-event catagory as single html text. Then add it to "bar-chart" area created above ***/
\echo   let htmlContent = "";
\echo   for (const [key, value] of Object.entries(counters)) {
\echo     if (value > 0){
\echo       let percentage = Math.round((totalEvents > 0) ? ((value / totalEvents) * 100) : 0);
\echo       htmlContent += "<div class=bar-group><div class=vbar style=height:" + percentage +"%;background-color:"+ colorMaps.get(key) +"><span>" + percentage + "%</span></div><div class=bar-label>" + key + "</div></div>"
\echo     }
\echo   }
\echo   chartDiv.innerHTML = htmlContent; 
\echo   tab.appendChild(tf); 
\echo }else {
\echo   tab.tBodies[0].innerHTML="No Wait Event information or CPU usage information is available, Probably the PostgreSQL is completely idle or data collection failed"
\echo }
\echo }
\echo function checksess(){
\echo tab=document.getElementById("tblsess")
\echo tab.caption.innerHTML="<span>Sessions</span>"
\echo trs=tab.rows;
\echo for (let tr of trs){
\echo  pid=tr.cells[0]; sql=tr.cells[5]; xidage=tr.cells[8]; stime=tr.cells[10];
\echo  if(xidage.innerText > 20) xidage.classList.add("warn");
\echo  if (blokers.indexOf(Number(pid.innerText)) > -1){ pid.classList.add("high"); pid.title="Blocker"; 
\echo    tr.cells[1].innerText = updateJson( tr.cells[1].innerText , "f6", "Blocker")
\echo  };
\echo  if (blkvictims.indexOf(Number(pid.innerText)) > -1) { 
\echo    pid.classList.add("warn"); 
\echo    tr.cells[1].innerText = updateJson( tr.cells[1].innerText , "f6", "Victim of Blocker: " + obj.victims.find(el => el.f1 == pid.innerText).f2.toString())
\echo   };
\echo   if(DurationtoSeconds(stime.innerText) > 300 && tr.cells[7].innerText.length > 3) stime.classList.add("warn");
\echo  if (sql.innerText.length > 100 && !sql.innerText.startsWith("**") ){ 
\echo   sql.title = sql.innerText; 
\echo   sql.innerText = sql.innerText.substring(0, 100); 
\echo  };
\echo }}
\echo function checkstmnts(){
\echo let tab= document.getElementById("tblstmnt");
\echo tab.caption.innerHTML = "<span>Top Statements</span> Ranked from high to low impact"
\echo blksize=obj.params.f4;
\echo let hwsql=0,hwbool=0;
\echo if(tab.rows.length < 2) 
\echo  tab.tBodies[0].innerHTML="No pg_stat_statements or pg_stat_monitor info found"
\echo else{
\echo  trs=tab.rows;
\echo  for (let tr of trs){
\echo  sql=tr.cells[1];
\echo  hwbool=0;
\echo  if (sql.innerText.length > 10 ){ sql.title = sql.innerText; sql.innerText = sql.innerText.substring(0, 100); }
\echo  let cel=tr.cells[2];
\echo  if ( cel.innerText > 10) cel.classList.add("lime");
\echo  cel=tr.cells[4];
\echo  if ( cel.innerText > 60000 ){ cel.classList.add("warn"); hwbool++; }
\echo  else if ( cel.innerText > 10000 ) cel.classList.add("lime");
\echo  cel=tr.cells[6];
\echo  if ( cel.innerText.trim() != "" && cel.innerText < 50) cel.classList.add("warn");
\echo  [5,7,8,9,10].forEach(function(num){ 
\echo   cel=tr.cells[num]; 
\echo   cel.title = bytesToSize(Number(cel.innerText*blksize));
\echo   if (cel.innerText > 12800){ cel.classList.add("warn"); hwbool++; }   
\echo   else if (cel.innerText > 4096) cel.classList.add("lime");
\echo  });
\echo  if (hwbool > 0) hwsql++;
\echo }
\echo setTitles(trs[0],["Weighted Dense Ranking. 1 has the highest impact","SQL Statement","SQL workload / Total workload %","Number of execution of the statement",
\echo "Avg. execution time of the statement (ms)","Average Reads (Blocks)","Cache Hit %","Avg. Dirtied Pages","Avg. Written Pages","Avg. Temp Pages Read","Avg. Temp Pages Written"]);
\echo if (hwsql > 0) strfind += "<li><b>"+ hwsql +" High impact SQL statements found.</b> Please refer <a href=#tblstmnt>Top Statements</a> section for details. Consider optimizing them</li>";
\echo }}
\echo function checkchkpntbgwrtr(){
\echo tab=document.getElementById("tblchkpnt")
\echo tab.caption.innerHTML="<span>BGWriter & Checkpointer</span>"
\echo trs=tab.rows;
\echo setTitles(trs[0],["Forced Checkpoint; Checkpoint triggered by xlog/wal; Need to adjust the max_wal_size","Average Minutes between Checkpoints","Average Write time of a checkpoint",
\echo "Average Disk sync time of a checkpoint","","","","","","","","Dirty buffers cleaned by Checkpointer","Dirty buffers cleaned by BGWriter","Dirty buffers cleaned by Session backends",
\echo "Percentage of bgwriter runs results in a halt","Percentage of bgwriter halts are due to hitting on bgwriter_lru_maxpages limit","Number of days before stats have been reset"]);
\echo if (trs.length > 1){
\echo   tr=trs[1]
\echo   if (tr.cells[0].innerText > 10){
\echo     tr.cells[0].classList.add("high"); tr.cells[0].title="More than 10% of forced checkpoints is not desirable, increase max_wal_size";
\echo   }
\echo   if(tr.cells[1].innerText < 10 ){
\echo     tr.cells[1].classList.add("high"); tr.cells[1].title="checkpoints are too frequent. Tune the checkpoint related parameters to reduce the frequency";
\echo   }
\echo   if(tr.cells[3].innerText > 0.04 ){
\echo     tr.cells[3].classList.add("high"); tr.cells[3].title="Checkpoint Sync time is high, Suspected slow storage. consider using faster storage";
\echo     strfind += "<li><b>Indications of Storage performance issue.</b> High checkpoint sync time. Consider performing benchmarking of storage.</li>"; 
\echo   }
\echo   if(tr.cells[11].innerText > 50){
\echo     tr.cells[11].classList.add("high"); tr.cells[11].title="Checkpointer is taking high load of cleaning dirty buffers";
\echo   }
\echo   if(tr.cells[13].innerText > tr.cells[12].innerText && tr.cells[13].innerText > 20 ){  
\echo     tr.cells[12].classList.add("high"); tr.cells[12].title="Bgwriter should be cleaning more pages than backends.";
\echo     if (tr.cells[13].innerText > 30){ tr.cells[13].classList.add("high"); tr.cells[13].title="too many dirty pages cleaned by backends"; 
\echo     strfind += "<li>High <b>memory pressure</b>. Consider increasing RAM and shared_buffers</li>"; }  
\echo     if(tr.cells[12].innerText < 20){ 
\echo       tr.cells[12].classList.add("high"); tr.cells[12].title+="Bgwriter is not efficient";
\echo       if(tr.cells[14].innerText > 30){
\echo         tr.cells[14].classList.add("high"); tr.cells[14].title="bgwriter could run more frequently. reduce bgwriter_delay";
\echo       }
\echo       if(tr.cells[15].innerText > 10){
\echo         let param = params.find(p => p.param === "bgwriter_lru_maxpages");
\echo         param["suggest"] = Math.ceil((parseInt(param["val"]) + tr.cells[15].innerText/15*100)/100)*100;
\echo         evalParam("bgwriter_lru_maxpages");
\echo         tr.cells[15].classList.add("high"); tr.cells[15].title="bgwriter halts too frequently. increase bgwriter_lru_maxpages";
\echo       }
\echo     }
\echo   }
\echo   if (tr.cells[16].innerText.trim() == "" || tr.cells[16].innerText < 1 ){
\echo     tr.cells[16].classList.add("high"); tr.cells[16].title="sufficient bgwriter stats are not available";
\echo     document.getElementById("tblchkpnt").classList.add("high");
\echo     document.getElementById("tblchkpnt").title = "Sufficient bgwriter stats are not available. This could happen if data is collected immediately after the stats reset or a crash. At least one day of stats are required to do meaningful calculations";
\echo   }
\echo   if( tr.cells[16].innerText > 45 ){
\echo     tr.cells[16].classList.add("high"); tr.cells[16].title="Statistics of long-term avarage won't be helpful. Please consider resetting. 1 week is ideal";
\echo   }
\echo }}
\echo function checkiostat(){
\echo tab=document.getElementById("tbliostat")
\echo tab.caption.innerHTML="<span>IO Statistics</span>"
\echo if (tab.rows.length > 1){
\echo   trs=tab.rows;
\echo   if (trs[0].cells.length < 12){
\echo   setTitles(trs[0],["Type of Backend Process","Average Bytes read per day","Average Bytes written (OS buffer) per day","Average Bytes flushed to disk per day","Average Bytes of file extends per day","Average number of times a block was found in shared buffer buffer per day",
\echo     "Average Number of times in a day, a block has been written out from a shared or local buffer in order to make it available for another",
\echo     "Average bumber of times in a day, buffer in ring buffer was reused as part of an I/O operation in the bulkread, bulkwrite, or vacuum",
\echo     "Average number of fsyncs in a day"]);
\echo   } else {
\echo     setTitles(trs[0],["Type of Backend Process","Read requests per day","Read Bytes per day","Write requests to OS per day", "Write Bytes to OS per day","Bytes flushed to disk per day","File extend requests per day","Bytes of file extends per day","Average number of times a block was found in shared buffer buffer per day",
\echo     "Average Number of times in a day, a block has been written out from a shared or local buffer in order to make it available for another",
\echo     "Average bumber of times in a day, buffer in ring buffer was reused as part of an I/O operation in the bulkread, bulkwrite, or vacuum",
\echo     "Average number of fsyncs in a day"]);
\echo   }
\echo   for (let tr of trs){
\echo   }
\echo }else  tab.tBodies[0].innerHTML="IO statistics is available for PostgreSQL 16 and above"
\echo }
\echo function checkreplstat(){
\echo tab=document.getElementById("tblreplstat")
\echo tab.caption.innerHTML="<span>Replication</span>"
\echo let strReps = 0;
\echo let param = params.find(p => p.param === "hot_standby_feedback");
\echo if (typeof param === "undefined") param = {};
\echo if (tab.rows.length > 1){
\echo   for(var i=1;i<tab.rows.length;i++){
\echo     row=tab.rows[i];
\echo     if (row.cells[3].innerText == "streaming") strReps++;
\echo     [4,5,6,7,16,17].forEach(function(num){ cell=row.cells[num]; cell.title=bytesToSize(Number(cell.innerText),1024); 
\echo      if(cell.innerText > 104857600){
\echo       cell.classList.add("warn");
\echo      }else{
\echo       cell.classList.add("lime");
\echo      }
\echo     });
\echo     [14,15].forEach(function(num){  if(row.cells[num].innerText > 20) row.cells[num].classList.add("warn"); });
\echo     if ((obj.primary && (row.cells[13].innerText == "f" || row.cells[2].innerText == "")) || (!obj.primary && row.cells[13].innerText == "f" && row.cells[14].innerText > 1000 )) {
\echo       row.cells[8].classList.add("high");
\echo       row.cells[8].title="Abandoned replication slot";
\echo       document.getElementById("finditem").innerHTML += "<li> Abandoned replication slot : <b>" +  row.cells[8].innerText + "</b> found. This can cause unwanted WAL retention" ;
\echo     }
\echo   }
\echo   if (strReps > 0  && param["val"] == "off" ){ strfind += "<li>Streaming replication(s) found. However, <b>hot_standby_feedback is off</b>. High chance of query cancellation at standby</li>"; 
\echo     param["suggest"] = "on";
\echo   }
\echo }else{
\echo   tab.tBodies[0].innerHTML="No Replication data found"
\echo   if (!obj.primary && param["val"] == "off" ) strfind += "<li><b>hot_standby_feedback is off</b>. High chance of query cancellation at standby</li></li>";
\echo }
\echo }
\echo document.onkeyup = function(e) {
\echo   if (e.altKey && e.which === 73) document.getElementById("topics").scrollIntoView({behavior: "smooth"});
\echo }
\echo </script>
\echo </html>
