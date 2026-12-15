library(dplyr)
library(tidyr)
library(jsonlite)
library(purrr)
library(caret)
library(ggplot2)

# -------------------------------------------------------------------------
# DATA PREPARATION
# -------------------------------------------------------------------------

inp=read.csv2("C:\\Users\\admin\\Documents\\SMF\\queryall_20260831.csv")
ah=read.csv2("C:\\Users\\admin\\Documents\\SMF\\ACRA\\query_AHIB.csv")

inp=inp %>% left_join(ah,by  =c("Plot_ID" = "plot_id")) %>% filter(is.na(speciescode))

#Parse JSON strings and unnest into columns
inp_parsed <- inp %>%
  mutate(parsed = map(lidarmetric, ~fromJSON(.x))) %>%
  unnest_wider(parsed)

inp_parsed$difh=abs(inp_parsed$zq95 - inp_parsed$MH)

inp_fltr=inp_parsed %>%
  mutate(PlotDate = as.Date(PlotDate, format = "%d/%m/%Y")) %>%
  filter(species == "ACRA", PlotDate >= as.Date("2024-01-01"),difh<5)

inp_fltr$TRV_log=log(inp_fltr$TRV) #ADJUST FOR BA!

# -------------------------------------------------------------------------
# DATA SPLITTING
# -------------------------------------------------------------------------

#Stratify based on Volume Distribution
inp_fltr <- inp_fltr %>%
  mutate(target_class = cut(TRV, 
                            breaks = c(-Inf, 50, 100, Inf), 
                            labels = c("Low", "Medium", "High")))

#Generate stratified row indices (80% train / 20% test)
set.seed(42)
train_indices <- createDataPartition(inp_fltr$target_class, p = 0.7, list = FALSE)

train_data <- inp_fltr[train_indices, ]
train_data=train_data[,-(132:134)]
train_data = train_data %>% select(-kde_peaks_count,-kde_peak1_elev,-kde_peak2_elev,-kde_peak3_elev,-kde_peak4_elev,-kde_peak1_value,-kde_peak2_elev,-kde_peak3_elev,-kde_peak4_elev,-kde_peak1_value,-kde_peak2_value,-kde_peak3_value,-kde_peak4_value,-kde_peak1_diff,-kde_peak2_diff,-kde_peak3_diff)
test_data  <- inp_fltr[-train_indices, ]
test_data=test_data[,-(132:134)]
test_data = test_data %>% select(-kde_peaks_count,-kde_peak1_elev,-kde_peak2_elev,-kde_peak3_elev,-kde_peak4_elev,-kde_peak1_value,-kde_peak2_elev,-kde_peak3_elev,-kde_peak4_elev,-kde_peak1_value,-kde_peak2_value,-kde_peak3_value,-kde_peak4_value,-kde_peak1_diff,-kde_peak2_diff,-kde_peak3_diff)


fitControl <- trainControl(
  method = "cv",
  number = 5)

# Separate predictors and target
X <- train_data[,28:118]
y <- train_data$TRV_log
X <- X %>%
  mutate(across(where(is.numeric), ~ ifelse(!is.finite(.x), 0, .x)))
X <- X %>%
  mutate(across(where(is.character), ~ ifelse(.x %in% c("NA", "N/A", "", "NULL","Inf"), "0", .x)))

# Identify valid (finite) indices in y
valid_idx <- is.finite(y)
X <- X[valid_idx, ]
y <- y[valid_idx]

# -------------------------------------------------------------------------
# Iterative Feature Elimination
# -------------------------------------------------------------------------

# Define rfe config
rfe_ctrl <- rfeControl(
  functions = rfFuncs,      # Use Random Forest for evaluation (or lmFuncs, treebagFuncs)
  method = "cv",            # 10-fold Cross-Validation
  number = 10,
  verbose = FALSE
)

# Set the number of feature(s) tested
feature_sizes <- c(2, 5, 10,20)

# Perform RFE
set.seed(42)
rfe_results <- rfe(
  x = X,
  y = y,
  sizes = feature_sizes,
  rfeControl = rfe_ctrl
)

# Print performance summary across iterations
print(rfe_results)

# Optimal features selected
opt_features <- predictors(rfe_results)
cat("Optimal number of features selected:", length(opt_features), "\n")
cat("Selected Features:\n", paste(opt_features, collapse = ", "), "\n")

# Plot RMSE across feature (number) iterations
plot(rfe_results, type = c("g", "o"))

# View performance metric breakdown by feature number
performance_by_size <- rfe_results$results %>%
  select(Variables, RMSE, Rsquared, MAE) %>%
  arrange(RMSE)

print(performance_by_size)

# Get feature importance 
rfe_imp <- varImp(rfe_results)

imp_df <- rfe_imp %>%
  as.data.frame() %>%
  tibble::rownames_to_column(var = "Feature") %>%
  arrange(desc(Overall))

print(imp_df)


# -------------------------------------------------------------------------
# MODEL TRAINING
# -------------------------------------------------------------------------

#Selected Features:zq99,zmean,L1,pz_0.15.2,pintermidiate,vzsd,ClosedGapSpace ,vzrumple
X_selected=X %>% select(zq99,zmean,L1,pz_0.15.2,pintermidiate,vzsd,ClosedGapSpace ,vzrumple)

#Algorithm list
models_to_test <- c("lm","rf", "xgbTree", "svmRadial", "knn", "ridge")

train_ctrl <- trainControl(
  method = "cv",
  number = 10,
  verboseIter = FALSE,
  savePredictions = "final"
)

# Train model using listed algorithm
trained_models <- map(models_to_test, function(model_name) {
  cat("Training model:", model_name, "...\n")
  
  set.seed(42)
  model <- tryCatch({
    train(
      x = X_selected,
      y = y,
      method = model_name,
      trControl = train_ctrl,
      preProcess = c("center", "scale") # Center and scale numeric features
    )
  }, error = function(e) {
    message("Failed to train ", model_name, ": ", e$message)
    return(NULL)
  })
  
  return(model)
})


# Result Comparison
names(trained_models) <- models_to_test
trained_models <- compact(trained_models)
resamples_obj <- resamples(trained_models)
summary(resamples_obj)
model_comparison <- imap_dfr(trained_models, function(model, name) {
  best_perf <- model$results %>%
    filter(RMSE == min(RMSE)) %>%
    slice(1)
  
  tibble(
    Model = name,
    RMSE = best_perf$RMSE,
    Rsquared = best_perf$Rsquared,
    MAE = best_perf$MAE
  )
}) %>%
  arrange(RMSE)

print(model_comparison)

# Visual comparison boxplot across models
bwplot(resamples_obj, metric = "RMSE", main = "TRV Model(s) Comparison")

# -------------------------------------------------------------------------
# MODEL TESTING
# -------------------------------------------------------------------------
X_test <- test_data[,28:118]
y_test <- test_data$TRV_log
X_test <- X_test %>%
  mutate(across(where(is.numeric), ~ ifelse(!is.finite(.x), 0, .x)))
X_test <- X_test %>%
  mutate(across(where(is.character), ~ ifelse(.x %in% c("NA", "N/A", "", "NULL","Inf"), "0", .x)))

valid_idx2 <- is.finite(y_test)
X_test <- X_test[valid_idx2, ]
y_test <- y_test[valid_idx2]


test_results <- imap_dfr(trained_models, function(model, model_name) {
  
  preds <- predict(model, newdata = X_test)
  
  metrics <- postResample(pred = preds, obs = y_test)
  
  tibble(
    Model    = model_name,
    RMSE     = metrics["RMSE"],
    Rsquared = metrics["Rsquared"],
    MAE      = metrics["MAE"]
  )
}) %>%
  arrange(RMSE)

print(test_results)

# -------------------------------------------------------------------------
# IDENTIFY BEST MODEL
# -------------------------------------------------------------------------
best_model_name <- test_results$Model[1]
best_model <- trained_models[[best_model_name]]

best_preds <- predict(best_model, newdata = X_test)

eval_df <- tibble(
  Observed = exp(y_test),
  Predicted = exp(best_preds)
)

#Calculate default model RMSE (without correction)
rmse=sqrt(mean((eval_df$Predicted - eval_df$Observed)^2))

# Calculate Sprugel's Bias Correction Factor (CF)
see <- sqrt(sum((y_test - best_preds)^2) / (nrow(train_data) - 8))
cf <- exp(see^2 / 2)
eval_df$Predicted.cf=eval_df$Predicted*cf
rmse.2=sqrt(mean((eval_df$Predicted.cf - eval_df$Observed)^2))

## Calculate bias correction

eval_df$bias=eval_df$Observed-eval_df$Predicted

eval_df$cal=eval_df$Observed/eval_df$Predicted

cal1= eval_df %>% filter(Predicted >= 30 & Predicted < 40)
cal1= mean(cal1$Observed) / mean(cal1$Predicted)

cal2= eval_df %>% filter(Predicted > 40 & Predicted <= 50)
cal2= mean(cal2$Observed) / mean(cal2$Predicted)

cal3= eval_df %>% filter(Predicted >= 60 & Predicted <= 70)
cal3= mean(cal3$Observed) / mean(cal3$Predicted)

cal4= eval_df %>% filter(Predicted >= 70 & Predicted <= 80)
cal4= mean(cal4$Observed) / mean(cal4$Predicted)

cal5= eval_df %>% filter(Predicted >= 120)
cal5= mean(cal5$Observed) / mean(cal5$Predicted)

# Calibration condition based on TRV result
eval_df <- eval_df %>%
  mutate(
    cal = case_when(
      Predicted >= 30 & Predicted <= 40  ~ cal1,
      Predicted >= 40 & Predicted <= 50  ~ cal1,
      Predicted >= 60 & Predicted <= 70  ~ cal3, 
      Predicted >= 70 & Predicted <= 80  ~ cal4,
      Predicted >= 120                   ~ cal5,
      TRUE                               ~ 1        
    )
  )

eval_df$Adjusted_Predicted=eval_df$Predicted*eval_df$cal

eval_df$adjbias=eval_df$Observed-eval_df$Adjusted_Predicted

eval_df <- eval_df %>%
  mutate(itv = cut(Predicted, breaks = seq(0, 135, by = 10)))

eval_df.pvt=eval_df %>% 
  group_by(itv) %>% 
  summarise(mean_bias=mean(bias),
            mean_adjbias=mean(adjbias))

eval_df.pvt=eval_df.pvt[1:13,] #Delete NA group

rmse.3=sqrt(mean((eval_df$Adjusted_Predicted - eval_df$Observed)^2))

# -------------------------------------------------------------------------
# SCATTERPLOT(s)
# -------------------------------------------------------------------------

plot.1=ggplot(eval_df, aes(x = Observed, y = Predicted)) +
  geom_point(shape = 21,color = "blue", fill = "white",size =2, stroke = 2) +
  geom_abline(intercept = 0, slope = 1, color = "red", linetype = "dashed") +
  labs(
    title ="ACRA TRV",
    subtitle = paste0("Best Model:", best_model_name, " | RMSE: ", round(rmse, 2), 
                      "m3/ha | R²: ", round(test_results$Rsquared[1], 2),
                      " | nPlot(train/test): ",nrow(X),"/",nrow(X_test)),
    x = "Actual TRV (m3/ha)",
    y = "Predicted TRV (m3/ha)"
  ) + xlim(0,150)+ ylim(0,150)+
  theme_minimal()+
  theme(plot.title = element_text(hjust = 0.5))

plot.2=ggplot(eval_df, aes(x = Observed, y = Predicted*cf)) +
  geom_point(shape = 21,color = "blue", fill = "white",size =2, stroke = 2) +
  geom_abline(intercept = 0, slope = 1, color = "red", linetype = "dashed") +
  labs(
    title ="ACRA TRV w/calib",
    subtitle = paste0("Best Model:", best_model_name, " | RMSE: ", round(rmse.2, 2), 
                      "m3/ha | R²: ", round(test_results$Rsquared[1], 2),
                      " | nPlot(train/test): ",nrow(X),"/",nrow(X_test)),
    x = "Actual TRV (m3/ha)",
    y = "Predicted TRV (m3/ha)"
  ) + xlim(0,150)+ ylim(0,150)+
  theme_minimal()+
  theme(plot.title = element_text(hjust = 0.5))

grid.arrange(plot.1,plot.2,ncol=2)

plot.3=ggplot(eval_df.pvt, aes(x = itv, y = mean_bias, group = 1)) +
  geom_col(color = "blue",fill="white", size = 1) +
  geom_point(color = "red", size = 1) +
  theme_minimal()+ylim(-5,15)+  
  labs(title = "Before Calib",
    x = "TRV Interval",
    y = "Mean Bias"
  )+ theme(
    plot.title = element_text(hjust = 0.5))

plot.4=ggplot(eval_df.pvt, aes(x = itv, y = mean_adjbias, group = 1)) +
  geom_col(color = "blue",fill="white", size = 1) +
  geom_point(color = "red", size = 1) +
  theme_minimal()+ylim(-5,15)+  
  labs(title = "After Calib",
    x = "TRV Interval",
    y = "Mean Bias"
  )+ theme(
    plot.title = element_text(hjust = 0.5))
    

grid.arrange(plot.3,plot.4,nrow=2)


plot.5=ggplot(eval_df, aes(x = Observed, y = Adjusted_Predicted)) +
  geom_point(shape = 21,color = "blue", fill = "white",size =2, stroke = 2) +
  geom_abline(intercept = 0, slope = 1, color = "red", linetype = "dashed") +
  labs(
    title ="ACRA TRV w/calib",
    subtitle = paste0("Best Model:", best_model_name, " | RMSE: ", round(rmse.3, 2), 
                      "m3/ha | R²: ", round(test_results$Rsquared[1], 2),
                      " | nPlot(train/test): ",nrow(X),"/",nrow(X_test)),
    x = "Actual TRV (m3/ha)",
    y = "Predicted TRV (m3/ha)"
  ) + xlim(0,150)+ ylim(0,150)+
  theme_minimal()+theme(
    plot.title = element_text(hjust = 0.5))

grid.arrange(plot.1,plot.5,ncol=2)