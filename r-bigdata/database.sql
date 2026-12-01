-- =============================================================
-- DB 설계 및 데이터 관리 SQL
-- 프로젝트: 환율 변화에 따른 코스피 지수 변화 분석 및 예측 모델 구축
-- 작성자  : 이하랑
-- =============================================================
-- 실행 방법: mysql -u root -p < database.sql
-- R에서 연동:
--   library(RMySQL)
--   con <- dbConnect(MySQL(), user="root", password="****",
--                    dbname="exchange_kospi_db", host="localhost")
-- =============================================================

CREATE DATABASE IF NOT EXISTS exchange_kospi_db
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

USE exchange_kospi_db;

-- 1. 환율 테이블
CREATE TABLE IF NOT EXISTS exchange_rate (
    date          DATE      NOT NULL  COMMENT '날짜 (영업일)',
    exchange_rate FLOAT     NOT NULL  COMMENT '원/달러 환율 (종가)',
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (date)
) COMMENT='USD/KRW 환율 일별 데이터';

-- 2. 코스피 테이블
CREATE TABLE IF NOT EXISTS kospi (
    date       DATE      NOT NULL  COMMENT '날짜 (영업일)',
    open       FLOAT               COMMENT '시가',
    high       FLOAT               COMMENT '고가',
    low        FLOAT               COMMENT '저가',
    close      FLOAT     NOT NULL  COMMENT '종가',
    volume     BIGINT              COMMENT '거래량',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (date)
) COMMENT='코스피 지수 일별 데이터';

-- 3. 병합 메인 테이블 (분석용)
CREATE TABLE IF NOT EXISTS exchange_kospi (
    date                 DATE   NOT NULL  COMMENT '날짜',
    exchange_rate        FLOAT  NOT NULL  COMMENT '원/달러 환율',
    kospi                FLOAT  NOT NULL  COMMENT '코스피 종가',
    volume               BIGINT           COMMENT '코스피 거래량',
    exchange_rate_change FLOAT            COMMENT '환율 전일대비 변화율 (%)',
    kospi_change         FLOAT            COMMENT '코스피 전일대비 변화율 (%)',
    exchange_ma7         FLOAT            COMMENT '환율 7일 이동평균',
    exchange_ma30        FLOAT            COMMENT '환율 30일 이동평균',
    kospi_ma7            FLOAT            COMMENT '코스피 7일 이동평균',
    kospi_ma30           FLOAT            COMMENT '코스피 30일 이동평균',
    exchange_lag1        FLOAT            COMMENT '전일 환율',
    exchange_lag5        FLOAT            COMMENT '5일 전 환율',
    exchange_vol7        FLOAT            COMMENT '환율 7일 변동성(std)',
    created_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (date),
    INDEX idx_exchange  (exchange_rate),
    INDEX idx_kospi     (kospi),
    INDEX idx_date      (date)
) COMMENT='환율-코스피 병합 분석 테이블';

-- 4. 예측 결과 저장 테이블
CREATE TABLE IF NOT EXISTS prediction_result (
    id              INT AUTO_INCREMENT PRIMARY KEY,
    date            DATE        NOT NULL  COMMENT '예측 대상 날짜',
    model_name      VARCHAR(50) NOT NULL  COMMENT '모델명',
    actual_kospi    FLOAT                 COMMENT '실제 코스피',
    predicted_kospi FLOAT                 COMMENT '예측 코스피',
    error           FLOAT                 COMMENT '오차',
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_model (model_name),
    INDEX idx_date  (date)
) COMMENT='머신러닝 예측 결과 저장';

-- =============================================================
-- R에서 DB에 데이터 저장하는 코드 예시 (주석)
-- =============================================================
-- library(RMySQL)
-- library(readr)
-- con <- dbConnect(MySQL(), user="root", password="비밀번호",
--                  dbname="exchange_kospi_db", host="localhost")
-- df <- read_csv("processed_data.csv")
-- dbWriteTable(con, "exchange_kospi", df, append=TRUE, row.names=FALSE)
-- dbDisconnect(con)

-- =============================================================
-- 분석 쿼리 예시
-- =============================================================

-- [쿼리 1] 연도별 환율 & 코스피 평균
SELECT YEAR(date) AS year,
       ROUND(AVG(exchange_rate), 2) AS avg_exchange_rate,
       ROUND(AVG(kospi), 2)         AS avg_kospi,
       COUNT(*)                     AS trading_days
FROM exchange_kospi
GROUP BY YEAR(date)
ORDER BY year;

-- [쿼리 2] 환율 구간별 코스피 평균
SELECT CASE WHEN exchange_rate >= 1400 THEN '1400원 이상' ELSE '1400원 미만' END AS rate_category,
       ROUND(AVG(kospi), 2)         AS avg_kospi,
       ROUND(AVG(exchange_rate), 2) AS avg_exchange,
       COUNT(*)                     AS days
FROM exchange_kospi
GROUP BY rate_category;

-- [쿼리 3] 환율 급등일(+1% 이상) 코스피 반응
SELECT date, exchange_rate,
       ROUND(exchange_rate_change, 2) AS exchange_change_pct,
       kospi,
       ROUND(kospi_change, 2)         AS kospi_change_pct
FROM exchange_kospi
WHERE exchange_rate_change >= 1.0
ORDER BY exchange_rate_change DESC
LIMIT 20;

-- [쿼리 4] 월별 집계
SELECT DATE_FORMAT(date, '%Y-%m')   AS month,
       ROUND(AVG(exchange_rate), 2) AS avg_exchange,
       ROUND(AVG(kospi), 2)         AS avg_kospi,
       ROUND(AVG(volume)/1e8, 2)    AS avg_volume_100M
FROM exchange_kospi
GROUP BY DATE_FORMAT(date, '%Y-%m')
ORDER BY month;

-- [쿼리 5] 모델별 예측 성능
SELECT model_name,
       ROUND(SQRT(AVG(POW(error,2))), 2) AS RMSE,
       ROUND(AVG(ABS(error)), 2)          AS MAE,
       COUNT(*)                           AS test_count
FROM prediction_result
GROUP BY model_name
ORDER BY RMSE;
