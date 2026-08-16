#!/bin/bash
# 중단된 db001 을 다시 올려서 현재 Master 의 Slave 로 편입
set -e
docker compose start db001
echo "db001 기동 대기..."
for i in $(seq 1 30); do
  docker exec db001 mysql -uroot -p12345 -e "select 1" >/dev/null 2>&1 && break
  sleep 2
done

MASTER=""
for n in db002 db003; do
  RO=$(docker exec "$n" mysql -uroot -p12345 -N -e "select @@read_only" 2>/dev/null || echo 1)
  if [ "$RO" = "0" ]; then MASTER=$n; break; fi
done

if [ -z "$MASTER" ]; then
  echo "현재 Master 를 찾을 수 없습니다."
  exit 1
fi

echo "현재 Master = $MASTER  -> db001 을 이 노드의 Slave 로 구성"
docker exec -i db001 mysql -uroot -p12345 2>/dev/null << SQL
set global read_only=1;
stop slave;
reset slave all;
change master to master_host='$MASTER', master_user='repl',
  master_password='12345', master_auto_position=1;
start slave;
SQL

sleep 3
docker exec db001 mysql -uroot -p12345 -e "show slave status\G" 2>/dev/null \
  | grep -E "Master_Host:|Slave_IO_Running:|Slave_SQL_Running:"
