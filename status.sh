#!/bin/bash
echo "=============================================="
echo " 컨테이너"
echo "=============================================="
docker compose ps --format "table {{.Name}}\t{{.Status}}"

echo
echo "=============================================="
echo " 노드 역할  (read_only=0 -> Master)"
echo "=============================================="
for n in db001 db002 db003; do
  printf "  %-8s " "$n"
  docker exec "$n" mysql -uroot -p12345 -N \
    -e "select concat('server_id=',@@server_id,'  read_only=',@@read_only)" 2>/dev/null \
    || echo "(접속 불가)"
done

echo
echo "=============================================="
echo " 복제 상태"
echo "=============================================="
for n in db001 db002 db003; do
  R=$(docker exec "$n" mysql -uroot -p12345 -e "show slave status\G" 2>/dev/null \
      | grep -E "Master_Host:|Slave_IO_Running:|Slave_SQL_Running:|Seconds_Behind_Master:")
  if [ -z "$R" ]; then
    echo "  $n : slave 아님 (Master)"
  else
    echo "  $n :"
    echo "$R" | sed 's/^ */      /'
  fi
done

echo
echo "=============================================="
echo " ProxySQL 서버 상태"
echo "=============================================="
docker exec proxysql mysql -h127.0.0.1 -P6032 -uradmin -pradmin \
  -e "select hostgroup_id, hostname, port, status from runtime_mysql_servers;" 2>/dev/null

echo
echo "=============================================="
echo " ProxySQL 라우팅 통계 (누적 쿼리 수)"
echo "=============================================="
docker exec proxysql mysql -h127.0.0.1 -P6032 -uradmin -pradmin \
  -e "select hostgroup, srv_host, status, Queries from stats_mysql_connection_pool;" 2>/dev/null
