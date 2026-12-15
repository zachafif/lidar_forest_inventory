# lidar_forest_inventory
Repo for LiDAR-based forest inventory scripts.

# LiDAR Forest Inventory

Scripts for a LiDAR-based forest inventory workflow, from raw point clouds to stand-level estimates. The pipeline is written in **Python** and **R**. Python handles orchestration (SFTP transfers, SQL Server queries, logging), and R does the point-cloud processing and modelling, mostly with [`lidR`](https://github.com/r-lidar/lidR).

<img width="640" height="360" alt="image" src="https://github.com/user-attachments/assets/a55396fe-41e3-4e79-a66a-91d91f9baee8" />
<img width="640" height="360" alt="image" src="https://github.com/user-attachments/assets/6b7d531a-87f1-445f-a2c3-b37a16ddb34b" />
<img width="640" height="360" alt="image" src="https://github.com/user-attachments/assets/eb604775-556e-4477-b981-afbb7003838b" />

## Workflow overview

```
Normalized / classified .laz point clouds
        │
        ├── DTM_ETL ─────────► DTM_Generation ─► per-stand DTM rasters (.tif)
        │
        ├── Lasmetric_ETL ───► LiDAR metrics per stand (.csv + DB log)
        │
        ├── Auto Plotlasmetric ─► auto_plotmetrics ─► LiDAR metrics per field plot (DB)
        │
        ├── auto_itd (.py/.R) ─► individual tree detection ─► trees per hectare (DB)
        │
        └── Script_modelling_* / caret_forest_modeling ─► volume & basal area models
```

## Scripts

### Data processing pipeline

| Script | Language | Description |
|---|---|---|
| `DTM_ETL_v1.5.py` | Python | ETL driver for terrain model generation. Finds classified `.laz` files on the SFTP server, downloads them, runs `DTM_Generation_v5.R` through `rpy2`, and uploads the resulting DTM GeoTIFFs back to the server, organised by district and stand. It skips stands that already have outputs. |
| `DTM_Generation_v5.R` | R | Reads ground-classified points (class 2) and builds a 1 m DTM with `rasterize_terrain()` using TIN interpolation. It then retrieves each stand boundary from the database, buffers it by 10 m, and masks the DTM to that area. |
| `Lasmetric_ETL_v8-7.py` | Python | ETL driver for stand-level LiDAR metric extraction. It scans the normalized point clouds on SFTP and uses the database to match each file to its stand, species, age and region. It runs the R metric extraction, uploads the metric CSV back to SFTP, and writes a processing record to the log table and the assessment plan. |
| `Auto Plotlasmetric_v1.3.py` | Python | Batch driver for plot-level metric extraction, looped over each vendor. It downloads the plot coordinate files and the matching normalized point clouds, then calls `auto_plotmetrics_v1.3.R` for each plot. |
| `auto_plotmetrics_v1.3.R` | R | Computes LiDAR metrics for each field plot (circular, 8.92 m radius) from the normalized point cloud. Points are clipped to 0–30 m height, and plot centres are reprojected from WGS84 to the point cloud's CRS. The metric set combines `lidRmetrics` height/density metrics, rumple, voxel, KDE and return-structure metrics with `lidR` shape and tree metrics. The results are saved to the database. |
| `auto_itd.py` | Python | Driver for automated individual tree detection. It queries the assessment table for stands without a tree-density value, downloads each stand's point cloud, and runs `auto_itd.R`. |
| `auto_itd.R` | R | Detects treetops with a local maximum filter (`locate_trees()` and `lmf()`, with a species-specific window size and a 10 m minimum height). It computes trees per hectare (TPHA) as treetops divided by stand area, then writes the value back to the database. |

### Modelling

| Script | Language | Description |
|---|---|---|
| `Script_modelling_acra.R` | R | Builds a stand **volume (TRV)** model for the species `ACRA`. It reads the exported plot data, parses the JSON-stored LiDAR metrics into columns, and filters plots by date and a height-consistency check. Data are split with stratification on volume class, and features are selected by recursive feature elimination with random forest. The script trains and compares candidate models with `caret`, applies a bias calibration, and plots observed vs. predicted values and bias by volume interval. |
| `Script_modelling_acra_ba.R` | R | Same workflow as above, but the response variable is **basal area (BA)** rather than volume. |
| `caret_forest_modeling.R` | R | A self-contained demo of area-based modelling that runs without any database or data files. It simulates 150 plots with five common LiDAR metrics (HMEAN, HCV, HMODE, HKUR, COV) and a non-linear volume response. It compares OLS, random forest, SVM, k-NN and ANN with repeated cross-validation, then reports R², RMSE, %RMSE and bias on a held-out test set. |

## Requirements

**Python:** `paramiko`, `pyodbc`, `pandas`, `rpy2`

**R:** `lidR`, `lidRmetrics`, `sf`, `terra`, `raster`, `sp`, `reshape2`, `Lmoments`, `stringr`, `dplyr`, `tidyr`, `purrr`, `jsonlite`, `sfheaders`, `RODBC`, `caret`, `randomForest`, `kernlab`, `ggplot2`, `gridExtra`

You will also need an ODBC driver for SQL Server and an SFTP server holding the point clouds.

## Configuration

The ETL scripts are built around a specific infrastructure (SFTP servers, a SQL Server database and fixed folder layouts), so you will need to adapt the following before running them:

- Credentials and hosts are read from a `config.ini` file (see the `NAS93`, `NAS94` and vendor sections used in the scripts). **Do not commit this file.**
- Local paths such as `D:/Apps/DFI/script/` and `D:/Apps/DFI/temp/` are hard-coded.
- Database tables and views referenced include `GY_LiDARLog`, `GY_Lidarassessmentresult`, `PQ_Lidarplan` and `R_landusereg`.
- The Python drivers read and execute the R scripts from the script directory (via `rpy2`), so keep the `.py` and `.R` files together.

## Usage

The Python drivers are batch scripts and are typically run on a schedule:

```bash
python DTM_ETL_v1.5.py
python Lasmetric_ETL_v8-7.py
python "Auto Plotlasmetric_v1.3.py"
python auto_itd.py
```

The modelling scripts are run interactively in R or RStudio, after you update the input CSV paths at the top of each file. To try the modelling approach without any data, run:

```r
source("caret_forest_modeling.R")
```

## Author

Zachary Afif

## AI Disclosure

AI is used for generating the readme. None of the scripts are AI generated.
