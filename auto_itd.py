# -*- coding: utf-8 -*-
"""
Created on Mon May 13 13:43:07 2024

@author: 00028263
"""

# Batch Script for Automatic Plot lidarmetric Extraction
# Version: 01.2
# Authors: Zachary Afif
# Created: 31/10/2024
# Modified: 17/12/2024

import os
import pyodbc
import rpy2.robjects as robjects
from datetime import datetime, timedelta
import rpy2.robjects.packages as rpackages
from rpy2.robjects.packages import importr
import pandas as pd
import argparse
import paramiko

def connect_sftp_source():

    # connect paramiko to SFTP 93
    source_username = "Lcca"
    source_host = "172.30.178.94"
    source_password = "!mbV0WUW"
    sftp = None
    
    try:
        # Create SSH client for source server
        ssh = paramiko.SSHClient()
        ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        ssh.connect(hostname=source_host, username=source_username, password=source_password,port=8022,banner_timeout=200)
                
        # Create SFTP client for source server
        sftp = ssh.open_sftp()
        print("Source SFTP Connected!")
            
    except Exception as e:
        print("An error occurred:", e)
    
    return sftp

#Connect to db
def dbcon48():
    con = pyodbc.connect(
        'DRIVER={SQL Server};'
        'SERVER=10.30.160.48;'
        'DATABASE=fmis_app;'
        'UID=LiDAR;'
        'PWD=LiDAR;'
        )

    cursor = con.cursor()
    return con,cursor

# import R's "base" package
base = importr('base')
lidr=importr('lidR')
sf=importr('sf')
raster=importr('raster')
sp=importr('sp')
terra=importr('terra')
tools=importr('tools')
RODBC=importr('RODBC')

local_file_maindir="D:/Apps/DFI/temp/"
                 
# Read file
print(f"Reading LiDAR assessment database!")
dbcon_48=dbcon48()
                        
# Open Lidar assessment table
sql=f"""
select *
from GY_Lidarassessmentresult
where period>=202601 and TPHAn is NULL
"""

result = pd.read_sql(sql, dbcon_48[0])
dbcon_48[0].close()
del dbcon_48
print("Successful query!")
               
#Iterate through joined table
for index, row in result.iterrows():
    timestamp_str = result.AssessmentDate[index].strftime('%Y%m%d')
    species=str(result.SpeciesCode[index])
    standregid=int(result.StandRegID[index])
    KeyID=str(result.KeyID[index])
    region=str(result.Region[index])
    area=float(result.Area[index])
    if region=="RIAU":
        vendor="RI_TDI"
    elif region=="SUMSEL":
        vendor="PB_TDI"
    else:
        vendor="JB_ITC"
    print(f"Processing Petak: {KeyID}!")

    lidar_file_maindir=f"/Lcca/Digital_Forest_Inventory/01 Data Acquisition/{vendor}/02 Normalized/"
    lidar_file_path=lidar_file_maindir+timestamp_str+"/"+timestamp_str+"_"+species+"_"+str(standregid)+".laz"
    local_lidar_path=local_file_maindir+timestamp_str+"_"+species+"_"+str(standregid)+".laz"
            
    source_sftp=connect_sftp_source()
            
    print(f"Downloading Petak: {lidar_file_path}!!")
    try:
        # Get the file from source server
        try:
            source_sftp.get(lidar_file_path, local_lidar_path)
            print(f"Petak Downloaded!!")
        except:
            os.remove(local_lidar_path)
            source_sftp.get(lidar_file_path, local_lidar_path)
            print(f"Petak Downloaded!!")
            
        source_sftp.close()
            
        # Assign the string vector to an R variable
        robjects.r.assign("las_input", local_lidar_path)
        robjects.r.assign("StandRegID", standregid)   
        robjects.r.assign("species", species)
        robjects.r.assign("area", area)
                        
        # Load the R script
        print(f"Running R Script...")
        with open("D:/Apps/DFI/script/auto_itd.R", "r") as r_script:
            r_code = r_script.read()
        # Execute the modified R code using rpy2
        try:
            robjects.r(r_code)
            os.remove(local_lidar_path)
            print(f"Successfully processed {local_lidar_path}!")
        except:
            print(f"Failed to processed {local_lidar_path}!")
            os.remove(local_lidar_path)
                            
        print(f"Finished Processing {local_lidar_path}!")
    except:
        print(f"Failed to process petak {KeyID}")


current_date=datetime.now()
print ("File transfer for batch "+str(current_date)+" is done!")