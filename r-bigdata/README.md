# R + MySQL follow-up (빅데이터 기말 프로젝트, 2026-1)

2025년 2학기 논문(상위 폴더)에서는 월별 데이터로 "환율과 코스피 수익률이 음의 상관"이라는 것까지 봤습니다. 이 폴더는 다음 학기 빅데이터 수업에서 같은 질문을 **일별 데이터**로 다시 본 기말 프로젝트입니다. 데이터를 수집해 MySQL에 넣고, 거기서 다시 읽어 여러 모델을 돌렸습니다.

결론부터 말하면 **환율 지표만으로 코스피 지수를 예측하는 데는 실패했고**, 그 이유를 확인한 것이 이 프로젝트에서 얻은 것입니다.

## What it does

1. `01_data_to_db.R`: Yahoo Finance에서 USD/KRW(`KRW=X`)와 코스피(`^KS11`) 일별 종가를 받아(2021-02~2026-06) 이동평균·래그·변동성 파생변수를 만들고 MySQL 3개 테이블(`exchange_rate`, `kospi`, `exchange_kospi`)에 저장합니다.
2. `database.sql`: 같은 스키마와 분석용 조회 쿼리 5개. 날짜가 PK이고, 적재 스크립트는 테이블을 비운 뒤 다시 넣기 때문에 재실행해도 행이 중복되지 않습니다.
3. `02_final_analysis.R`: DB에서 읽어 회귀(lm), 로지스틱 회귀, Decision Tree / Random Forest 비교, K-means, k-NN, 연관규칙(apriori), 감성분석을 수업 챕터 순서대로 돌리고 차트 12장을 저장합니다.

`data/merged_data.csv`는 1번 스크립트가 만든 병합 데이터(1,138일)라서 DB 없이도 내용을 볼 수 있습니다.

## Results

| 분석 | 결과 | 해석 |
| --- | --- | --- |
| 다중회귀 (전체 기간 적합) | R² = 0.316 | 학습 데이터 안에서도 설명력이 낮음 |
| 회귀 모델 비교 (앞 80% 학습, 뒤 20% 테스트) | LR / DT / RF 모두 테스트 R² 약 -2 | 평균만 찍는 것보다 못함 |
| k-NN 3분류 (상승·보합·하락) | 정확도 38.6% | 테스트 구간 "상승" 비율(47%)보다 낮음 |

![Actual vs predicted](charts/chart_04_regression_timeseries.png)

테스트 구간(2025년 말~2026년)은 코스피가 3,500 안팎에서 8,000대로 오른 시기라 학습 구간에 없던 값입니다. 트리 모델은 학습 범위 밖으로 예측하지 못하고, 환율 변수로는 이 상승을 설명할 수 없었습니다. 시간 순서대로 나눠 평가했기 때문에 이 한계가 숫자로 드러났습니다. 무작위로 섞어 나눴다면 점수는 좋게 나왔겠지만 의미 없는 결과였을 겁니다.

감성분석(`chart_12`)은 직접 만든 단어 사전과 예시 문장 4개로 기법만 시연한 것이라 분석 결과로 보지 않습니다.

## Run

R 패키지: `quantmod dplyr tidyr lubridate readr DBI RMySQL zoo ggplot2 ggcorrplot rpart randomForest cluster class arules SentimentAnalysis tm`

```sh
export DB_PASS=...           # MySQL 비밀번호 (없으면 빈 문자열)
Rscript 01_data_to_db.R      # 수집 + DB 저장
Rscript 02_final_analysis.R  # 분석 + 차트 저장
```

## Charts

| | |
| --- | --- |
| ![](charts/chart_01_exchange_rate.png) | ![](charts/chart_02_kospi.png) |
| ![](charts/chart_03_heatmap.png) | ![](charts/chart_07_model_comparison.png) |
| ![](charts/chart_08_feature_importance.png) | ![](charts/chart_10_knn_confusion.png) |
