---
date: 2026-12-04
keywords: ["phpunit", "paratest", "mariadb", "innodb", "buffer-pool"]
trigger-on: ["paratest-parallelism", "local-test-suite-database"]
---

## Paratest at 4 processes can abort the shared MariaDB container mid-suite

Running a full PHP suite with `PARATEST_PROCESSES=4` (the default in these repos) against the shared dev MariaDB aborts `shared-db-1` with exit 134. The container log names the cause directly: `[FATAL] InnoDB: Over 95 percent of the buffer pool is occupied by lock heaps or the adaptive hash index! … review if innodb_buffer_pool_size=126M could be bigger`, then `mariadbd got signal 6`. The suite then reports thousands of errors that look like application failures — `SQLSTATE[HY000] [1042]`/`[2002] getaddrinfo for db failed` once the container is down, or `Table '<shard>_phpunit_N.trips' doesn't exist` if a shard was mid-copy — while the real cause is one container crash. Two mitigations: pass `PARATEST_PROCESSES=2` (validated green on a 6.6 k-test suite), or raise the shared MariaDB's `innodb_buffer_pool_size`. Before diagnosing any mass failure, check `docker ps -a` for an exited `shared-db-1` and read its last lines; a crashed dependency is not a regression in the branch under test.
