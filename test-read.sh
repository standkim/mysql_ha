#!/bin/bash
# 읽기(SELECT) 로드밸런싱 테스트
# hostname 이 db001/db002/db003 으로 번갈아 나오면 정상. Ctrl+C 로 중단.
while true; do
    docker exec proxysql mysql -uappuser -papppass -h127.0.0.1 -P6033 -N \
      -e "select @@hostname, now()" 2>/dev/null
    sleep 1
done
