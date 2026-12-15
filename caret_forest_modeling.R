# ==============================================================================
# Forest Inventory Area-Based Modeling (ABA) comparison using caret
# Grounded in forest inventory research comparing OLS, RF, k-NN, SVM, and ANN
# ==============================================================================

# Load necessary libraries (install first if not available: install.packages(c("caret", "ggplot2", "kernlab", "randomForest")))
library(caret)
library(ggplot2)

# ------------------------------------------------------------------------------
# 1. GENERATE REPRODUCIBLE MOCK DATA
# Generating 150 plots with 5 PCA-selected lidar metrics (from the literature)
# Predictor variables:
#   - HMEAN: Mean height of ALS points
#   - HCV: Height coefficient of variation
#   - HMODE: Mode height of ALS points
#   - HKUR: Height kurtosis
#   - COV: Canopy cover percentage (proportion of points above a threshold)
# Target variable:
#   - Volume: Stem total volume (m3/ha) exhibiting non-linear relationships
# ------------------------------------------------------------------------------
set.seed(42)
n_plots <- 150

hmean <- runif(n_plots, min = 8, max = 28)
hcv <- runif(n_plots, min = 0.1, max = 0.6)
hmode <- hmean * runif(n_plots, min = 0.8, max = 1.1)
hkur <- rnorm(n_plots, mean = 2, sd = 0.5)
cov_pct <- runif(n_plots, min = 20, max = 95)

# Simulate stem volume with non-linear relationships and random noise
volume <- 15 * (hmean^1.2) * (cov_pct/100)^0.8 + rnorm(n_plots, mean = 0, sd = 25)
volume <- pmax(volume, 10) # Ensure no negative volumes

# Assemble into a clean data frame
forest_data <- data.frame(
  Volume = volume,
  HMEAN = hmean,
  HCV = hcv,
  HMODE = hmode,
  HKUR = hkur,
  COV = cov_pct
)

cat("--- Forest Inventory Dataset Summary ---\n")
print(summary(forest_data))
cat("\n")

# ------------------------------------------------------------------------------
# 2. SPLIT DATA INTO TRAINING AND TEST SETS (70% Train, 30% Test)
# ------------------------------------------------------------------------------
train_idx <- createDataPartition(forest_data$Volume, p = 0.70, list = FALSE)
train_data <- forest_data[train_idx, ]
test_data  <- forest_data[-train_idx, ]

# ------------------------------------------------------------------------------
# 3. CONFIGURE CROSS-VALIDATION CONTROL
# Setting up 10-fold cross-validation, repeated 3 times
# ------------------------------------------------------------------------------
cv_control <- trainControl(
  method = "repeatedcv",
  number = 10,
  repeats = 3,
  verboseIter = FALSE
)

# ------------------------------------------------------------------------------
# 4. TRAIN AND TUNE MODELS IN CARET
# ------------------------------------------------------------------------------
models <- list()

# (i) Ordinary Least Squares (OLS) Multiple Linear Regression
cat("Training Model 1/5: Ordinary Least Squares (OLS) Linear Regression...\n")
models$OLS <- train(
  Volume ~ HMEAN + HCV + HMODE + HKUR + COV,
  data = train_data,
  method = "lm",
  trControl = cv_control,
  preProcess = c("center", "scale")
)

# (ii) Random Forest (RF)
# Tuning parameters: mtry (number of variables randomly sampled as candidates at each split)
cat("Training Model 2/5: Random Forest (RF)...\n")
rf_grid <- expand.grid(mtry = c(2, 3, 4))
models$RF <- train(
  Volume ~ HMEAN + HCV + HMODE + HKUR + COV,
  data = train_data,
  method = "rf",
  trControl = cv_control,
  tuneGrid = rf_grid,
  ntree = 500,
  preProcess = c("center", "scale")
)

# (iii) Support Vector Machine (SVM) with Radial Basis Function Kernel
# Tuning parameters: sigma (kernel parameter) and C (cost penalty)
cat("Training Model 3/5: Support Vector Machine (SVM with Radial Kernel)...\n")
models$SVM <- train(
  Volume ~ HMEAN + HCV + HMODE + HKUR + COV,
  data = train_data,
  method = "svmRadial",
  trControl = cv_control,
  preProcess = c("center", "scale"),
  tuneLength = 5
)

# (iv) k-Nearest Neighbors (k-NN) Imputation
# Tuning parameters: k (number of nearest neighbors)
cat("Training Model 4/5: k-Nearest Neighbors (k-NN)...\n")
models$kNN <- train(
  Volume ~ HMEAN + HCV + HMODE + HKUR + COV,
  data = train_data,
  method = "knn",
  trControl = cv_control,
  preProcess = c("center", "scale"),
  tuneGrid = expand.grid(k = c(1, 3, 5, 7, 9)) # testing small k values
)

# (v) Artificial Neural Network (ANN)
# Tuning parameters: size (number of hidden units) and decay (weight decay)
cat("Training Model 5/5: Artificial Neural Network (ANN)...\n")
ann_grid <- expand.grid(
  size = c(3, 5, 7),
  decay = c(0.1, 0.01)
)
models$ANN <- train(
  Volume ~ HMEAN + HCV + HMODE + HKUR + COV,
  data = train_data,
  method = "nnet",
  trControl = cv_control,
  preProcess = c("center", "scale"),
  tuneGrid = ann_grid,
  linout = TRUE, # Linear output for regression
  trace = FALSE,
  maxit = 1000
)

# ------------------------------------------------------------------------------
# 5. RESAMPLE COMPARISONS (COMPARE CROSS-VALIDATION PERFORMANCE)
# ------------------------------------------------------------------------------
cat("\n--- Resample Comparison (Cross-Validation) ---\n")
results <- resamples(models)
print(summary(results))

# Plot CV comparisons (Boxplot of R2 and RMSE across folds)
# dev.new() # Uncomment if running interactively to pop out screen
comparison_plot <- bwplot(results, metric = c("RMSE", "Rsquared"), 
                          main = "Lidar Model Comparison (Cross-Validation Metrics)")
print(comparison_plot)

# ------------------------------------------------------------------------------
# 6. TEST DATA SET EVALUATION (INDEPENDENT ACCURACY, PRECISION & BIAS)
# Calculating standard forestry inventory validation metrics:
#   - Root Mean Square Error (RMSE)
#   - Relative Root Mean Square Error (%RMSE)
#   - Bias / Mean Error (ME)
#   - Relative Bias (%Bias)
# ------------------------------------------------------------------------------
cat("\n--- Independent Test Dataset Evaluation ---\n")

evaluation_results <- data.frame()

for (model_name in names(models)) {
  # Predict on test data
  predictions <- predict(models[[model_name]], newdata = test_data)
  observed <- test_data$Volume
  
  # Calculate metrics
  rmse_val <- sqrt(mean((observed - predictions)^2))
  rmse_pct <- (rmse_val / mean(observed)) * 100
  
  bias_val <- mean(predictions - observed)
  bias_pct <- (bias_val / mean(observed)) * 100
  
  r2_val <- cor(observed, predictions)^2
  
  # Append results
  evaluation_results <- rbind(
    evaluation_results, 
    data.frame(
      Model = model_name,
      R2 = round(r2_val, 3),
      RMSE = round(rmse_val, 2),
      RMSE_pct = round(rmse_pct, 2),
      Bias = round(bias_val, 2),
      Bias_pct = round(bias_pct, 2)
    )
  )
}

print(evaluation_results)

# ------------------------------------------------------------------------------
# 7. IDENTIFY BEST PERFORMING MODEL
# ------------------------------------------------------------------------------
best_model_name <- evaluation_results$Model[which.min(evaluation_results$RMSE)]
cat(sprintf("\nBased on test data RMSE, the best performing model is: %s\n", best_model_name))
cat("You can save and export this model with:\n")
cat(sprintf("saveRDS(models$%s, file = 'best_lidar_model.rds')\n", best_model_name))
