#Script Plot lidarmetric extraction to DB
# Version: 01.3
# Authors: Zachary Afif
# Created: 31/10/2024
# Last Modified: 03/11/2025


# Read arguments
las<-las_input
x <- x_input
y <- y_input
keyid<-KeyID
standregid<-StandRegID
plot<-plot
species<-species


metrics_echo <- function(ReturnNumber, NumberOfReturns, z=NULL, zmin=NA) {
  
  if (!is.na(zmin) & is.null(z)) {warning("Both z and zmin parameters are required to apply zmin filter. zmin threshold not applied.")}
  
  if (!is.na(zmin) & !is.null(z))  {
    zfilter <- z>zmin
    ReturnNumber <- ReturnNumber[zfilter]
    NumberOfReturns <- NumberOfReturns[zfilter]
  }
  
  
  filter <- ReturnNumber > 0 & NumberOfReturns > 0 & ReturnNumber <= NumberOfReturns
  ReturnNumber <- ReturnNumber[filter]
  NumberOfReturns <- NumberOfReturns[filter]
  
  n = length(ReturnNumber)
  
  first = sum(ReturnNumber == 1)/n * 100
  intermediate = sum(ReturnNumber > 1 & ReturnNumber < NumberOfReturns)/n * 100
  last = sum(ReturnNumber == NumberOfReturns & ReturnNumber > 1)/n * 100
  
  
  #single/multiple
  single <- sum(NumberOfReturns==1) / n * 100
  multiple <- sum(NumberOfReturns > 1) / n * 100
  
  
  out <- list(pfirst = first, pintermidiate = intermediate, plast = last, psingle=single, pmultiple=multiple)
  
  return(out)
}


metrics_set4  <- function(x, y, z,
                          ReturnNumber,NumberOfReturns,
                          zmin=NA, 
                          threshold = c(2,5), 
                          dz=1, 
                          interval_count=10, 
                          zintervals=c(0, 0.15, 2, 5, 10, 20, 30),
                          pixel_size=1,
                          vox_size=1) {
  
  m_set1    <- metrics_set1(z = z, zmin = zmin, threshold = threshold, dz = dz, interval_count = interval_count, zintervals = zintervals)
  m_rumple  <- metrics_rumple(x = x, y = y, z = z, pixel_size = pixel_size)
  m_vox     <- metrics_voxels(x = x, y = y, z = z, vox_size = vox_size, zmin = zmin)
  m_kde     <- metrics_kde(z = z, zmin = zmin)
  m_echo    <- metrics_echo(z = z, ReturnNumber = ReturnNumber, NumberOfReturns=NumberOfReturns)
  m_shape <- lidR::stdshapemetrics(x, y, z)
  m_tree <- lidR::stdtreemetrics(x, y, z)
  
  m <- c(m_set1, m_rumple, m_vox, m_kde, m_echo, m_shape, m_tree)
  
  return(m)
  
}

#read LAS
dat <- readALSLAS(las,select="* -a -i",filter = "-drop_z_below 0 -drop_z_above 30")

#Reproject Point
options(digits = 10)
coords_df<- cbind(x,y)
target.crs=paste0("EPSG:",st_crs(dat)$epsg)
pts=sf_project(from="EPSG:4326",to=target.crs,coords_df)
df<-as.data.frame(pts)
colnames(df)[1]<-"X"
colnames(df)[2]<-"Y"

x_gcs<-df$X
y_gcs<-df$Y

df_final<-data.frame(
  ID=paste0(keyid,"_",plot),
  standregid=standregid,
  keyid=keyid,
  Plot=plot,
  x=x_gcs,
  y=y_gcs,
  species=species)

sf <- sfheaders::sf_point(
  obj = df_final
  , x = "x"
  , y = "y"
) 

st_crs(sf)<-st_crs(dat)$epsg

print(paste("Extract Metric Started", sep=" "))
metric <- plot_metrics(dat,~metrics_set4(X, Y, Z, ReturnNumber, NumberOfReturns, zmin=NA, threshold = c(2,5), dz=1, interval_count=10, zintervals=c(0, 0.15, 2, 5, 10, 20, 30), pixel_size=1, vox_size=1),sf,radius=8.92)
print(paste("Extract Metric Finished", sep=" "))
df_join<-cbind(df_final,metric)

rm(dat)

# r odbc connect - odbcconnect
  
driver<-'{SQL Server};'
host<-'10.30.160.48;'
my_db<-  'fmis_app;'
uid<-'LiDAR;'
pwd<-'LiDAR;'

db <- odbcDriverConnect(paste0("DRIVER={SQL Server};
                                 server=",host,";
                                 database=",my_db,";
                                 uid=",uid,";
                                 pwd=",pwd))


#trv=toJSON(as.list(trv),pretty = TRUE, auto_unbox = TRUE)
#ba=toJSON(as.list(ba),pretty = TRUE, auto_unbox = TRUE)

metricjson=toJSON(df_join)

plot_id<-paste0("36_",standregid,"_",plot)

#test<-data.frame(keyid=keyid,plot=plot,species=species,,ba=toJSON(ba))

print(paste("Begin Metric Insert", sep=" "))
query=paste0("insert INTO GY_plotextract (plot_id,standregid,keyid,species,lidarmetric) Values (","'",plot_id,"'",",","'",standregid,"'",",","'",keyid,"'",",","'",species,"'",",","'",metricjson,"'",")")
res <- sqlQuery(db,query)
print(paste("Metrics Injected", sep=" "))

#output<-str_replace(las,".laz", ".csv")      
#write.table(test,output)
