#!/bin/bash
# 쓰기(INSERT) 라우팅 테스트
# 출력이 없는 것이 정상. Ctrl+C 로 중단 후 결과 확인:
#   docker exec db001 mysql -uroot -p12345 -e "select * from testdb.insert_test;" 2>/dev/null
while true; do
    docker exec proxysql mysql -uappuser -papppass -h127.0.0.1 -P6033 -N \
      -e "insert into testdb.insert_test select @@hostname, now()" 2>/dev/null
    sleep 1
done
