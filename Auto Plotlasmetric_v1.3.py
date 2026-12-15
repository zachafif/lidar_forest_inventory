# -*- coding: utf-8 -*-
"""
Created on Mon May 13 13:43:07 2024

@author: 00028263
"""

# Batch Script for Automatic Plot lidarmetric Extraction
# Version: 01.3
# Authors: Zachary Afif
# Created: 31/10/2024
# Modified: 03/11/2025

import os
import pyodbc
import rpy2.robjects as robjects
from datetime import datetime, timedelta
import rpy2.robjects.packages as rpackages
from rpy2.robjects.packages import importr
import pandas as pd
import argparse
import paramiko
import configparser

config = configparser.ConfigParser()
config.read(r"D:\Apps\DFI\script\config.ini")

def connect_sftp_source(vendor):

    # connect paramiko to SFTP 93
    source_username = config[vendor]['USERNAME']
    source_host = config[vendor]['HOST']
    source_password = config[vendor]['PASSWORD']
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
        
def connect_sftp_dest(vendor):
    # connect paramiko to SFTP 94
    dest_username = config['NAS94']['USERNAME']
    dest_host = config['NAS94']['HOST']
    dest_password = config['NAS94']['PASSWORD']
    sftp = None

    try:
        # Create SSH client for destination server
        ssh = paramiko.SSHClient()
        ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        ssh.connect(hostname=dest_host, username=dest_username, password=dest_password,port=8022,banner_timeout=200)
                
        # Create SFTP client for destination server
        sftp = ssh.open_sftp()
                
        print("Dest SFTP Connected!")
            
    except Exception as e:
        print("An error occurred:", e)
    
    return sftp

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
    
vendor={'ri_tdi': 'RI_TDI', 'jb_itc': 'JB_ITC', 'pb_tdi': 'PB_TDI'}

# import R's "base" package
base = importr('base')
lidr=importr('lidR')
sf=importr('sf')
lidrmetrics=importr('lidRmetrics')
raster=importr('raster')
reshape=importr('reshape2')
sp=importr('sp')
terra=importr('terra')
tools=importr('tools')
Lmoments=importr('Lmoments')
stringr=importr('stringr')
dplyr=importr('dplyr')
rjson=importr('rjson')
sfheaders=importr('sfheaders')
RODBC=importr('RODBC')

for key, value in vendor.items():  
    print(f"Key: {key}, Value: {value}")
    print(f"start checking vendor {value}")
    source_sftp=connect_sftp_source(value)
    dest_sftp=connect_sftp_dest(value)

    source_file_maindir=f"/PrecForestry/ortho_image/Raw_UAV_Orthomosaic/{key}/DEVELOPMENT/GPS/"
    local_file_maindir="D:/Apps/DFI/temp/"
    lidar_file_maindir=f"/Lcca/Digital_Forest_Inventory/01 Data Acquisition/{value}/02 Normalized/"

    #Loop through Folder in 81 server
    input_folder = source_sftp.listdir(source_file_maindir)
        
    for folder in input_folder: #Loop through folder in normalized directory
        print(f"Opening folder {folder} ...")
        source_file_dir=source_file_maindir+"/"+folder
        local_file_dir=local_file_maindir+"/"+folder

        input_file = source_sftp.listdir(source_file_dir)
        for file in input_file:
            source_file_path=source_file_dir+"/"+file
            local_file_path=local_file_dir+"/"+file
                    
            # Get the last modified time of the file
            utime = source_sftp.stat(source_file_path).st_mtime
            last_modified = datetime.fromtimestamp(utime)
                
            # Get the current time
            current_datetime = datetime.now()
                
            # Calculate the time difference between the last modified time and the current time
            time_difference = current_datetime - last_modified
                
            # Check if the time difference is within one hour
            if time_difference < timedelta(days=1):
                if(os.path.exists(local_file_dir)): # Test if remote_path exists
                    print(f"Folder {local_file_dir} already exist!")
                else:
                    print(f"Creating Folder {local_file_dir}!")
                    os.mkdir(local_file_dir)
                
                #Check if the csv file is exist in local
                if(os.path.exists(local_file_path)):
                    print(f"Folder {local_file_path} already exist!")
                    os.remove(local_file_path)
                else:
                    print(f"Creating Folder {local_file_path}!")
                    pass
                        
                # Get the file from source server
                try:
                    source_sftp.get(source_file_path, local_file_path)
                except:
                    source_sftp = source_ssh.open_sftp()
                    source_sftp.get(source_file_path, local_file_path)
                        
                # Read file
                print(f"Reading CSV File {local_file_path}!")
                df=pd.read_csv(local_file_path,sep=";")
                df.rename(columns={'keyid': 'KeyID'}, inplace=True)
                
                dbcon_48=dbcon48()
                        
                # Open Lidar assessment table
                sql="SELECT * FROM [FMIS_APP].[dbo].[GY_LidarAssessmentResult]"
                df2 = pd.read_sql(sql, dbcon_48[0])
                print("Successful query GY_LidarAssessmentResult!")
                    
                # Open plotmetrics table
                sql2="SELECT * FROM [FMIS_APP].[dbo].[GY_Plotextract]"
                df3 = pd.read_sql(sql2, dbcon_48[0])
                df3['KeyID'] = df3['KeyID'].astype(str)
                print("Successful query GY_plotextract!")
                    
                #Join tables
                df_join1=pd.merge(df,df3,on='KeyID',how='left')
                df_join1=df_join1[df_join1['plot_id'].isnull()]
                df_join1=df_join1[["KeyID", "plot", "X", "Y", "Z"]]
                #df_join1=df
                #df_join1.rename(columns={'keyid': 'KeyID'}, inplace=True)
                df2['KeyID'] = df2['KeyID'].astype(str)
                df_join1['KeyID'] = df_join1['KeyID'].astype(str)
                result = pd.merge(df_join1, df2, how='left', on='KeyID')
                result.rename(columns={'plot': 'plotno'}, inplace=True)
                result=result.dropna(subset=["AssessmentDate"])
                
                dbcon_48[0].close()
                del dbcon_48
                
                
                #Iterate through joined table
                for index, row in result.iterrows():
                    timestamp_str = result.AssessmentDate[index].strftime('%Y%m%d')
                    species=str(result.SpeciesCode[index])
                    standregid=int(result.StandRegID[index])
                    KeyID=str(result.KeyID[index])
                    x_input=float(result.X[index])
                    y_input=float(result.Y[index])
                    plot=int(result.plotno[index])
                    print(f"Processing Petak: {KeyID}!, X: {x_input}!, Y: {y_input}!")
                    
                    lidar_file_path=lidar_file_maindir+timestamp_str+"/"+timestamp_str+"_"+species+"_"+str(standregid)+".laz"
                    local_lidar_path=local_file_maindir+timestamp_str+"_"+species+"_"+str(standregid)+".laz"
                    print(f"Downloading Petak: {lidar_file_path}!!")
                    
                    # Get the file from source server
                    try:
                        dest_sftp.get(lidar_file_path, local_lidar_path)
                        print(f"Petak Downloaded!!")
                    except:
                        os.remove(local_lidar_path)
                        dest_sftp.get(lidar_file_path, local_lidar_path)
                        
                    # Assign the string vector to an R variable
                    robjects.r.assign("las_input", local_lidar_path)
                    robjects.r.assign("x_input", x_input)
                    robjects.r.assign("y_input", y_input)
                    robjects.r.assign("StandRegID", standregid)   
                    robjects.r.assign("KeyID", KeyID)
                    robjects.r.assign("plot", plot)
                    robjects.r.assign("species", species)
                    
                    # Load the R script
                    print(f"Running R Script...")
                    with open("D:/Apps/DFI/script/auto_plotmetrics_v1.3.R", "r") as r_script:
                        r_code = r_script.read()
                    # Execute the modified R code using rpy2
                    try:
                        robjects.r(r_code)
                        os.remove(local_lidar_path)
                        print(f"Successfully extract {local_lidar_path}!")
                    except:
                        print(f"Failed to extract {local_lidar_path}!")
                        os.remove(local_lidar_path)
                        
                print(f"Finished Processing {local_file_path}!")        
                source_sftp.remove(source_file_path)

    # Close source SFTP and SSH connection
    source_sftp.close()
            
    # Close destination SFTP and SSH connection
    dest_sftp.close()

    current_date=datetime.now()
    print ("File transfer for batch "+str(current_date)+" is done!")
