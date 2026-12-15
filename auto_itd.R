#Script Plot lidarmetric extraction to DB
# Version: 01.2
# Authors: Zachary Afif
# Created: 31/10/2024
# Last Modified: 4/12/2024

library(base)
library(lidR)
library(sf)
library(raster)
library(sp)
library(terra)
library(tools)
library(RODBC)

# Read arguments
las<-las_input
standregid<-StandRegID
species<-species
area<-area

# Create a connection (example for SQL Server)
# Replace with your actual DSN, UID, and PWD
driver<-'{SQL Server};'
host<-'10.30.160.48;'
my_db<-  'fmis_app;'
uid<-'LiDAR;'
pwd<-'LiDAR;'

con <- odbcDriverConnect(paste0("DRIVER={SQL Server};
                                 server=",host,";
                                 database=",my_db,";
                                 uid=",uid,";
                                 pwd=",pwd))

#read LAS
print(paste("Tree counting Started", sep=" "))
dat <- readALSLAS(las,select="*xyz",filter = "-drop_z_below 0 -drop_z_above 30")

ws=ifelse(species=="EPEL",2.5,2)
ttops <- locate_trees(dat, lmf(ws,hmin=10))
tpha=nrow(ttops)/area

print(paste("TPHA=",tpha, sep=" "))
print(paste("Tree counting Finished", sep=" "))

rm(dat)

query <- sprintf("UPDATE GY_Lidarassessmentresult SET TPHAn=%f Where standregid=%d",tpha,standregid)
sqlQuery(con, query)

#output<-"C:\\Users\\00028263\\OneDrive - PT. Global Komunikasi Mandiri\\Zachary\\Data\\itd_test\\df.csv"    
#write.table(df,output,append = TRUE, quote = FALSE,row.names = FALSE,col.names = TRUE, sep = ";")
