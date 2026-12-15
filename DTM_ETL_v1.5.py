# ETL Script for Generating DTM.
# Version: 01.5
# Authors: Zachary Afif
# Created: 07/05/2024
# Last Modified: 14/04/2026

import paramiko
import os
import pyodbc
import rpy2.robjects as robjects
from datetime import datetime, timedelta
import rpy2.robjects.packages as rpackages
from rpy2.robjects.packages import importr
import pandas as pd
from subprocess import call
import configparser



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

config = configparser.ConfigParser()
config.read(r"D:\Apps\DFI\script\config.ini")


def connect_sftp93():

    # connect paramiko to SFTP 93
    source_username = config['NAS93']['USERNAME']
    source_host = config['NAS93']['HOST']
    source_password = config['NAS93']['PASSWORD']
    sftp = None
    
    try:
        # Create SSH client for source server
        ssh = paramiko.SSHClient()
        ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        ssh.connect(hostname=source_host, username=source_username, password=source_password,port=8022,banner_timeout=200)
        ssh.get_transport().set_keepalive(300)
                
        # Create SFTP client for source server
        sftp = ssh.open_sftp()
        print("Source SFTP Connected!")
            
    except Exception as e:
        print("An error occurred:", e)
    
    return sftp
        
def connect_sftp94():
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
        ssh.get_transport().set_keepalive(300)
                
        # Create SFTP client for destination server
        sftp = ssh.open_sftp()
                
        print("Dest SFTP Connected!")
            
    except Exception as e:
        print("An error occurred:", e)
    
    return sftp

#Connect to db
con = pyodbc.connect(
    'DRIVER={SQL Server};'
    'SERVER=10.30.160.48;'
    'DATABASE=fmis_app;'
    'UID=LiDAR;'
    'PWD=LiDAR;'
    )

cursor = con.cursor()

def dtm_ext(las_file, folder,las_file_path_loc,las_file_path_sftp,output_sftp,folder_petak,local_dir,petak):
    
    print("Start DTM extraction...")
    sftp93=connect_sftp93()
    sftp94=connect_sftp94()
    try:
        sftp94.get(las_file_path_sftp, las_file_path_loc)
        print(f"Successfully download {las_file_path_loc}")
    except:
        print(f"Already downloaded {las_file_path_loc}") 
    # Load the R script
    with open("D:/Apps/DFI/script/DTM_Generation_v5.R", "r") as r_script:
        r_code = r_script.read()
        
    # Assign the string vector to an R variable
    robjects.r.assign("input_r", las_file_path_loc)
    robjects.r.assign("output_r", local_dir)

    # Execute the modified R code using rpy2
    try:
        print("R Script start running!")
        robjects.r(r_code)
        print("R Script finished running!")
        os.remove(las_file_path_loc)
        loc_petak=petak.split("_")
        for ptk in loc_petak:
            try:
                sql_petak=f"Select * from [FMIS_APP].[dbo].[GY_LiDARAssessmentResult] Where KeyID='{ptk}'"
                df_petak = pd.read_sql(sql_petak, con)
                stdregid=df_petak['StandRegID'][0]
                output_sftp_petak= output_sftp+"/"+ptk
                rst_name=ptk+".Tif"
                rst_name2=str(stdregid)+"_"+ptk+"_DTM.Tif"
                rst_dest=output_sftp_petak+"/"+rst_name2
                folder_petak=local_dir+"/"+distr+"/"  
                rst_source=folder_petak+ptk+"/"+rst_name
                rst_source2=folder_petak+ptk+"/"+rst_name2
                print(f"Renaming from {rst_name} to {rst_name2} successfully uploaded!")
                os.rename(rst_source,rst_source2)
            except:
                print("Renaming error!")
           
        #Push lasmetric to SFTP
            try:
                sftp93.chdir(output_sftp)  # Test if remote_path exists
            except IOError:
                sftp93.mkdir(output_sftp)  # Create remote path if doesn't exist
            try:
                sftp93.chdir(output_sftp_petak)  # Test if remote_path exists
            except IOError:
                sftp93.mkdir(output_sftp_petak) # Create remote path if doesn't exist
              
            #Push lasmetric to SFTP
            try:
                sftp93.put(rst_source2,rst_dest)
                print(f"Data {rst_name2} successfully uploaded!")
            except:
                print(f"Data {rst_name2} not uploaded!")
    except:
        print("R Script failed to run!")


#ls_vendor=['JB_ITC']    
ls_vendor=['RI_TDI','JB_ITC','PB_TDI']
#ls_vendor=['JB_ITC']

for folder in ls_vendor:
    sftp93=connect_sftp93()
    sftp94=connect_sftp94()
    # create an SFTP client object
    parent_dir=f"/Lcca/Digital_Forest_Inventory/01 Data Acquisition/{folder}/01 Classified" #Input folder SFTP
    #parent_dir="/Lcca/Digital_Forest_Inventory/05 Other/test_script_dtm/input/internal/01 Classified" #Input folder SFTP
    vendor_dir = sftp94.listdir(parent_dir)
    output_dir="/Lcca/Digital_Forest_Inventory/04 Raster/" #Output Folder SFTP
    #output_dir="/Lcca/Digital_Forest_Inventory/05 Other/test_script_dtm/output/"

    #district_list = sftp.listdir(output_dir)

    #create List Petak that DTM already exist
    district_list = sftp93.listdir(output_dir)
    col_names =  ['district','petak']  
    df  = pd.DataFrame(columns = col_names) 
    petak_list=[]
    for district in district_list:
        district_folder=output_dir+"/"+district
        petak_list = sftp93.listdir(district_folder)
        for petak in petak_list:
            df=df._append({'district': district,'petak': petak},ignore_index=True)

    #Path for Output file in local
    #local_dir="D:/Apps/DFI/data/DTM/tes" #Output Folder Local
    local_dir="D:/Apps/DFI/data/DTM"
    current_date=(datetime.now() + timedelta(days=-60))
    
    for vendor in vendor_dir:
        print(f"Opening folder {vendor} ...")
        vendor_path=parent_dir+"/"+vendor
        input_folder = sftp94.listdir(vendor_path)
        for folder in input_folder:
            print(f"Opening folder {folder} ...")
            folder_path=vendor_path+"/"+folder
            utime = sftp94.stat(folder_path).st_mtime
            last_modified = datetime.fromtimestamp(utime)
            print(f"Folder last modified on {last_modified}")
            print(f"Current date is {current_date}")
            if (current_date<=last_modified): #Loop through only folder last modified yesterday
            #if (current_date>=last_modified): #Loop through only folder last modified yesterday
                start=datetime.now()
                starttime=datetime.now().strftime("%Y-%m-%d %H:%M:%S") #record process start time
                input_file=sftp94.listdir(folder_path)   
                for las_file in input_file:
                    if las_file.endswith('.laz'):
                        #Path list
                        print(f"Start process {las_file}...time start: {starttime}")
                        petak=las_file.split(".")[0]
                        las_file_path_loc=local_dir+"/"+vendor+"/"+las_file
                        las_file_path_sftp=folder_path+"/"+las_file
                        if (folder=='PB_TDI'):
                            distr=las_file[0:2]
                        else:
                            distr=las_file[0:3]
                        output_sftp = output_dir+distr
                        rst_name=las_file.replace(".laz",".Tif")
                        folder_petak=local_dir+"/"+distr+"/"  
                                        
                                #DTM Extraction
                        if  ((petak.split("_")[0] in df['petak'].values)): #Check if there is any match record in table
                            print(f"File {las_file} has been processed!")
                            try:
                                os.remove(las_file_path_loc)
                            except:
                                pass
                        else: #No match in table (default condition)
                            if(os.path.exists(local_dir+"/"+vendor)):
                                try:
                                    print(f"Folder: {local_dir+'/'+vendor} exist!")
                                    dtm_ext(las_file, folder,las_file_path_loc,las_file_path_sftp,output_sftp,folder_petak,local_dir,petak)
                                    os.remove(las_file_path_loc)
                                except:   
                                    print(f"File {las_file} failed to be processed!")
                                    try:
                                        os.remove(las_file_path_loc)
                                    except:
                                        pass
                            else:
                                os.mkdir(local_dir+'/'+vendor) #create directory if not exist
                                try:
                                    dtm_ext(las_file, folder,las_file_path_loc,las_file_path_sftp,output_sftp,folder_petak,local_dir,petak)
                                    os.remove(las_file_path_loc)
                                except:
                                    print(f"File {las_file} failed to be processed!")
                                    try:
                                        os.remove(las_file_path_loc)
                                    except:
                                        pass
                            
                                
                        end=datetime.now()
                        proctime=end-start
                        proctime_minute=proctime.seconds/60
                        print(f"File {las_file} successfully processed!, time taken {proctime_minute} minutes")
                    
 
#close connection to db
con.close()
print ("processing for batch "+str(current_date)+" is done!")         