#!/bin/bash
# Master(db001) 를 중단시켜 자동 Failover 를 확인
set -e
echo ">>> 현재 상태"
bash "$(dirname "$0")/status.sh" | grep -A5 "노드 역할"

echo
echo ">>> db001 (Master) 중단"
docker compose stop db001

echo
echo ">>> Orchestrator 감지 및 승격 대기 (최대 60초)"
NEW_MASTER=""
for i in $(seq 1 30); do
  LINE=""
  for N in db002 db003; do
    RO=$(docker exec "$N" mysql -uroot -p12345 -N -e "select @@read_only" 2>/dev/null || echo "?")
    LINE="$LINE $N=$RO"
    if [ "$RO" = "0" ]; then NEW_MASTER="$N"; fi
  done
  printf "\r    %2ds  read_only:%s " "$((i*2))" "$LINE"
  if [ -n "$NEW_MASTER" ]; then
    echo; echo "    -> $NEW_MASTER 가 Master 로 승격됨 (약 $((i*2))초)"; break
  fi
  sleep 2
done

if [ -z "$NEW_MASTER" ]; then
  echo; echo "    -> 60초 내에 승격이 확인되지 않음. orchestrator 로그를 확인하세요."
fi

echo
echo ">>> 승격 후 상태"
bash "$(dirname "$0")/status.sh"
