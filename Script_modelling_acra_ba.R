library(dplyr)
library(tidyr)
library(jsonlite)
library(purrr)
library(caret)
library(ggplot2)

inp=read.csv2("C:\\Users\\admin\\Documents\\SMF\\queryall_20260831.csv")
ah=read.csv2("C:\\Users\\admin\\Documents\\SMF\\ACRA\\query_AHIB.csv")

inp=inp %>% left_join(ah,by = join_by(StandRegID)) %>% filter(is.na(speciescode))

# 1. Parse JSON strings into a list column
# 2. Unnest into standard columns
inp_parsed <- inp %>%
  mutate(parsed = map(lidarmetric, ~fromJSON(.x))) %>%
  unnest_wider(parsed)

inp_parsed$difh=abs(inp_parsed$zq95 - inp_parsed$MH)

inp_fltr=inp_parsed %>%
  mutate(PlotDate = as.Date(PlotDate, format = "%d/%m/%Y")) %>%
  filter(species == "ACRA", PlotDate >= as.Date("2024-01-01"),difh<5)

inp_fltr <- inp_fltr %>%
  mutate(target_class = cut(TRV, 
                            breaks = c(-Inf, 50, 100, Inf), 
                            labels = c("Low", "Medium", "High")))

inp_fltr$BA_log=log(inp_fltr$BA)


# 2. Generate stratified row indices (80% train / 20% test)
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
y <- train_data$BA_log
X <- X %>%
  mutate(across(where(is.numeric), ~ ifelse(!is.finite(.x), 0, .x)))
X <- X %>%
  mutate(across(where(is.character), ~ ifelse(.x %in% c("NA", "N/A", "", "NULL","Inf"), "0", .x)))

# 1. Identify valid (finite) indices in y
valid_idx <- is.finite(y)

# 2. Filter y and X together so row counts match
X <- X[valid_idx, ]
y <- y[valid_idx]


# Define cross-validation control for the feature selection iteration
rfe_ctrl <- rfeControl(
  functions = rfFuncs,      # Use Random Forest for evaluation (or lmFuncs, treebagFuncs)
  method = "cv",            # 10-fold Cross-Validation
  number = 10,
  verbose = FALSE
)

# Set the predictor subset sizes you want to evaluate iteratively
# e.g., test models using 2, 5, 10, 15, or all features
feature_sizes <- c(2, 5, 10,20)

# -------------------------------------------------------------------------
# 3. Execute Iterative Feature Elimination
# -------------------------------------------------------------------------
set.seed(42)
rfe_results <- rfe(
  x = X,
  y = y,
  sizes = feature_sizes,
  rfeControl = rfe_ctrl
)

# -------------------------------------------------------------------------
# 4. Extract and Inspect Results
# -------------------------------------------------------------------------
# Print performance summary across iterations
print(rfe_results)

# Optimal features selected
opt_features <- predictors(rfe_results)
cat("Optimal number of features selected:", length(opt_features), "\n")
cat("Selected Features:\n", paste(opt_features, collapse = ", "), "\n")

# Plot RMSE / Performance across feature subset iterations
plot(rfe_results, type = c("g", "o"))

# -------------------------------------------------------------------------
# 5. Extract Feature Importance Iteration Table
# -------------------------------------------------------------------------
# View performance metric breakdown by subset size
performance_by_size <- rfe_results$results %>%
  select(Variables, RMSE, Rsquared, MAE) %>%
  arrange(RMSE)

print(performance_by_size)

# 1. Get feature importance for the optimal subset
rfe_imp <- varImp(rfe_results)

# 2. Convert to a clean, sorted dataframe
imp_df <- rfe_imp %>%
  as.data.frame() %>%
  tibble::rownames_to_column(var = "Feature") %>%
  arrange(desc(Overall))

print(imp_df)


# ---------------------------------------------------------------
# Training Model

#Selected Features:pz_0.15.2 L1 zmean zq99 vzrumple vzsd
X_selected=X %>% select(pz_0.15.2, L1, zmean, zq99, vzrumple, vzsd)

# Models to test with caret's built-in tuning
models_to_test <- c("lm","rf", "xgbTree", "svmRadial", "knn", "ridge")

# -------------------------------------------------------------------------
# 2. Configure Cross-Validation
# -------------------------------------------------------------------------
train_ctrl <- trainControl(
  method = "cv",
  number = 10,
  verboseIter = FALSE,
  savePredictions = "final"
)

# -------------------------------------------------------------------------
# 3. Iteratively Train Models over X_clean and y_clean
# -------------------------------------------------------------------------
# Map through each model, handling potential errors gracefully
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

# Assign names to the list elements
names(trained_models) <- models_to_test
# Remove any models that failed during execution
trained_models <- compact(trained_models)

# -------------------------------------------------------------------------
# 4. Compare Cross-Validation Metrics Across Models
# -------------------------------------------------------------------------
# Resample results to compare models directly on the same folds
resamples_obj <- resamples(trained_models)

# Summary table (RMSE, Rsquared, MAE across CV folds)
summary(resamples_obj)

# -------------------------------------------------------------------------
# 5. Extract Sorted Comparison Table
# -------------------------------------------------------------------------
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

# Visual comparison boxplot across 10 folds
bwplot(resamples_obj, metric = "RMSE", main = "BA Model(s) Comparison")

# ---------------------------------------------------------------
# Testing Model

X_test <- test_data[,28:118]
y_test <- test_data$BA_log
X_test <- X_test %>%
  mutate(across(where(is.numeric), ~ ifelse(!is.finite(.x), 0, .x)))
X_test <- X_test %>%
  mutate(across(where(is.character), ~ ifelse(.x %in% c("NA", "N/A", "", "NULL","Inf"), "0", .x)))
# 1. Identify valid (finite) indices in y
valid_idx2 <- is.finite(y_test)

# 2. Filter y and X together so row counts match
X_test <- X_test[valid_idx2, ]
y_test <- y_test[valid_idx2]
# -------------------------------------------------------------------------
# 1. Generate Test Set Predictions Across All Iterated Models
# -------------------------------------------------------------------------
# Assumes X_test and y_test are already separated and pre-cleaned
test_results <- imap_dfr(trained_models, function(model, model_name) {
  
  # Predict on independent test set predictors
  preds <- predict(model, newdata = X_test)
  
  # Compute performance metrics (RMSE, Rsquared, MAE)
  metrics <- postResample(pred = preds, obs = y_test)
  
  tibble(
    Model    = model_name,
    RMSE     = metrics["RMSE"],
    Rsquared = metrics["Rsquared"],
    MAE      = metrics["MAE"]
  )
}) %>%
  arrange(RMSE)

# Print sorted test set performance table
print(test_results)

# -------------------------------------------------------------------------
# 2. Extract Top Model & Plot Predicted vs. Observed Values
# -------------------------------------------------------------------------
best_model_name <- test_results$Model[1]
best_model <- trained_models[[best_model_name]]

best_preds <- predict(best_model, newdata = X_test)

# Plot Observed vs Predicted for the best model
eval_df <- tibble(
  Observed = exp(y_test),
  Predicted = exp(best_preds)
)

rmse=sqrt(mean((eval_df$Predicted - eval_df$Observed)^2))

# Calculate SEE on the log scale
see <- sqrt(sum((y_test - best_preds)^2) / (nrow(train_data) - 8))

# Calculate Sprugel's Bias Correction Factor (CF)
cf <- exp(see^2 / 2)

eval_df$Predicted.cf=eval_df$Predicted*cf

rmse.2=sqrt(mean((eval_df$Predicted.cf - eval_df$Observed)^2))

plot.1=ggplot(eval_df, aes(x = Observed, y = Predicted)) +
  geom_point(shape = 21,color = "blue", fill = "white",size =2, stroke = 2) +
  geom_abline(intercept = 0, slope = 1, color = "red", linetype = "dashed") +
  labs(
    title ="ACRA BA",
    subtitle = paste0("Best Model:", best_model_name, " | RMSE: ", round(rmse, 2), 
                      " m2/ha | R²: ", round(test_results$Rsquared[1], 2),
                      " | nPlot(train/test): ",nrow(X),"/",nrow(X_test)),
    x = "Actual BA (m2/ha)",
    y = "Predicted BA (m2/ha)"
  ) + xlim(0,25)+ ylim(0,25)+
  theme_minimal()+
  theme(plot.title = element_text(hjust = 0.5))

plot.2=ggplot(eval_df, aes(x = Observed, y = Predicted*cf)) +
  geom_point(shape = 21,color = "blue", fill = "white",size =2, stroke = 2) +
  geom_abline(intercept = 0, slope = 1, color = "red", linetype = "dashed") +
  labs(
    title ="ACRA BA w/cf",
    subtitle = paste0("Best Model:", best_model_name, " | RMSE: ", round(rmse.2, 2), 
                      " m2/ha | R²: ", round(test_results$Rsquared[1], 2),
                      " | nPlot(train/test): ",nrow(X),"/",nrow(X_test)),
    x = "Actual BA (m2/ha)",
    y = "Predicted BA (m32ha)"
  ) + xlim(0,25)+ ylim(0,25)+
  theme_minimal()+
  theme(plot.title = element_text(hjust = 0.5))

grid.arrange(plot.1,plot.2,ncol=2)

## Calculate bias correction

eval_df$bias=eval_df$Observed-eval_df$Predicted

cal1= eval_df %>% filter(Predicted >= 4 & Predicted < 6)
cal1= mean(cal1$Observed) / mean(cal1$Predicted)

# Basic for loop iteration
eval_df <- eval_df %>%
  mutate(
    cal = case_when(
      Predicted >= 4 & Predicted < 6  ~ cal1,
      TRUE                               ~ 1        # Default case
    )
  )

eval_df$Adjusted_Predicted=eval_df$Predicted*eval_df$cal

eval_df$adjbias=eval_df$Observed-eval_df$Adjusted_Predicted

eval_df <- eval_df %>%
  mutate(itv = cut(Predicted, breaks = seq(0, 135, by = 2)))

eval_df.pvt=eval_df %>% 
  group_by(itv) %>% 
  summarise(mean_bias=mean(bias),
            mean_adjbias=mean(adjbias))

plot.3=ggplot(eval_df.pvt, aes(x = itv, y = mean_bias, group = 1)) +
  geom_col(color = "blue",fill="white", size = 1) +
  geom_point(color = "red", size = 1) +
  theme_minimal()+ylim(-5,15)+  
  labs(title = "Before Calib",
       x = "BA Interval",
       y = "Mean Bias"
  )+ theme(
    plot.title = element_text(hjust = 0.5))

plot.4=ggplot(eval_df.pvt, aes(x = itv, y = mean_adjbias, group = 1)) +
  geom_col(color = "blue",fill="white", size = 1) +
  geom_point(color = "red", size = 1) +
  theme_minimal()+ylim(-5,15)+  
  labs(title = "After Calib",
       x = "BA Interval",
       y = "Mean Bias"
  )+ theme(
    plot.title = element_text(hjust = 0.5))


grid.arrange(plot.3,plot.4,nrow=2)


rmse.3=sqrt(mean((eval_df$Adjusted_Predicted - eval_df$Observed)^2))

plot.5=ggplot(eval_df, aes(x = Observed, y = Adjusted_Predicted)) +
  geom_point(shape = 21,color = "blue", fill = "white",size =2, stroke = 2) +
  geom_abline(intercept = 0, slope = 1, color = "red", linetype = "dashed") +
  labs(
    title ="ACRA BA w/calib",
    subtitle = paste0("Best Model:", best_model_name, " | RMSE: ", round(rmse.3, 2), 
                      " m2/ha | R²: ", round(test_results$Rsquared[1], 2),
                      " | nPlot(train/test): ",nrow(X),"/",nrow(X_test)),
    x = "Actual BA (m2/ha)",
    y = "Predicted BA (m2/ha)"
  ) + xlim(0,25)+ ylim(0,25)+
  theme_minimal()+theme(
    plot.title = element_text(hjust = 0.5))

grid.arrange(plot.1,plot.5,ncol=2)