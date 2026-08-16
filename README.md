# MySQL HA Stack

Percona 5.7.30 1 Master / 2 Slave · ProxySQL R/W Split · Orchestrator Auto-Failover · Prometheus + Grafana

```text
                               Client / App
                      (knows only one address :16033)
                                     |
                       +-------------v-------------+
                       |          ProxySQL         |
                       |   decides where to send   |
                       |   write -> db001 only     |
                       |   read  -> all 3 nodes    |
                       +-------------+-------------+
                                     |
           +-------------------------+-------------------------+
           |                         |                         |
    +------v------+           +------v------+           +------v------+
    |    db001    |           |    db002    |           |    db003    |
    |   Master    |           |    Slave    |           |    Slave    |
    |  read+write |           |  read only  |           |  read only  |
    |    :5001    |           |    :5002    |           |    :5003    |
    +------+------+           +------^------+           +------^------+
           |                         |                         |
           +-------------------------+-------------------------+
             GTID replication  (db001 copies to db002 / db003)
```

데이터 경로 밖에서 전체를 지켜보는 두 부분:

```text
   [ Orchestrator :3000 ]     3대를 5초마다 확인, Master 장애 시 자동 승격

   [ exporter x3 ]  -->  [ Prometheus :9090 ]  -->  [ Grafana :13000 ]
        지표 수집               15초마다 저장            그래프로 확인
```

---

## 사전 요구사항

| 항목 | 요구 사항 |
|-|-|
| Docker Engine | 20.10 이상 |
| Docker Compose | v2 (`docker compose`, 하이픈 없음) |
| 메모리 | 8 GB 이상 권장 (컨테이너 12개) |
| 여유 디스크 | 5 GB 이상 |
| 사용 포트 | 3000, 5001-5003, 9090, 13000, 16032, 16033 |

---

## 실행

```bash
tar xzf mysql-ha-stack.tar.gz
cd mysql-ha-stack
docker compose up -d
```

`chmod +x` 는 불필요 없다. `setup.sh` 는 `entrypoint: ["bash","/setup/setup.sh"]` 로 직접 호출,
DB / ProxySQL 설정 파일은 컨테이너 기동 시 내부로 복사한 뒤 권한을 재설정하므로
호스트 쪽 파일 권한(zip 해제 시 실행 권한 소실, world-writable 등)과 무관하게 동작.

진행 상황:

```bash
docker compose logs -f setup
```

완료 신호:

```
  db002   Master_Host=db001  IO=Yes  SQL=Yes   [OK]
  db003   Master_Host=db001  IO=Yes  SQL=Yes   [OK]

############################################
  초기 설정 완료
############################################
```

상태 확인은 `bash status.sh`.

---

## 접속 정보

| 서비스 | 주소 | 계정 |
|-|-|-|
| Orchestrator UI | http://localhost:3000 | — |
| Grafana | http://localhost:13000 | admin / grafana123 |
| Prometheus | http://localhost:9090 | — |
| ProxySQL (앱) | localhost:16033 | appuser / apppass |
| ProxySQL (관리) | localhost:16032 | radmin / radmin |
| db001 (Master) | localhost:5001 | root / 12345 |
| db002 (Slave) | localhost:5002 | root / 12345 |
| db003 (Slave) | localhost:5003 | root / 12345 |

VMware 게스트에서는 `localhost` 대신 게스트 IP 를 사용.

### 자동 생성 계정

### 자동 생성 계정

| 계정 | 용도 |
|-|-|
| `root` | 관리 |
| `repl` | 복제 |
| `orc_client_user` | Orchestrator |
| `monitor` | ProxySQL 헬스체크 |
| `exporter` | Prometheus |
| `appuser` | 애플리케이션 |

비밀번호는 `.env` 파일에서 설정한다. `.env.example`을 복사해 사용:

> 위 계정 정보는 **로컬 실습 전용**. 운영 전환 시 조치는 아래 보안 고려사항 참고.

---

## 검증

| 스크립트 | 확인 항목 | 기대 결과 |
|-|-|-|
| `bash test-read.sh` | 읽기 분산 | hostname 이 db001 / db002 / db003 으로 순환 출력 |
| `bash test-write.sh` | 쓰기 라우팅 | 출력 없음. `insert_test` 조회 시 hostname 이 전부 db001 |
| `bash failover-test.sh` | Failover | db001 중단 → db002 또는 db003 중 하나가 자동 승격 |
| `bash failback-db001.sh` | 복구 | db001 재기동 → 현재 Master 의 Slave 로 재편입 |

```bash
docker exec db001 mysql -uroot -p12345 -e "select * from testdb.insert_test;" 2>/dev/null
```

측정값: db001 중단 시점부터 신규 Master 의 `read_only=0` 전환까지 **약 30초 소요**
(Orchestrator `InstancePollSeconds=5` + 승격 + ProxySQL `monitor_read_only_interval=1.5s` 반영).

> 승격 대상은 Orchestrator 가 매 회차 동적으로 선정한다. db002 로 고정되지 않으므로
> `failover-test.sh` 는 두 슬레이브를 모두 폴링.

---

## Grafana

http://localhost:13000 (admin / grafana123)

Dashboards → New → Import → ID `7362` → 데이터소스 `Prometheus` → Import

타겟 상태는 http://localhost:9090/targets 에서 확인.

---

## 정리

```bash
docker compose stop      # 컨테이너 중지, 데이터 유지
docker compose down      # 컨테이너 삭제, 데이터 유지
docker compose down -v   # 데이터까지 삭제
```

`proxysql.cnf` 수정 후 반영 (restart 로는 미반영):

```bash
docker compose up -d --force-recreate proxysql
```

---

## 파일 구조

```text
mysql-ha-stack/
|-- docker-compose.yml
|-- setup/
|   `-- setup.sh                     계정 생성 + 복제 구성
|-- conf/
|   |-- db001/my.cnf                 server-id 100
|   |-- db002/my.cnf                 server-id 200, read_only
|   |-- db003/my.cnf                 server-id 300, read_only
|   |-- proxysql/proxysql.cnf        hostgroup / 유저 / 쿼리룰
|   |-- orchestrator/orchestrator.conf.json
|   |-- prometheus/prometheus.yml
|   `-- grafana/provisioning/datasources/prometheus.yml
|-- status.sh
|-- test-read.sh
|-- test-write.sh
|-- failover-test.sh
`-- failback-db001.sh
```

---

## 설계 결정

| 항목 | 결정 | 비고 |
|-|-|-|
| 네트워크 | compose 자동 생성 | `docker network create` 불필요 |
| 볼륨 | named volume | 호스트 경로 권한 이슈 제거 |
| 설정 파일 | `:ro` 마운트 후 컨테이너 내부에서 `cp` + `chmod 644` | 호스트 파일 권한과 무관하게 동작 |
| `setup.sh` 실행 | `entrypoint: ["bash","/setup/setup.sh"]` | `chmod +x` 불필요 |
| 계정 · 복제 | `setup` 컨테이너 1회 실행 후 종료 | SQL 수기 입력 제거 |
| ProxySQL 규칙 | `proxysql.cnf` 선언 + `--initial` | runtime / disk 저장 누락 제거 |
| Orchestrator 등록 | `orchestrator-discover` 가 3노드 순차 API 호출 | 수동 등록 누락 방지 |
| MySQL 로그 | `log-error` 미사용, stderr 출력 | 로그 디렉터리 권한 문제 회피 |
| Grafana | `GF_ANGULAR_SUPPORT_ENABLED=true` | 구버전 Angular 대시보드 호환 |
| 이미지 태그 | 전 서비스 태그 고정 | 재현성 확보 |

### 쿼리 라우팅

| Rule | 패턴 | → Hostgroup |
|-|-|-|
| 1 | `^select.*for update` | 10 (writer) |
| 2 | `^select` | 20 (reader) |
| default | 그 외 전부 | 10 (writer) |

writer / reader 는 `read_only` 값으로 동적 판별
(`mysql_replication_hostgroups`, `check_type=read_only`).
Failover 로 Master 가 바뀌어도 write 대상이 자동 전환되므로 애플리케이션 설정 변경 불필요.

### 기동 순서

```text
[1]  db001 · db002 · db003
       healthcheck: mysqladmin ping
              |
              v   service_healthy
[2]  setup
       계정 생성 + CHANGE MASTER TO -> 완료 후 종료
              |
              v   service_completed_successfully
[3]  orchestrator · proxysql · exporter x3
              |
              v
[4]  prometheus -> grafana
```

---

## 트러블슈팅

구축 과정에서 실제로 겪은 이슈와 조치. 모두 `docker-compose.yml` / `conf/` 수준에서 항구 조치.

| # | 증상 | 원인 | 조치 |
|-|-|-|-|
| 1 | `my.cnf` 설정이 전부 무시됨 | zip 해제 시 파일이 world-writable 이 되어 MySQL 이 조용히 무시 | entrypoint 에서 컨테이너 내부로 `cp` 후 `chmod 644` |
| 2 | `START SLAVE` 시 `ERROR 1794` | `my.cnf` 무시로 `server-id=0` 상태 | 노드별 `server-id`(100/200/300) 명시 + 1번 조치 선행 |
| 3 | 컨테이너가 기동 직후 종료 | `log-error` 지정 경로에 쓰기 권한 없음 | `log-error` 미사용, stderr 로 출력 |
| 4 | 재기동 시 쿼리 룰이 사라짐 | ProxySQL Admin 에서 `LOAD` / `SAVE` 누락 | `proxysql.cnf` 선언 + `--initial` 로 기동 |
| 5 | Grafana 대시보드 패널 미표시 | ID 7362(구 PMM) 가 Angular 패널 사용, Grafana 11 에서 기본 비활성 | `GF_ANGULAR_SUPPORT_ENABLED=true` |

### 확인 명령

```bash
# 설정이 실제로 반영됐는지
docker exec db001 mysql -uroot -p12345 -e "select @@server_id, @@gtid_mode, @@read_only"

# 복제 상태
docker exec db002 mysql -uroot -p12345 -e "show slave status\G" | grep -E "Master_Host|Running|Seconds_Behind"

# ProxySQL 이 보는 서버 상태
docker exec proxysql mysql -h127.0.0.1 -P6032 -uradmin -pradmin \
  -e "select hostgroup_id, hostname, status from runtime_mysql_servers"
```

---

## 보안 고려사항

운영 환경으로 옮길 경우  선행 요구 사항.

| 구분 | 현재 상태 | 조치 |
|-|-|-|
| 인증 정보 | `root/12345` 등이 compose · cnf 에 평문 | `.env` 분리 또는 Docker secrets, 강한 비밀번호 |
| ProxySQL Admin | `admin:admin` 기본 계정 유지, `0.0.0.0:6032` 바인딩 | 기본 계정 제거, 관리 인터페이스는 내부망 / 루프백 한정 |
| `orc_client_user` | `SUPER, PROCESS, REPLICATION SLAVE, RELOAD, DROP ON *.*` | Orchestrator 문서 기준 최소 권한으로 축소 |
| `exporter` | `PROCESS, REPLICATION CLIENT, SELECT ON *.*` | `SELECT ON *.*` 제거, 앞의 두 권한만 유지 |
| 슬레이브 쓰기 차단 | `read_only` 만 설정 (root 는 쓰기 가능) | `super_read_only=ON` 추가 |
| MySQL 버전 | Percona 5.7.30 (5.7 계열은 EOL) | 8.0 이상으로 업그레이드 검토 |
| 포트 노출 | DB 3대가 호스트로 직접 노출 (5001-5003) | 운영에서는 ProxySQL 만 노출 |

---

## 한계 및 개선 방향

| 구분 | 현재 구성 | 개선 방향 |
|-|-|-|
| 가용성 | ProxySQL · Orchestrator 가 각각 단일 인스턴스 (SPOF) | ProxySQL 이중화 + Keepalived VIP, Orchestrator 3노드 raft |
| 정합성 | 비동기 복제 — Master 장애 시 마지막 트랜잭션 유실 가능 (RPO 미보장) | 반동기 복제(`rpl_semi_sync`) 또는 Group Replication |
| 운영 | Grafana 대시보드 수동 Import | `provisioning/dashboards` 로 자동화 |
| 배포 | 단일 호스트 (호스트 장애 = 전체 장애) | 노드 분산 배치 |

---

## 작성

김기준 · 클라우드 기반 AI 보안 엔지니어링 과정 미니 프로젝트 · 2026.08

