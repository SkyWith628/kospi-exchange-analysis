# =============================================================
# 빅데이터 분석 최종 통합 스크립트 (R)
# 프로젝트: 환율 변화에 따른 코스피 지수 변화 분석 및 예측 모델 구축
# 작성자  : 이하랑
# =============================================================
# [실행 순서]
#   1) 01_data_to_db.R   → 데이터 수집 및 MySQL DB 저장
#   2) 02_final_analysis.R (이 파일) → 분석 + 머신러닝 + 시각화 전체
#
# [적용 분석 기법 - 강의 Chapter 8~12]
#   Ch8  연관규칙분석   (arules, apriori)
#   Ch9  다중선형회귀   (lm)  +  로지스틱회귀 (glm)
#   Ch10 텍스트마이닝/감성분석 (SentimentAnalysis, tm)
#   Ch11 군집분석       (cluster, kmeans)
#   Ch12 분류분석       (class, knn)
#   + 추가 비교 모델    (Decision Tree, Random Forest)
#
# [필요 패키지 설치 - 최초 1회]
install.packages(c("DBI","RMySQL","dplyr","zoo","ggplot2","ggcorrplot",
                   "randomForest","rpart","arules","cluster","class",
                   "SentimentAnalysis","tm","scales"))
#
# ※ 그래프 라벨은 영어(한글 깨짐 방지), 주석·콘솔 출력은 한글.
# =============================================================

library(DBI); library(RMySQL); library(dplyr); library(zoo)
library(ggplot2); library(ggcorrplot)

# ──────────────────────────────────────────
# ★ DB 접속 설정 (01_data_to_db.R과 동일하게 맞출 것)
# ──────────────────────────────────────────
DB_HOST <- "localhost"; DB_PORT <- 3306
DB_USER <- "root";      DB_PASS <- Sys.getenv("DB_PASS", "")
DB_NAME <- "exchange_kospi_db"

# ──────────────────────────────────────────
# 그래프 공통 테마 & 색상 (한 번만 정의)
# ──────────────────────────────────────────
theme_custom <- theme_minimal(base_size=12) +
  theme(plot.background  = element_rect(fill="#1a1a2e", color=NA),
        panel.background = element_rect(fill="#1a1a2e", color=NA),
        panel.grid.major = element_line(color="#2a2a4a"),
        panel.grid.minor = element_blank(),
        text             = element_text(color="white"),
        axis.text        = element_text(color="#aaaacc"),
        plot.title       = element_text(size=14, face="bold"),
        plot.subtitle    = element_text(size=11, color="#aaaacc"),
        legend.background= element_rect(fill="#1a1a2e"),
        legend.key       = element_rect(fill="#1a1a2e"),
        strip.text       = element_text(color="white", face="bold"),
        strip.background = element_rect(fill="#2a2a4a"))

COL_BLUE <- "#4361ee"; COL_GREEN <- "#06d6a0"
COL_ORANGE <- "#f77f00"; COL_RED <- "#ef233c"


# ══════════════════════════════════════════════════════════
# STEP 1. DB에서 데이터 로드 (공통 - 한 번만)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 1. MySQL DB에서 데이터 로드\n")
cat("================================================\n")

con <- dbConnect(MySQL(), host=DB_HOST, port=DB_PORT,
                 user=DB_USER, password=DB_PASS, dbname=DB_NAME)
df <- dbGetQuery(con, "
  SELECT date, exchange_rate, kospi, volume,
         exchange_rate_change, kospi_change,
         exchange_ma7, exchange_ma30, kospi_ma7, kospi_ma30,
         exchange_lag1, exchange_lag5, exchange_vol7
  FROM exchange_kospi ORDER BY date
")
dbDisconnect(con)
df$date <- as.Date(df$date)
cat(paste0("  ✓ DB 로드 완료: ", nrow(df), "행 × ", ncol(df), "열\n"))
cat(paste0("  기간: ", min(df$date), " ~ ", max(df$date), "\n\n"))


# ══════════════════════════════════════════════════════════
# STEP 2. 기초 통계 분석 (설명용)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 2. 기초 통계 분석\n")
cat("================================================\n")

corr_val <- cor(df$exchange_rate, df$kospi, use="complete.obs")
cat(sprintf("\n  환율 평균: %.1f원 / 코스피 평균: %.1f\n",
            mean(df$exchange_rate), mean(df$kospi)))
cat(sprintf("  환율-코스피 상관계수: %.4f\n", corr_val))
if (corr_val < -0.3) {
  cat("  → 음의 상관관계: 환율 상승 시 코스피 하락 경향\n\n")
} else if (corr_val > 0.3) {
  cat("  → 양의 상관관계\n\n")
} else {
  cat("  → 상관관계 약함\n\n")
}

# 기초 시각화: 환율 & 코스피 추이 + 상관관계 히트맵 ----------
g_rate <- ggplot(df, aes(x=date)) +
  geom_line(aes(y=exchange_rate, color="Exchange Rate"), linewidth=0.8) +
  geom_line(aes(y=exchange_ma30, color="30-day MA"), linewidth=1.1, linetype="dashed") +
  scale_color_manual(values=c("Exchange Rate"=COL_BLUE,"30-day MA"=COL_ORANGE)) +
  labs(title="USD/KRW Exchange Rate Trend (2021-2026)",
       x="Date", y="Exchange Rate (KRW)", color=NULL) + theme_custom
print(g_rate)
ggsave("chart_01_exchange_rate.png", g_rate, width=12, height=4, dpi=150, bg="#1a1a2e")

g_kospi <- ggplot(df, aes(x=date)) +
  geom_line(aes(y=kospi, color="KOSPI"), linewidth=0.8) +
  geom_line(aes(y=kospi_ma30, color="30-day MA"), linewidth=1.1, linetype="dashed") +
  scale_color_manual(values=c("KOSPI"=COL_GREEN,"30-day MA"=COL_ORANGE)) +
  labs(title="KOSPI Index Trend (2021-2026)",
       x="Date", y="KOSPI Index", color=NULL) + theme_custom
print(g_kospi)
ggsave("chart_02_kospi.png", g_kospi, width=12, height=4, dpi=150, bg="#1a1a2e")

corr_cols <- c("exchange_rate","kospi","volume",
               "exchange_rate_change","kospi_change","exchange_ma7","kospi_ma7")
cm_mat <- cor(df[, corr_cols], use="complete.obs")
colnames(cm_mat) <- rownames(cm_mat) <- c("ExRate","KOSPI","Volume",
                                          "ExRate_Chg","KOSPI_Chg","ExRate_MA7","KOSPI_MA7")
g_heat <- ggcorrplot(cm_mat, method="square", type="lower", lab=TRUE, lab_size=3,
                     colors=c(COL_RED,"white",COL_BLUE), title="Correlation Heatmap") +
  theme_custom + theme(axis.text.x=element_text(angle=45, hjust=1))
print(g_heat)
ggsave("chart_03_heatmap.png", g_heat, width=8, height=6, dpi=150, bg="#1a1a2e")
cat("  ✓ chart_01_exchange_rate.png / chart_02_kospi.png / chart_03_heatmap.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 3. [Ch9-A] 다중선형 회귀분석 (lm)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 3. [Ch9-A] 다중선형 회귀분석 (lm)\n")
cat("================================================\n")

mod1 <- lm(kospi ~ exchange_rate + volume + exchange_ma7, data = df)
b<-coef(mod1)[1]; w1<-coef(mod1)[2]; w2<-coef(mod1)[3]; w3<-coef(mod1)[4]
r2_lm <- summary(mod1)$r.squared
cat(sprintf("  회귀식: KOSPI = %.4f*환율 + %.6f*거래량 + %.4f*MA7 + %.2f\n", w1,w2,w3,b))
cat(sprintf("  모델 설명력(R²): %.4f\n", r2_lm))

# 예측 예시
pred_demo <- w1*1400 + w2*5e8 + w3*1395 + b
cat(sprintf("  [예측] 환율 1400원, 거래량 5억일 때 코스피: %.2f\n\n", pred_demo))

df$kospi_pred_lm <- predict(mod1, df)

# 시각화: 실제 vs 예측 (시계열 + 산점도)
g_lm1 <- ggplot(df, aes(x=date)) +
  geom_line(aes(y=kospi, color="Actual"), linewidth=0.7) +
  geom_line(aes(y=kospi_pred_lm, color="Predicted"), linewidth=0.7, linetype="dashed") +
  scale_color_manual(values=c("Actual"="white","Predicted"=COL_ORANGE)) +
  labs(title=paste0("Linear Regression: Actual vs Predicted (R2=", round(r2_lm,3), ")"),
       x="Date", y="KOSPI", color=NULL) + theme_custom
print(g_lm1)
ggsave("chart_04_regression_timeseries.png", g_lm1, width=12, height=4.5, dpi=150, bg="#1a1a2e")

g_lm2 <- ggplot(df, aes(x=kospi, y=kospi_pred_lm)) +
  geom_point(alpha=0.4, size=1.2, color=COL_BLUE) +
  geom_abline(slope=1, intercept=0, color=COL_RED, linewidth=1, linetype="dashed") +
  labs(title="Linear Regression: Predicted vs Actual",
       subtitle="Closer to red line = more accurate",
       x="Actual KOSPI", y="Predicted KOSPI") + theme_custom
print(g_lm2)
ggsave("chart_05_regression_scatter.png", g_lm2, width=6, height=6, dpi=150, bg="#1a1a2e")
cat("  ✓ chart_04_regression_timeseries.png / chart_05_regression_scatter.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 4. [Ch9-B] 로지스틱 회귀분석 (glm)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 4. [Ch9-B] 로지스틱 회귀분석 (glm)\n")
cat("================================================\n")

df$kospi_up <- ifelse(df$kospi_change > 0, 1, 0)
modS <- glm(kospi_up ~ exchange_rate_change + volume + exchange_ma7,
            data=df, family=binomial)
df$prob_up <- predict(modS, df, type="response")

unknown <- data.frame(exchange_rate_change=1.0, volume=5e8, exchange_ma7=1395)
prob1 <- predict(modS, unknown, type="response")
cat(sprintf("  [예측] 환율 1%% 상승 시 코스피 상승 확률: %.1f%% → %s\n\n",
            prob1*100, ifelse(prob1>0.5,"상승","하락")))

g_logit <- ggplot(df, aes(x=prob_up, fill=factor(kospi_up))) +
  geom_histogram(bins=30, alpha=0.7, position="identity") +
  geom_vline(xintercept=0.5, color="white", linetype="dashed", linewidth=0.8) +
  scale_fill_manual(values=c("0"=COL_RED,"1"=COL_GREEN),
                    labels=c("0"="Actual Down","1"="Actual Up"), name=NULL) +
  labs(title="Logistic Regression: Probability of KOSPI Rise",
       subtitle="Dashed line = 0.5 threshold",
       x="Predicted Probability (Up)", y="Count") + theme_custom
print(g_logit)
ggsave("chart_06_logistic_probability.png", g_logit, width=9, height=5, dpi=150, bg="#1a1a2e")
cat("  ✓ chart_06_logistic_probability.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 5. [추가] 회귀 예측 모델 비교 (lm / Decision Tree / Random Forest)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 5. 예측 모델 비교 (lm / DT / RF)\n")
cat("================================================\n")
library(rpart); library(randomForest)

# 정규화 + 8:2 분리
FEATURES <- c("exchange_rate","exchange_rate_change","exchange_ma7",
              "exchange_ma30","exchange_lag1","exchange_lag5","exchange_vol7","volume")
minmax <- function(x)(x-min(x))/(max(x)-min(x))
minmax_inv <- function(xs,o)xs*(max(o)-min(o))+min(o)
X_sc <- as.data.frame(lapply(df[,FEATURES], minmax)); y_orig <- df$kospi
y_sc <- minmax(y_orig)
n<-nrow(df); tr<-1:floor(n*0.8); te<-(floor(n*0.8)+1):n
train_df <- cbind(X_sc[tr,], kospi=y_sc[tr]); test_df <- cbind(X_sc[te,], kospi=y_sc[te])
inv <- function(xs) minmax_inv(xs, y_orig)

metrics <- function(a,p) c(RMSE=sqrt(mean((a-p)^2)),
                           R2=1-sum((a-p)^2)/sum((a-mean(a))^2),
                           MAE=mean(abs(a-p)))
actual <- inv(y_sc[te])

m_lm <- metrics(actual, inv(predict(lm(kospi~.,train_df), test_df)))
m_dt <- metrics(actual, inv(predict(rpart(kospi~.,train_df,control=rpart.control(maxdepth=5)), test_df)))
set.seed(42)
rf_model <- randomForest(kospi~., train_df, ntree=100, maxnodes=50)
m_rf <- metrics(actual, inv(predict(rf_model, test_df)))

cat(sprintf("  Linear Regression : RMSE=%.2f  R²=%.4f  MAE=%.2f\n", m_lm[1],m_lm[2],m_lm[3]))
cat(sprintf("  Decision Tree     : RMSE=%.2f  R²=%.4f  MAE=%.2f\n", m_dt[1],m_dt[2],m_dt[3]))
cat(sprintf("  Random Forest     : RMSE=%.2f  R²=%.4f  MAE=%.2f\n", m_rf[1],m_rf[2],m_rf[3]))
best_name <- c("Linear Regression","Decision Tree","Random Forest")[which.max(c(m_lm[2],m_dt[2],m_rf[2]))]
cat(sprintf("  ★ 최고 성능 모델: %s\n\n", best_name))

# 모델 성능 비교 막대그래프
metrics_df <- data.frame(
  model=rep(c("Linear\nRegression","Decision\nTree","Random\nForest"),3),
  metric=rep(c("RMSE","R2","MAE"),each=3),
  value=c(m_lm[1],m_dt[1],m_rf[1], m_lm[2],m_dt[2],m_rf[2], m_lm[3],m_dt[3],m_rf[3]))
g_cmp <- ggplot(metrics_df, aes(x=model, y=value, fill=model)) +
  geom_col(width=0.6, alpha=0.85) +
  geom_text(aes(label=round(value,3)), vjust=-0.4, color="white", size=3.3) +
  facet_wrap(~metric, scales="free_y") +
  scale_fill_manual(values=c("Linear\nRegression"=COL_BLUE,"Decision\nTree"=COL_GREEN,"Random\nForest"=COL_ORANGE)) +
  labs(title="Model Performance Comparison", x=NULL, y=NULL) +
  theme_custom + theme(legend.position="none")
print(g_cmp)
ggsave("chart_07_model_comparison.png", g_cmp, width=12, height=4, dpi=150, bg="#1a1a2e")

# RF 피처 중요도
imp_df <- data.frame(feature=FEATURES, importance=as.numeric(rf_model$importance)) %>%
  arrange(importance) %>% mutate(feature=factor(feature, levels=feature))
g_imp <- ggplot(imp_df, aes(x=importance, y=feature)) +
  geom_col(fill=COL_BLUE, alpha=0.85, width=0.6) +
  geom_text(aes(label=round(importance,3)), hjust=-0.1, color="white", size=3.3) +
  labs(title="Random Forest Feature Importance", x="Importance", y=NULL) + theme_custom
print(g_imp)
ggsave("chart_08_feature_importance.png", g_imp, width=8, height=5, dpi=150, bg="#1a1a2e")
cat("  ✓ chart_07_model_comparison.png / chart_08_feature_importance.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 6. [Ch11] 군집분석 (K-means)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 6. [Ch11] 군집분석 (K-means)\n")
cat("================================================\n")
library(cluster)

mydata_scaled <- as.data.frame(scale(df[,c("exchange_rate","kospi","volume")]))
set.seed(42)
fit <- kmeans(mydata_scaled, centers=3)
df$cluster <- factor(fit$cluster)
cat("  군집별 거래일 수:\n"); print(table(df$cluster))
cat("\n  군집별 평균 특성:\n")
print(as.data.frame(df %>% group_by(cluster) %>%
                      summarise(평균환율=round(mean(exchange_rate),1),
                                평균코스피=round(mean(kospi),1), 거래일수=n())))

centers_orig <- df %>% group_by(cluster) %>% summarise(cx=mean(exchange_rate), cy=mean(kospi))
g_clust <- ggplot(df, aes(x=exchange_rate, y=kospi, color=cluster)) +
  geom_point(alpha=0.5, size=1.5) +
  geom_point(data=centers_orig, aes(x=cx,y=cy), color="white", shape=8, size=5, stroke=1.5) +
  scale_color_manual(values=c("1"=COL_BLUE,"2"=COL_GREEN,"3"=COL_ORANGE), name="Cluster") +
  labs(title="K-means Clustering of Trading Days (k=3)",
       subtitle="White stars = cluster centers",
       x="Exchange Rate (KRW)", y="KOSPI") + theme_custom
print(g_clust)
ggsave("chart_09_kmeans_cluster.png", g_clust, width=8, height=5.5, dpi=150, bg="#1a1a2e")
cat("\n  ✓ chart_09_kmeans_cluster.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 7. [Ch12] 분류분석 (k-NN)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 7. [Ch12] 분류분석 (k-NN)\n")
cat("================================================\n")
library(class)

df$kospi_class <- cut(df$kospi_change, breaks=c(-Inf,-0.5,0.5,Inf),
                      labels=c("Down","Flat","Up"))
df_knn <- df %>% filter(!is.na(kospi_class))
set.seed(42)
nk<-nrow(df_knn); tk<-1:floor(nk*0.7)
feat<-c("exchange_rate_change","exchange_ma7","volume")
ds.tr<-scale(df_knn[tk,feat])
ds.ts<-scale(df_knn[-tk,feat], center=attr(ds.tr,"scaled:center"), scale=attr(ds.tr,"scaled:scale"))
cl.tr<-df_knn$kospi_class[tk]; cl.ts<-df_knn$kospi_class[-tk]
pred<-knn(ds.tr, ds.ts, cl.tr, k=3)
accuracy<-mean(pred==cl.ts)
cat(sprintf("  k-NN 분류 정확도 (k=3): %.1f%%\n\n", accuracy*100))
cat("  혼동행렬:\n"); print(table(예측=pred, 실제=cl.ts))

cm_df <- as.data.frame(table(Predicted=pred, Actual=cl.ts))
g_cm <- ggplot(cm_df, aes(x=Actual, y=Predicted, fill=Freq)) +
  geom_tile(color="#1a1a2e", linewidth=1) +
  geom_text(aes(label=Freq), color="white", size=5, fontface="bold") +
  scale_fill_gradient(low="#2a2a4a", high=COL_BLUE, name="Count") +
  labs(title=paste0("k-NN Confusion Matrix (Accuracy=", round(accuracy*100,1), "%)"),
       subtitle="Diagonal = correct predictions",
       x="Actual Class", y="Predicted Class") + theme_custom
print(g_cm)
ggsave("chart_10_knn_confusion.png", g_cm, width=7, height=6, dpi=150, bg="#1a1a2e")
cat("\n  ✓ chart_10_knn_confusion.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 8. [Ch8] 연관규칙분석 (apriori)
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 8. [Ch8] 연관규칙분석 (apriori)\n")
cat("================================================\n")
library(arules)

df_ar <- df %>%
  mutate(ExRate=ifelse(exchange_rate_change>0,"ExRate_Up","ExRate_Down"),
         Volume=ifelse(volume>median(volume),"Volume_High","Volume_Low"),
         KOSPI =ifelse(kospi_change>0,"KOSPI_Up","KOSPI_Down")) %>%
  select(ExRate, Volume, KOSPI)
df_ar[] <- lapply(df_ar, as.factor)
trans <- as(df_ar, "transactions")

rules <- apriori(trans, parameter=list(supp=0.05, conf=0.4, minlen=2),
                 control=list(verbose=FALSE))
rules_kospi <- sort(subset(rules, rhs %in% c("KOSPI=KOSPI_Up","KOSPI=KOSPI_Down")),
                    by="lift", decreasing=TRUE)
cat(sprintf("  전체 규칙 %d개 중 코스피 관련 규칙 상위 5개:\n\n", length(rules)))
if (length(rules_kospi)>0) arules::inspect(head(rules_kospi,5)) else cat("  규칙 없음\n")

rules_df <- data.frame(support=quality(rules)$support,
                       confidence=quality(rules)$confidence,
                       lift=quality(rules)$lift)
g_rules <- ggplot(rules_df, aes(x=support, y=confidence, color=lift, size=lift)) +
  geom_point(alpha=0.8) +
  scale_color_gradient(low=COL_BLUE, high=COL_RED, name="Lift") +
  scale_size(range=c(2,8), guide="none") +
  labs(title="Association Rules: Support vs Confidence",
       subtitle="Color & size = Lift (higher = stronger)",
       x="Support", y="Confidence") + theme_custom
print(g_rules)
ggsave("chart_11_association_rules.png", g_rules, width=8, height=5.5, dpi=150, bg="#1a1a2e")
cat("\n  ✓ chart_11_association_rules.png\n\n")


# ══════════════════════════════════════════════════════════
# STEP 9. [Ch10] 텍스트마이닝 / 감성분석
# ══════════════════════════════════════════════════════════
cat("================================================\n")
cat("  STEP 9. [Ch10] 텍스트마이닝/감성분석\n")
cat("================================================\n")

tryCatch({
  library(SentimentAnalysis); library(tm)
  rev <- data.frame(
    word =c("상승","급등","호조","강세","회복","하락","급락","약세","부진","불안"),
    score=c(2,2,1,1,1,-2,-2,-1,-1,-1))
  sentdic <- SentimentDictionaryWeighted(words=rev$word, scores=rev$score)
  txt <- c("오늘 코스피는 환율 안정으로 상승 강세를 보였다",
           "환율 급등으로 코스피가 급락하며 약세 마감했다",
           "외국인 매수로 코스피가 회복세를 보이며 호조를 띄었다",
           "글로벌 불안으로 투자심리가 부진하며 하락했다")
  corpus <- Corpus(VectorSource(txt))
  sent <- analyzeSentiment(corpus, rules=list("Sentiment"=list(ruleSentiment, sentdic)))
  for (i in seq_along(txt)) {
    sc<-sent$Sentiment[i]; sc<-ifelse(is.na(sc),0,sc)
    cat(sprintf("  [%d] %s\n      감성점수: %.2f (%s)\n", i, txt[i], sc,
                ifelse(sc>0,"긍정",ifelse(sc<0,"부정","중립"))))
  }
  scores <- sapply(seq_along(txt), function(i){s<-sent$Sentiment[i]; ifelse(is.na(s),0,s)})
}, error=function(e){
  cat("  ⚠ 패키지 미설치 → 샘플 점수로 시각화\n")
  scores <<- c(2.0,-2.0,1.0,-1.0)
})

sentiment_df <- data.frame(
  text_id=factor(paste0("News ",1:4), levels=paste0("News ",1:4)),
  score=scores,
  label=ifelse(scores>0,"Positive","Negative"))
g_sent <- ggplot(sentiment_df, aes(x=text_id, y=score, fill=label)) +
  geom_col(width=0.6, alpha=0.85) +
  geom_hline(yintercept=0, color="white", linewidth=0.5) +
  geom_text(aes(label=round(score,1)), vjust=ifelse(sentiment_df$score>0,-0.4,1.3),
            color="white", size=4) +
  scale_fill_manual(values=c("Positive"=COL_GREEN,"Negative"=COL_RED), name=NULL) +
  labs(title="Sentiment Analysis of Market News",
       subtitle="Positive = bullish, Negative = bearish",
       x=NULL, y="Sentiment Score") + theme_custom
print(g_sent)
ggsave("chart_12_sentiment.png", g_sent, width=8, height=5, dpi=150, bg="#1a1a2e")
cat("\n  ✓ chart_12_sentiment.png\n\n")


# ══════════════════════════════════════════════════════════
# 최종 요약
# ══════════════════════════════════════════════════════════
cat("═══════════════════════════════════════════════\n")
cat("  ✅ 전체 분석 완료! (Chapter 8~12 통합)\n\n")
cat("  [데이터]\n")
cat(sprintf("  기간 %s ~ %s, 총 %d 거래일\n", min(df$date), max(df$date), nrow(df)))
cat(sprintf("  환율-코스피 상관계수: %.4f\n\n", corr_val))
cat("  [분석 기법 & 결과]\n")
cat(sprintf("  Ch9  회귀(lm)      : R²=%.4f\n", r2_lm))
cat(sprintf("  Ch9  로지스틱(glm) : 상승확률 예측 모델\n"))
cat(sprintf("  추가 모델 비교     : 최고=%s (R²=%.4f)\n", best_name, max(m_lm[2],m_dt[2],m_rf[2])))
cat(sprintf("  Ch11 군집(kmeans)  : 3개 군집 분류\n"))
cat(sprintf("  Ch12 분류(knn)     : 정확도 %.1f%%\n", accuracy*100))
cat(sprintf("  Ch8  연관규칙       : 규칙 %d개 추출\n", length(rules)))
cat(sprintf("  Ch10 감성분석       : 시황 텍스트 긍정/부정\n\n"))
cat("  [생성 그래프] chart_01 ~ chart_12 (총 12장)\n")
cat("═══════════════════════════════════════════════\n")
