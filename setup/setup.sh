#!/bin/bash
# ============================================================
#  자동 초기 설정
#  1) db001(Master)에 필요한 계정과 테스트 DB 생성
#  2) db002, db003을 db001의 Slave로 구성
#  compose가 1회 실행하고 종료합니다.
# ============================================================

set -e

RPW="12345"

say() { echo ""; echo "=== $* ==="; }

wait_db() {
    local host=$1
    for i in $(seq 1 60); do
        if mysql -h"$host" -uroot -p"$RPW" -e "select 1" >/dev/null 2>&1; then
            echo "  $host 접속 확인"
            return 0
        fi
        sleep 2
    done
    echo "  [실패] $host 에 접속할 수 없습니다"
    return 1
}

# 첫 인자는 호스트, 나머지는 그대로 mysql 클라이언트에 전달됨
q() {
    local h="$1"; shift
    mysql -h"$h" -uroot -p"$RPW" "$@" 2>/dev/null
}

# ------------------------------------------------------------
say "1/5  DB 3대 접속 대기"
for h in db001 db002 db003; do wait_db "$h"; done

# ------------------------------------------------------------
say "2/5  db001 계정 생성"

q db001 << SQL
-- 복제용
create user if not exists 'repl'@'%' identified by '12345';
grant replication slave on *.* to 'repl'@'%';

-- Orchestrator용
create user if not exists 'orc_client_user'@'%' identified by 'orc_client_password';
grant super, process, replication slave, reload, drop on *.* to 'orc_client_user'@'%';
grant select on mysql.slave_master_info to 'orc_client_user'@'%';

-- ProxySQL 모니터링용
create user if not exists 'monitor'@'%' identified by 'monitor';
grant replication client on *.* to 'monitor'@'%';

-- Prometheus exporter용
create user if not exists 'exporter'@'%' identified by 'exporter123';
grant process, replication client, select on *.* to 'exporter'@'%';

-- 애플리케이션용
create user if not exists 'appuser'@'%' identified by 'apppass';

flush privileges;
SQL
echo "  repl / orc_client_user / monitor / exporter / appuser 생성"

# ------------------------------------------------------------
say "3/5  테스트 DB 및 테이블 생성"

q db001 << 'SQL'
create database if not exists testdb default character set utf8;
grant select, insert, update, delete on testdb.* to 'appuser'@'%';
flush privileges;

use testdb;
create table if not exists insert_test (
  hostname    varchar(10) not null,
  insert_time datetime    not null
);
SQL
echo "  testdb.insert_test 생성"

# ------------------------------------------------------------
say "4/5  db002, db003 을 Slave 로 구성"

for s in db002 db003; do
    q "$s" << SQL
stop slave;
reset slave all;
reset master;
change master to
  master_host='db001',
  master_user='repl',
  master_password='12345',
  master_auto_position=1;
start slave;
SQL
    echo "  $s -> db001 복제 시작"
done

# ------------------------------------------------------------
say "5/5  복제 상태 확인"
sleep 5

FAIL=0
for s in db002 db003; do
    OUT=$(q "$s" -e "show slave status\G" || true)
    IO=$(echo "$OUT"  | grep -m1 "Slave_IO_Running:"  | awk '{print $2}')
    SQLT=$(echo "$OUT" | grep -m1 "Slave_SQL_Running:" | awk '{print $2}')
    MH=$(echo "$OUT"  | grep -m1 "Master_Host:"       | awk '{print $2}')

    printf "  %-7s Master_Host=%-7s IO=%-4s SQL=%-4s" "$s" "$MH" "$IO" "$SQLT"
    if [ "$IO" = "Yes" ] && [ "$SQLT" = "Yes" ]; then
        echo "  [OK]"
    else
        echo "  [확인 필요]"
        FAIL=1
        echo "$OUT" | grep -E "Last_IO_Error:|Last_SQL_Error:" | sed 's/^/      /'
    fi
done

echo ""
if [ "$FAIL" = "0" ]; then
    echo "############################################"
    echo "  초기 설정 완료"
    echo "############################################"
else
    echo "일부 노드의 복제가 정상이 아닙니다. 위 에러를 확인하세요."
fi

exit 0
