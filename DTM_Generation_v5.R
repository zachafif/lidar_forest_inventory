#Script DTM extraction from LiDAR per file
# Version: 05
# Authors: Zachary Afif
# Created: 24/01/2024
# Last Modified: 13/04/2026


library(lidR)
library(sf)
library(raster)
library(terra)
library(stringr)
library(RODBC)


#Declare input and output

#input<-file.choose()

##Setting up the working directory
#wd<-choose.dir(default = "", caption = "Select input folder")
#setwd(wd) #adjust the working directory according to where the file is stored

##Get all file names with .las or .laz extension from wd 
#data_frame_names <- list.files(pattern = "*.laz") #adjust file extention to .laz or .las
#output<-choose.dir(default = "", caption = "Select output folder")
#AOI_input<-"D:/Apps/DFI/script/AOI/LU_WGS84_v2.shp"
#st_crs(AOI)<-32614 #adjust per output

# Read arguments
input <-input_r
output<-output_r

tryCatch({
	#Read data without scan angle
	print(paste("Read Lasfile Started", sep=" "))
	print(Sys.time())
	#las<-paste0(wd,"\\",i)
	dat <- readALSLAS(input,select = "xyzc", filter="-keep_class 2") #read lasfile
},
error = function(e) {
  #what should be done in case of exeption?
  str(e) # prints structure of exeption
})	
#Open landuse File
#AOI_latlong<-st_read(AOI_input)
#AOI<-st_transform(AOI_latlong,crs=dat@crs)
#las_ground<-dat[dat$Classification==2]
#rm(dat)
print(paste("Lasfile Loaded", sep=" "))
print(Sys.time())

##call lasfile by petak name
name <- basename(input)
name_2<- tools::file_path_sans_ext(name)
ptk_list<-list()
len<-lengths(strsplit(name_2, '_')) #to identify/count petak name from lazfile name
j=1
while (j<=len){
  ptk<-scan(text=name_2, sep="_", what="", quiet=TRUE)[j]
  ptk_list<-append(ptk_list,ptk)
  j <- j + 1
}
print(paste("Start processing",name_2, sep=" "))

#Compute DTM
print(paste("Start Generate DEM", sep=" "))
tryCatch({
  #dtm = rasterize_terrain(dat,res=1, algorithm = knnidw(k = 6L, p = 2))
  dtm = rasterize_terrain(dat,res=1, algorithm = tin(),overwrite=TRUE)
  writeRaster(dtm,paste0(output,"\\",name_2,"_dtm.Tif"),overwrite=TRUE)
},
error = function(e) {
  #what should be done in case of exeption?
  str(e) # prints structure of exeption
  dtm = rasterize_terrain(dat,res=1, algorithm = tin(),overwrite=TRUE)
  writeRaster(dtm,paste0(output,"\\",name_2,"_dtm.Tif"),overwrite=TRUE)
}
)


##Clipping Process
for(k in ptk_list){
  print(paste("Start Clipping",k, sep=" "))
  if(!(is.na(k))){
## Connect to LU DB
	tryCatch({
		conn_string <- "Driver={SQL Server};Server=10.30.160.35;Database=fmis_app;Uid=fmisregion;Pwd=fmisregion;"
		conn <- odbcDriverConnect(conn_string)
		
		query <- paste0("SELECT [keyid],area,shape.STAsText() as shape FROM [fmis_app].[dbo].[R_landusereg] WHERE keyid='", k, "'")
		dbpetak <- sqlQuery(conn, query)
		odbcClose(conn)
		
		# Validate query returned data
		if (nrow(dbpetak) == 0) {
			stop(paste("No DB record found for keyid:", k))
		}
		
		petak <- st_as_sf(dbpetak, wkt = "shape")
		st_crs(petak) <- 4326
		petak_trf <- st_transform(petak, crs = dat@crs)
		
		comp_aoi_buff <- st_buffer(petak_trf, 10)
		dtm_cropped <- mask(dtm, comp_aoi_buff, inverse = FALSE)
		
		district <- str_sub(k, 1, 3)
		district_dir <- paste0(output, "\\", district)
		petak_dir <- paste0(district_dir, "\\", k)
		output_name <- paste0(petak_dir, "\\", k, ".Tif")
		
		ifelse(!dir.exists(file.path(district_dir)), dir.create(file.path(district_dir)), FALSE)
		ifelse(!dir.exists(file.path(petak_dir)), dir.create(file.path(petak_dir)), FALSE)
		
		writeRaster(dtm_cropped, output_name, overwrite = TRUE)
		print(paste("Successfully Clipping", k, sep = " "))
		
	}, error = function(e) {
		# Close connection if still open
		if (exists("conn") && !is.null(conn)) {
			try(odbcClose(conn), silent = TRUE)
		}
		print(paste("ERROR processing keyid", k, ":", conditionMessage(e)))
		
	}, warning = function(w) {
		print(paste("WARNING processing keyid", k, ":", conditionMessage(w)))
		# Continue execution despite warning
		invokeRestart("muffleWarning")
	})}
}

print(paste("Finished processing",name_2, sep=" "))
file.remove(paste0(output,"\\",name_2,"_dtm.Tif"))