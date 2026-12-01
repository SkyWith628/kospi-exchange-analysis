# =============================================================
# 데이터 수집 → MySQL DB 저장 스크립트 (R)
# 프로젝트: 환율 변화에 따른 코스피 지수 변화 분석 및 예측 모델 구축
# 작성자  : 이하랑
# =============================================================
# [필요 패키지 설치 - 최초 1회]
# install.packages(c("quantmod", "dplyr", "lubridate", "readr", "RMySQL", "DBI"))
#
# [실행 전 확인]
# 1. XAMPP 또는 MySQL 서버가 실행 중이어야 함
# 2. 아래 DB_* 설정값을 본인 환경에 맞게 수정
#
# [실행 방법]
# source("01_data_to_db.R")
# =============================================================

library(quantmod)
library(dplyr)
library(tidyr)
library(lubridate)
library(readr)
library(DBI)
library(RMySQL)

# ──────────────────────────────────────────
# ★ DB 접속 설정 (본인 환경에 맞게 수정)
# ──────────────────────────────────────────
DB_HOST <- "localhost"
DB_PORT <- 3306
DB_USER <- "root"
DB_PASS <- Sys.getenv("DB_PASS", "")   # 환경변수로 받음 (XAMPP 기본값은 빈 문자열)
DB_NAME <- "exchange_kospi_db"

START_DATE <- "2021-01-01"
END_DATE   <- format(Sys.Date(), "%Y-%m-%d")


# ══════════════════════════════════════════════════════════
# STEP 1. MySQL 데이터베이스 및 테이블 생성
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 1. DB 접속 및 테이블 생성\n")
cat("================================================\n")

# DB 없이 먼저 서버에 접속해서 DB 생성
con_root <- dbConnect(MySQL(),
                      host     = DB_HOST,
                      port     = DB_PORT,
                      user     = DB_USER,
                      password = DB_PASS)

dbExecute(con_root, paste0(
  "CREATE DATABASE IF NOT EXISTS ", DB_NAME,
  " CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
))
dbDisconnect(con_root)
cat("  ✓ 데이터베이스 생성 완료:", DB_NAME, "\n")

# 이제 해당 DB에 접속
con <- dbConnect(MySQL(),
                 host     = DB_HOST,
                 port     = DB_PORT,
                 user     = DB_USER,
                 password = DB_PASS,
                 dbname   = DB_NAME)

# ★ LOAD DATA LOCAL INFILE 활성화 (dbWriteTable 저장 오류 해결)
#   이 설정이 없으면 "Loading local data is disabled" 에러로 저장 실패함
tryCatch(
  dbExecute(con, "SET GLOBAL local_infile = true"),
  error = function(e) cat("  ⚠ local_infile 설정 권한 없음 (root로 재시도하거나 RMariaDB 사용)\n")
)
cat("  ✓ DB 접속 성공\n\n")

# ── 환율 테이블 생성
dbExecute(con, "
  CREATE TABLE IF NOT EXISTS exchange_rate (
    date          DATE    NOT NULL COMMENT '날짜(영업일)',
    exchange_rate FLOAT   NOT NULL COMMENT '원/달러 환율 종가',
    PRIMARY KEY (date)
  ) COMMENT='USD/KRW 환율 일별 데이터'
")

# ── 코스피 테이블 생성
dbExecute(con, "
  CREATE TABLE IF NOT EXISTS kospi (
    date   DATE   NOT NULL COMMENT '날짜(영업일)',
    open   FLOAT           COMMENT '시가',
    high   FLOAT           COMMENT '고가',
    low    FLOAT           COMMENT '저가',
    close  FLOAT  NOT NULL COMMENT '종가',
    volume BIGINT          COMMENT '거래량',
    PRIMARY KEY (date)
  ) COMMENT='코스피 지수 일별 데이터'
")

# ── 병합 분석용 테이블 생성
dbExecute(con, "
  CREATE TABLE IF NOT EXISTS exchange_kospi (
    date                 DATE   NOT NULL COMMENT '날짜',
    exchange_rate        FLOAT  NOT NULL COMMENT '원/달러 환율',
    kospi                FLOAT  NOT NULL COMMENT '코스피 종가',
    volume               BIGINT          COMMENT '거래량',
    exchange_rate_change FLOAT           COMMENT '환율 전일대비 변화율(%)',
    kospi_change         FLOAT           COMMENT '코스피 전일대비 변화율(%)',
    exchange_ma7         FLOAT           COMMENT '환율 7일 이동평균',
    exchange_ma30        FLOAT           COMMENT '환율 30일 이동평균',
    kospi_ma7            FLOAT           COMMENT '코스피 7일 이동평균',
    kospi_ma30           FLOAT           COMMENT '코스피 30일 이동평균',
    exchange_lag1        FLOAT           COMMENT '전일 환율',
    exchange_lag5        FLOAT           COMMENT '5일 전 환율',
    exchange_vol7        FLOAT           COMMENT '환율 7일 변동성',
    PRIMARY KEY (date),
    INDEX idx_exchange (exchange_rate),
    INDEX idx_kospi    (kospi)
  ) COMMENT='환율-코스피 병합 분석 테이블'
")

cat("  ✓ 테이블 생성 완료 (exchange_rate / kospi / exchange_kospi)\n")


# ══════════════════════════════════════════════════════════
# STEP 2. 데이터 수집
# ══════════════════════════════════════════════════════════
cat("\n================================================\n")
cat("  STEP 2. 데이터 수집 (Yahoo Finance)\n")
cat("================================================\n")

# ── 환율 수집
cat("[1/2] 환율 데이터 수집 중 (KRW=X)...\n")
tryCatch({
  getSymbols("KRW=X", src="yahoo", from=START_DATE, to=END_DATE, auto.assign=TRUE)
  exchange_df <- data.frame(
    date          = as.Date(index(`KRW=X`)),
    exchange_rate = as.numeric(Cl(`KRW=X`))
  ) %>% filter(!is.na(exchange_rate)) %>% arrange(date)
  cat(paste0("  ✓ 환율 수집 완료: ", nrow(exchange_df), "행\n"))
}, error = function(e) {
  cat("  ⚠ 수집 실패 → 샘플 데이터로 대체\n")
  set.seed(42)
  dates <- seq(as.Date(START_DATE), as.Date(END_DATE), by="day")
  dates <- dates[!weekdays(dates) %in% c("Saturday","Sunday","토요일","일요일")]
  exchange_df <<- data.frame(
    date          = dates,
    exchange_rate = round(1200 + cumsum(rnorm(length(dates), 0, 3)), 2)
  )
})

# ── 코스피 수집
cat("[2/2] 코스피 데이터 수집 중 (^KS11)...\n")
tryCatch({
  getSymbols("^KS11", src="yahoo", from=START_DATE, to=END_DATE, auto.assign=TRUE)
  kospi_df <- data.frame(
    date   = as.Date(index(KS11)),
    open   = as.numeric(Op(KS11)),
    high   = as.numeric(Hi(KS11)),
    low    = as.numeric(Lo(KS11)),
    close  = as.numeric(Cl(KS11)),
    volume = as.numeric(Vo(KS11))
  ) %>% filter(!is.na(close)) %>% arrange(date)
  cat(paste0("  ✓ 코스피 수집 완료: ", nrow(kospi_df), "행\n"))
}, error = function(e) {
  cat("  ⚠ 수집 실패 → 샘플 데이터로 대체\n")
  set.seed(7)
  dates <- seq(as.Date(START_DATE), as.Date(END_DATE), by="day")
  dates <- dates[!weekdays(dates) %in% c("Saturday","Sunday","토요일","일요일")]
  close_vals <- round(2700 + cumsum(rnorm(length(dates), 0, 15)), 2)
  kospi_df <<- data.frame(
    date   = dates,
    open   = round(close_vals * 0.995, 2),
    high   = round(close_vals * 1.010, 2),
    low    = round(close_vals * 0.990, 2),
    close  = close_vals,
    volume = sample(3e8:9e8, length(dates), replace=TRUE)
  )
})


# ══════════════════════════════════════════════════════════
# STEP 3. DB에 저장
# ══════════════════════════════════════════════════════════
cat("\n================================================\n")
cat("  STEP 3. MySQL DB에 데이터 저장\n")
cat("================================================\n")

# 기존 데이터 삭제 후 새로 삽입 (중복 방지)
dbExecute(con, "TRUNCATE TABLE exchange_rate")
dbExecute(con, "TRUNCATE TABLE kospi")

dbWriteTable(con, "exchange_rate", exchange_df,
             append=TRUE, row.names=FALSE)
cat(paste0("  ✓ exchange_rate 테이블 저장 완료: ", nrow(exchange_df), "행\n"))

dbWriteTable(con, "kospi", kospi_df,
             append=TRUE, row.names=FALSE)
cat(paste0("  ✓ kospi 테이블 저장 완료: ", nrow(kospi_df), "행\n"))


# ══════════════════════════════════════════════════════════
# STEP 4. DB에서 데이터 읽어서 전처리 후 병합 테이블 저장
# ══════════════════════════════════════════════════════════
cat("\n================================================\n")
cat("  STEP 4. DB에서 불러와 전처리 → exchange_kospi 저장\n")
cat("================================================\n")

# ★ 핵심: DB에서 직접 읽기 (CSV 아님!)
ex_from_db <- dbGetQuery(con, "SELECT date, exchange_rate FROM exchange_rate ORDER BY date")
kp_from_db <- dbGetQuery(con, "SELECT date, close AS kospi, volume FROM kospi ORDER BY date")

ex_from_db$date <- as.Date(ex_from_db$date)
kp_from_db$date <- as.Date(kp_from_db$date)

cat("  ✓ DB에서 환율 데이터 로드:", nrow(ex_from_db), "행\n")
cat("  ✓ DB에서 코스피 데이터 로드:", nrow(kp_from_db), "행\n")

# 병합 및 전처리
library(zoo)
merged <- inner_join(ex_from_db, kp_from_db, by="date") %>%
  arrange(date) %>%
  mutate(
    exchange_rate_change = (exchange_rate / lag(exchange_rate) - 1) * 100,
    kospi_change         = (kospi / lag(kospi) - 1) * 100,
    exchange_ma7         = rollmean(exchange_rate, 7,  fill=NA, align="right"),
    exchange_ma30        = rollmean(exchange_rate, 30, fill=NA, align="right"),
    kospi_ma7            = rollmean(kospi, 7,  fill=NA, align="right"),
    kospi_ma30           = rollmean(kospi, 30, fill=NA, align="right"),
    exchange_lag1        = lag(exchange_rate, 1),
    exchange_lag5        = lag(exchange_rate, 5),
    exchange_vol7        = rollapply(exchange_rate, 7, sd, fill=NA, align="right")
  ) %>%
  drop_na()

# CSV로도 백업 저장
write_csv(merged, "merged_data.csv")

# DB에 저장
dbExecute(con, "TRUNCATE TABLE exchange_kospi")
dbWriteTable(con, "exchange_kospi", merged, append=TRUE, row.names=FALSE)
cat(paste0("  ✓ exchange_kospi 테이블 저장 완료: ", nrow(merged), "행\n"))

# 저장 확인
count_result <- dbGetQuery(con, "SELECT COUNT(*) AS cnt FROM exchange_kospi")
cat(paste0("  ✓ DB 저장 확인: exchange_kospi 총 ", count_result$cnt, "행\n"))

dbDisconnect(con)

cat("\n✅ 완료! 다음 단계: source('02_analysis_ml.R')\n")
cat("   MySQL Workbench 또는 phpMyAdmin에서 DB 확인 가능\n")